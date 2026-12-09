import CryptoKit
import Foundation

public struct AudioCache: Sendable {
    public static let defaultCapacity: Int64 = 2_000_000_000

    public struct Entry: Codable, Equatable, Sendable {
        public let track: Track
        public let fileName: String
        public let byteCount: Int64
        public var key: String? = nil
    }

    public struct Usage: Equatable, Sendable {
        public let key: String
        public let byteCount: Int64
        public let lastPlayed: Date
    }

    public let directory: URL
    public let capacity: Int64

    public init(directory: URL, capacity: Int64 = defaultCapacity) {
        self.directory = directory
        self.capacity = capacity
    }

    public static func standard(bundleIdentifier: String?, capacity: Int64 = defaultCapacity) -> AudioCache {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return AudioCache(directory: caches.appending(path: bundleIdentifier ?? "com.karbassi.sorl").appending(path: "Audio"),
                          capacity: capacity)
    }

    public func withCapacity(_ capacity: Int64) -> AudioCache {
        AudioCache(directory: directory, capacity: capacity)
    }

    public var maxFileSize: Int64 { capacity / 4 }

    private static let sidecarExtension = "json"
    private static let partExtension = "part"
    private static let keyCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    static let maxBaseNameLength = 200

    static func baseName(forKey key: String) -> String {
        if let encoded = key.addingPercentEncoding(withAllowedCharacters: keyCharacters), encoded.utf8.count <= maxBaseNameLength {
            return encoded
        }
        return "sha256-" + SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func sidecarURL(forKey key: String) -> URL {
        directory.appending(path: Self.baseName(forKey: key)).appendingPathExtension(Self.sidecarExtension)
    }

    public func partURL(forKey key: String) -> URL {
        directory.appending(path: Self.baseName(forKey: key)).appendingPathExtension(Self.partExtension)
    }

    public func entry(forKey key: String) -> (track: Track, file: URL)? {
        guard let entry = readEntry(at: sidecarURL(forKey: key)) else { return nil }
        let file = directory.appending(path: entry.fileName)
        guard Self.size(of: file) == entry.byteCount else { return nil }
        return (entry.track, file)
    }

    public func contains(_ key: String) -> Bool { entry(forKey: key) != nil }

    public func touch(_ key: String, now: Date = Date()) {
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: sidecarURL(forKey: key).path)
    }

    public var totalSize: Int64 {
        files().reduce(0) { $0 + (Self.size(of: $1) ?? 0) }
    }

    public func usage() -> [Usage] {
        files().filter { $0.pathExtension == Self.sidecarExtension }.compactMap { sidecar in
            guard let entry = readEntry(at: sidecar),
                  let size = Self.size(of: directory.appending(path: entry.fileName)), size == entry.byteCount else { return nil }
            let played = (try? sidecar.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let key = entry.key ?? sidecar.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? ""
            return Usage(key: key, byteCount: size, lastPlayed: played)
        }
    }

    @discardableResult
    public func commit(partFile: URL, track: Track, forKey key: String, now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        guard let byteCount = Self.size(of: partFile), byteCount > 0 else { throw CocoaError(.fileReadCorruptFile) }
        remove(forKey: key)
        let fileName = Self.baseName(forKey: key) + "." + (track.streamExtension ?? "m4a")
        let file = directory.appending(path: fileName)
        try fm.moveItem(at: partFile, to: file)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(Entry(track: track, fileName: fileName, byteCount: byteCount, key: key)).write(to: sidecarURL(forKey: key), options: .atomic)
        touch(key, now: now)
        evict(keeping: key)
        return file
    }

    public func preparePartFile(forKey key: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let part = partURL(forKey: key)
        try? FileManager.default.removeItem(at: part)
        guard FileManager.default.createFile(atPath: part.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        return part
    }

    public func remove(forKey key: String) {
        let sidecar = sidecarURL(forKey: key)
        let fileName = readEntry(at: sidecar)?.fileName
        try? FileManager.default.removeItem(at: sidecar)
        if let fileName { try? FileManager.default.removeItem(at: directory.appending(path: fileName)) }
    }

    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    public func evict(keeping: String? = nil) {
        for key in Self.evictionPlan(usage(), capacity: capacity, keeping: keeping) {
            remove(forKey: key)
        }
    }

    public func sweep() {
        let owned = Set(files().filter { $0.pathExtension == Self.sidecarExtension }.compactMap { readEntry(at: $0)?.fileName })
        for file in files() where file.pathExtension != Self.sidecarExtension && !owned.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    public static func evictionPlan(_ usage: [Usage], capacity: Int64, keeping: String?) -> [String] {
        var total = usage.reduce(0) { $0 + $1.byteCount }
        var plan: [String] = []
        for item in usage.sorted(by: { $0.lastPlayed < $1.lastPlayed }) where total > capacity && item.key != keeping {
            plan.append(item.key)
            total -= item.byteCount
        }
        return plan
    }

    private func readEntry(at sidecar: URL) -> Entry? {
        guard let data = try? Data(contentsOf: sidecar) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Entry.self, from: data)
    }

    private func files() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
    }

    private static func size(of url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }
}
