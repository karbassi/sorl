import Foundation

public struct QueueItem: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var videoID: String?
    public var url: URL
    public var title: String
    public var duration: Double?
    public var source: String?

    public init(id: UUID = UUID(), videoID: String?, url: URL, title: String, duration: Double? = nil, source: String? = nil) {
        self.id = id
        self.videoID = videoID
        self.url = url
        self.title = title
        self.duration = duration
        self.source = source
    }

    public init(_ entry: PlaylistEntry, source: String? = nil) {
        self.init(videoID: entry.link.videoID, url: entry.url, title: entry.title, duration: entry.duration,
                  source: source ?? entry.playlistTitle)
    }

    public func copy() -> QueueItem {
        QueueItem(videoID: videoID, url: url, title: title, duration: duration, source: source)
    }

    public var link: MediaLink {
        if let videoID { return MediaLink(original: url, kind: .video(id: videoID)) }
        return LinkParser.parse(url.absoluteString) ?? MediaLink(original: url, kind: .other)
    }

    public var cacheKey: String { link.cacheKey }
}

public struct UpNext: Codable, Equatable, Sendable {
    public static let limit = 500
    public static let playedLimit = 50

    public private(set) var current: QueueItem?
    public private(set) var upcoming: [QueueItem]
    public private(set) var played: [QueueItem]
    public private(set) var sourceTitle: String?
    public private(set) var sourceURL: URL?
    public private(set) var sourceIsMix: Bool

    public init(current: QueueItem? = nil, upcoming: [QueueItem] = [], played: [QueueItem] = [],
                sourceTitle: String? = nil, sourceURL: URL? = nil, sourceIsMix: Bool = false) {
        self.current = current
        self.upcoming = Array(upcoming.prefix(Self.limit))
        self.played = Array(played.suffix(Self.playedLimit))
        self.sourceTitle = sourceTitle
        self.sourceURL = sourceURL
        self.sourceIsMix = sourceIsMix
    }

    public init(decoding data: Data) {
        self = (try? JSONDecoder().decode(UpNext.self, from: data)) ?? UpNext()
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    public var isEmpty: Bool { upcoming.isEmpty }
    public var next: QueueItem? { upcoming.first }

    public var headerSource: String? {
        guard let sourceTitle, upcoming.contains(where: { $0.source == sourceTitle }) else { return nil }
        return sourceTitle
    }

    public func index(of id: QueueItem.ID) -> Int? { upcoming.firstIndex { $0.id == id } }

    public func item(atOffset offset: Int) -> QueueItem? {
        guard let current else { return nil }
        if offset == 0 { return current }
        if offset > 0 { return offset <= upcoming.count ? upcoming[offset - 1] : nil }
        return -offset <= played.count ? played[played.count + offset] : nil
    }

    public func items(fromOffset from: Int, toOffset to: Int) -> (items: [QueueItem], currentIndex: Int?) {
        guard current != nil, from <= to else { return ([], nil) }
        let lower = max(from, -played.count), upper = min(to, upcoming.count)
        guard lower <= upper else { return ([], nil) }
        let items = (lower...upper).compactMap { item(atOffset: $0) }
        return (items, (lower...upper).contains(0) ? -lower : nil)
    }

    public var nowPlayingPosition: (index: Int, count: Int)? {
        guard !upcoming.isEmpty || !played.isEmpty else { return nil }
        return (played.count, played.count + 1 + upcoming.count)
    }

    public func item(withID id: QueueItem.ID) -> QueueItem? {
        if current?.id == id { return current }
        return upcoming.first { $0.id == id } ?? played.first { $0.id == id }
    }

    public mutating func playNow(_ item: QueueItem) {
        retireCurrent()
        current = item
    }

    @discardableResult
    public mutating func advance() -> QueueItem? {
        guard !upcoming.isEmpty else { return nil }
        retireCurrent()
        current = upcoming.removeFirst()
        return current
    }

    @discardableResult
    public mutating func advance(through id: QueueItem.ID) -> QueueItem? {
        guard let i = index(of: id) else { return nil }
        retireCurrent()
        played.append(contentsOf: upcoming[..<i])
        upcoming.removeFirst(i)
        current = upcoming.removeFirst()
        trim()
        return current
    }

    @discardableResult
    public mutating func jump(to id: QueueItem.ID) -> QueueItem? {
        guard let i = index(of: id) else { return nil }
        retireCurrent()
        current = upcoming.remove(at: i)
        return current
    }

    @discardableResult
    public mutating func goBack() -> QueueItem? {
        guard let previous = played.popLast() else { return nil }
        if let current { upcoming.insert(current, at: 0) }
        current = previous
        trim()
        return current
    }

    @discardableResult
    public mutating func wrapAround() -> QueueItem? {
        var all = played
        if let current { all.append(current) }
        guard !all.isEmpty else { return nil }
        played = []
        current = nil
        upcoming = Array((all + upcoming).prefix(Self.limit))
        return advance()
    }

    public mutating func finish() {
        retireCurrent()
        current = nil
    }

    @discardableResult
    public mutating func replace(with entries: [PlaylistEntry], title: String?, sourceURL: URL?, isMix: Bool,
                                 startVideoID: String? = nil, startIndex: Int? = nil) -> QueueItem? {
        let playable = entries.filter(\.isAvailable)
        let title = title ?? entries.first?.playlistTitle
        guard !playable.isEmpty else { return nil }
        let start = Self.startPosition(in: entries, playable: playable, startVideoID: startVideoID, startIndex: startIndex)
        let items = playable[start...].map { QueueItem($0, source: title) }
        retireCurrent()
        current = items.first
        upcoming = Array(items.dropFirst().prefix(Self.limit))
        sourceTitle = title
        self.sourceURL = sourceURL
        sourceIsMix = isMix
        return current
    }

    @discardableResult
    public mutating func append(_ items: [QueueItem]) -> Int {
        let room = max(0, Self.limit - upcoming.count)
        let added = Array(items.prefix(room))
        upcoming.append(contentsOf: added)
        return added.count
    }

    @discardableResult
    public mutating func insertNext(_ items: [QueueItem]) -> Int {
        let room = max(0, Self.limit - upcoming.count)
        let added = Array(items.prefix(room))
        upcoming.insert(contentsOf: added, at: 0)
        return added.count
    }

    @discardableResult
    public mutating func remove(_ id: QueueItem.ID) -> (item: QueueItem, index: Int)? {
        guard let i = index(of: id) else { return nil }
        return (upcoming.remove(at: i), i)
    }

    @discardableResult
    public mutating func move(_ id: QueueItem.ID, to destination: Int) -> Int? {
        guard let i = index(of: id) else { return nil }
        let item = upcoming.remove(at: i)
        let target = max(0, min(destination, upcoming.count))
        upcoming.insert(item, at: target)
        return target
    }

    @discardableResult
    public mutating func move(_ id: QueueItem.ID, by delta: Int) -> Int? {
        guard let i = index(of: id) else { return nil }
        let target = i + delta
        guard upcoming.indices.contains(target) else { return nil }
        return move(id, to: target)
    }

    @discardableResult
    public mutating func clear() -> Int {
        let n = upcoming.count
        upcoming.removeAll()
        return n
    }

    public mutating func restoreQueue(from snapshot: UpNext) {
        upcoming = snapshot.upcoming
        sourceTitle = snapshot.sourceTitle
        sourceURL = snapshot.sourceURL
        sourceIsMix = snapshot.sourceIsMix
    }

    public mutating func update(_ id: QueueItem.ID, title: String? = nil, duration: Double? = nil) {
        func apply(_ item: inout QueueItem) {
            if let title { item.title = title }
            if let duration { item.duration = duration }
        }
        if current?.id == id, var c = current { apply(&c); current = c }
        if let i = upcoming.firstIndex(where: { $0.id == id }) { apply(&upcoming[i]) }
        if let i = played.firstIndex(where: { $0.id == id }) { apply(&played[i]) }
    }

    private mutating func retireCurrent() {
        if let current { played.append(current) }
        trim()
    }

    private mutating func trim() {
        if played.count > Self.playedLimit { played.removeFirst(played.count - Self.playedLimit) }
    }

    static func startPosition(in entries: [PlaylistEntry], playable: [PlaylistEntry], startVideoID: String?, startIndex: Int?) -> Int {
        if let startVideoID, let i = playable.firstIndex(where: { $0.id == startVideoID }) { return i }
        if let startIndex, startIndex >= 1, startIndex <= entries.count {
            let playableBefore = entries[..<(startIndex - 1)].filter(\.isAvailable).count
            return min(playableBefore, playable.count - 1)
        }
        return 0
    }
}
