import Foundation

public enum LegacyMigration {
    public static let legacyBundleID = "com.jverissimo.undertone"
    public static let doneKey = "migratedFromUndertone"

    public struct Outcome: Equatable, Sendable {
        public var copiedKeys = 0
        public var movedAudio = false

        public init(copiedKeys: Int = 0, movedAudio: Bool = false) {
            self.copiedKeys = copiedKeys
            self.movedAudio = movedAudio
        }
    }

    @discardableResult
    public static func run(defaults: UserDefaults, bundleID: String, cachesDirectory: URL,
                           legacyID: String = legacyBundleID, fileManager: FileManager = .default) -> Outcome {
        guard !defaults.bool(forKey: doneKey) else { return Outcome() }
        var outcome = Outcome()
        outcome.copiedKeys = copyDefaults(from: defaults.persistentDomain(forName: legacyID),
                                          existing: defaults.persistentDomain(forName: bundleID), into: defaults)
        outcome.movedAudio = moveAudio(from: cachesDirectory.appending(path: legacyID).appending(path: "Audio"),
                                       to: cachesDirectory.appending(path: bundleID).appending(path: "Audio"),
                                       fileManager: fileManager)
        defaults.set(true, forKey: doneKey)
        return outcome
    }

    static func copyDefaults(from legacy: [String: Any]?, existing: [String: Any]?, into defaults: UserDefaults) -> Int {
        guard let legacy, !legacy.isEmpty else { return 0 }
        guard (existing ?? [:]).keys.allSatisfy({ $0 == doneKey }) else { return 0 }
        for (key, value) in legacy { defaults.set(value, forKey: key) }
        return legacy.count
    }

    static func moveAudio(from old: URL, to new: URL, fileManager: FileManager) -> Bool {
        guard fileManager.fileExists(atPath: old.path) else { return false }
        if let contents = try? fileManager.contentsOfDirectory(atPath: new.path) {
            guard contents.isEmpty else { return false }
            try? fileManager.removeItem(at: new)
        }
        do {
            try fileManager.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: old, to: new)
            return true
        } catch {
            return false
        }
    }
}
