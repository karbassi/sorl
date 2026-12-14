import Foundation
import Testing
@testable import SorlCore

@Suite struct YTDLPVersionTests {
    @Test func parsesAndCompares() {
        #expect(YTDLPVersion("2026.08.19") == YTDLPVersion(2026, 8, 19))
        #expect(YTDLPVersion("2026.08.19.123456\n") == YTDLPVersion(2026, 8, 19))
        #expect(YTDLPVersion("2026.03.03")! < YTDLPVersion.minimumRecommended)
        #expect(YTDLPVersion("2026.09.01")! > YTDLPVersion.minimumRecommended)
        #expect(YTDLPVersion("garbage") == nil)
        #expect(YTDLPVersion("2026.13.01") == nil)
        #expect(YTDLPVersion(2026, 8, 19).description == "2026.08.19")
    }
}

@Suite struct YTDLPDiagnosticsTests {
    @Test func extractsLastErrorLine() {
        let stderr = """
        WARNING: [youtube] something
        ERROR: [youtube] test-vid_02: The page needs to be reloaded.
        """
        #expect(YTDLPDiagnostics.lastErrorLine(in: stderr) == "The page needs to be reloaded.")
        #expect(YTDLPDiagnostics.lastErrorLine(in: "ERROR: unable to download video data: HTTP Error 403: Forbidden") == "unable to download video data: HTTP Error 403: Forbidden")
        #expect(YTDLPDiagnostics.lastErrorLine(in: "") == nil)
    }

    @Test func classifiesFailures() {
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: unable to download video data: HTTP Error 403: Forbidden") == .outdated(message: "unable to download video data: HTTP Error 403: Forbidden"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: [youtube] x: Requested format is not available. Use --list-formats for a list of available formats") == .outdated(message: "Requested format is not available. Use --list-formats for a list of available formats"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: [youtube] x: Video unavailable") == .unavailable(message: "Video unavailable"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: [youtube] x: Private video. Sign in if you've been granted access to this video") == .unavailable(message: "Private video. Sign in if you've been granted access to this video"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: Unable to download webpage: <urlopen error [Errno 8] nodename nor servname provided>") == .network(message: "Unable to download webpage: <urlopen error [Errno 8] nodename nor servname provided>"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: [youtube] x: No supported JavaScript runtime could be found") == .missingJSRuntime(message: "No supported JavaScript runtime could be found"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: [youtube] x: This video is not available").message == "This video is not available")
        if case .unavailable = YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: [youtube] x: This video is not available") {} else { Issue.record("expected .unavailable for a genuinely unavailable video") }
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: Unable to download webpage: HTTP Error 403: Forbidden") == .outdated(message: "Unable to download webpage: HTTP Error 403: Forbidden"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: Unable to download webpage: HTTP Error 429: Too Many Requests").shouldRetryWithDefaultClients)
        #expect(YTDLPDiagnostics.classify(exitCode: 2, stderr: "something odd") == .failed(exitCode: 2, message: "something odd"))
        #expect(YTDLPFailure.outdated(message: "x").shouldRetryWithDefaultClients)
        #expect(!YTDLPFailure.unavailable(message: "x").shouldRetryWithDefaultClients)
        #expect(YTDLPFailure.outdated(message: "x").suggestion(using: .homebrew) == "Update it: brew upgrade yt-dlp")
    }

    @Test func classifiesUnsupportedSites() {
        let noExtractor = "ERROR: No suitable extractor found for URL https://apnews.com/article/abc123"
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: noExtractor, host: "apnews.com") == .unsupported(host: "apnews.com"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: "ERROR: Unsupported URL: https://example.com/", host: "example.com") == .unsupported(host: "example.com"))
        #expect(YTDLPDiagnostics.classify(exitCode: 1, stderr: noExtractor) == .unsupported(host: "this site"))
        let failure = YTDLPFailure.unsupported(host: "apnews.com")
        #expect(failure.message == "Sorl can't play links from apnews.com.")
        #expect(failure.suggestion(using: .homebrew) != nil)
        #expect(!failure.shouldRetryWithDefaultClients)
    }
}

final class FakeRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var calls: [[String]] = []
    private(set) var timeouts: [Duration] = []
    var results: [ProcessResult]
    var errors: [Error]

    init(results: [ProcessResult], errors: [Error] = []) {
        self.results = results
        self.errors = errors
    }

    func run(executable: URL, arguments: [String], environment: [String: String], timeout: Duration) async throws -> ProcessResult {
        try lock.withLock {
            calls.append(arguments)
            timeouts.append(timeout)
            if !errors.isEmpty { throw errors.removeFirst() }
            guard !results.isEmpty else { return ProcessResult(exitCode: 1, stdout: Data(), stderr: Data("ERROR: no canned result".utf8)) }
            return results.removeFirst()
        }
    }
}

@Suite struct YTDLPClientTests {
    let executable = URL(fileURLWithPath: "/usr/local/bin/yt-dlp")
    let link = LinkParser.parse("https://youtu.be/test-vid_02")!

    @Test func fastClientFirstThenFallback() async throws {
        let runner = FakeRunner(results: [
            ProcessResult(exitCode: 1, stdout: Data(), stderr: Data("ERROR: [youtube] x: Requested format is not available".utf8)),
            ProcessResult(exitCode: 0, stdout: Data(Fixtures.videoJSON.utf8), stderr: Data()),
        ])
        let client = YTDLPClient(executable: executable, jsRuntime: URL(fileURLWithPath: "/usr/local/bin/deno"), environment: [:], runner: runner)
        let track = try await client.resolve(link)
        #expect(track.id == "test-vid_02")
        #expect(runner.calls.count == 2)
        #expect(runner.calls[0].contains("youtube:player_client=visionos"))
        #expect(!runner.calls[1].contains("youtube:player_client=visionos"))
        #expect(runner.calls[0].contains("--js-runtimes"))
        #expect(runner.calls[0].contains("deno:/usr/local/bin/deno"))
        #expect(runner.calls[0].contains("--no-playlist"))
        #expect(runner.calls[0].last == "https://www.youtube.com/watch?v=test-vid_02")
    }

    @Test func hungFastClientFallsBackToDefaultClients() async throws {
        let runner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data(Fixtures.videoJSON.utf8), stderr: Data())],
                                errors: [YTDLPFailure.timedOut])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner, timeout: .seconds(45))
        let track = try await client.resolve(link)
        #expect(track.id == "test-vid_02")
        #expect(runner.calls.count == 2)
        #expect(runner.calls[0].contains("youtube:player_client=visionos"))
        #expect(!runner.calls[1].contains("youtube:player_client=visionos"))
        #expect(runner.timeouts == [YTDLPClient.fastClientTimeout, .seconds(45)])
    }

    @Test func defaultClientTimeoutIsReported() async {
        let runner = FakeRunner(results: [], errors: [YTDLPFailure.timedOut, YTDLPFailure.timedOut])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        await #expect(throws: YTDLPFailure.timedOut) {
            try await client.resolve(link)
        }
        #expect(runner.calls.count == 2)
    }

    @Test func unavailableIsNotRetried() async {
        let runner = FakeRunner(results: [
            ProcessResult(exitCode: 1, stdout: Data(), stderr: Data("ERROR: [youtube] x: Video unavailable".utf8)),
        ])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        await #expect(throws: YTDLPFailure.unavailable(message: "Video unavailable")) {
            try await client.resolve(link)
        }
        #expect(runner.calls.count == 1)
    }

    @Test func nonYouTubeSkipsFastClient() async throws {
        let runner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data(Fixtures.videoJSON.utf8), stderr: Data())])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        _ = try await client.resolve(LinkParser.parse("https://audio.example.com/a/b")!)
        #expect(runner.calls.count == 1)
        #expect(!runner.calls[0].contains("--extractor-args"))
        #expect(runner.calls[0].contains("--use-extractors"))
        #expect(runner.calls[0].contains(YTDLPClient.supportedExtractors))
        #expect(runner.calls[0].last == "https://audio.example.com/a/b")
    }

    @Test func youTubeIsNotRestrictedToSiteExtractors() async throws {
        let runner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data(Fixtures.videoJSON.utf8), stderr: Data())])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        _ = try await client.resolve(link)
        #expect(runner.calls.count == 1)
        #expect(!runner.calls[0].contains("--use-extractors"))
        #expect(runner.calls[0].contains("youtube:player_client=visionos"))
    }

    @Test func unsupportedSiteFailsOnceWithItsHost() async {
        let runner = FakeRunner(results: [
            ProcessResult(exitCode: 1, stdout: Data(), stderr: Data("ERROR: No suitable extractor found for URL https://www.example-news.com/story".utf8)),
        ])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        await #expect(throws: YTDLPFailure.unsupported(host: "example-news.com")) {
            try await client.resolve(LinkParser.parse("https://www.example-news.com/story")!)
        }
        #expect(runner.calls.count == 1)
        #expect(runner.calls[0].contains("--use-extractors"))
    }

    @Test func playlistListing() async throws {
        let runner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data(Fixtures.playlistLines.utf8), stderr: Data())])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        let entries = try await client.playlistEntries(LinkParser.parse("https://www.youtube.com/playlist?list=PLtestPlaylist_0001")!)
        #expect(entries.count == 4)
        #expect(runner.calls[0].contains("--flat-playlist"))
    }

    @Test func soundcloudSetListsAndEntriesAreNonYouTube() async throws {
        let scFlatJSON = """
        {"_type": "url", "ie_key": "Soundcloud", "id": "100000002", "url": "https://soundcloud.com/sample-artist/sample-track-one", "title": "Sample Artist - Sample Track One", "duration": 240, "playlist_title": "Sample Artist - Sample Set", "playlist_id": "200000001"}
        {"_type": "url", "ie_key": "Soundcloud", "id": "100000003", "url": "https://soundcloud.com/sample-artist/sample-track-two", "title": "Sample Track Two", "duration": 300, "playlist_title": "Sample Artist - Sample Set", "playlist_id": "200000001"}
        """
        let runner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data(scFlatJSON.utf8), stderr: Data())])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        let setLink = try #require(LinkParser.parse("https://soundcloud.com/sample-artist/sets/sample-set"))
        let entries = try await client.playlistEntries(setLink)
        #expect(runner.calls[0].contains("--flat-playlist"))
        #expect(entries.count == 2)
        let first = try #require(entries.first)
        #expect(first.link.isYouTube == false)
        #expect(first.link.videoID == nil)

        let resolveRunner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data(Fixtures.soundcloudTrackJSON.utf8), stderr: Data())])
        let resolveClient = YTDLPClient(executable: executable, environment: [:], runner: resolveRunner)
        _ = try await resolveClient.resolve(first.link)
        #expect(!resolveRunner.calls[0].contains("--extractor-args"))
        #expect(resolveRunner.calls[0].contains("--use-extractors"))
        #expect(resolveRunner.calls[0].contains(YTDLPClient.supportedExtractors))
    }

    @Test func versionParsing() async throws {
        let runner = FakeRunner(results: [ProcessResult(exitCode: 0, stdout: Data("2026.08.19\n".utf8), stderr: Data())])
        let client = YTDLPClient(executable: executable, environment: [:], runner: runner)
        #expect(try await client.version() == YTDLPVersion(2026, 8, 19))
        #expect(runner.calls[0] == ["--version"])
    }
}

@Suite struct ToolPathsTests {
    @Test func mergesWithoutDuplicates() {
        let path = ToolPaths.mergedPATH(home: "/Users/me", systemPATH: ["/usr/local/bin", "/Users/me/custom/bin"], currentPATH: "/usr/bin:/bin")
        let parts = path.split(separator: ":").map(String.init)
        #expect(parts.first == "/Users/me/.local/bin")
        #expect(parts.contains("/Users/me/custom/bin"))
        #expect(Set(parts).count == parts.count)
        #expect(parts.firstIndex(of: "/opt/homebrew/bin")! < parts.firstIndex(of: "/usr/bin")!)
    }

    @Test func mergeIncludesExtraDirectoriesAfterSystem() throws {
        let path = ToolPaths.mergedPATH(home: "/Users/me", systemPATH: ["/Users/me/custom/bin"], extraDirectories: ["/Users/me/odd/bin"], currentPATH: "/Users/me/current/bin:/usr/bin")
        let parts = path.split(separator: ":").map(String.init)
        let system = try #require(parts.firstIndex(of: "/Users/me/custom/bin"))
        let extra = try #require(parts.firstIndex(of: "/Users/me/odd/bin"))
        let current = try #require(parts.firstIndex(of: "/Users/me/current/bin"))
        #expect(system < extra)
        #expect(extra < current)
        #expect(Set(parts).count == parts.count)
    }

    @Test func systemPATHReadsFileThenSortedDirectory() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("paths.d")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("paths")
        try "/a\n\n# note\n /b \n".write(to: file, atomically: true, encoding: .utf8)
        for (name, entry) in [("b", "/pb"), ("a", "/pa"), ("c", "/pc"), ("10", "/p10"), ("9", "/p9")] {
            try "\(entry)\n".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let result = ToolPaths.systemPATH(pathsFile: file.path, pathsDirectory: dir.path)
        #expect(result == ["/a", "/b", "/p10", "/p9", "/pa", "/pb", "/pc"])
    }

    @Test func systemPATHMissingFilesIsEmpty() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let result = ToolPaths.systemPATH(pathsFile: root.appendingPathComponent("paths").path, pathsDirectory: root.appendingPathComponent("paths.d").path)
        #expect(result == [])
    }

    @Test func candidatesIncludeShimAndMacPortsDirs() throws {
        let dirs = ToolPaths.candidateDirectories(home: "/Users/me")
        for expected in ["/opt/local/bin", "/Users/me/.local/share/mise/shims", "/Users/me/.pyenv/shims", "/Users/me/.asdf/shims", "/Users/me/.nix-profile/bin"] {
            #expect(dirs.contains(expected))
        }
        let brew = try #require(dirs.firstIndex(of: "/opt/homebrew/bin"))
        let usr = try #require(dirs.firstIndex(of: "/usr/bin"))
        #expect(brew < usr)
    }

    @Test func environmentOverridesEssentials() {
        let env = ToolPaths.environment(home: "/Users/me", path: "/a:/b", base: ["PATH": "/x", "TMPDIR": "/tmp/t"])
        #expect(env["PATH"] == "/a:/b")
        #expect(env["HOME"] == "/Users/me")
        #expect(env["TMPDIR"] == "/tmp/t")
        #expect(env["NO_COLOR"] == "1")
    }

    @Test func locatesExecutables() {
        #expect(ToolPaths.locate("ls", in: "/nonexistent:/bin")?.path == "/bin/ls")
        #expect(ToolPaths.locate("definitely-not-a-tool", in: "/bin:/usr/bin") == nil)
    }
}

@Suite struct FormattingTests {
    @Test func clock() {
        #expect(TimeFormat.clock(5) == "0:05")
        #expect(TimeFormat.clock(754) == "12:34")
        #expect(TimeFormat.clock(3723) == "1:02:03")
        #expect(TimeFormat.clock(.nan) == "--:--")
        #expect(TimeFormat.clock(-1) == "--:--")
        #expect(TimeFormat.remaining(10, of: 211) == "\u{2212}3:21")
        #expect(TimeFormat.remaining(10, of: 0) == "--:--")
    }

    @Test func speedCycle() {
        let cycle = sequence(first: PlaybackSpeed.normal) { $0.next == .normal ? nil : $0.next }.map(\.rawValue)
        #expect(cycle == [1, 1.25, 1.5, 1.75, 2, 0.75])
        #expect(PlaybackSpeed.double.label == "2×")
    }
}
