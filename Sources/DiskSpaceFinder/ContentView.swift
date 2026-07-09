import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = DiskUsageViewModel()
    @State private var itemPendingDeletion: DiskUsageItem?
    @State private var isFolderImporterPresented = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 560, ideal: 680)
        } detail: {
            DetailView(item: viewModel.selectedItem, rootItem: viewModel.rootItem)
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    isFolderImporterPresented = true
                } label: {
                    Label("Scan Folder", systemImage: "folder")
                }

                Button {
                    viewModel.rescan()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.rootItem == nil || viewModel.isScanning)

                if viewModel.isScanning {
                    Button {
                        viewModel.cancelScan()
                    } label: {
                        Label("Cancel", systemImage: "xmark.circle")
                    }
                }

                Spacer()

                Button {
                    viewModel.revealSelectedItemInFinder()
                } label: {
                    Label("Reveal in Finder", systemImage: "magnifyingglass")
                }
                .disabled(viewModel.selectedItem == nil)

                Button(role: .destructive) {
                    itemPendingDeletion = viewModel.selectedItem
                } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .disabled(!viewModel.canDeleteSelectedItem || viewModel.isScanning)
            }
        }
        .alert(
            "Move to Trash?",
            isPresented: Binding(
                get: { itemPendingDeletion != nil },
                set: { if !$0 { itemPendingDeletion = nil } }
            ),
            presenting: itemPendingDeletion
        ) { item in
            Button("Move to Trash", role: .destructive) {
                Task {
                    await viewModel.moveItemToTrash(item)
                    itemPendingDeletion = nil
                }
            }
            Button("Cancel", role: .cancel) {
                itemPendingDeletion = nil
            }
        } message: { item in
            Text("\(item.displayName)\n\(item.url.path)")
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .fileImporter(
            isPresented: $isFolderImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else {
                    return
                }

                viewModel.startScan(at: url)
            case .failure(let error):
                viewModel.showError(error.localizedDescription)
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            scanHeader

            if let rootItem = viewModel.rootItem {
                List(selection: $viewModel.selectedItemID) {
                    DiskUsageRow(item: rootItem, maxSize: max(rootItem.allocatedSize, 1))
                        .tag(rootItem.id)

                    OutlineGroup(viewModel.visibleChildren, children: \.childrenForOutline) { item in
                        DiskUsageRow(item: item, maxSize: max(rootItem.allocatedSize, 1))
                            .tag(item.id)
                    }
                }
                .listStyle(.sidebar)
            } else {
                EmptyScanView {
                    isFolderImporterPresented = true
                }
            }
        }
    }

    private var scanHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(viewModel.scanStatus)
                    .lineLimit(2)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Spacer()

                if viewModel.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            TextField("Filter by name or path", text: $viewModel.searchText)
                .textFieldStyle(.roundedBorder)
                .disabled(viewModel.rootItem == nil)
        }
        .padding(12)
        .background(.bar)
    }
}

private struct EmptyScanView: View {
    let onScan: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "externaldrive")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)

            VStack(spacing: 6) {
                Text("No Scan")
                    .font(.title2.weight(.semibold))

                Text("Choose a folder or volume to analyze disk usage.")
                    .foregroundStyle(.secondary)
            }

            Button {
                onScan()
            } label: {
                Label("Select Folder", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

private struct DiskUsageRow: View {
    let item: DiskUsageItem
    let maxSize: Int64

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(item.isDirectory ? .blue : .secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.displayName)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if item.skippedCount > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                            .help("\(item.skippedCount.formatted()) items could not be scanned.")
                    }
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.quaternary)

                        Capsule()
                            .fill(.tint.opacity(0.65))
                            .frame(width: max(3, proxy.size.width * sizeRatio))
                    }
                }
                .frame(height: 5)
            }

            Spacer(minLength: 8)

            Text(DiskSizeFormatter.string(fromByteCount: item.allocatedSize))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .help(item.url.path)
    }

    private var iconName: String {
        if item.isSymbolicLink {
            return "link"
        }

        return item.isDirectory ? "folder" : "doc"
    }

    private var sizeRatio: Double {
        guard maxSize > 0 else {
            return 0
        }

        return min(1, max(0, Double(item.allocatedSize) / Double(maxSize)))
    }
}

private struct DetailView: View {
    let item: DiskUsageItem?
    let rootItem: DiskUsageItem?

    var body: some View {
        Group {
            if let item {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(item.displayName, systemImage: item.isDirectory ? "folder" : "doc")
                            .font(.title2.weight(.semibold))
                            .lineLimit(2)

                        Text(item.url.path)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 16) {
                        MetricRow("Allocated size", DiskSizeFormatter.string(fromByteCount: item.allocatedSize))
                        MetricRow("Items", item.itemCount.formatted())
                        MetricRow("Direct size", DiskSizeFormatter.string(fromByteCount: item.directAllocatedSize))
                        MetricRow("Skipped", item.skippedCount.formatted())
                        MetricRow("Modified", item.modifiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown")
                        MetricRow("Kind", item.isDirectory ? "Directory" : item.isSymbolicLink ? "Symbolic link" : "File")

                        if let rootItem, rootItem.allocatedSize > 0 {
                            MetricRow(
                                "Share of scan",
                                item.allocatedSize.formatted(.percent.precision(.fractionLength(1)).scale(1.0 / Double(rootItem.allocatedSize)))
                            )
                        }
                    }

                    Spacer()
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ContentUnavailableView(
                    "Select an Item",
                    systemImage: "sidebar.left",
                    description: Text("Pick a file or directory from the scan results.")
                )
            }
        }
    }
}

private struct MetricRow: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        GridRow {
            Text(title)
                .foregroundStyle(.secondary)

            Text(value)
                .textSelection(.enabled)
        }
    }
}
