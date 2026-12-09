import Foundation

public enum ByteRange {
    /// The size an Icecast server gives a live stream asked for a range: 2³⁰ − 1, standing in for "endless".
    public static let icecastEndless: Int64 = 1_073_741_823

    /// The resource's total size from a `Content-Range: bytes 0-1/115150454` header, or nil if absent or `*`.
    public static func total(fromContentRange header: String?) -> Int64? {
        guard let header, let slash = header.lastIndex(of: "/") else { return nil }
        return Int64(header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces))
    }

    /// Whether a reply to a byte-range request comes from internet radio rather than a file: any Shoutcast/Icecast
    /// `icy-*` header, or a 206 whose total is Icecast's endless size. Its body never ends, so it can't be downloaded.
    public static func isLiveStream(statusCode: Int, headers: [String: String]) -> Bool {
        let lowered = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        if lowered.keys.contains(where: { $0.hasPrefix("icy-") }) { return true }
        return statusCode == 206 && total(fromContentRange: lowered["content-range"]) == icecastEndless
    }
}
