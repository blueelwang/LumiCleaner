import Foundation

public enum PathRejectionReason: String, Sendable, Equatable {
    case emptyPath
    case relativePath
    case protectedSystemPath
    case protectedUserRoot
    case protectedAppleComponent
    case sensitiveUserData
    case symlinkEscape
    case customProtectedRule
}

public struct PathSafetyVerdict: Sendable, Equatable {
    public let isAllowed: Bool
    public let standardizedPath: String
    public let resolvedPath: String
    public let reason: PathRejectionReason?

    public static func allowed(standardizedPath: String, resolvedPath: String) -> PathSafetyVerdict {
        PathSafetyVerdict(
            isAllowed: true,
            standardizedPath: standardizedPath,
            resolvedPath: resolvedPath,
            reason: nil
        )
    }

    public static func rejected(
        standardizedPath: String,
        resolvedPath: String,
        reason: PathRejectionReason
    ) -> PathSafetyVerdict {
        PathSafetyVerdict(
            isAllowed: false,
            standardizedPath: standardizedPath,
            resolvedPath: resolvedPath,
            reason: reason
        )
    }
}

public struct PathSafetyValidator: Sendable {
    public let homeDirectory: String
    public let extraProtectedPathSubstrings: [String]

    private static let protectedSystemPrefixes: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/dev",
        "/etc",
        "/private/etc",
        "/private/var/db",
        "/private/var/root",
        "/Library/Apple",
        "/Library/SystemExtensions",
        "/Library/Extensions"
    ]

    private static let protectedExactSystemRoots: Set<String> = [
        "/",
        "/Applications",
        "/Library",
        "/Users",
        "/Volumes",
        "/private",
        "/var",
        "/tmp",
        "/opt",
        "/opt/homebrew"
    ]

    private static let sensitiveHomeRelativePrefixes: [String] = [
        ".ssh",
        ".gnupg",
        ".aws",
        "Library/Keychains",
        "Library/Accounts",
        "Library/Cookies",
        "Library/Mail",
        "Library/Messages",
        "Library/Safari/Bookmarks.plist"
    ]

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        extraProtectedPathSubstrings: [String] = []
    ) {
        self.homeDirectory = URL(fileURLWithPath: homeDirectory).standardizedFileURL.path
        self.extraProtectedPathSubstrings = extraProtectedPathSubstrings
    }

    public func validate(path: String) -> PathSafetyVerdict {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .rejected(standardizedPath: "", resolvedPath: "", reason: .emptyPath)
        }
        guard trimmed.hasPrefix("/") else {
            return .rejected(standardizedPath: trimmed, resolvedPath: trimmed, reason: .relativePath)
        }

        let standardized = URL(fileURLWithPath: trimmed).standardizedFileURL.path
        if let reason = checkNormalizedPath(standardized) {
            return .rejected(standardizedPath: standardized, resolvedPath: standardized, reason: reason)
        }

        // Resolve symlinks to prevent escaping into protected paths.
        let fileURL = URL(fileURLWithPath: standardized)
        let resolved = fileURL.resolvingSymlinksInPath().standardizedFileURL.path

        if resolved != standardized {
            if checkNormalizedPath(resolved) != nil {
                return .rejected(
                    standardizedPath: standardized,
                    resolvedPath: resolved,
                    reason: .symlinkEscape
                )
            }
        }

        // Also check direct symlink destination even if target does not exist or differs.
        if let linkDestination = try? FileManager.default.destinationOfSymbolicLink(atPath: standardized) {
            let resolvedTarget: String
            if linkDestination.hasPrefix("/") {
                resolvedTarget = URL(fileURLWithPath: linkDestination).standardizedFileURL.path
            } else {
                let parent = fileURL.deletingLastPathComponent()
                resolvedTarget = parent.appendingPathComponent(linkDestination).standardizedFileURL.path
            }
            if checkNormalizedPath(resolvedTarget) != nil {
                return .rejected(
                    standardizedPath: standardized,
                    resolvedPath: resolvedTarget,
                    reason: .symlinkEscape
                )
            }
        }

        return .allowed(standardizedPath: standardized, resolvedPath: resolved)
    }

    private func checkNormalizedPath(_ normalizedPath: String) -> PathRejectionReason? {
        if Self.protectedExactSystemRoots.contains(normalizedPath) {
            return .protectedSystemPath
        }

        for prefix in Self.protectedSystemPrefixes {
            if normalizedPath == prefix || normalizedPath.hasPrefix(prefix + "/") {
                return .protectedSystemPath
            }
        }

        let protectedUserRoots: Set<String> = [
            homeDirectory,
            "\(homeDirectory)/Applications",
            "\(homeDirectory)/Library",
            "\(homeDirectory)/Library/Application Support",
            "\(homeDirectory)/Library/Caches",
            "\(homeDirectory)/Library/Containers",
            "\(homeDirectory)/Library/Group Containers",
            "\(homeDirectory)/Library/Preferences",
            "\(homeDirectory)/Downloads",
            "\(homeDirectory)/Desktop",
            "\(homeDirectory)/Documents",
            "\(homeDirectory)/Pictures",
            "\(homeDirectory)/Movies",
            "\(homeDirectory)/Music"
        ]
        if protectedUserRoots.contains(normalizedPath) {
            return .protectedUserRoot
        }

        for relPrefix in Self.sensitiveHomeRelativePrefixes {
            let fullPrefix = "\(homeDirectory)/\(relPrefix)"
            if normalizedPath == fullPrefix || normalizedPath.hasPrefix(fullPrefix + "/") {
                return .sensitiveUserData
            }
        }

        let components = URL(fileURLWithPath: normalizedPath).pathComponents
        for component in components {
            if component.lowercased().hasPrefix("com.apple.") {
                return .protectedAppleComponent
            }
        }

        for substring in extraProtectedPathSubstrings where !substring.isEmpty {
            if normalizedPath.localizedCaseInsensitiveContains(substring) {
                return .customProtectedRule
            }
        }

        return nil
    }
}
