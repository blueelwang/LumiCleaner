import Foundation

public struct FileScanner: Sendable {
    public init() {}

    /// Measures total regular-file bytes and count for a file or directory without following symlinks.
    public func measure(url: URL) async throws -> DirectoryStats {
        try Task.checkCancellation()

        let fm = FileManager.default
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ]

        let rootValues = try url.resourceValues(forKeys: resourceKeys)
        if rootValues.isSymbolicLink == true {
            return DirectoryStats(totalBytes: 0, fileCount: 0)
        }
        if rootValues.isRegularFile == true {
            return DirectoryStats(totalBytes: Int64(rootValues.fileSize ?? 0), fileCount: 1)
        }
        guard rootValues.isDirectory == true else {
            return DirectoryStats(totalBytes: 0, fileCount: 0)
        }

        // FileManager.enumerator does not traverse into symlinked directories by default.
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return DirectoryStats(totalBytes: 0, fileCount: 0)
        }

        var totalBytes: Int64 = 0
        var fileCount = 0
        var iteration = 0

        while let nextObject = enumerator.nextObject() {
            iteration += 1
            if iteration % 256 == 0 {
                try Task.checkCancellation()
            }
            guard let itemURL = nextObject as? URL else { continue }
            guard let values = try? itemURL.resourceValues(forKeys: resourceKeys) else { continue }
            if values.isSymbolicLink == true {
                continue
            }
            if values.isRegularFile == true {
                totalBytes += Int64(values.fileSize ?? 0)
                fileCount += 1
            }
        }

        return DirectoryStats(totalBytes: totalBytes, fileCount: fileCount)
    }

    /// Concurrently measures multiple URLs while bounding maximum concurrent workers.
    public func measureBatch(
        urls: [URL],
        maxConcurrency: Int = 6
    ) async -> [URL: DirectoryStats] {
        guard !urls.isEmpty else { return [:] }
        let limit = max(1, maxConcurrency)

        return await withTaskGroup(of: (URL, DirectoryStats?).self) { group in
            var results: [URL: DirectoryStats] = [:]
            results.reserveCapacity(urls.count)

            var iterator = urls.makeIterator()
            var inFlight = 0

            while inFlight < limit, let nextURL = iterator.next() {
                inFlight += 1
                group.addTask {
                    let stats = try? await self.measure(url: nextURL)
                    return (nextURL, stats)
                }
            }

            while let (url, stats) = await group.next() {
                if let stats {
                    results[url] = stats
                }
                if let nextURL = iterator.next() {
                    group.addTask {
                        let stats = try? await self.measure(url: nextURL)
                        return (nextURL, stats)
                    }
                }
            }

            return results
        }
    }
}
