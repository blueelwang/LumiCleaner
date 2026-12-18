import AppUninstaller
import CoreServices
import Foundation
import LumiCoreFoundation

public enum ArchiveKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case installer
    case compressed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .installer: return "安装包"
        case .compressed: return "压缩包"
        }
    }
}

public struct ArchiveEntry: Identifiable, Sendable, Equatable {
    public var id: String { item.id }
    public let item: CleanItem
    public let kind: ArchiveKind
    public let fileExtension: String
    public let matchedInstalledAppName: String?

    public init(
        item: CleanItem,
        kind: ArchiveKind,
        fileExtension: String,
        matchedInstalledAppName: String?
    ) {
        self.item = item
        self.kind = kind
        self.fileExtension = fileExtension
        self.matchedInstalledAppName = matchedInstalledAppName
    }
}

public struct ArchiveScanner: Sendable {
    public let searchDirectories: [String]
    public let minimumSizeBytes: Int64
    private let validator: PathSafetyValidator

    private static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "xip"]
    private static let compressedExtensions: Set<String> = ["zip", "tgz", "rar", "7z", "gz", "bz2", "xz"]

    public static func defaultSearchDirectories(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> [String] {
        [
            "\(homeDirectory)/Downloads",
            "\(homeDirectory)/Desktop",
            "\(homeDirectory)/Documents"
        ]
    }

    public init(
        searchDirectories: [String] = ArchiveScanner.defaultSearchDirectories(),
        minimumSizeBytes: Int64 = 5 * 1_048_576,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.searchDirectories = searchDirectories
        self.minimumSizeBytes = max(0, minimumSizeBytes)
        self.validator = PathSafetyValidator(homeDirectory: homeDirectory)
    }

    public func scanArchives(installedApps: [InstalledApp]) async -> [ArchiveEntry] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .creationDateKey,
            .contentAccessDateKey,
            .contentModificationDateKey
        ]

        let normalizedInstalledNames: [(normalized: String, original: String)] = installedApps.compactMap { app in
            let norm = normalizeForMatching(app.name)
            guard norm.count >= 3 else { return nil }
            return (norm, app.name)
        }

        var entries: [ArchiveEntry] = []
        var seenPaths: Set<String> = []

        for dirPath in searchDirectories {
            let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
            guard fm.fileExists(atPath: dirURL.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: dirURL,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }

            while let object = enumerator.nextObject() {
                if Task.isCancelled { break }
                guard let fileURL = object as? URL else { continue }
                guard let (kind, ext) = classifyArchive(fileURL: fileURL) else { continue }

                guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                      values.isSymbolicLink != true,
                      values.isRegularFile == true
                else { continue }

                let size = Int64(values.fileSize ?? 0)
                guard size >= minimumSizeBytes else { continue }

                let verdict = validator.validate(path: fileURL.path)
                guard verdict.isAllowed, seenPaths.insert(verdict.standardizedPath).inserted else { continue }

                let createdAt = values.creationDate
                let lastUsedAt = readSpotlightLastUsedDate(for: fileURL) ?? values.contentAccessDate
                let modifiedAt = values.contentModificationDate

                let matchedApp = kind == .installer
                    ? matchInstalledAppName(fileName: fileURL.lastPathComponent, installed: normalizedInstalledNames)
                    : nil

                let safety: SafetyLevel = (kind == .installer && matchedApp != nil) ? .safeL1 : .reviewL2
                let category: CleanCategory = (kind == .installer) ? .installerArchive : .compressedArchive

                let item = CleanItem(
                    id: verdict.standardizedPath,
                    path: verdict.standardizedPath,
                    displayName: fileURL.lastPathComponent,
                    category: category,
                    safetyLevel: safety,
                    sizeBytes: size,
                    fileCount: 1,
                    createdAt: createdAt,
                    lastUsedAt: lastUsedAt,
                    lastModifiedAt: modifiedAt,
                    requiresPrivilege: false,
                    ownerAppName: matchedApp,
                    defaultSelected: safety == .safeL1
                )

                entries.append(
                    ArchiveEntry(
                        item: item,
                        kind: kind,
                        fileExtension: ext,
                        matchedInstalledAppName: matchedApp
                    )
                )
            }
        }

        return entries.sorted { $0.item.sizeBytes > $1.item.sizeBytes }
    }

    private func classifyArchive(fileURL: URL) -> (ArchiveKind, String)? {
        let lowerName = fileURL.lastPathComponent.lowercased()
        if lowerName.hasSuffix(".tar.gz") {
            return (.compressed, "tar.gz")
        }
        if lowerName.hasSuffix(".tar.bz2") {
            return (.compressed, "tar.bz2")
        }
        let ext = fileURL.pathExtension.lowercased()
        if Self.installerExtensions.contains(ext) {
            return (.installer, ext)
        }
        if Self.compressedExtensions.contains(ext) {
            return (.compressed, ext)
        }
        return nil
    }

    private func matchInstalledAppName(
        fileName: String,
        installed: [(normalized: String, original: String)]
    ) -> String? {
        let normalizedFile = normalizeForMatching(fileName)
        for app in installed {
            if normalizedFile.contains(app.normalized) {
                return app.original
            }
        }
        return nil
    }

    private func normalizeForMatching(_ raw: String) -> String {
        raw.lowercased().filter { $0.isLetter }
    }

    private func readSpotlightLastUsedDate(for url: URL) -> Date? {
        guard let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let raw = MDItemCopyAttribute(mdItem, kMDItemLastUsedDate)
        else {
            return nil
        }
        return raw as? Date
    }
}
