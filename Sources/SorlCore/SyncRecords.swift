import CloudKit
import CryptoKit
import Foundation

public enum SyncZone {
    public static let id = CKRecordZone.ID(zoneName: "Sorl")
}

extension CKRecord {
    func setEncrypted(_ key: String, _ value: (any CKRecordValueProtocol)?) {
        if self[key] != nil { self[key] = nil }
        if let value {
            encryptedValues[key] = value
        } else {
            encryptedValues[key] = nil as String?
        }
    }
}

public enum SyncRecords {
    public static let savedLinkType = "SavedLink"
    public static let syncKeyType = "SyncKey"
    public static let syncKeyRecordName = "sync-key"

    public static func savedRecordName(for url: URL, key: SymmetricKey) -> String {
        "saved-" + SyncHash.keyedHex(url.absoluteString, key: key)
    }

    public static func record(for link: SavedLink, key: SymmetricKey, base: CKRecord?) -> CKRecord {
        let record = base ?? CKRecord(
            recordType: savedLinkType,
            recordID: CKRecord.ID(recordName: savedRecordName(for: link.url, key: key), zoneID: SyncZone.id)
        )
        record.setEncrypted("url", link.url.absoluteString)
        record.setEncrypted("title", link.title)
        record.setEncrypted("savedAt", SyncDate.trunc(link.savedAt))
        record.setEncrypted("kind", link.kind?.rawValue)
        record.setEncrypted("duration", link.duration)
        record.setEncrypted("count", link.count.map { Int64($0) })
        return record
    }

    public static func savedLink(from record: CKRecord) -> SavedLink? {
        let values = record.encryptedValues
        guard let urlString = values["url"] as? String, let url = URL(string: urlString), url.scheme != nil,
              let title = values["title"] as? String,
              let savedAt = values["savedAt"] as? Date
        else { return nil }
        let kind = (values["kind"] as? String).flatMap(LinkKind.init(rawValue:))
        let duration = (values["duration"] as? NSNumber)?.doubleValue
        let count = (values["count"] as? NSNumber).map { Int($0.int64Value) }
        return SavedLink(url: url, title: title, savedAt: SyncDate.trunc(savedAt), kind: kind, duration: duration, count: count)
    }

    public static func syncKeyRecord(key: SymmetricKey, base: CKRecord?) -> CKRecord {
        let record = base ?? CKRecord(
            recordType: syncKeyType,
            recordID: CKRecord.ID(recordName: syncKeyRecordName, zoneID: SyncZone.id)
        )
        record.setEncrypted("key", key.withUnsafeBytes { Data($0) })
        let createdAt = (record.encryptedValues["createdAt"] as? Date) ?? SyncDate.trunc(Date())
        record.setEncrypted("createdAt", createdAt)
        return record
    }

    public static func syncKey(from record: CKRecord) -> SymmetricKey? {
        guard let data = record.encryptedValues["key"] as? Data, data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }
}
