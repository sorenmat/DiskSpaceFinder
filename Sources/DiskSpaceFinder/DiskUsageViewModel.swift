import AppKit
import Foundation

@MainActor
final class DiskUsageViewModel: ObservableObject {
    @Published private(set) var rootItem: DiskUsageItem?
    @Published private(set) var isScanning = false
    @Published private(set) var scanStatus = "Choose a folder to scan."
    @Published var selectedItemID: DiskUsageItem.ID?
    @Published var searchText = ""
    @Published var errorMessage: String?

    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0
    private let scanner = DiskScanner()

    var selectedItem: DiskUsageItem? {
        guard let selectedItemID, let rootItem else {
            return nil
        }

        return rootItem.item(matching: selectedItemID)
    }

    var canDeleteSelectedItem: Bool {
        guard let selectedItem else { return false }
        return canDelete(selectedItem)
    }

    var visibleChildren: [DiskUsageItem] {
        guard let rootItem else {
            return []
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return rootItem.children
        }

        return rootItem.children.compactMap { item in
            item.filtered(by: query)
        }
    }

    func rescan() {
        guard let rootItem else {
            return
        }

        startScan(at: rootItem.url)
    }

    func showError(_ message: String) {
        errorMessage = message
    }

    func startScan(at url: URL) {
        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        selectedItemID = nil
        isScanning = true
        scanStatus = "Scanning \(url.path)"
        errorMessage = nil

        scanTask = Task.detached(priority: .userInitiated) { [scanner, url, weak self] in
            do {
                let scannedItem = try await scanner.scan(rootURL: url) { progress in
                    Task { @MainActor in
                        guard self?.scanGeneration == generation else {
                            return
                        }

                        self?.scanStatus = "Scanned \(progress.visitedItemCount.formatted()) items..."
                    }
                }

                await MainActor.run {
                    guard let self, self.scanGeneration == generation else {
                        return
                    }

                    self.rootItem = scannedItem
                    self.isScanning = false
                    self.scanStatus = Self.summary(for: scannedItem)
                }
            } catch is CancellationError {
                await MainActor.run {
                    guard self?.scanGeneration == generation else {
                        return
                    }

                    self?.isScanning = false
                    self?.scanStatus = "Scan cancelled."
                }
            } catch {
                await MainActor.run {
                    guard self?.scanGeneration == generation else {
                        return
                    }

                    self?.isScanning = false
                    self?.errorMessage = error.localizedDescription
                    self?.scanStatus = "Scan failed."
                }
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    func revealSelectedItemInFinder() {
        guard let selectedItem else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([selectedItem.url])
    }

    func canDelete(_ item: DiskUsageItem) -> Bool {
        item.id != rootItem?.id
    }

    func moveItemToTrash(_ item: DiskUsageItem) async {
        guard canDelete(item) else {
            return
        }

        do {
            var resultingURL: NSURL?
            try FileManager.default.trashItem(at: item.url, resultingItemURL: &resultingURL)
            selectedItemID = nil
            rescan()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func summary(for item: DiskUsageItem) -> String {
        let skipped = item.skippedCount == 0 ? "" : " • \(item.skippedCount.formatted()) skipped"
        return "\(item.itemCount.formatted()) items • \(DiskSizeFormatter.string(fromByteCount: item.allocatedSize))\(skipped)"
    }
}

private extension DiskUsageItem {
    func filtered(by query: String) -> DiskUsageItem? {
        let childMatches = children.compactMap { $0.filtered(by: query) }
        let matchesSelf = displayName.localizedCaseInsensitiveContains(query) ||
            url.path.localizedCaseInsensitiveContains(query)

        if matchesSelf || !childMatches.isEmpty {
            return DiskUsageItem(
                id: id,
                url: url,
                name: name,
                isDirectory: isDirectory,
                isSymbolicLink: isSymbolicLink,
                allocatedSize: allocatedSize,
                directAllocatedSize: directAllocatedSize,
                itemCount: itemCount,
                skippedCount: skippedCount,
                children: childMatches,
                modifiedAt: modifiedAt
            )
        }

        return nil
    }
}

enum DiskSizeFormatter {
    static func string(fromByteCount byteCount: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }
}
