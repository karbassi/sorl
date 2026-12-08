import AVFoundation
import Foundation
import SorlCore
import UniformTypeIdentifiers
import os

nonisolated final class ChunkedStreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "sorl-stream"
    static let chunkSize: Int64 = 1 << 20

    let queue = DispatchQueue(label: "com.karbassi.sorl.stream-loader")
    private let streamURL: URL
    private let headers: [String: String]
    private let contentType: String
    private let session: URLSession
    private let log = Logger(subsystem: "com.karbassi.sorl", category: "stream")
    private let state = OSAllocatedUnfairLock(initialState: State())

    private let onRefused: @Sendable (ChunkedStreamLoader, StreamRefused) -> Void

    private struct State {
        var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]
        var contentLength: Int64?
        var reportedRefusal = false
    }

    init(streamURL: URL, headers: [String: String], fileExtension: String?, onRefused: @escaping @Sendable (ChunkedStreamLoader, StreamRefused) -> Void) {
        self.streamURL = streamURL
        self.headers = headers
        self.onRefused = onRefused
        contentType = fileExtension.flatMap { UTType(filenameExtension: $0)?.identifier } ?? UTType.mpeg4Movie.identifier
        session = RangeFetch.makeSession()
        super.init()
    }

    var assetURL: URL {
        var components = URLComponents(url: streamURL, resolvingAgainstBaseURL: false)!
        components.scheme = Self.scheme
        return components.url!
    }

    func cancelAll() {
        let tasks = state.withLock { state in
            defer { state.tasks.removeAll() }
            return Array(state.tasks.values)
        }
        tasks.forEach { $0.cancel() }
        session.invalidateAndCancel()
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        let key = ObjectIdentifier(loadingRequest)
        let request = UncheckedRequest(value: loadingRequest)
        let task = Task { [weak self] in
            await self?.serve(request.value)
            _ = self?.state.withLock { $0.tasks.removeValue(forKey: key) }
        }
        state.withLock { $0.tasks[key] = task }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        state.withLock { $0.tasks.removeValue(forKey: ObjectIdentifier(loadingRequest)) }?.cancel()
    }

    private func serve(_ request: AVAssetResourceLoadingRequest) async {
        do {
            if let info = request.contentInformationRequest {
                info.contentType = contentType
                info.contentLength = try await contentLength()
                info.isByteRangeAccessSupported = true
            }
            if let dataRequest = request.dataRequest {
                let total = try await contentLength()
                var offset = dataRequest.currentOffset
                let end = dataRequest.requestsAllDataToEndOfResource
                    ? total
                    : min(total, dataRequest.requestedOffset + Int64(dataRequest.requestedLength))
                while offset < end {
                    try Task.checkCancellation()
                    let chunk = try await fetch(from: offset, through: min(end, offset + Self.chunkSize) - 1)
                    guard !chunk.isEmpty else {
                        throw URLError(.zeroByteResource, userInfo: [NSLocalizedDescriptionKey: "Stream returned no bytes at offset \(offset)"])
                    }
                    try Task.checkCancellation()
                    dataRequest.respond(with: chunk)
                    offset += Int64(chunk.count)
                }
            }
            request.finishLoading()
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            log.error("stream fetch failed: \(error.localizedDescription, privacy: .public)")
            request.finishLoading(with: error)
            if let refused = error as? StreamRefused, state.withLock({ s in defer { s.reportedRefusal = true }; return !s.reportedRefusal }) {
                onRefused(self, refused)
            }
        }
    }

    private func contentLength() async throws -> Int64 {
        if let known = state.withLock({ $0.contentLength }) { return known }
        _ = try await fetch(from: 0, through: 1)
        guard let known = state.withLock({ $0.contentLength }) else { throw URLError(.cannotParseResponse) }
        return known
    }

    private func fetch(from start: Int64, through end: Int64) async throws -> Data {
        let (data, total) = try await RangeFetch.fetch(streamURL, headers: headers, from: start, through: end, session: session)
        if let total { state.withLock { $0.contentLength = total } }
        return data
    }
}

private struct UncheckedRequest: @unchecked Sendable {
    let value: AVAssetResourceLoadingRequest
}
