import Foundation

public struct ToolCommands: Equatable, Sendable {
    public static let ytdlpWithoutHomebrew = "curl -fL --create-dirs -o ~/.local/bin/yt-dlp.download https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos && chmod +x ~/.local/bin/yt-dlp.download && mv -f ~/.local/bin/yt-dlp.download ~/.local/bin/yt-dlp"
    public static let denoWithoutHomebrew = "curl -fsSL https://deno.land/install.sh | sh -s -- -y"

    public let installYTDLP: String
    public let updateYTDLP: String
    public let installDeno: String

    public static let homebrew = ToolCommands(ytdlpPath: nil, resolvedYTDLPPath: nil, brewInstalled: true, home: "")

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
            updateYTDLP = "\(Self.shellWord(ytdlpPath, home: home)) -U"
        } else if brewInstalled {
            updateYTDLP = "brew upgrade yt-dlp"
        } else {
            updateYTDLP = installYTDLP
        }
    }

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
