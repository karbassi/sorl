import Foundation
import Testing
@testable import SorlCore

@Suite struct DroppedLinkTests {
    @Test func takesAURLFromTheAddressBar() {
        let link = DroppedLink.link(from: ["https://www.youtube.com/watch?v=testVideo01"])
        #expect(link?.videoID == "testVideo01")
    }

    @Test func takesPlainTextThatIsALink() {
        #expect(DroppedLink.link(from: ["  youtu.be/testVideo01\n"])?.videoID == "testVideo01")
        #expect(DroppedLink.link(from: ["https://audio.example.com/artist/track"])?.kind == .other)
    }

    @Test func refusesWhatSorlCannotPlay() {
        #expect(DroppedLink.link(from: []) == nil)
        #expect(DroppedLink.link(from: ["", "   "]) == nil)
        #expect(DroppedLink.link(from: ["just some words"]) == nil)
        #expect(DroppedLink.link(from: ["file:///Users/someone/song.mp3"]) == nil)
        #expect(DroppedLink.link(from: ["mailto:someone@example.com"]) == nil)
        // A paragraph that mentions a link is not a link.
        #expect(DroppedLink.link(from: ["watch this https://youtu.be/testVideo01 later"]) == nil)
    }

    @Test func skipsUnplayableCandidatesForALaterOne() {
        let link = DroppedLink.link(from: ["file:///tmp/a.txt", "https://youtu.be/testVideo01"])
        #expect(link?.videoID == "testVideo01")
    }

    @Test func readsWeblocFiles() throws {
        let plist = ["URL": "https://www.youtube.com/watch?v=testVideo01"]
        for format in [PropertyListSerialization.PropertyListFormat.xml, .binary] {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0)
            let url = DroppedLink.weblocURL(from: data)
            #expect(url == "https://www.youtube.com/watch?v=testVideo01")
            #expect(DroppedLink.link(from: [try #require(url)])?.videoID == "testVideo01")
        }
        #expect(DroppedLink.weblocURL(from: Data("not a plist".utf8)) == nil)
        let noURL = try PropertyListSerialization.data(fromPropertyList: ["Other": "x"], format: .xml, options: 0)
        #expect(DroppedLink.weblocURL(from: noURL) == nil)
    }
}
