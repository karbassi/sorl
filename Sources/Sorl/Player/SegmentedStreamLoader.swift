import AVFoundation
import Foundation
import SorlCore
import UniformTypeIdentifiers
import os

nonisolated final class SegmentedStreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "sorl-hls"
    static let initialFetch: Int64 = 64 << 10
    static let indexByteLimit: Int64 = 4 << 20
    static let forwardBufferDuration: TimeInterval = 5 * 60

    let queue = DispatchQueue(label: "com.karbassi.sorl.playlist-loader")
    let assetURL = URL(string: "\(scheme)://stream/playlist.m3u8")!
    private let playlist: Data
    private static let log = Logger(subsystem: "com.karbassi.sorl", category: "stream")

    private init(playlist: Data) {
        self.playlist = playlist
        super.init()
    }

    static func load(streamURL: URL, headers: [String: String]) async throws(StreamRefused) -> SegmentedStreamLoader? {
        let session = RangeFetch.makeSession(timeout: 10)
        defer { session.finishTasksAndInvalidate() }

        var data = Data()
        var wanted = initialFetch
        do {
            while true {
                let (chunk, total) = try await RangeFetch.fetch(streamURL, headers: headers, from: Int64(data.count), through: wanted - 1, session: session)
                guard !chunk.isEmpty else { throw URLError(.zeroByteResource) }
                data.append(chunk)
                switch try SegmentIndex.parse(data) {
                case .index(let index):
                    guard index.coversFile(ofLength: total) else {
                        log.error("segment index does not cover the stream; using the chunked loader")
                        return nil
                    }
                    log.notice("segment index: \(index.segments.count) segments from \(data.count) leading bytes")
                    return SegmentedStreamLoader(playlist: Data(HLSPlaylist.media(index, url: streamURL).utf8))
                case .needsBytes(let needed):
                    guard needed <= indexByteLimit else { throw SegmentIndex.ParseError.noIndex }
                    wanted = min(indexByteLimit, max(needed, Int64(data.count) * 2))
                }
            }
        } catch let refused as StreamRefused {
            log.error("stream refused (HTTP \(refused.statusCode)) while reading its segment index")
            throw refused
        } catch {
            if !Task.isCancelled {
                log.error("no segment index (\(String(describing: error), privacy: .public)); using the chunked loader")
            }
            return nil
        }
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard loadingRequest.request.url?.scheme == Self.scheme else { return false }
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = UTType.m3uPlaylist.identifier
            info.contentLength = Int64(playlist.count)
            info.isByteRangeAccessSupported = true
        }
        if let dataRequest = loadingRequest.dataRequest {
            let start = Int(min(dataRequest.requestedOffset, Int64(playlist.count)))
            let end = dataRequest.requestsAllDataToEndOfResource ? playlist.count : min(playlist.count, start + dataRequest.requestedLength)
            dataRequest.respond(with: playlist.subdata(in: start..<end))
        }
        loadingRequest.finishLoading()
        return true
    }
}
