import Foundation
import Testing
@testable import SorlCore

@Suite struct LinkParserTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=testVideo01",
        "https://youtube.com/watch?v=testVideo01&t=42s",
        "https://m.youtube.com/watch?v=testVideo01",
        "https://music.youtube.com/watch?v=testVideo01&si=abc",
        "https://youtu.be/testVideo01?si=xyz",
        "https://www.youtube.com/shorts/testVideo01",
        "https://www.youtube.com/live/testVideo01",
        "https://www.youtube.com/embed/testVideo01",
        "youtube.com/watch?v=testVideo01",
        "youtu.be/testVideo01",
        "  check this out https://youtu.be/testVideo01 !! ",
        "<https://www.youtube.com/watch?v=testVideo01>",
    ])
    func parsesVideoLinks(_ text: String) {
        let link = LinkParser.parse(text)
        #expect(link?.videoID == "testVideo01")
        #expect(link?.isYouTube == true)
        #expect(link?.resolvedURL.absoluteString == "https://www.youtube.com/watch?v=testVideo01")
        if case .video = link?.kind {} else { Issue.record("expected .video, got \(String(describing: link?.kind))") }
    }

    @Test func parsesStartTime() {
        #expect(LinkParser.parse("https://youtu.be/testVideo01?t=90")?.startTime == 90)
        #expect(LinkParser.parse("https://www.youtube.com/watch?v=testVideo01&t=1m30s")?.startTime == 90)
        #expect(LinkParser.parse("https://www.youtube.com/watch?v=testVideo01&t=1h2m3s")?.startTime == 3723)
        #expect(LinkParser.parse("https://www.youtube.com/watch?v=testVideo01&start=15")?.startTime == 15)
        #expect(LinkParser.parse("https://www.youtube.com/watch?v=testVideo01")?.startTime == nil)
    }

    @Test func parsesPlaylists() throws {
        let link = try #require(LinkParser.parse("https://www.youtube.com/playlist?list=PLtestPlaylist_0001"))
        #expect(link.playlistID == "PLtestPlaylist_0001")
        #expect(link.videoID == nil)
        #expect(link.resolvedURL.absoluteString == "https://www.youtube.com/playlist?list=PLtestPlaylist_0001")

        let withVideo = try #require(LinkParser.parse("https://www.youtube.com/watch?v=testVideo01&list=PLtestPlaylist_0001&index=3"))
        guard case .playlist(let id, let startVideo, let startIndex) = withVideo.kind else {
            Issue.record("expected .playlist"); return
        }
        #expect(id == "PLtestPlaylist_0001")
        #expect(startVideo == "testVideo01")
        #expect(startIndex == 3)
    }

    @Test func personalMixesStayMixes() throws {
        for list in ["RDtest-vid_02", "RDAMVMtest-vid_02", "RDMM", "ULtest-vid_02"] {
            let link = try #require(LinkParser.parse("https://www.youtube.com/watch?v=test-vid_02&list=\(list)&start_radio=1"))
            #expect(link.kind == .mix(videoID: "test-vid_02", listID: list), "\(list)")
        }
    }

    @Test func youTubeMusicCuratedListsArePlaylists() throws {
        let link = try #require(LinkParser.parse("https://www.youtube.com/playlist?list=RDCLAK5uy_testCuratedList0001"))
        #expect(link.playlistID == "RDCLAK5uy_testCuratedList0001")
    }

    @Test func playlistRadiosPlayTheUnderlyingPlaylist() throws {
        let link = try #require(LinkParser.parse("https://www.youtube.com/watch?v=test-vid_02&list=RDAMPLPLtestPlaylist_0002"))
        guard case .playlist(let id, let start, _) = link.kind else { Issue.record("expected .playlist"); return }
        #expect(id == "PLtestPlaylist_0002")
        #expect(start == "test-vid_02")
    }

    @Test func mixesKeepTheirListForYTDLP() throws {
        let link = try #require(LinkParser.parse("https://www.youtube.com/watch?v=test-vid_02&list=RDtest-vid_02"))
        #expect(link.kind == .mix(videoID: "test-vid_02", listID: "RDtest-vid_02"))
        #expect(link.resolvedURL.absoluteString == "https://www.youtube.com/watch?v=test-vid_02&list=RDtest-vid_02")
        #expect(link.cacheKey == "test-vid_02")
        #expect(!link.isPlaylist)
        #expect(link.isPlaylist == false)
    }

    @Test func otherSitesPassThrough() throws {
        let link = try #require(LinkParser.parse("https://audio.example.com/artist/track"))
        #expect(link.kind == .other)
        #expect(link.isYouTube == false)
        #expect(link.resolvedURL.absoluteString == "https://audio.example.com/artist/track")
    }

    @Test func soundcloudSetsAreLists() throws {
        let set = try #require(LinkParser.parse("https://soundcloud.com/sample-artist/sets/sample-set"))
        #expect(set.kind == .otherList)
        #expect(set.isYouTube == false)
        #expect(set.isPlaylist == true)
        #expect(set.videoID == nil)
        #expect(set.resolvedURL.absoluteString == "https://soundcloud.com/sample-artist/sets/sample-set")

        // A plain SoundCloud track must NOT be treated as a list (guards against over-matching).
        let track = try #require(LinkParser.parse("https://soundcloud.com/sample-artist/sample-track"))
        #expect(track.kind == .other)
        #expect(track.isPlaylist == false)
    }

    @Test(arguments: ["", "   ", "hello world", "ftp://youtube.com/watch?v=testVideo01", "https://www.youtube.com/watch?v=tooshort", "not a url at all"])
    func rejectsGarbage(_ text: String) {
        let link = LinkParser.parse(text)
        #expect(link == nil || link?.videoID == nil)
        if text.hasPrefix("ftp") || text.isEmpty || text == "   " || text == "hello world" || text == "not a url at all" {
            #expect(link == nil)
        }
    }

    @Test func timestampParsing() {
        #expect(LinkParser.parseTimestamp("90") == 90)
        #expect(LinkParser.parseTimestamp("90s") == 90)
        #expect(LinkParser.parseTimestamp("2m") == 120)
        #expect(LinkParser.parseTimestamp("1h") == 3600)
        #expect(LinkParser.parseTimestamp("abc") == nil)
        #expect(LinkParser.parseTimestamp("-5") == nil)
    }
}
