public enum PlaybackSpeed: Double, CaseIterable, Sendable, Identifiable {
    case slower = 0.75
    case normal = 1.0
    case quick = 1.25
    case faster = 1.5
    case fastest = 1.75
    case double = 2.0

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .slower: return "0.75×"
        case .normal: return "1×"
        case .quick: return "1.25×"
        case .faster: return "1.5×"
        case .fastest: return "1.75×"
        case .double: return "2×"
        }
    }

    public var next: PlaybackSpeed {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    public var previous: PlaybackSpeed {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + all.count - 1) % all.count]
    }
}
