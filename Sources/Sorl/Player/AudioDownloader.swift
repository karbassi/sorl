import Foundation
import SorlCore
import os

nonisolated enum AudioDownloader {
    static let chunkSize: Int64 = 4 << 20

    static let maxPlaylistSize = 5 << 20

    static let attemptsPerPart = 3

    enum Failure: Error {
        case tooLarge(Int64)
        case unknownLength
        case shortRead(at: Int64)
        case unsupportedSegments
        case playlistNotFile
        case playlistTooLarge(Int)
        case unsupportedProtocol(String)
        case liveStream
        case rangeIgnored
    }

    private static let log = Logger(subsystem: "com.karbassi.sorl", category: "audio-cache")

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
    }

    private static func downloadHLS(_ track: Track, key: String, into cache: AudioCache,
                                    progress: @escaping @Sendable (_ written: Int64, _ total: Int64) -> Void) async throws {
        let part = try cache.preparePartFile(forKey: key)
        let session = RangeFetch.makeSession(timeout: 30)
        defer { session.invalidateAndCancel() }
        do {
            let (body, servedFrom) = try await fetchWhole(.init(url: track.streamURL, range: nil), headers: track.httpHeaders, session: session)
            guard body.count <= maxPlaylistSize else { throw Failure.playlistTooLarge(body.count) }
            guard let text = String(data: body, encoding: .utf8) else { throw HLSMediaPlaylist.Unsupported.notAPlaylist }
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
