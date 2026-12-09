import Testing
@testable import SorlCore

@Suite struct ByteRangeTests {
    @Test func parsesContentRangeTotals() {
        #expect(ByteRange.total(fromContentRange: "bytes 0-1/115150454") == 115_150_454)
        #expect(ByteRange.total(fromContentRange: "bytes 0-1/*") == nil)
        #expect(ByteRange.total(fromContentRange: nil) == nil)
    }

    @Test func spotsInternetRadio() {
        #expect(ByteRange.isLiveStream(statusCode: 206, headers: ["Content-Range": "bytes 0-1/1073741823"]))
        #expect(ByteRange.isLiveStream(statusCode: 200, headers: ["icy-br": "128", "Content-Type": "audio/mpeg"]))
        #expect(ByteRange.isLiveStream(statusCode: 206, headers: ["ICY-NAME": "x", "Content-Range": "bytes 0-1/5000"]))
        #expect(!ByteRange.isLiveStream(statusCode: 206, headers: ["content-range": "bytes 0-1/8945229"]))
        #expect(!ByteRange.isLiveStream(statusCode: 200, headers: ["Content-Length": "8945229"]))
    }

    @Test func refusedStatusesMeanTheURLIsDead() {
        #expect(StreamRefused.isRefusal(403))
        #expect(StreamRefused.isRefusal(410))
        #expect(!StreamRefused.isRefusal(206))
        #expect(!StreamRefused.isRefusal(500))
        #expect(StreamRefused(statusCode: 403).localizedDescription == "Stream returned HTTP 403")
    }
}
