import CryptoKit
import Foundation

public enum SyncHash {
    public static func hex(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func keyedHex(_ s: String, key: SymmetricKey) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(s.utf8), using: key).map { String(format: "%02x", $0) }.joined()
    }
}

public enum SyncDate {
    public static func trunc(_ d: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: floor(d.timeIntervalSinceReferenceDate))
    }
}
