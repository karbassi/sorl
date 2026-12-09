import Foundation

public struct HLSMediaPlaylist: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public let url: URL
        public let range: ClosedRange<Int64>?

        public init(url: URL, range: ClosedRange<Int64>?) {
            self.url = url
            self.range = range
        }
    }

    public enum Unsupported: Error, Equatable {
        case notAPlaylist
        case masterPlaylist
        case encrypted
        case noSegments
        case byteRangeWithoutOffset
        case live
        case discontinuity
    }

    public let initSection: Part?
    public let segments: [Part]

    public static func parse(_ text: String, baseURL: URL) throws -> HLSMediaPlaylist {
        let text = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.first == "#EXTM3U" else { throw Unsupported.notAPlaylist }

        var initSection: Part?
        var sawMap = false
        var segments: [Part] = []
        var ended = false
        var inSegment = false
        var pendingRange: (length: Int64, offset: Int64?)?
        var previous: (url: URL, end: Int64)?

        for line in lines.dropFirst() {
            if line.hasPrefix("#") {
                let (tag, value) = split(line)
                switch tag {
                case "#EXT-X-STREAM-INF", "#EXT-X-I-FRAME-STREAM-INF":
                    throw Unsupported.masterPlaylist
                case "#EXT-X-KEY":
                    if attributes(value)["METHOD"] != "NONE" { throw Unsupported.encrypted }
                case "#EXT-X-DISCONTINUITY":
                    throw Unsupported.discontinuity
                case "#EXT-X-MAP":
                    if sawMap || !segments.isEmpty { throw Unsupported.discontinuity }
                    sawMap = true
                    let attrs = attributes(value)
                    guard let uri = attrs["URI"], let url = resolve(uri, baseURL) else { throw Unsupported.notAPlaylist }
                    var range: ClosedRange<Int64>?
                    if let spec = attrs["BYTERANGE"] {
                        guard let parsed = byteRange(spec), let offset = parsed.offset else {
                            throw Unsupported.byteRangeWithoutOffset
                        }
                        range = offset...(offset + parsed.length - 1)
                    }
                    initSection = Part(url: url, range: range)
                case "#EXTINF":
                    inSegment = true
                case "#EXT-X-BYTERANGE":
                    guard let parsed = byteRange(value) else { throw Unsupported.notAPlaylist }
                    pendingRange = parsed
                case "#EXT-X-PLAYLIST-TYPE":
                    if value == "EVENT" { throw Unsupported.live }
                case "#EXT-X-ENDLIST":
                    ended = true
                default:
                    break
                }
                continue
            }
            guard inSegment else { continue }
            guard let url = resolve(line, baseURL) else { throw Unsupported.notAPlaylist }
            var range: ClosedRange<Int64>?
            if let pending = pendingRange {
                let offset: Int64
                if let given = pending.offset {
                    offset = given
                } else if let previous, previous.url == url {
                    offset = previous.end + 1
                } else {
                    throw Unsupported.byteRangeWithoutOffset
                }
                range = offset...(offset + pending.length - 1)
                previous = (url, offset + pending.length - 1)
            } else {
                previous = nil
            }
            segments.append(Part(url: url, range: range))
            inSegment = false
            pendingRange = nil
        }

        guard ended else { throw Unsupported.live }
        guard !segments.isEmpty else { throw Unsupported.noSegments }
        return HLSMediaPlaylist(initSection: initSection, segments: segments)
    }

    private static func split(_ line: String) -> (String, String) {
        guard let colon = line.firstIndex(of: ":") else { return (line, "") }
        return (String(line[..<colon]), String(line[line.index(after: colon)...]))
    }

    private static func attributes(_ list: String) -> [String: String] {
        var pairs: [String] = []
        var current = ""
        var quoted = false
        for ch in list {
            if ch == "\"" { quoted.toggle() }
            if ch == ",", !quoted {
                pairs.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        pairs.append(current)

        var result: [String: String] = [:]
        for pair in pairs {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let key = pair[..<eq].trimmingCharacters(in: .whitespaces)
            var value = pair[pair.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") { value = String(value.dropFirst().dropLast()) }
            result[key] = value
        }
        return result
    }

    private static func byteRange(_ spec: String) -> (length: Int64, offset: Int64?)? {
        let parts = spec.split(separator: "@", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let length = Int64(parts[0]), length > 0 else { return nil }
        guard parts.count == 2 else { return (length, nil) }
        guard let offset = Int64(parts[1]), offset >= 0 else { return nil }
        return (length, offset)
    }

    private static func resolve(_ uri: String, _ baseURL: URL) -> URL? {
        URL(string: uri, relativeTo: baseURL)?.absoluteURL
    }
}
