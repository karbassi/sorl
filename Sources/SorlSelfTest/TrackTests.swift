import Foundation
import Testing
@testable import SorlCore

@Suite struct TrackTests {
    @Test func decodesRealOutput() throws {
        let track = try Track.decode(fromYTDLPJSON: Data(Fixtures.videoJSON.utf8))
        #expect(track.id == "test-vid_02")
        #expect(track.title.hasPrefix("Sample Video"))
        #expect(track.channel == "Sample Channel")
        #expect(track.duration == 635)
        #expect(track.streamExtension == "m4a")
        #expect(track.audioCodec == "mp4a.40.2")
        #expect(track.streamURL.host() == "media.example.com")
        #expect(track.userAgent?.hasPrefix("Mozilla/5.0") == true)
        #expect(track.isYouTube)
        #expect(track.artworkURL?.absoluteString == "https://i.ytimg.com/vi/test-vid_02/mqdefault.jpg")
        #expect(track.expiresAt == Date(timeIntervalSince1970: 1788564066))
        #expect(track.streamProtocol == "https")
        #expect(!track.isHLS)
    }

    @Test func decodesSoundCloudHLS() throws {
        let track = try Track.decode(fromYTDLPJSON: Data(Fixtures.soundcloudHLSJSON.utf8))
        #expect(track.streamProtocol == "m3u8_native")
        #expect(track.streamExtension == "m4a")
        #expect(track.audioCodec == "mp4a.40.2")
        #expect(track.isHLS)
        #expect(track.expiresAt == Date(timeIntervalSince1970: 1788564066))
    }

    @Test func progressiveSoundCloudIsNotHLS() throws {
        let track = try Track.decode(fromYTDLPJSON: Data(Fixtures.soundcloudTrackJSON.utf8))
        #expect(track.streamProtocol == nil)
        #expect(!track.isHLS)
    }

    @Test func cachedTrackWithoutProtocolIsHLSByURL() throws {
        let original = Track(id: "abc", title: "t", streamURL: URL(string: "https://media.example.com/sample-track/playlist.m3u8?expires=1&Signature=abc")!, streamProtocol: "m3u8_native", extractor: "soundcloud")
        var dict = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        #expect(dict.removeValue(forKey: "streamProtocol") != nil)
        let legacy = try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: dict))
        #expect(legacy.streamProtocol == nil)
        #expect(legacy.isHLS)
    }

    @Test func expiryIsCheckedWithMargin() throws {
        let track = try Track.decode(fromYTDLPJSON: Data(Fixtures.videoJSON.utf8))
        let expiry = Date(timeIntervalSince1970: 1788564066)
        #expect(!track.isExpired(at: expiry.addingTimeInterval(-3600)))
        #expect(track.isExpired(at: expiry.addingTimeInterval(-60)))
        #expect(track.isExpired(at: expiry.addingTimeInterval(10)))
        var noExpiry = track
        noExpiry.expiresAt = nil
        #expect(!noExpiry.isExpired())
    }

    @Test func missingURLIsInvalidOutput() {
        #expect(throws: YTDLPFailure.invalidOutput) {
            try Track.decode(fromYTDLPJSON: Data("{\"id\": \"x\", \"title\": \"t\"}".utf8))
        }
        #expect(throws: YTDLPFailure.invalidOutput) {
            try Track.decode(fromYTDLPJSON: Data("nope".utf8))
        }
    }

    @Test func nonYouTubeUsesSiteThumbnail() {
        let track = Track(id: "abc", title: "t", thumbnailURL: URL(string: "https://example.com/t.jpg"), streamURL: URL(string: "https://example.com/a.mp3")!, extractor: "soundcloud")
        #expect(track.artworkURL?.absoluteString == "https://example.com/t.jpg")
        #expect(track.expiresAt == nil)
    }
}
