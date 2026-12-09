import Foundation
import Security

enum ICloudEntitlement {
    static let hasCloudKit: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil)
        guard let services = value as? [String] else { return false }
        return services.contains("CloudKit")
    }()
}
