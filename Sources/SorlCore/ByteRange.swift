import Foundation

public enum ByteRange {
    public static let icecastEndless: Int64 = 1_073_741_823

    public static func total(fromContentRange header: String?) -> Int64? {
        guard let header, let slash = header.lastIndex(of: "/") else { return nil }
        return Int64(header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces))
    }

    public static func isLiveStream(statusCode: Int, headers: [String: String]) -> Bool {
        let lowered = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        if lowered.keys.contains(where: { $0.hasPrefix("icy-") }) { return true }
        return statusCode == 206 && total(fromContentRange: lowered["content-range"]) == icecastEndless
    }
}
