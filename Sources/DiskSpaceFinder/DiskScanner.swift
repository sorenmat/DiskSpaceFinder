import Foundation

struct ScanProgress: Sendable {
    let visitedItemCount: Int
    let currentPath: String
}

struct DiskScanner: Sendable {
    private let progressInterval: Int
    private let maxConcurrentDirectoryItems: Int

    init(progressInterval: Int = 100, maxConcurrentDirectoryItems: Int = 8) {
        self.progressInterval = max(1, progressInterval)
        self.maxConcurrentDirectoryItems = max(1, maxConcurrentDirectoryItems)
    }

    func scan(
        rootURL: URL,
        progress: @Sendable @escaping (ScanProgress) -> Void = { _ in }
    ) async throws -> DiskUsageItem {
        let root = rootURL.resolvingSymlinksInPath()
        let progressReporter = ScanProgressReporter(progressInterval: progressInterval, progress: progress)
        return try await scanItem(at: root, progressReporter: progressReporter)
    }

    private func scanItem(
        at url: URL,
        progressReporter: ScanProgressReporter
    ) async throws -> DiskUsageItem {
        try Task.checkCancellation()
        await progressReporter.itemVisited(at: url)

        let values = try resourceValues(for: url)
        let isDirectory = values.isDirectory == true
        let isSymbolicLink = values.isSymbolicLink == true
        let directSize = allocatedSize(from: values)
        let modifiedAt = values.contentModificationDate
        let name = url.lastPathComponent

        guard isDirectory, !isSymbolicLink else {
            return DiskUsageItem(
                url: url,
                name: name,
                isDirectory: isDirectory,
                isSymbolicLink: isSymbolicLink,
                allocatedSize: directSize,
                directAllocatedSize: directSize,
                itemCount: 1,
                skippedCount: 0,
                children: [],
                modifiedAt: modifiedAt
            )
        }

        var children: [DiskUsageItem] = []
        var skippedCount = 0

        do {
            let childURLs = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: DiskScanner.resourceKeyList,
                options: [.skipsSubdirectoryDescendants]
            )

            let scanResult = try await scanChildren(
                at: childURLs,
                progressReporter: progressReporter
            )
            children = scanResult.children
            skippedCount += scanResult.skippedCount
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            skippedCount += 1
        }

        return directoryItem(
            url: url,
            name: name,
            directSize: directSize,
            modifiedAt: modifiedAt,
            children: children,
            skippedCount: skippedCount
        )
    }

    private func scanChildren(
        at childURLs: [URL],
        progressReporter: ScanProgressReporter
    ) async throws -> ScanChildrenResult {
        var children: [DiskUsageItem] = []
        var skippedCount = 0
        var nextIndex = 0
        let initialTaskCount = min(maxConcurrentDirectoryItems, childURLs.count)

        try await withThrowingTaskGroup(of: ChildScanResult.self) { group in
            for _ in 0..<initialTaskCount {
                addScanTask(
                    to: &group,
                    childURL: childURLs[nextIndex],
                    progressReporter: progressReporter
                )
                nextIndex += 1
            }

            while let result = try await group.next() {
                switch result {
                case .scanned(let item):
                    children.append(item)
                    skippedCount += item.skippedCount
                case .skipped:
                    skippedCount += 1
                }

                if nextIndex < childURLs.count {
                    addScanTask(
                        to: &group,
                        childURL: childURLs[nextIndex],
                        progressReporter: progressReporter
                    )
                    nextIndex += 1
                }
            }
        }

        return ScanChildrenResult(children: children, skippedCount: skippedCount)
    }

    private func addScanTask(
        to group: inout ThrowingTaskGroup<ChildScanResult, Error>,
        childURL: URL,
        progressReporter: ScanProgressReporter
    ) {
        group.addTask {
            do {
                return .scanned(try await scanItem(at: childURL, progressReporter: progressReporter))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                return .skipped
            }
        }
    }

    private func directoryItem(
        url: URL,
        name: String,
        directSize: Int64,
        modifiedAt: Date?,
        children: [DiskUsageItem],
        skippedCount: Int
    ) -> DiskUsageItem {
        var children = children
        children.sort {
            if $0.allocatedSize == $1.allocatedSize {
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }

            return $0.allocatedSize > $1.allocatedSize
        }

        let childrenSize = children.reduce(Int64(0)) { $0 + $1.allocatedSize }
        let childrenItemCount = children.reduce(0) { $0 + $1.itemCount }

        return DiskUsageItem(
            url: url,
            name: name,
            isDirectory: true,
            isSymbolicLink: false,
            allocatedSize: directSize + childrenSize,
            directAllocatedSize: directSize,
            itemCount: 1 + childrenItemCount,
            skippedCount: skippedCount,
            children: children,
            modifiedAt: modifiedAt
        )
    }

    private func resourceValues(for url: URL) throws -> URLResourceValues {
        try url.resourceValues(forKeys: DiskScanner.resourceKeySet)
    }

    private func allocatedSize(from values: URLResourceValues) -> Int64 {
        let totalAllocatedSize = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0
        return Int64(totalAllocatedSize)
    }

    private static let resourceKeyList: [URLResourceKey] = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .fileAllocatedSizeKey,
        .totalFileAllocatedSizeKey,
        .contentModificationDateKey
    ]

    private static let resourceKeySet: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .fileAllocatedSizeKey,
        .totalFileAllocatedSizeKey,
        .contentModificationDateKey
    ]
}

private actor ScanProgressReporter {
    private let progressInterval: Int
    private let progress: @Sendable (ScanProgress) -> Void
    private var visitedItemCount = 0

    init(progressInterval: Int, progress: @Sendable @escaping (ScanProgress) -> Void) {
        self.progressInterval = progressInterval
        self.progress = progress
    }

    func itemVisited(at url: URL) {
        visitedItemCount += 1
        if visitedItemCount == 1 || visitedItemCount.isMultiple(of: progressInterval) {
            progress(ScanProgress(visitedItemCount: visitedItemCount, currentPath: url.path))
        }
    }
}

private struct ScanChildrenResult {
    let children: [DiskUsageItem]
    let skippedCount: Int
}

private enum ChildScanResult {
    case scanned(DiskUsageItem)
    case skipped
}
