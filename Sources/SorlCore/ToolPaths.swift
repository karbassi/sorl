import Foundation

public enum ToolPaths {
    public static func candidateDirectories(home: String) -> [String] {
        [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.deno/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
    }

    public static func mergedPATH(home: String, loginPATH: String? = nil, currentPATH: String? = nil) -> String {
        var seen = Set<String>()
        var result: [String] = []
        let sources = candidateDirectories(home: home)
            + (loginPATH ?? "").split(separator: ":").map(String.init)
            + (currentPATH ?? "").split(separator: ":").map(String.init)
        for dir in sources where !dir.isEmpty && seen.insert(dir).inserted {
            result.append(dir)
        }
        return result.joined(separator: ":")
    }

    public static func environment(home: String, path: String, base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        env["HOME"] = home
        env["PATH"] = path
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        env["PYTHONIOENCODING"] = "utf-8"
        env["NO_COLOR"] = "1"
        return env
    }

    public static func locate(_ name: String, in path: String, fileManager: FileManager = .default) -> URL? {
        for dir in path.split(separator: ":") {
            let candidate = "\(dir)/\(name)"
            if fileManager.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }
}
