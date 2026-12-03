import Foundation
import Observation
import SorlCore
import os

enum ToolStatus: Equatable {
    case checking
    case ready(YTDLPVersion)
    case outdated(YTDLPVersion)
    case missing
    case broken(String)

    /// Outdated still gets to try: YouTube may work for a while after a breaking change.
    var isUsable: Bool {
        switch self {
        case .ready, .outdated: return true
        default: return false
        }
    }
}

/// Finds yt-dlp and deno, probes the version, and hands out configured clients.
@Observable
final class YTDLPService {
    private(set) var status: ToolStatus = .checking
    private(set) var executable: URL?
    private(set) var jsRuntime: URL?
    private(set) var searchPath = ""
    /// Pinned by the demo harness (`sorl://demo?…&tools=…`); nil and false mean detect.
    private(set) var simulatedCommands: ToolCommands?
    private(set) var simulatedDenoMissing = false

    @ObservationIgnored private var environment: [String: String] = [:]
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let log = Logger(subsystem: "com.karbassi.sorl", category: "ytdlp")
    @ObservationIgnored private var cachedLoginPATH: String?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
    }

    var client: YTDLPClient? {
        executable.map(makeClient)
    }

    /// Kick off the initial locate+probe. Call once at launch.
    /// The demo harness's "yt-dlp out of date" state. Nothing re-probes until relaunch.
    func simulate(_ status: ToolStatus, commands: ToolCommands? = nil, denoMissing: Bool = false) {
        self.status = status
        simulatedCommands = commands
        simulatedDenoMissing = denoMissing
    }

    func start() {
        guard refreshTask == nil else { return }
        refreshTask = Task { await refresh() }
    }

    /// Recheck (or path change): replaces any probe in flight so `readyClient()` waits for the new result
    /// and repeated clicks never run concurrent probes.
    func recheck(rereadLoginPath: Bool = true) {
        refreshTask?.cancel()
        refreshTask = Task { await refresh(rereadLoginPath: rereadLoginPath) }
    }

    /// The client, waiting for the first probe to finish if it is still running. This is what callers
    /// should use so a link opened right after launch waits for yt-dlp instead of failing "not installed".
    func readyClient() async -> YTDLPClient? {
        if refreshTask == nil { start() }
        await refreshTask?.value
        return client
    }

    /// How to install or update yt-dlp and deno on this Mac: Homebrew's commands when yt-dlp came from Homebrew
    /// (or isn't installed and Homebrew is), yt-dlp's own otherwise.
    var commands: ToolCommands {
        if let simulatedCommands { return simulatedCommands }
        return ToolCommands(ytdlpPath: executable?.path,
                            resolvedYTDLPPath: executable?.resolvingSymlinksInPath().path,
                            brewInstalled: ToolPaths.locate("brew", in: searchPath) != nil,
                            home: NSHomeDirectory())
    }

    var installCommand: String {
        switch status {
        case .outdated: return commands.updateYTDLP
        default: return commands.installYTDLP
        }
    }

    /// Whether deno, yt-dlp's JavaScript runtime for YouTube, was found.
    var denoFound: Bool { !simulatedDenoMissing && jsRuntime != nil }

    /// Locates the tools and probes the version. Safe to call again (Recheck button, path change).
    func refresh(rereadLoginPath: Bool = false) async {
        status = .checking
        let home = NSHomeDirectory()

        // Fast path: reuse a recent, still-valid probe so a normal launch (incl. launch-at-login) spawns
        // nothing. Recheck, a path override, an outdated cached version, or a stale (>24 h) probe skip it.
        if !rereadLoginPath, settings.ytdlpPathOverride == nil,
           let cachedPath = settings.ytdlpCachedPath, FileManager.default.isExecutableFile(atPath: cachedPath),
           let probedAt = settings.ytdlpProbedAt, Date().timeIntervalSince(probedAt) < 24 * 3600,
           let cachedVersion = settings.ytdlpCachedVersion.flatMap(YTDLPVersion.init),
           cachedVersion >= YTDLPVersion.minimumRecommended {
            searchPath = ToolPaths.mergedPATH(home: home, loginPATH: cachedLoginPATH, currentPATH: ProcessInfo.processInfo.environment["PATH"])
            environment = ToolPaths.environment(home: home, path: searchPath)
            executable = URL(fileURLWithPath: cachedPath)
            if let deno = settings.ytdlpCachedDeno, FileManager.default.isExecutableFile(atPath: deno) {
                jsRuntime = URL(fileURLWithPath: deno)
            } else {
                jsRuntime = ToolPaths.locate("deno", in: searchPath)
            }
            status = .ready(cachedVersion)
            log.notice("yt-dlp \(cachedVersion.description, privacy: .public) at \(cachedPath, privacy: .public) (cached probe, no processes spawned)")
            return
        }

        if cachedLoginPATH == nil || rereadLoginPath { cachedLoginPATH = await Self.loginShellPATH() }
        searchPath = ToolPaths.mergedPATH(home: home, loginPATH: cachedLoginPATH, currentPATH: ProcessInfo.processInfo.environment["PATH"])
        environment = ToolPaths.environment(home: home, path: searchPath)
        jsRuntime = ToolPaths.locate("deno", in: searchPath)

        if let override = settings.ytdlpPathOverride, !override.isEmpty {
            guard FileManager.default.isExecutableFile(atPath: override) else {
                executable = nil
                status = .broken("Not an executable: \(override)")
                return
            }
            executable = URL(fileURLWithPath: override)
        } else {
            executable = ToolPaths.locate("yt-dlp", in: searchPath)
        }

        guard let executable else {
            status = .missing
            log.notice("yt-dlp not found on \(self.searchPath, privacy: .public)")
            return
        }
        do {
            let version = try await makeClient(executable).version()
            status = version < YTDLPVersion.minimumRecommended ? .outdated(version) : .ready(version)
            settings.ytdlpCachedPath = executable.path
            settings.ytdlpCachedDeno = jsRuntime?.path
            settings.ytdlpCachedVersion = version.description
            settings.ytdlpProbedAt = Date()
            log.notice("yt-dlp \(version.description, privacy: .public) at \(executable.path, privacy: .public); deno: \(self.jsRuntime?.path ?? "none", privacy: .public)")
        } catch {
            if Task.isCancelled || (error as? YTDLPFailure) == .cancelled { return }   // superseded by a newer probe
            let message = (error as? YTDLPFailure)?.message ?? error.localizedDescription
            status = .broken(message)
            log.error("yt-dlp probe failed: \(message, privacy: .public)")
        }
    }

    func setOverride(_ path: String?) {
        settings.ytdlpPathOverride = path
        recheck(rereadLoginPath: false)
    }

    private func makeClient(_ executable: URL) -> YTDLPClient {
        YTDLPClient(executable: executable, jsRuntime: jsRuntime, environment: environment)
    }

    /// PATH as the user's login shell sees it (Homebrew, nvm, pyenv…), capped at 5 s in case a dotfile misbehaves.
    private static func loginShellPATH() async -> String? {
        let runner = SystemProcessRunner()
        guard let result = try? await runner.run(
            executable: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-lic", "print -r -- $PATH"],
            environment: ProcessInfo.processInfo.environment,
            timeout: .seconds(5)
        ), result.exitCode == 0 else { return nil }
        let lines = String(decoding: result.stdout, as: UTF8.self).split(whereSeparator: \.isNewline)
        return lines.last(where: { $0.contains("/") }).map(String.init)
    }
}
