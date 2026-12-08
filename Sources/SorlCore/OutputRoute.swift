public enum OutputRoute {
    public static let headphones = fourCC("hdpn")
    public static let internalSpeakers = fourCC("ispk")

    public static func shouldPause(isPlaying: Bool, previous: UInt32, current: UInt32, previousStillPresent: Bool) -> Bool {
        guard isPlaying, previous != current, previous != 0 else { return false }
        return !previousStillPresent
    }

    public static func shouldPause(isPlaying: Bool, fromDataSource: UInt32, toDataSource: UInt32) -> Bool {
        isPlaying && fromDataSource == headphones && toDataSource == internalSpeakers
    }

    static func fourCC(_ code: String) -> UInt32 {
        code.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }
}
