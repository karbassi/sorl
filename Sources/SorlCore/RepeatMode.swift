public enum RepeatMode: String, CaseIterable, Sendable, Codable {
    case off, all, one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    public var isOn: Bool { self != .off }

    public var label: String {
        switch self {
        case .off: return "Repeat off"
        case .all: return "Repeat all"
        case .one: return "Repeat one"
        }
    }

    public var accessibilityValue: String {
        switch self {
        case .off: return "Off"
        case .all: return "All"
        case .one: return "One"
        }
    }

    public var symbolName: String { self == .one ? "repeat.1" : "repeat" }
}
