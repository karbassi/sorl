import Foundation

public struct StreamRefused: Error, Equatable, Sendable, LocalizedError {
    public let statusCode: Int

    public init(statusCode: Int) { self.statusCode = statusCode }

    public static func isRefusal(_ statusCode: Int) -> Bool {
        [401, 403, 404, 410].contains(statusCode)
    }

    public var errorDescription: String? { "Stream returned HTTP \(statusCode)" }
}
