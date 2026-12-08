import Foundation

public enum DroppedLink {
    public static func link(from candidates: [String]) -> MediaLink? {
        for candidate in candidates {
            let text = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 2048, !text.contains(where: \.isWhitespace) else { continue }
            if let link = LinkParser.parse(text) { return link }
        }
        return nil
    }

    public static func weblocURL(from data: Data) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let url = plist["URL"] as? String
        else { return nil }
        return url
    }
}
