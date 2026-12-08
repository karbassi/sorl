import Foundation

public struct YTDLPClient: Sendable {
    public var executable: URL
    public var jsRuntime: URL?
    public var environment: [String: String]
    public var runner: any ProcessRunning
    public var timeout: Duration

    public static let formatSelector = "bestaudio[ext=m4a]/bestaudio[acodec^=mp4a]/bestaudio[ext=mp3]/bestaudio[acodec^=mp3]/bestaudio[acodec^=aac]/best[ext=mp4]/best"
    public static let fastClient = "visionos"
    public static let fastClientTimeout: Duration = .seconds(20)
    public static let supportedExtractors = "default,-generic"

    public init(executable: URL, jsRuntime: URL? = nil, environment: [String: String],
                runner: any ProcessRunning = SystemProcessRunner(), timeout: Duration = .seconds(45)) {
        self.executable = executable
        self.jsRuntime = jsRuntime
        self.environment = environment
        self.runner = runner
        self.timeout = timeout
    }

    public var baseArguments: [String] {
        var args = ["--ignore-config", "--no-update", "--no-warnings", "--quiet"]
        if let jsRuntime {
            args += ["--js-runtimes", "deno:\(jsRuntime.path)"]
        }
        return args
    }

    public func version() async throws -> YTDLPVersion {
        let result = try await runner.run(executable: executable, arguments: ["--version"], environment: environment, timeout: .seconds(20))
        let text = String(decoding: result.stdout, as: UTF8.self)
        guard result.exitCode == 0,
              let last = text.split(whereSeparator: \.isNewline).last,
              let version = YTDLPVersion(String(last))
        else {
            throw YTDLPFailure.failed(exitCode: result.exitCode, message: "Could not read the yt-dlp version.")
        }
        return version
    }

    public func resolve(_ link: MediaLink) async throws -> Track {
        let target = link.resolvedURL.absoluteString
        let common = baseArguments + ["--no-playlist", "-f", Self.formatSelector, "-j"]
        if link.isYouTube {
            do {
                return try await resolveOnce(common + ["--extractor-args", "youtube:player_client=\(Self.fastClient)", target],
                                             timeout: min(timeout, Self.fastClientTimeout), host: link.displayHost)
            } catch let failure as YTDLPFailure where failure.shouldRetryWithDefaultClients || failure == .timedOut {
            }
        }
        let restrict = link.isYouTube ? [] : ["--use-extractors", Self.supportedExtractors]
        return try await resolveOnce(common + restrict + [target], timeout: timeout, host: link.displayHost)
    }

    private func resolveOnce(_ arguments: [String], timeout: Duration, host: String? = nil) async throws -> Track {
        let result = try await runner.run(executable: executable, arguments: arguments, environment: environment, timeout: timeout)
        guard result.exitCode == 0 else {
            throw YTDLPDiagnostics.classify(exitCode: result.exitCode, stderr: String(decoding: result.stderr, as: UTF8.self), host: host)
        }
        return try Track.decode(fromYTDLPJSON: result.stdout)
    }

    public func playlistEntries(_ link: MediaLink, limit: Int = 500) async throws -> [PlaylistEntry] {
        let arguments = baseArguments + ["--flat-playlist", "--playlist-end", String(limit), "-j", link.resolvedURL.absoluteString]
        let result = try await runner.run(executable: executable, arguments: arguments, environment: environment, timeout: timeout)
        guard result.exitCode == 0 else {
            throw YTDLPDiagnostics.classify(exitCode: result.exitCode, stderr: String(decoding: result.stderr, as: UTF8.self))
        }
        let entries = PlaylistEntry.decodeLines(result.stdout)
        guard !entries.isEmpty else { throw YTDLPFailure.unavailable(message: "That playlist is empty or can't be read.") }
        return entries
    }
}
