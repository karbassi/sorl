import Foundation
import SorlCore
import os

/// Downloads a track's whole stream into `AudioCache`, so the next play of it needs no network. Works for every site
/// yt-dlp resolves to a plain file or an HLS media playlist.
///
/// The player streams only what it is about to play and keeps none of it, so the file is fetched separately and
/// committed only once every byte is on disk. A plain file is read one bounded range at a time like the loaders. An HLS
/// track has its playlist read, then its init section (if any) and every segment fetched in order and joined into one
/// file. That only works for fMP4 segments or raw MP3/AAC ones; MPEG-TS segments aren't cached.
nonisolated enum AudioDownloader {
    /// Big enough to keep the request count low, still well under the ~10 MB YouTube serves unthrottled.
    static let chunkSize: Int64 = 4 << 20

    /// A media playlist is a few hundred lines; anything this big isn't one.
    static let maxPlaylistSize = 5 << 20

    /// Each HLS part gets this many tries, so one bad GET out of hundreds doesn't lose the whole download.
    static let attemptsPerPart = 3

    enum Failure: Error {
        case tooLarge(Int64)
        case unknownLength
        case shortRead(at: Int64)
        /// HLS segments that don't join into a file AVFoundation can play (MPEG-TS).
        case unsupportedSegments
        /// The stream URL served a playlist where a file was expected.
        case playlistNotFile
        case playlistTooLarge(Int)
        /// A yt-dlp protocol that isn't a plain file or HLS (DASH, RTMP, …).
        case unsupportedProtocol(String)
        /// Internet radio: its body never ends, so there's no file to keep.
        case liveStream
        /// The server answered a byte range with the whole body (HTTP 200).
        case rangeIgnored
    }

    private static let log = Logger(subsystem: "com.karbassi.sorl", category: "audio-cache")

    /// Off the main actor: the writes and the final move are blocking file I/O.
    /// - Parameter progress: work done so far and the total, after each chunk or segment. For a plain file that's bytes;
    ///   for HLS it's segments, since their sizes aren't known up front. The engine uses only the ratio.
    @concurrent
    static func download(_ track: Track, key: String, into cache: AudioCache,
                         progress: @escaping @Sendable (_ written: Int64, _ total: Int64) -> Void = { _, _ in }) async throws {
        if track.isHLS {
            try await downloadHLS(track, key: key, into: cache, progress: progress)
        } else {
            try await downloadFile(track, key: key, into: cache, progress: progress)
        }
    }

    private static func downloadFile(_ track: Track, key: String, into cache: AudioCache,
                                     progress: @escaping @Sendable (_ written: Int64, _ total: Int64) -> Void) async throws {
        // Only a plain file can be read in ranges; a DASH manifest or an RTMP URL would be saved as if it were audio.
        // No protocol is a track resolved before it was recorded.
        if let proto = track.streamProtocol?.lowercased(), proto != "http", proto != "https" {
            throw Failure.unsupportedProtocol(proto)
        }
        let session = RangeFetch.makeSession(timeout: 30)
        defer { session.invalidateAndCancel() }
        try await probe(track, session: session)
        let part = try cache.preparePartFile(forKey: key)
        do {
            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }
            var offset: Int64 = 0
            var total: Int64?
            repeat {
                try Task.checkCancellation()
                let end = min(offset + chunkSize, total ?? .max) - 1
                let (data, reported) = try await RangeFetch.fetch(track.streamURL, headers: track.httpHeaders, from: offset, through: end, session: session)
                if total == nil {
                    // Backstop for an HLS URL with neither an `.m3u8` path nor a recorded protocol.
                    if data.starts(with: Data("#EXTM3U".utf8)) { throw Failure.playlistNotFile }
                    guard let reported else { throw Failure.unknownLength }
                    guard reported <= cache.maxFileSize else { throw Failure.tooLarge(reported) }
                    total = reported
                }
                guard !data.isEmpty else { throw Failure.shortRead(at: offset) }
                try handle.write(contentsOf: data)
                offset += Int64(data.count)
                progress(offset, total!)
            } while offset < total!
            try handle.close()
            try Task.checkCancellation()
            try cache.commit(partFile: part, track: track, forKey: key)
            log.notice("cached \(key, privacy: .public) (\(offset) bytes)")
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw error
        }
    }

    /// Asks for the first two bytes and reads only the reply's headers, so internet radio is turned away before any of
    /// it is fetched. `RangeFetch.fetch` waits for the whole body, which for a radio stream never ends: a 200 one would
    /// grow in memory for as long as it played, and a 206 one trickles in at listening speed.
    private static func probe(_ track: Track, session: URLSession) async throws {
        var request = URLRequest(url: track.streamURL)
        for (name, value) in track.httpHeaders { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        let (bytes, response) = try await session.bytes(for: request)
        bytes.task.cancel()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let headers = Dictionary(http.allHeaderFields.compactMap { key, value in
            (key as? String).map { ($0, "\(value)") }
        }, uniquingKeysWith: { first, _ in first })
        if ByteRange.isLiveStream(statusCode: http.statusCode, headers: headers) { throw Failure.liveStream }
        if http.statusCode == 200 { throw Failure.rangeIgnored }
        // Any other status is left to the first real fetch, which already sorts refusals from server hiccups.
    }

    /// Fetches the media playlist, then its init section and segments one after another, appending each to the part file.
    private static func downloadHLS(_ track: Track, key: String, into cache: AudioCache,
                                    progress: @escaping @Sendable (_ written: Int64, _ total: Int64) -> Void) async throws {
        let part = try cache.preparePartFile(forKey: key)
        let session = RangeFetch.makeSession(timeout: 30)
        defer { session.invalidateAndCancel() }
        do {
            let (body, servedFrom) = try await fetchWhole(.init(url: track.streamURL, range: nil), headers: track.httpHeaders, session: session)
            guard body.count <= maxPlaylistSize else { throw Failure.playlistTooLarge(body.count) }
            guard let text = String(data: body, encoding: .utf8) else { throw HLSMediaPlaylist.Unsupported.notAPlaylist }
            // Relative URIs resolve against where the playlist came from after any redirect, as a player would.
            let playlist = try HLSMediaPlaylist.parse(text, baseURL: servedFrom)

            let joinable = playlist.initSection != nil || ["mp3", "aac"].contains(track.streamExtension?.lowercased() ?? "")
            guard joinable else { throw Failure.unsupportedSegments }

            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }
            var total: Int64 = 0
            func append(_ piece: HLSMediaPlaylist.Part) async throws {
                try Task.checkCancellation()
                let (data, _) = try await fetchWhole(piece, headers: track.httpHeaders, session: session)
                guard !data.isEmpty else { throw Failure.shortRead(at: total) }
                total += Int64(data.count)
                guard total <= cache.maxFileSize else { throw Failure.tooLarge(total) }
                try handle.write(contentsOf: data)
            }

            if let initSection = playlist.initSection { try await append(initSection) }
            let count = playlist.segments.count
            for (index, segment) in playlist.segments.enumerated() {
                try await append(segment)
                progress(Int64(index + 1), Int64(count))
            }
            try handle.close()
            try Task.checkCancellation()
            try cache.commit(partFile: part, track: track, forKey: key)
            log.notice("cached \(key, privacy: .public) (\(total) bytes, \(count) segments)")
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw error
        }
    }

    /// One HLS resource in full and the URL it was finally served from, retried on any failure but a refused URL
    /// (401/403/404/410) or a cancellation: network errors, 5xx, and other statuses such as 429.
    private static func fetchWhole(_ part: HLSMediaPlaylist.Part, headers: [String: String], session: URLSession) async throws -> (data: Data, url: URL) {
        var attempt = 1
        while true {
            do {
                return try await fetchOnce(part, headers: headers, session: session)
            } catch let error as URLError where error.code != .cancelled && attempt < attemptsPerPart {
                log.debug("retrying \(part.url.lastPathComponent, privacy: .public) after \(error.localizedDescription, privacy: .public)")
                try await Task.sleep(for: .milliseconds(500 * attempt))
                attempt += 1
            }
        }
    }

    /// `RangeFetch.fetch` for a byte range (it expects 206); otherwise a plain GET that must answer 200.
    private static func fetchOnce(_ part: HLSMediaPlaylist.Part, headers: [String: String], session: URLSession) async throws -> (data: Data, url: URL) {
        if let range = part.range {
            return (try await RangeFetch.fetch(part.url, headers: headers, from: range.lowerBound, through: range.upperBound, session: session).data, part.url)
        }
        var request = URLRequest(url: part.url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200:
            return (data, http.url ?? part.url)
        case let status where StreamRefused.isRefusal(status):
            throw StreamRefused(statusCode: status)
        default:
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "Stream returned HTTP \(http.statusCode)"])
        }
    }
}
