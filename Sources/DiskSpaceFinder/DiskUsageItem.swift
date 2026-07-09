import Foundation

struct DiskUsageItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let name: String
    let isDirectory: Bool
    let isSymbolicLink: Bool
    let allocatedSize: Int64
    let directAllocatedSize: Int64
    let itemCount: Int
    let skippedCount: Int
    let children: [DiskUsageItem]
    let modifiedAt: Date?

    init(
        id: UUID = UUID(),
        url: URL,
        name: String,
        isDirectory: Bool,
        isSymbolicLink: Bool,
        allocatedSize: Int64,
        directAllocatedSize: Int64,
        itemCount: Int,
        skippedCount: Int,
        children: [DiskUsageItem],
        modifiedAt: Date?
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.allocatedSize = allocatedSize
        self.directAllocatedSize = directAllocatedSize
        self.itemCount = itemCount
        self.skippedCount = skippedCount
        self.children = children
        self.modifiedAt = modifiedAt
    }

    var hasChildren: Bool {
        !children.isEmpty
    }

    var displayName: String {
        if name.isEmpty {
            return url.path
        }
        return name
    }

    var childrenForOutline: [DiskUsageItem]? {
        children.isEmpty ? nil : children
    }

    func item(matching id: UUID) -> DiskUsageItem? {
        if self.id == id {
            return self
        }

        for child in children {
            if let match = child.item(matching: id) {
                return match
            }
        }

        return nil
    }
}
