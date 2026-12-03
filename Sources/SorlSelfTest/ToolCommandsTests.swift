import Testing
@testable import SorlCore

@Suite struct ToolCommandsTests {
    @Test func homebrewYTDLPUpdatesWithBrew() {
        let arm = ToolCommands(ytdlpPath: "/opt/homebrew/bin/yt-dlp", resolvedYTDLPPath: "/opt/homebrew/Cellar/yt-dlp/2026.11.23/bin/yt-dlp", brewInstalled: true, home: "/Users/me")
        #expect(arm.updateYTDLP == "brew upgrade yt-dlp")
        #expect(arm.installYTDLP == "brew install yt-dlp")
        #expect(arm.installDeno == "brew install deno")
        // Intel Homebrew lives in /usr/local, so only the Cellar link tells it apart from a pip install there.
        let intel = ToolCommands(ytdlpPath: "/usr/local/bin/yt-dlp", resolvedYTDLPPath: "/usr/local/Cellar/yt-dlp/2026.11.23/bin/yt-dlp", brewInstalled: true, home: "/Users/me")
        #expect(intel.updateYTDLP == "brew upgrade yt-dlp")
    }

    @Test func standaloneYTDLPUpdatesItself() {
        let c = ToolCommands(ytdlpPath: "/Users/me/.local/bin/yt-dlp", resolvedYTDLPPath: "/Users/me/.local/bin/yt-dlp", brewInstalled: false, home: "/Users/me")
        #expect(c.updateYTDLP == "~/.local/bin/yt-dlp -U")
        #expect(c.installYTDLP == ToolCommands.ytdlpWithoutHomebrew)
        #expect(c.installDeno == ToolCommands.denoWithoutHomebrew)
    }

    @Test func pipxAndMacPortsUseTheirOwnUpdaters() {
        let pipx = ToolCommands(ytdlpPath: "/Users/me/.local/bin/yt-dlp", resolvedYTDLPPath: "/Users/me/.local/share/pipx/venvs/yt-dlp/bin/yt-dlp", brewInstalled: true, home: "/Users/me")
        #expect(pipx.updateYTDLP == "pipx upgrade yt-dlp")
        let ports = ToolCommands(ytdlpPath: "/opt/local/bin/yt-dlp", resolvedYTDLPPath: "/opt/local/bin/yt-dlp", brewInstalled: false, home: "/Users/me")
        #expect(ports.updateYTDLP == "sudo port upgrade yt-dlp")
        // A link elsewhere on the search path into MacPorts is still MacPorts'.
        let linkedPorts = ToolCommands(ytdlpPath: "/Users/me/.local/bin/yt-dlp", resolvedYTDLPPath: "/opt/local/bin/yt-dlp", brewInstalled: false, home: "/Users/me")
        #expect(linkedPorts.updateYTDLP == "sudo port upgrade yt-dlp")
    }

    @Test func standaloneDownloadReplacesALinkInsteadOfWritingThroughIt() {
        // ~/.local/bin/yt-dlp may be pipx's link into its venv; `curl -o` on it would overwrite pipx's file.
        let c = ToolCommands.ytdlpWithoutHomebrew
        #expect(!c.contains("-o ~/.local/bin/yt-dlp "))
        #expect(c.hasSuffix("&& mv -f ~/.local/bin/yt-dlp.download ~/.local/bin/yt-dlp"))
    }

    @Test func otherYTDLPOnAHomebrewMacGetsItsOwnUpdate() {
        // A pip install in /usr/local: yt-dlp answers `-U` with its own "use pip" hint.
        let c = ToolCommands(ytdlpPath: "/usr/local/bin/yt-dlp", resolvedYTDLPPath: "/usr/local/bin/yt-dlp", brewInstalled: true, home: "/Users/me")
        #expect(c.updateYTDLP == "/usr/local/bin/yt-dlp -U")
        #expect(c.installYTDLP == "brew install yt-dlp")
    }

    @Test func nothingInstalledAndNoHomebrew() {
        let c = ToolCommands(ytdlpPath: nil, resolvedYTDLPPath: nil, brewInstalled: false, home: "/Users/me")
        #expect(c.installYTDLP == ToolCommands.ytdlpWithoutHomebrew)
        #expect(c.updateYTDLP == ToolCommands.ytdlpWithoutHomebrew)
        #expect(c.installDeno == ToolCommands.denoWithoutHomebrew)
    }

    @Test func quotesPathsTheShellWouldSplit() {
        let c = ToolCommands(ytdlpPath: "/Users/me/My Tools/yt-dlp", resolvedYTDLPPath: "/Users/me/My Tools/yt-dlp", brewInstalled: true, home: "/Users/me")
        #expect(c.updateYTDLP == "'/Users/me/My Tools/yt-dlp' -U")
        #expect(ToolCommands.shellWord("/Users/me/it's/yt-dlp", home: "/Users/me") == #"'/Users/me/it'\''s/yt-dlp'"#)
    }

    @Test func homebrewDefaultKeepsTheOldWording() {
        #expect(ToolCommands.homebrew.installYTDLP == "brew install yt-dlp")
        #expect(ToolCommands.homebrew.updateYTDLP == "brew upgrade yt-dlp")
        #expect(ToolCommands.homebrew.installDeno == "brew install deno")
    }

    @Test func failureSuggestionsUseTheCommands() {
        let standalone = ToolCommands(ytdlpPath: "/Users/me/.local/bin/yt-dlp", resolvedYTDLPPath: "/Users/me/.local/bin/yt-dlp", brewInstalled: false, home: "/Users/me")
        #expect(YTDLPFailure.notInstalled.suggestion(using: standalone) == ToolCommands.ytdlpWithoutHomebrew)
        #expect(YTDLPFailure.outdated(message: "x").suggestion(using: standalone) == "Update it: ~/.local/bin/yt-dlp -U")
        #expect(YTDLPFailure.missingJSRuntime(message: "x").suggestion(using: standalone) == ToolCommands.denoWithoutHomebrew)
        #expect(YTDLPFailure.failed(exitCode: 1, message: "x").suggestion(using: standalone) == "Try again; if it keeps failing: ~/.local/bin/yt-dlp -U")
        #expect(YTDLPFailure.network(message: "x").suggestion(using: standalone) == "Check your connection and try again.")
        #expect(YTDLPFailure.outdated(message: "x").suggestion(using: .homebrew) == "Update it: brew upgrade yt-dlp")
    }
}
