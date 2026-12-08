import Foundation
import SorlCore
import os

nonisolated enum AudioDownloader {
    static let chunkSize: Int64 = 4 << 20

    enum Failure: Error {
        case tooLarge(Int64)
        case unknownLength
        case shortRead(at: Int64)
    }

    private static let log = Logger(subsystem: "com.karbassi.sorl", category: "audio-cache")

    @concurrent
    static func download(_ track: Track, key: String, into cache: AudioCache,
                         progress: @escaping @Sendable (_ written: Int64, _ total: Int64) -> Void = { _, _ in }) async throws {
        let part = try cache.preparePartFile(forKey: key)
        let session = RangeFetch.makeSession(timeout: 30)
        defer { session.invalidateAndCancel() }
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
}
