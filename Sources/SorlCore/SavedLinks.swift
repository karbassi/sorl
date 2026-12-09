import CryptoKit
import Foundation

public struct SavedLink: Codable, Equatable, Sendable, Identifiable {
    public var id: String { url.absoluteString }
    public let url: URL
    public var title: String
    public var savedAt: Date
    public var kind: LinkKind?
    public var duration: Double?
    public var count: Int?

    public init(url: URL, title: String, savedAt: Date, kind: LinkKind? = nil, duration: Double? = nil, count: Int? = nil) {
        self.url = url
        self.title = title
        self.savedAt = savedAt
        self.kind = kind
        self.duration = duration
        self.count = count
    }

    public var resolvedKind: LinkKind { kind ?? .infer(from: url) }
    public var trailingText: String? { LibraryTrailing.text(kind: resolvedKind, duration: duration, count: count) }
}

public struct SavedLinksStore: Equatable, Sendable {
    public static let limit = 500
    public private(set) var items: [SavedLink]

    public init(items: [SavedLink] = []) {
        self.items = Array(items.prefix(Self.limit))
    }

    public init(decoding data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.init(items: (try? decoder.decode([SavedLink].self, from: data)) ?? [])
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(items)
    }

    public func contains(_ url: URL) -> Bool {
        items.contains { $0.url == url }
    }

    public mutating func save(url: URL, title: String, kind: LinkKind? = nil, duration: Double? = nil, count: Int? = nil,
                              date: Date = Date()) {
        let savedAt = SyncDate.trunc(date)
        items.removeAll { $0.url == url }
        let link = SavedLink(url: url, title: title, savedAt: savedAt, kind: kind, duration: duration, count: count)
        items.insert(link, at: items.firstIndex { $0.savedAt <= savedAt } ?? items.endIndex)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
    }

    public mutating func remove(_ url: URL) {
        items.removeAll { $0.url == url }
    }

    @discardableResult
    public mutating func toggle(url: URL, title: String, kind: LinkKind? = nil, duration: Double? = nil, count: Int? = nil,
                                date: Date = Date()) -> Bool {
        if contains(url) {
            remove(url)
            return false
        }
        save(url: url, title: title, kind: kind, duration: duration, count: count, date: date)
        return true
    }

    public static func changes(from old: Self, to new: Self) -> (upserts: [SavedLink], deletes: [URL]) {
        let oldByURL = Dictionary(old.items.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        let upserts = new.items.filter { link in
            guard let before = oldByURL[link.url] else { return true }
            return !sameContent(before, link)
        }
        let newURLs = Set(new.items.map(\.url))
        let full = new.items.count == Self.limit
        let oldest = new.items.map { SyncDate.trunc($0.savedAt) }.min() ?? .distantPast
        let deletes = old.items
            .filter { !newURLs.contains($0.url) }
            .filter { !(full && SyncDate.trunc($0.savedAt) <= oldest) }
            .map(\.url)
        return (upserts: upserts, deletes: deletes)
    }

    private static func sameContent(_ a: SavedLink, _ b: SavedLink) -> Bool {
        a.title == b.title && a.kind == b.kind && a.duration == b.duration && a.count == b.count
            && SyncDate.trunc(a.savedAt) == SyncDate.trunc(b.savedAt)
    }

    public func recordNameMap(key: SymmetricKey) -> [String: URL] {
        Dictionary(items.map { (SyncRecords.savedRecordName(for: $0.url, key: key), $0.url) }, uniquingKeysWith: { first, _ in first })
    }

    @discardableResult
    public mutating func applyRemote(_ link: SavedLink, hasPendingDelete: Bool = false) -> Bool {
        if hasPendingDelete { return true }
        let savedAt = SyncDate.trunc(link.savedAt)
        if let local = items.first(where: { $0.url == link.url }), SyncDate.trunc(local.savedAt) > savedAt { return false }
        items.removeAll { $0.url == link.url }
        var incoming = link
        incoming.savedAt = savedAt
        items.insert(incoming, at: items.firstIndex { $0.savedAt <= savedAt } ?? items.endIndex)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        return true
    }

    public mutating func applyRemoteDelete(recordName: String, map: [String: URL], hasPendingSave: Bool = false) {
        guard !hasPendingSave, let url = map[recordName] else { return }
        remove(url)
    }
}
