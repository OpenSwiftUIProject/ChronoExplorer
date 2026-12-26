import ChronoExplorerCore
import SwiftUI

struct SidebarView: View {
    @Bindable var model: ExplorerModel

    private var library: SourceLibrary { model.library }

    var body: some View {
        @Bindable var library = model.library
        let groups = library.visibleGroups
        List(selection: $model.selection) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.widgetGroups) { WidgetGroupRow(widget: $0) }
                } header: {
                    SourceHeader(group: group) { model.showDatabase($0) }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if groups.isEmpty && !library.isScanning {
                ContentUnavailableView.search
            }
        }
        .searchable(text: $library.searchText, placement: .sidebar, prompt: "Widget, kind, or bundle ID")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Picker("Show", selection: $library.filter) {
                    ForEach(SourceLibrary.Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                if library.isScanning {
                    ProgressView()
                        .controlSize(.small)
                        .help("Scanning Simulators")
                } else {
                    Button("Rescan Simulators", systemImage: "arrow.clockwise") {
                        Task { await library.scan() }
                    }
                    .help("Rescan Simulators")
                }
                Button("Open…", systemImage: "folder") { model.presentOpenPanel() }
                    .help("Open archives or a folder")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(10)
            .background(.bar)
        }
    }
}

private struct SourceHeader: View {
    let group: ChronoSourceGroup
    let showDatabase: (ChronoDatabaseSummary) -> Void

    private var detail: String {
        if case .simulator(_, let runtime, let isBooted) = group.sourceType {
            return isBooted ? "\(runtime), booted" : runtime
        }
        return ""
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(group.name)
            Text(detail)
                .foregroundStyle(.secondary)
                .fontWeight(.regular)
            Spacer()
            if let database = group.databaseSummary {
                Button("Show Database", systemImage: "cylinder.split.1x2") { showDatabase(database) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Show this device’s chrono.sql")
            }
        }
        .lineLimit(1)
    }
}

/// A widget with one file selects it directly; otherwise its files are nested.
private struct WidgetGroupRow: View {
    let widget: ChronoSourceGroup.WidgetGroup

    private var name: String { widget.displayName ?? widget.widgetKind }

    var body: some View {
        if widget.items.count == 1, let item = widget.items.first {
            ItemRow(title: name, item: item)
                .tag(item)
                .help(widget.widgetKind)
        } else {
            DisclosureGroup {
                ForEach(widget.items) { item in
                    ItemRow(title: item.title, item: item)
                        .tag(item)
                }
            } label: {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .badge(widget.items.count)
                    .help(widget.widgetKind)
            }
        }
    }
}

private struct ItemRow: View {
    let title: String
    let item: ChronoDiscoveredItem

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(item.artifactKind.rawValue), \(item.fileSize.formatted(.byteCount(style: .file)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: item.artifactKind.symbolName)
        }
    }
}
