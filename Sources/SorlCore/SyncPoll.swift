import Foundation

public enum SyncPoll {
    public static let interval: TimeInterval = 300
    public static let tolerance: TimeInterval = 60

    public struct Conditions: Equatable, Sendable {
        public var syncEnabled: Bool
        public var isDemo: Bool
        public var engineRunning: Bool
        public var keyReady: Bool
        public var isAsleep: Bool
        public var isScreenLocked: Bool

        public init(syncEnabled: Bool, isDemo: Bool, engineRunning: Bool, keyReady: Bool,
                    isAsleep: Bool, isScreenLocked: Bool) {
            self.syncEnabled = syncEnabled
            self.isDemo = isDemo
            self.engineRunning = engineRunning
            self.keyReady = keyReady
            self.isAsleep = isAsleep
            self.isScreenLocked = isScreenLocked
        }
    }

    public static func shouldRun(_ c: Conditions) -> Bool {
        c.syncEnabled && !c.isDemo && c.engineRunning && c.keyReady && !c.isAsleep && !c.isScreenLocked
    }

    public static func delay(lastSuccess: Date?, now: Date, interval: TimeInterval = interval) -> TimeInterval {
        guard let lastSuccess else { return interval }
        let elapsed = now.timeIntervalSince(lastSuccess)
        return min(interval, max(0, interval - elapsed))
    }
}
