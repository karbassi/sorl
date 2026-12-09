import Testing
@testable import SorlCore

@Suite struct ByteRangeTests {
    @Test func parsesContentRangeTotals() {
        #expect(ByteRange.total(fromContentRange: "bytes 0-1/115150454") == 115_150_454)
        #expect(ByteRange.total(fromContentRange: "bytes 0-1/*") == nil)
        #expect(ByteRange.total(fromContentRange: nil) == nil)
    }

    @Test func spotsInternetRadio() {
        // Radio Paradise and SomaFM: a 206 with Icecast's endless total.
        #expect(ByteRange.isLiveStream(statusCode: 206, headers: ["Content-Range": "bytes 0-1/1073741823"]))
        // FIP and BBC: a 200 that ignores the range, marked by icy headers.
        #expect(ByteRange.isLiveStream(statusCode: 200, headers: ["icy-br": "128", "Content-Type": "audio/mpeg"]))
        #expect(ByteRange.isLiveStream(statusCode: 206, headers: ["ICY-NAME": "x", "Content-Range": "bytes 0-1/5000"]))
        // A real file, and a plain server that ignores the range: neither is radio.
        #expect(!ByteRange.isLiveStream(statusCode: 206, headers: ["content-range": "bytes 0-1/8945229"]))
        #expect(!ByteRange.isLiveStream(statusCode: 200, headers: ["Content-Length": "8945229"]))
    }

    @Test func refusedStatusesMeanTheURLIsDead() {
        #expect(StreamRefused.isRefusal(403))
        #expect(StreamRefused.isRefusal(410))
        #expect(!StreamRefused.isRefusal(206))
        #expect(!StreamRefused.isRefusal(500))   // a server hiccup, not a dead URL
        #expect(StreamRefused(statusCode: 403).localizedDescription == "Stream returned HTTP 403")
    }
}
