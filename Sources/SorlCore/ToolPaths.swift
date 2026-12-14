import Foundation

public enum ToolPaths {
    public static func candidateDirectories(home: String) -> [String] {
        [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.deno/bin",
            "/opt/local/bin",
            "\(home)/.local/share/mise/shims",
            "\(home)/.pyenv/shims",
            "\(home)/.asdf/shims",
            "\(home)/.nix-profile/bin",
            "/run/current-system/sw/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
    }

    public static func systemPATH(pathsFile: String = "/etc/paths", pathsDirectory: String = "/etc/paths.d", fileManager: FileManager = .default) -> [String] {
        var files = [pathsFile]
        if let names = try? fileManager.contentsOfDirectory(atPath: pathsDirectory) {
            for name in names.sorted() {
                let full = (pathsDirectory as NSString).appendingPathComponent(name)
                var isDirectory: ObjCBool = false
                if fileManager.fileExists(atPath: full, isDirectory: &isDirectory), !isDirectory.boolValue {
                    files.append(full)
                }
            }
        }
        var entries: [String] = []
        for file in files {
            guard let data = fileManager.contents(atPath: file),
                  let text = String(data: data, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
                entries.append(trimmed)
            }
        }
        return entries
    }

    public static func mergedPATH(home: String, systemPATH: [String] = [], extraDirectories: [String] = [], currentPATH: String? = nil) -> String {
        var seen = Set<String>()
        var result: [String] = []
        let sources = candidateDirectories(home: home)
            + systemPATH
            + extraDirectories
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
