import Foundation

public struct Chapter: Equatable, Hashable, Sendable, Codable {
    public var start: Double
    public var end: Double?
    public var title: String

    public init(start: Double, end: Double? = nil, title: String) {
        self.start = start
        self.end = end
        self.title = title
    }
}

extension Track {
    public static let chapterTolerance: Double = 0.5

    public func chapter(at seconds: Double) -> Chapter? {
        chapterIndex(at: seconds).map { chapters[$0] }
    }

    public func nextChapterStart(after seconds: Double) -> Double? {
        guard !chapters.isEmpty else { return nil }
        let next = chapterIndex(at: seconds).map { $0 + 1 } ?? 0
        return chapters.indices.contains(next) ? chapters[next].start : nil
    }

    public func previousChapterStart(from seconds: Double, restartAfter: Double = 3) -> Double? {
        guard !chapters.isEmpty else { return nil }
        guard let index = chapterIndex(at: seconds) else { return 0 }
        if seconds - chapters[index].start > restartAfter { return chapters[index].start }
        return index > 0 ? chapters[index - 1].start : 0
    }

    func chapterIndex(at seconds: Double) -> Int? {
        chapters.lastIndex { $0.start <= seconds + Self.chapterTolerance }
    }
}
