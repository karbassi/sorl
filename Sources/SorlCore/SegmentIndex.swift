import Foundation

public struct SegmentIndex: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public var offset: Int64
        public var size: Int64
        public var duration: Double

        public init(offset: Int64, size: Int64, duration: Double) {
            self.offset = offset
            self.size = size
            self.duration = duration
        }

        public var end: Int64 { offset + size }
    }

    public var initRange: Range<Int64>
    public var timescale: UInt32
    public var segments: [Segment]

    public init(initRange: Range<Int64>, timescale: UInt32, segments: [Segment]) {
        self.initRange = initRange
        self.timescale = timescale
        self.segments = segments
    }

    public func coversFile(ofLength length: Int64?) -> Bool {
        guard let length, let last = segments.last else { return false }
        return last.end == length
    }

    public enum ParseResult: Equatable, Sendable {
        case index(SegmentIndex)
        case needsBytes(Int64)
    }

    public enum ParseError: Error, Equatable, Sendable {
        case malformed
        case noIndex
        case unsupported
    }

    public static func parse(_ data: Data) throws -> ParseResult {
        let bytes = ByteReader(data)
        var offset: Int64 = 0
        var moovEnd: Int64?
        while true {
            guard offset <= Int64.max - 8 else { throw ParseError.malformed }
            guard bytes.count >= offset + 8 else { return .needsBytes(offset + 8) }
            var size = Int64(bytes.uint(at: offset, width: 4))
            let type = bytes.fourCC(at: offset + 4)
            var headerSize: Int64 = 8
            if size == 1 {
                guard bytes.count >= offset + 16 else { return .needsBytes(offset + 16) }
                guard let large = Int64(exactly: bytes.uint(at: offset + 8, width: 8)) else { throw ParseError.malformed }
                size = large
                headerSize = 16
            } else if size == 0 {
                throw ParseError.noIndex
            }
            guard size >= headerSize, offset <= Int64.max - size else { throw ParseError.malformed }
            let end = offset + size
            switch type {
            case "moov":
                moovEnd = end
            case "sidx":
                guard let moovEnd else { throw ParseError.unsupported }
                guard bytes.count >= end else { return .needsBytes(end) }
                return .index(try parseSIDX(bytes, from: offset + headerSize, to: end, initEnd: moovEnd))
            case "moof", "mdat":
                throw ParseError.noIndex
            default:
                break
            }
            offset = end
        }
    }

    private static func parseSIDX(_ bytes: ByteReader, from start: Int64, to end: Int64, initEnd: Int64) throws -> SegmentIndex {
        var p = start
        func require(_ length: Int64) throws {
            guard p + length <= end else { throw ParseError.malformed }
        }
        try require(12)
        let version = bytes.uint(at: p, width: 1)
        let timescale = UInt32(bytes.uint(at: p + 8, width: 4))
        p += 12
        let firstOffset: UInt64
        switch version {
        case 0:
            try require(8)
            firstOffset = bytes.uint(at: p + 4, width: 4)
            p += 8
        case 1:
            try require(16)
            firstOffset = bytes.uint(at: p + 8, width: 8)
            p += 16
        default:
            throw ParseError.unsupported
        }
        try require(4)
        let count = Int64(bytes.uint(at: p + 2, width: 2))
        p += 4
        guard timescale > 0, count > 0 else { throw ParseError.malformed }
        try require(count * 12)
        guard let first = Int64(exactly: firstOffset), end <= Int64.max - first else { throw ParseError.malformed }

        var offset = end + first
        var segments: [Segment] = []
        segments.reserveCapacity(Int(count))
        for _ in 0..<count {
            let reference = bytes.uint(at: p, width: 4)
            guard reference & 0x8000_0000 == 0 else { throw ParseError.unsupported }
            let size = Int64(reference & 0x7FFF_FFFF)
            guard offset <= Int64.max - size else { throw ParseError.malformed }
            let ticks = bytes.uint(at: p + 4, width: 4)
            segments.append(Segment(offset: offset, size: size, duration: Double(ticks) / Double(timescale)))
            offset += size
            p += 12
        }
        return SegmentIndex(initRange: 0..<initEnd, timescale: timescale, segments: segments)
    }
}

private struct ByteReader {
    let bytes: [UInt8]

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    var count: Int64 { Int64(bytes.count) }

    func uint(at offset: Int64, width: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<width { value = value << 8 | UInt64(bytes[Int(offset) + i]) }
        return value
    }

    func fourCC(at offset: Int64) -> String {
        String(decoding: bytes[Int(offset)..<Int(offset) + 4], as: UTF8.self)
    }
}
