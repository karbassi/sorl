import Foundation

public struct Track: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var title: String
    public var channel: String?
    public var duration: Double?
    public var webpageURL: URL?
    public var thumbnailURL: URL?
    public var streamURL: URL
    public var streamExtension: String?
    public var audioCodec: String?
    public var streamProtocol: String?
    public var httpHeaders: [String: String]
    public var expiresAt: Date?
    public var extractor: String?
    public var chapters: [Chapter]

    public init(
        id: String, title: String, channel: String? = nil, duration: Double? = nil,
        webpageURL: URL? = nil, thumbnailURL: URL? = nil, streamURL: URL,
        streamExtension: String? = nil, audioCodec: String? = nil, streamProtocol: String? = nil,
        httpHeaders: [String: String] = [:], expiresAt: Date? = nil, extractor: String? = nil,
        chapters: [Chapter] = []
    ) {
        self.id = id
        self.title = title
        self.channel = channel
        self.duration = duration
        self.webpageURL = webpageURL
        self.thumbnailURL = thumbnailURL
        self.streamURL = streamURL
        self.streamExtension = streamExtension
        self.audioCodec = audioCodec
        self.streamProtocol = streamProtocol
        self.httpHeaders = httpHeaders
        self.expiresAt = expiresAt
        self.extractor = extractor
        self.chapters = chapters
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        channel = try c.decodeIfPresent(String.self, forKey: .channel)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        webpageURL = try c.decodeIfPresent(URL.self, forKey: .webpageURL)
        thumbnailURL = try c.decodeIfPresent(URL.self, forKey: .thumbnailURL)
        streamURL = try c.decode(URL.self, forKey: .streamURL)
        streamExtension = try c.decodeIfPresent(String.self, forKey: .streamExtension)
        audioCodec = try c.decodeIfPresent(String.self, forKey: .audioCodec)
        streamProtocol = try c.decodeIfPresent(String.self, forKey: .streamProtocol)
        httpHeaders = try c.decode([String: String].self, forKey: .httpHeaders)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        extractor = try c.decodeIfPresent(String.self, forKey: .extractor)
        chapters = try c.decodeIfPresent([Chapter].self, forKey: .chapters) ?? []
    }

    public var userAgent: String? { httpHeaders["User-Agent"] }

    public var isYouTube: Bool { extractor?.lowercased().hasPrefix("youtube") ?? false }

    public var isHLS: Bool {
        streamProtocol?.hasPrefix("m3u8") == true || streamURL.pathExtension.lowercased() == "m3u8"
    }

    public var artworkURL: URL? {
        isYouTube ? URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg") : thumbnailURL
    }

    public func isExpired(at now: Date = Date(), margin: TimeInterval = 120) -> Bool {
        guard let expiresAt else { return false }
        return now.addingTimeInterval(margin) >= expiresAt
    }

    public static func decode(fromYTDLPJSON data: Data) throws -> Track {
        let info: YTDLPInfo
        do {
            info = try JSONDecoder().decode(YTDLPInfo.self, from: data)
        } catch {
            throw YTDLPFailure.invalidOutput
        }
        guard let urlString = info.url, let streamURL = URL(string: urlString) else {
            throw YTDLPFailure.invalidOutput
        }
        return Track(
            id: info.id,
            title: info.title ?? info.id,
            channel: info.channel ?? info.uploader,
            duration: info.duration,
            webpageURL: info.webpageURL.flatMap(URL.init(string:)),
            thumbnailURL: info.thumbnail.flatMap(URL.init(string:)),
            streamURL: streamURL,
            streamExtension: info.ext,
            audioCodec: info.acodec,
            streamProtocol: info.protocol_,
            httpHeaders: (info.httpHeaders ?? [:]).filter { $0.key == "User-Agent" },
            expiresAt: expiry(from: streamURL),
            extractor: info.extractor,
            chapters: chapters(from: info.chapters ?? [])
        )
    }

    private static func chapters(from raw: [YTDLPChapter]) -> [Chapter] {
        let timed = raw.compactMap { c in c.startTime.map { (start: $0, end: c.endTime, title: c.title) } }
        return timed.sorted { $0.start < $1.start }.enumerated().map { i, c in
            let title = c.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Chapter(start: c.start, end: c.end, title: title.isEmpty ? "Chapter \(i + 1)" : title)
        }
    }

    static func expiry(from url: URL) -> Date? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let raw = items.first(where: { $0.name == "expire" || $0.name == "expires" })?.value,
              let seconds = TimeInterval(raw)
        else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}

private struct YTDLPInfo: Decodable {
    let id: String
    let title: String?
    let channel: String?
    let uploader: String?
    let duration: Double?
    let webpageURL: String?
    let thumbnail: String?
    let url: String?
    let ext: String?
    let acodec: String?
    let protocol_: String?
    let httpHeaders: [String: String]?
    let extractor: String?
    let chapters: [YTDLPChapter]?

    enum CodingKeys: String, CodingKey {
        case id, title, channel, uploader, duration, thumbnail, url, ext, acodec, extractor, chapters
        case protocol_ = "protocol"
        case webpageURL = "webpage_url"
        case httpHeaders = "http_headers"
    }
}

private struct YTDLPChapter: Decodable {
    let startTime: Double?
    let endTime: Double?
    let title: String?

    enum CodingKeys: String, CodingKey {
        case title
        case startTime = "start_time"
        case endTime = "end_time"
    }
}
