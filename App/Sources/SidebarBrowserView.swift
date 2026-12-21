import ChronoExplorerCore
import SwiftUI

// MARK: - SidebarBrowserView

struct SidebarBrowserView: View {
    @Bindable var viewModel: ExplorerViewModel

    var body: some View {
        VStack(spacing: 0) {
            filterHeader
            Divider()

            if viewModel.filteredSourceGroups.isEmpty {
                emptyState
            } else {
                List(selection: $viewModel.selectedItem) {
                    ForEach(viewModel.filteredSourceGroups) { group in
                        Section {
                            ForEach(group.widgetGroups) { widgetGroup in
                                if isPinnedTopGroup(group.sourceType), widgetGroup.items.count == 1, let single = widgetGroup.items.first {
                                    pinnedSingleItemRow(widgetGroup: widgetGroup, item: single)
                                        .tag(single)
                                } else {
                                    DisclosureGroup {
                                        ForEach(widgetGroup.items) { item in
                                            artifactRow(item)
                                                .tag(item)
                                        }
                                    } label: {
                                        widgetGroupLabel(widgetGroup)
                                    }
                                }
                            }
                        } header: {
                            sourceGroupHeader(group)
                        }
                    }
                }
                .listStyle(.sidebar)
                .onChange(of: viewModel.selectedItem) { _, item in
                    guard let item else { return }
                    Task { @MainActor in
                        viewModel.handleSelectedItemChanged(item)
                    }
                }
            }
        }
        .searchable(text: $viewModel.searchText, placement: .sidebar, prompt: "Filter widgets, kinds, families")
    }

    private var filterHeader: some View {
        Picker("Filter", selection: $viewModel.artifactFilter) {
            ForEach(ExplorerViewModel.ArtifactFilter.allCases) { filter in
                Text(filter.rawValue).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func sourceGroupHeader(_ group: ChronoSourceGroup) -> some View {
        HStack(spacing: 6) {
            Image(systemName: iconName(for: group.sourceType))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(group.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if case .simulator(_, _, true) = group.sourceType {
                        Circle()
                            .fill(.green)
                            .frame(width: 7, height: 7)
                            .help("Booted Simulator")
                    }
                }
                Text("\(group.subtitle) · \(group.totalItemCount)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let db = group.databaseSummary {
                Button {
                    viewModel.activeDatabaseSummary = db
                    viewModel.inspectorTab = .database
                } label: {
                    Image(systemName: "cylinder.split.1x2")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Inspect chrono.sql (\(db.descriptors.count) descriptors)")
            }
        }
    }

    private func widgetGroupLabel(_ wg: ChronoSourceGroup.WidgetGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(wg.displayName ?? wg.widgetKind)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text("\(wg.items.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
            if wg.displayName != nil {
                Text(wg.widgetKind)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let ext = wg.extensionBundleIdentifier {
                Text(ext)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func artifactRow(_ item: ChronoDiscoveredItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.artifactKind.symbolName)
                .foregroundStyle(badgeColor(for: item.artifactKind))
                .frame(width: 15)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.callout)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.artifactKind.rawValue)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(badgeColor(for: item.artifactKind))
                    Text(ByteCountFormatter.string(fromByteCount: item.fileSize, countStyle: .file))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if !item.pairedSnapshotURLs.isEmpty && item.artifactKind != .snapshotBitmap {
                        Label("\(item.pairedSnapshotURLs.count)", systemImage: "photo")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 1)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Matching Archives", systemImage: "archivebox")
        } description: {
            Text("Open a .chrono-timeline archive, scan iOS Simulators, or generate a sample OpenSwiftUI archive.")
        } actions: {
            HStack(spacing: 10) {
                Button("Open File…") {
                    viewModel.presentOpenPanel()
                }
                Button("Generate Sample") {
                    viewModel.generateAndOpenSampleArchive()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func isPinnedTopGroup(_ source: ChronoSourceGroup.SourceType) -> Bool {
        switch source {
        case .showcase, .featuredTimelines:
            return true
        default:
            return false
        }
    }

    private func pinnedSingleItemRow(
        widgetGroup: ChronoSourceGroup.WidgetGroup,
        item: ChronoDiscoveredItem
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.artifactKind.symbolName)
                .foregroundStyle(badgeColor(for: item.artifactKind))
                .frame(width: 15)
            VStack(alignment: .leading, spacing: 2) {
                Text(widgetGroup.displayName ?? widgetGroup.widgetKind)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: item.fileSize, countStyle: .file))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func iconName(for source: ChronoSourceGroup.SourceType) -> String {
        switch source {
        case .showcase: return "wand.and.stars"
        case .featuredTimelines: return "star.circle.fill"
        case .simulator: return "iphone"
        case .macOSLocal: return "desktopcomputer"
        case .customSelection: return "folder.badge.plus"
        }
    }

    private func badgeColor(for kind: ChronoDiscoveredItem.ArtifactKind) -> Color {
        switch kind {
        case .timeline: return .blue
        case .placeholder: return .orange
        case .snapshotArchive: return .teal
        case .controls: return .purple
        case .relevance: return .indigo
        case .snapshotBitmap: return .green
        case .standaloneArchive: return .cyan
        }
    }
}
