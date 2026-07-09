import XCTest
@testable import DiskSpaceFinder

final class DiskScannerTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskSpaceFinderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
        temporaryDirectory = nil
    }

    func testScannerBuildsSizeSortedDirectoryTree() async throws {
        let smallFile = temporaryDirectory.appendingPathComponent("small.txt")
        let largeDirectory = temporaryDirectory.appendingPathComponent("large", isDirectory: true)
        let largeFile = largeDirectory.appendingPathComponent("large.bin")

        try FileManager.default.createDirectory(at: largeDirectory, withIntermediateDirectories: true)
        try Data(repeating: 0x1, count: 1_024).write(to: smallFile)
        try Data(repeating: 0x2, count: 64 * 1_024).write(to: largeFile)

        let result = try await DiskScanner(progressInterval: 1).scan(rootURL: temporaryDirectory)

        XCTAssertEqual(result.children.map(\.displayName), ["large", "small.txt"])
        XCTAssertEqual(result.children.first?.children.first?.displayName, "large.bin")
        XCTAssertGreaterThan(result.allocatedSize, result.children[0].allocatedSize)
        XCTAssertEqual(result.itemCount, 4)
        XCTAssertEqual(result.skippedCount, 0)
    }

    func testScannerDoesNotFollowSymbolicLinks() async throws {
        let targetDirectory = temporaryDirectory.appendingPathComponent("target", isDirectory: true)
        let targetFile = targetDirectory.appendingPathComponent("target.bin")
        let linkURL = temporaryDirectory.appendingPathComponent("target-link")

        try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
        try Data(repeating: 0x3, count: 16 * 1_024).write(to: targetFile)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetDirectory)

        let result = try await DiskScanner(progressInterval: 1).scan(rootURL: temporaryDirectory)
        let link = try XCTUnwrap(result.children.first { $0.displayName == "target-link" })

        XCTAssertTrue(link.isSymbolicLink)
        XCTAssertTrue(link.children.isEmpty)
    }

    func testParallelScannerReportsEveryVisitedItem() async throws {
        for index in 0..<20 {
            let directory = temporaryDirectory.appendingPathComponent("dir-\(index)", isDirectory: true)
            let file = directory.appendingPathComponent("file-\(index).txt")

            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(repeating: UInt8(index), count: 512).write(to: file)
        }

        let recorder = ProgressRecorder()
        let result = try await DiskScanner(
            progressInterval: 1,
            maxConcurrentDirectoryItems: 4
        ).scan(rootURL: temporaryDirectory) { progress in
            recorder.record(progress)
        }

        let snapshots = recorder.snapshots

        XCTAssertEqual(result.itemCount, 41)
        XCTAssertEqual(snapshots.last?.visitedItemCount, result.itemCount)
    }
}

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedSnapshots: [ScanProgress] = []

    var snapshots: [ScanProgress] {
        lock.lock()
        defer { lock.unlock() }
        return recordedSnapshots
    }

    func record(_ progress: ScanProgress) {
        lock.lock()
        defer { lock.unlock() }
        recordedSnapshots.append(progress)
    }
}
