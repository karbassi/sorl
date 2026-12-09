import CloudKit
import Foundation

public enum ShortcutState: Sendable {
    case set(String)
    case disabled

    public static func defaultsKey(_ rawValue: String) -> String {
        "KeyboardShortcuts_" + rawValue
    }

    public init?(storedValue: Any?) {
        guard let storedValue else { return nil }
        if let string = storedValue as? String {
            self = .set(string)
            return
        }
        guard CFGetTypeID(storedValue as CFTypeRef) == CFBooleanGetTypeID(),
              let bool = storedValue as? Bool, !bool
        else { return nil }
        self = .disabled
    }

    public var storedValue: Any {
        switch self {
        case .set(let json): json
        case .disabled: false
        }
    }

    public static func same<S: Decodable & Equatable>(_ a: Self, _ b: Self, as type: S.Type) -> Bool {
        switch (a, b) {
        case (.disabled, .disabled):
            return true
        case (.set(let x), .set(let y)):
            let decoder = JSONDecoder()
            guard let dx = try? decoder.decode(S.self, from: Data(x.utf8)),
                  let dy = try? decoder.decode(S.self, from: Data(y.utf8))
            else { return false }
            return dx == dy
        default:
            return false
        }
    }
}

public enum ShortcutSync {
    public static let shortcutType = "Shortcut"
    public static let recordPrefix = "shortcut-"

    public static func recordName(for rawValue: String) -> String {
        recordPrefix + rawValue
    }

    public static func record(name rawValue: String, state: ShortcutState, modifiedAt: Date, base: CKRecord?) -> CKRecord {
        let record = base ?? CKRecord(
            recordType: shortcutType,
            recordID: CKRecord.ID(recordName: recordName(for: rawValue), zoneID: SyncZone.id)
        )
        switch state {
        case .set(let json):
            record.setEncrypted("state", "set")
            record.setEncrypted("value", json)
        case .disabled:
            record.setEncrypted("state", "disabled")
            record.setEncrypted("value", nil)
        }
        record.setEncrypted("modifiedAt", SyncDate.trunc(modifiedAt))
        return record
    }

    public static func shortcut(from record: CKRecord) -> (name: String, state: ShortcutState, modifiedAt: Date)? {
        let recordName = record.recordID.recordName
        guard recordName.hasPrefix(recordPrefix) else { return nil }
        let name = String(recordName.dropFirst(recordPrefix.count))
        let values = record.encryptedValues
        guard !name.isEmpty,
              let stateString = values["state"] as? String,
              let modifiedAt = values["modifiedAt"] as? Date
        else { return nil }
        let state: ShortcutState
        switch stateString {
        case "set":
            guard let json = values["value"] as? String else { return nil }
            state = .set(json)
        case "disabled":
            state = .disabled
        default:
            return nil
        }
        return (name, state, SyncDate.trunc(modifiedAt))
    }

    public static func localWins(local: Date?, remote: Date) -> Bool {
        (local ?? .distantPast) > remote
    }

    public static func nextStamp(previous: Date?, now: Date) -> Date {
        max(SyncDate.trunc(now), (previous ?? .distantPast) + 1)
    }

    public static func firstEnableStamp(isInitial: Bool, existing: Date?, now: Date) -> Date {
        if isInitial { return .distantPast }
        return existing ?? SyncDate.trunc(now)
    }
}

public struct ShortcutTimes: Equatable, Sendable {
    public var entries: [String: Date]

    public init(entries: [String: Date] = [:]) {
        self.entries = entries
    }

    public init(decoding data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.init(entries: (try? decoder.decode([String: Date].self, from: data)) ?? [:])
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(entries)
    }

    public subscript(name: String) -> Date? {
        get { entries[name] }
        set { entries[name] = newValue }
    }
}
