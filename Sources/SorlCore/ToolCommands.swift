import Foundation

/// The Terminal commands Sorl shows for installing or updating yt-dlp and deno, matched to how this Mac has them.
/// Sorl doesn't include either tool; these are the commands a person runs to install them. Homebrew's when yt-dlp
/// came from Homebrew (or Homebrew is there to install it), pipx's or MacPorts' when yt-dlp came from those, and
/// otherwise yt-dlp's standalone build and its own `-U`. Pure, so it's tested without touching the file system.
public struct ToolCommands: Equatable, Sendable {
    /// Downloads yt-dlp's standalone macOS build into ~/.local/bin, which Sorl searches (ToolPaths). It downloads
    /// beside the target and moves into place, so a link already there (pipx's, into its venv) is replaced rather
    /// than written through. No shell variables, so it pastes into fish as well as zsh.
    public static let ytdlpWithoutHomebrew = "curl -fL --create-dirs -o ~/.local/bin/yt-dlp.download https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos && chmod +x ~/.local/bin/yt-dlp.download && mv -f ~/.local/bin/yt-dlp.download ~/.local/bin/yt-dlp"
    /// deno's installer puts it in ~/.deno/bin, which Sorl searches; `-y` skips its questions.
    public static let denoWithoutHomebrew = "curl -fsSL https://deno.land/install.sh | sh -s -- -y"

    public let installYTDLP: String
    public let updateYTDLP: String
    public let installDeno: String

    /// A Mac with Homebrew where no yt-dlp was found: the commands Sorl always showed before.
    public static let homebrew = ToolCommands(ytdlpPath: nil, resolvedYTDLPPath: nil, brewInstalled: true, home: "")

    /// - Parameters:
    ///   - ytdlpPath: the yt-dlp Sorl runs, as found on its search path; nil when there is none.
    ///   - resolvedYTDLPPath: the same path with symlinks resolved. Homebrew's `bin/yt-dlp` links into `Cellar`,
    ///     pipx's into `pipx/venvs`.
    ///   - brewInstalled: whether `brew` is on Sorl's search path.
    ///   - home: the home folder, shortened to `~` in commands.
    public init(ytdlpPath: String?, resolvedYTDLPPath: String?, brewInstalled: Bool, home: String) {
        installYTDLP = brewInstalled ? "brew install yt-dlp" : Self.ytdlpWithoutHomebrew
        installDeno = brewInstalled ? "brew install deno" : Self.denoWithoutHomebrew
        let resolved = resolvedYTDLPPath ?? ytdlpPath
        let fromHomebrew = resolved?.contains("/Cellar/") == true || ytdlpPath?.hasPrefix("/opt/homebrew/") == true
        if resolved?.contains("/pipx/venvs/") == true {
            updateYTDLP = "pipx upgrade yt-dlp"
        } else if resolved?.hasPrefix("/opt/local/") == true || ytdlpPath?.hasPrefix("/opt/local/") == true {
            updateYTDLP = "sudo port upgrade yt-dlp"
        } else if let ytdlpPath, !fromHomebrew {
            // The standalone build updates itself. A plain pip install refuses `-U` and says to use pip instead,
            // which is still the right next step for whoever installed it that way.
            updateYTDLP = "\(Self.shellWord(ytdlpPath, home: home)) -U"
        } else if brewInstalled {
            updateYTDLP = "brew upgrade yt-dlp"
        } else {
            updateYTDLP = installYTDLP
        }
    }

    /// A path as one shell word: `~/…` when it's under home and needs no quoting, otherwise single-quoted.
    static func shellWord(_ path: String, home: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._/+-")
        guard path.unicodeScalars.allSatisfy(safe.contains) else {
            return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        if !home.isEmpty, path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}
