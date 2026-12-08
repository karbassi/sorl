import Foundation

public struct SavedPosition: Codable, Equatable, Sendable {
    public var seconds: Double
    public var duration: Double
    public var updatedAt: Date

    public init(seconds: Double, duration: Double, updatedAt: Date) {
        self.seconds = seconds
        self.duration = duration
        self.updatedAt = updatedAt
    }
}

public struct PlaybackPositions: Equatable, Sendable {
    public static let limit = 200
    public static let minimumDuration: Double = 10 * 60
    public static let edgeMargin: Double = 30

    public private(set) var entries: [String: SavedPosition]

    public init(entries: [String: SavedPosition] = [:]) {
        guard entries.count > Self.limit else {
            self.entries = entries
            return
        }
        let newest = entries.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(Self.limit)
        self.entries = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }

    public init(decoding data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.init(entries: (try? decoder.decode([String: SavedPosition].self, from: data)) ?? [:])
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(entries)
    }

    public subscript(key: String) -> SavedPosition? { entries[key] }

    public func start(forKey key: String, linkStart: Double?) -> Double? {
        entries[key]?.seconds ?? linkStart
    }

    public func position(for url: URL) -> SavedPosition? {
        LinkParser.parse(url.absoluteString).flatMap { entries[$0.cacheKey] }
    }

    public mutating func record(_ seconds: Double, duration: Double?, forKey key: String, at date: Date = Date()) {
        guard let duration, seconds.isFinite else { return }
        guard duration >= Self.minimumDuration, seconds >= Self.edgeMargin, seconds <= duration - Self.edgeMargin else {
            entries[key] = nil
            return
        }
        entries[key] = SavedPosition(seconds: seconds, duration: duration, updatedAt: date)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.updatedAt < $1.value.updatedAt })?.key {
            entries[oldest] = nil
        }
    }

    public mutating func forget(_ key: String) {
        entries[key] = nil
    }
}
