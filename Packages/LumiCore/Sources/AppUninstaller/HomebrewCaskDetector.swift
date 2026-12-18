import Foundation

/// 扫描 Homebrew Caskroom 目录，建立 `.app` 文件名与 Homebrew Cask Token 的映射。
public struct HomebrewCaskDetector: Sendable {
    public let caskroomDirectories: [String]

    public static let defaultCaskroomDirectories: [String] = [
        "/opt/homebrew/Caskroom",
        "/usr/local/Caskroom"
    ]

    public init(caskroomDirectories: [String] = defaultCaskroomDirectories) {
        self.caskroomDirectories = caskroomDirectories
    }

    /// Returns mapping from lowercased `.app` filename (e.g. "visual studio code.app") to cask token.
    public func buildAppNameToCaskMap() -> [String: String] {
        let fm = FileManager.default
        var map: [String: String] = [:]

        for rootPath in caskroomDirectories {
            guard let caskTokens = try? fm.contentsOfDirectory(atPath: rootPath) else { continue }
            for token in caskTokens where !token.hasPrefix(".") {
                let tokenDir = URL(fileURLWithPath: rootPath).appendingPathComponent(token)
                guard let entries = try? fm.contentsOfDirectory(atPath: tokenDir.path) else { continue }

                for entry in entries where !entry.hasPrefix(".") {
                    let versionDir = tokenDir.appendingPathComponent(entry)
                    guard let children = try? fm.contentsOfDirectory(atPath: versionDir.path) else { continue }
                    for child in children {
                        if child.lowercased().hasSuffix(".app") {
                            map[child.lowercased()] = token
                        }
                    }
                }
            }
        }

        return map
    }

    public func detectCaskToken(forAppURL appURL: URL, precomputedMap: [String: String]) -> String? {
        let fileNameKey = appURL.lastPathComponent.lowercased()
        if let token = precomputedMap[fileNameKey] {
            return token
        }

        // Also inspect if the .app is a symlink pointing directly into a Caskroom directory.
        let resolvedPath = appURL.resolvingSymlinksInPath().path
        for root in caskroomDirectories {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if resolvedPath.hasPrefix(prefix) {
                let remainder = resolvedPath.dropFirst(prefix.count)
                if let token = remainder.split(separator: "/").first {
                    return String(token)
                }
            }
        }
        return nil
    }
}
