import Foundation

public enum RangeFetch {
    public static func fetch(_ url: URL, headers: [String: String], from start: Int64, through end: Int64, session: URLSession) async throws -> (data: Data, total: Int64?) {
        var request = URLRequest(url: url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 206:
            return (data, ByteRange.total(fromContentRange: http.value(forHTTPHeaderField: "Content-Range")))
        case 200:
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "Stream ignored the byte range (HTTP 200)"])
        case let status where StreamRefused.isRefusal(status):
            throw StreamRefused(statusCode: status)
        default:
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "Stream returned HTTP \(http.statusCode)"])
        }
    }

    public static func makeSession(timeout: TimeInterval? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        if let timeout { config.timeoutIntervalForRequest = timeout }
        return URLSession(configuration: config)
    }
}
