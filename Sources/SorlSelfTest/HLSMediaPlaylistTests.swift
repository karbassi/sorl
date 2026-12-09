import Foundation
import Testing
@testable import SorlCore

@Suite struct HLSMediaPlaylistTests {
    typealias Part = HLSMediaPlaylist.Part
    let base = URL(string: "https://media.example.com/playlist/track-123/playlist.m3u8?Policy=abc~def&Signature=x%3D%3D&Key-Pair-Id=K1")!

    func parse(_ text: String) throws -> HLSMediaPlaylist {
        try HLSMediaPlaylist.parse(text, baseURL: base)
    }

    func url(_ string: String) -> URL { URL(string: string)! }

    @Test func parsesAnAbsoluteMapAndAbsoluteSegments() throws {
        let initURI = "https://media.example.com/media/track-123/init.mp4?Policy=eyJ~a=b&Signature=s0~x,y==&Key-Pair-Id=K1"
        let seg = (0..<3).map { "https://media.example.com/media/track-123/\($0).m4s?Policy=p\($0)~q=&Signature=s\($0)&Key-Pair-Id=K1" }
        let playlist = try parse("""
        #EXTM3U
        #EXT-X-VERSION:6
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-TARGETDURATION:10
        #EXT-X-MEDIA-SEQUENCE:0
        #EXT-X-MAP:URI="\(initURI)"
        #EXTINF:9.98,
        \(seg[0])
        #EXTINF:9.98,
        \(seg[1])
        #EXTINF:4.2,
        \(seg[2])
        #EXT-X-ENDLIST
        """)
        #expect(playlist.initSection == Part(url: url(initURI), range: nil))
        #expect(playlist.initSection?.url.absoluteString == initURI)
        #expect(playlist.segments == seg.map { Part(url: url($0), range: nil) })
        #expect(playlist.segments.map(\.url.absoluteString) == seg)
    }

    @Test func resolvesRelativeURIsWithoutThePlaylistQuery() throws {
        let playlist = try parse("""
        #EXTM3U
        #EXT-X-MAP:URI="init.mp4"
        #EXTINF:10,
        seg/0.m4s
        #EXTINF:10,
        /abs/1.m4s?token=t1
        #EXT-X-ENDLIST
        """)
        #expect(playlist.initSection?.url.absoluteString == "https://media.example.com/playlist/track-123/init.mp4")
        #expect(playlist.segments.map(\.url.absoluteString) == [
            "https://media.example.com/playlist/track-123/seg/0.m4s",
            "https://media.example.com/abs/1.m4s?token=t1",
        ])
    }

    @Test func parsesExplicitByteRanges() throws {
        let playlist = try parse("""
        #EXTM3U
        #EXT-X-MAP:URI="audio.mp4",BYTERANGE="700@0"
        #EXTINF:10,
        #EXT-X-BYTERANGE:1000@700
        audio.mp4
        #EXTINF:10,
        #EXT-X-BYTERANGE:500@1700
        audio.mp4
        #EXT-X-ENDLIST
        """)
        let audio = url("https://media.example.com/playlist/track-123/audio.mp4")
        #expect(playlist.initSection == Part(url: audio, range: 0...699))
        #expect(playlist.segments == [Part(url: audio, range: 700...1699), Part(url: audio, range: 1700...2199)])
    }

    @Test func continuesAByteRangeWithoutAnOffset() throws {
        let playlist = try parse("""
        #EXTM3U
        #EXTINF:10,
        #EXT-X-BYTERANGE:1000@700
        audio.mp4
        #EXTINF:10,
        #EXT-X-BYTERANGE:500
        audio.mp4
        #EXTINF:10,
        #EXT-X-BYTERANGE:250
        audio.mp4
        #EXT-X-ENDLIST
        """)
        #expect(playlist.segments.map(\.range) == [700...1699, 1700...2199, 2200...2449])
    }

    @Test func throwsForAByteRangeWithNothingToContinue() {
        #expect(throws: HLSMediaPlaylist.Unsupported.byteRangeWithoutOffset) {
            try parse("#EXTM3U\n#EXTINF:10,\n#EXT-X-BYTERANGE:500\naudio.mp4\n#EXT-X-ENDLIST\n")
        }
        // The previous range is on another URI, so it can't be continued.
        #expect(throws: HLSMediaPlaylist.Unsupported.byteRangeWithoutOffset) {
            try parse("""
            #EXTM3U
            #EXTINF:10,
            #EXT-X-BYTERANGE:500@0
            a.mp4
            #EXTINF:10,
            #EXT-X-BYTERANGE:500
            b.mp4
            #EXT-X-ENDLIST
            """)
        }
    }

    @Test func roundTripsHLSPlaylistMedia() throws {
        let stream = URL(string: "https://media.example.com/videoplayback?expire=1788564066&itag=140&mime=audio%2Fmp4&sig=abc")!
        let index = SegmentIndex(initRange: 0..<723, timescale: 44100, segments: [
            .init(offset: 9311, size: 162_288, duration: 440_320 / 44100.0),
            .init(offset: 171_599, size: 161_441, duration: 10.5),
            .init(offset: 333_040, size: 80_000, duration: 4.25),
        ])
        let playlist = try HLSMediaPlaylist.parse(HLSPlaylist.media(index, url: stream), baseURL: base)
        #expect(playlist.initSection == Part(url: stream, range: 0...722))
        #expect(playlist.segments == index.segments.map { Part(url: stream, range: $0.offset...($0.end - 1)) })
    }

    @Test func throwsForAMasterPlaylist() {
        #expect(throws: HLSMediaPlaylist.Unsupported.masterPlaylist) {
            try parse("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS=\"mp4a.40.2\"\nlow/index.m3u8\n")
        }
        #expect(throws: HLSMediaPlaylist.Unsupported.masterPlaylist) {
            try parse("#EXTM3U\n#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=1000,URI=\"iframe.m3u8\"\n")
        }
    }

    @Test func throwsForAnEncryptedPlaylist() {
        #expect(throws: HLSMediaPlaylist.Unsupported.encrypted) {
            try parse("""
            #EXTM3U
            #EXT-X-KEY:METHOD=AES-128,URI="https://media.example.com/key?id=1",IV=0x0
            #EXTINF:10,
            0.ts
            #EXT-X-ENDLIST
            """)
        }
    }

    @Test func allowsMethodNone() throws {
        let playlist = try parse("#EXTM3U\n#EXT-X-KEY:METHOD=NONE\n#EXTINF:10,\n0.ts\n#EXT-X-ENDLIST\n")
        #expect(playlist.segments.count == 1)
    }

    @Test func skipsALeadingByteOrderMark() throws {
        let playlist = try parse("\u{FEFF}#EXTM3U\n#EXTINF:10,\nseg0.m4s\n#EXT-X-ENDLIST\n")
        #expect(playlist.segments == [Part(url: url("https://media.example.com/playlist/track-123/seg0.m4s"), range: nil)])
    }

    @Test func throwsForSomethingElse() {
        #expect(throws: HLSMediaPlaylist.Unsupported.notAPlaylist) { try parse("<html>Not found</html>") }
        #expect(throws: HLSMediaPlaylist.Unsupported.notAPlaylist) { try parse("") }
    }

    @Test func throwsForNoSegments() {
        #expect(throws: HLSMediaPlaylist.Unsupported.noSegments) {
            try parse("#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXT-X-ENDLIST\n")
        }
    }

    @Test func throwsForALivePlaylistWithoutEndList() {
        #expect(throws: HLSMediaPlaylist.Unsupported.live) {
            try parse("#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\n0.ts\n#EXTINF:10,\n1.ts\n")
        }
    }

    @Test func throwsForAnEventPlaylist() {
        #expect(throws: HLSMediaPlaylist.Unsupported.live) {
            try parse("#EXTM3U\n#EXT-X-PLAYLIST-TYPE:EVENT\n#EXTINF:10,\n0.ts\n#EXT-X-ENDLIST\n")
        }
    }

    @Test func throwsForADiscontinuity() {
        #expect(throws: HLSMediaPlaylist.Unsupported.discontinuity) {
            try parse("#EXTM3U\n#EXTINF:10,\n0.ts\n#EXT-X-DISCONTINUITY\n#EXTINF:10,\n1.ts\n#EXT-X-ENDLIST\n")
        }
    }

    @Test func throwsForASecondMap() {
        #expect(throws: HLSMediaPlaylist.Unsupported.discontinuity) {
            try parse("""
            #EXTM3U
            #EXT-X-MAP:URI="a.mp4"
            #EXTINF:10,
            0.m4s
            #EXT-X-MAP:URI="b.mp4"
            #EXTINF:10,
            1.m4s
            #EXT-X-ENDLIST
            """)
        }
    }

    @Test func throwsForAMapAfterSegments() {
        #expect(throws: HLSMediaPlaylist.Unsupported.discontinuity) {
            try parse("#EXTM3U\n#EXTINF:10,\n0.m4s\n#EXT-X-MAP:URI=\"a.mp4\"\n#EXTINF:10,\n1.m4s\n#EXT-X-ENDLIST\n")
        }
    }

    @Test func handlesCRLFAndStrayWhitespace() throws {
        let text = "  #EXTM3U \r\n#EXT-X-MAP:URI=\"init.mp4\"\r\n\r\n#EXTINF:10,\r\n  0.m4s  \r\n#EXTINF:10,\r\n1.m4s\r\n#EXT-X-ENDLIST\r\n"
        let playlist = try parse(text)
        #expect(playlist.initSection?.url.absoluteString == "https://media.example.com/playlist/track-123/init.mp4")
        #expect(playlist.segments.map(\.url.absoluteString) == [
            "https://media.example.com/playlist/track-123/0.m4s",
            "https://media.example.com/playlist/track-123/1.m4s",
        ])
    }
}
