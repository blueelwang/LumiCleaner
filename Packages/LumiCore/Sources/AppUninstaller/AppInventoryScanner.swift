import CoreServices
import Foundation
import LumiCoreFoundation

public struct AppInventoryScanner: Sendable {
    public let applicationDirectories: [String]
    public let homebrewDetector: HomebrewCaskDetector
    private let fileScanner: FileScanner

    public static func defaultApplicationDirectories(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> [String] {
        [
            "/Applications",
            "\(homeDirectory)/Applications"
        ]
    }

    public init(
        applicationDirectories: [String] = AppInventoryScanner.defaultApplicationDirectories(),
        homebrewDetector: HomebrewCaskDetector = HomebrewCaskDetector(),
        fileScanner: FileScanner = FileScanner()
    ) {
        self.applicationDirectories = applicationDirectories
        self.homebrewDetector = homebrewDetector
        self.fileScanner = fileScanner
    }

    public func scanInstalledApps() async -> [InstalledApp] {
        let caskMap = homebrewDetector.buildAppNameToCaskMap()
        let appURLs = discoverAppBundleURLs()
        guard !appURLs.isEmpty else { return [] }

        let sizeMap = await fileScanner.measureBatch(urls: appURLs, maxConcurrency: 8)
        var apps: [InstalledApp] = []
        apps.reserveCapacity(appURLs.count)

        for appURL in appURLs {
            guard let app = parseAppBundle(
                at: appURL,
                bundleSize: sizeMap[appURL]?.totalBytes ?? 0,
                caskMap: caskMap
            ) else {
                continue
            }
            apps.append(app)
        }

        return apps.sorted { $0.totalSizeBytes > $1.totalSizeBytes }
    }

    private func discoverAppBundleURLs() -> [URL] {
        let fm = FileManager.default
        var discovered: [URL] = []
        var seenPaths: Set<String> = []

        for dirPath in applicationDirectories {
            guard let entries = try? fm.contentsOfDirectory(atPath: dirPath) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                let entryURL = URL(fileURLWithPath: dirPath).appendingPathComponent(entry)
                if entry.lowercased().hasSuffix(".app") {
                    let std = entryURL.standardizedFileURL.path
                    if seenPaths.insert(std).inserted {
                        discovered.append(entryURL)
                    }
                } else {
                    // Check one nested subfolder level (e.g. /Applications/Setapp or /Applications/Utilities).
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: entryURL.path, isDirectory: &isDir), isDir.boolValue,
                       let nestedEntries = try? fm.contentsOfDirectory(atPath: entryURL.path) {
                        for nested in nestedEntries where nested.lowercased().hasSuffix(".app") {
                            let nestedURL = entryURL.appendingPathComponent(nested)
                            let std = nestedURL.standardizedFileURL.path
                            if seenPaths.insert(std).inserted {
                                discovered.append(nestedURL)
                            }
                        }
                    }
                }
            }
        }

        return discovered
    }

    private func parseAppBundle(
        at appURL: URL,
        bundleSize: Int64,
        caskMap: [String: String]
    ) -> InstalledApp? {
        let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else {
            return nil
        }

        let bundleID = (plist["CFBundleIdentifier"] as? String) ?? ""
        if bundleID.lowercased().hasPrefix("com.apple.") && appURL.path.hasPrefix("/System/") {
            return nil
        }

        let fallbackName = appURL.deletingPathExtension().lastPathComponent
        let displayName = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? fallbackName
        let version = (plist["CFBundleShortVersionString"] as? String) ?? "—"
        let buildVersion = (plist["CFBundleVersion"] as? String) ?? ""

        let masReceiptPath = appURL.appendingPathComponent("Contents/_MASReceipt/receipt").path
        let isMAS = FileManager.default.fileExists(atPath: masReceiptPath)
        let caskToken = isMAS ? nil : homebrewDetector.detectCaskToken(forAppURL: appURL, precomputedMap: caskMap)

        let source: AppInstallSource
        if isMAS {
            source = .appStore
        } else if caskToken != nil {
            source = .homebrew
        } else {
            source = .manual
        }

        let lastUsedAt = readSpotlightLastUsedDate(for: appURL)

        return InstalledApp(
            bundleID: bundleID.isEmpty ? "unknown.\(fallbackName.lowercased())" : bundleID,
            name: displayName,
            version: version,
            buildVersion: buildVersion,
            bundlePath: appURL.standardizedFileURL.path,
            installSource: source,
            homebrewCaskToken: caskToken,
            bundleSizeBytes: bundleSize,
            relatedSizeBytes: 0,
            lastUsedAt: lastUsedAt
        )
    }

    private func readSpotlightLastUsedDate(for url: URL) -> Date? {
        guard let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else {
            return nil
        }
        guard let rawValue = MDItemCopyAttribute(mdItem, kMDItemLastUsedDate) else {
            return nil
        }
        return rawValue as? Date
    }
}
