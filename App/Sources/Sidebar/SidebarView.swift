import ChronoExplorerCore
import SwiftUI

private enum SidebarSelection: Hashable {
    case widget(String, ChronoDiscoveredItem)
    case file(ChronoDiscoveredItem)
}

struct SidebarView: View {
    @Bindable var model: ExplorerModel
    @State private var expandedWidgets: Set<String> = []

    private var selection: Binding<SidebarSelection?> {
        Binding {
            model.selection.map(SidebarSelection.file)
        } set: { selection in
            switch selection {
            case .widget(let id, let first):
                expandedWidgets.insert(id)
                model.selection = first
            case .file(let item):
                model.selection = item
            case nil:
                model.selection = nil
            }
        }
    }

    private var library: SourceLibrary { model.library }

    var body: some View {
        @Bindable var library = model.library
        let groups = library.visibleGroups
        List(selection: selection) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.widgetGroups) { widget in
                        WidgetGroupRow(widget: widget, expanded: $expandedWidgets)
                    }
                } header: {
                    SourceHeader(group: group) { model.showDatabase($0) }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Picker("Source", selection: $library.scope) {
                    Text("All Sources").tag(ChronoDiscoveryScope.all)
                    Text("This Mac").tag(ChronoDiscoveryScope.mac)
                    Text("iPhone Widgets via Mac").tag(ChronoDiscoveryScope.iphone)
                    Text("iPhone Imports").tag(ChronoDiscoveryScope.device)
                    Text("Simulators").tag(ChronoDiscoveryScope.simulator)
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                Button("Import from iPhone…", systemImage: "iphone.and.arrow.forward") {
                    model.isImportPresented = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Import archives from a connected iPhone")
                .disabled(!library.canImport)
            }
            .padding(10)
            .background(.bar)
        }
        .overlay {
            if groups.isEmpty && !library.isScanning {
                if !library.searchText.isEmpty || library.filter != .all {
                    ContentUnavailableView.search
                } else if library.scope == .device {
                    ContentUnavailableView {
                        Label("No Imports", systemImage: "iphone")
                    } description: {
                        Text("Import archives exported by a development app on your iPhone.")
                    } actions: {
                        Button("Import from iPhone…") { model.isImportPresented = true }
                    }
                } else if library.needsWidgetAccess {
                    ContentUnavailableView {
                        Label("Widget Access Required", systemImage: "lock")
                    } description: {
                        Text("Allow the Reader to scan widgets stored on this Mac, or open an exported folder.")
                    } actions: {
                        Button("Set Up Widget Access…") { model.showWidgetAccess() }
                        Button("Open Folder…") { model.presentOpenPanel() }
                    }
                } else if library.scope == .iphone, let error = library.continuityError {
                    ContentUnavailableView {
                        Label("Widget Cache Unavailable", systemImage: "lock")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Open Folder…") { model.presentOpenPanel() }
                    }
                } else if library.scope == .iphone {
                    ContentUnavailableView(
                        "No Synced Widgets", systemImage: "iphone.and.arrow.forward",
                        description: Text("Enable Use iPhone Widgets in Desktop & Dock, then open the Mac widget gallery and rescan.")
                    )
                } else {
                    ContentUnavailableView("No Archives", systemImage: "tray",
                                           description: Text("Check access to this source, then rescan."))
                }
            }
        }
        .searchable(text: $library.searchText, placement: .sidebar, prompt: "Widget, kind, or bundle ID")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if library.needsWidgetAccess && !groups.isEmpty {
                    Divider()
                    Button("Set Up Widget Access…", systemImage: "lock") { model.showWidgetAccess() }
                        .buttonStyle(.link)
                        .help("macOS blocked part of the widget library.")
                        .padding(.top, 8)
                }
                footer
            }
            .background(.bar)
        }
    }

    private var footer: some View {
        @Bindable var library = model.library
        return HStack {
            Picker("Show", selection: $library.filter) {
                ForEach(SourceLibrary.Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Spacer()
            if library.isScanning {
                ProgressView()
                    .controlSize(.small)
                    .help("Scanning sources")
            } else {
                Button("Rescan Sources", systemImage: "arrow.clockwise") {
                    Task { await library.scan(library.scope) }
                }
                .help("Rescan Sources")
            }
            Button("Open…", systemImage: "folder") { model.presentOpenPanel() }
                .help("Open archives or a folder")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(10)
    }
}

private struct SourceHeader: View {
    let group: ChronoSourceGroup
    let showDatabase: (ChronoDatabaseSummary) -> Void

    private var detail: String {
        if case .simulator(_, let runtime, let isBooted) = group.sourceType {
            return isBooted ? "\(runtime), booted" : runtime
        }
        return group.subtitle
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(group.name).layoutPriority(1)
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
        .help(group.subtitle)
    }
}

/// A widget with one file selects it directly; otherwise its files are nested.
private struct WidgetGroupRow: View {
    let widget: ChronoSourceGroup.WidgetGroup
    @Binding var expanded: Set<String>

    private var isExpanded: Binding<Bool> {
        Binding {
            expanded.contains(widget.id)
        } set: { value in
            if value { expanded.insert(widget.id) } else { expanded.remove(widget.id) }
        }
    }

    private var name: String { widget.displayName ?? widget.widgetKind }
    private var identity: String {
        [widget.widgetKind, widget.extensionBundleIdentifier].compactMap { $0 }.joined(separator: "\n")
    }

    var body: some View {
        if widget.items.count == 1, let item = widget.items.first {
            ItemRow(title: name, item: item)
                .tag(SidebarSelection.file(item))
                .help(identity)
        } else if let first = widget.items.first {
            DisclosureGroup(isExpanded: isExpanded) {
                ForEach(widget.items) { item in
                    ItemRow(title: item.title, item: item)
                        .tag(SidebarSelection.file(item))
                }
            } label: {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .badge(widget.items.count)
                    .help(identity)
            }
            .tag(SidebarSelection.widget(widget.id, first))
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
