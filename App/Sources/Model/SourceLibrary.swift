import ChronoExplorerCore
import ChronoSampleArchives
import Foundation
import Observation

// MARK: - SourceLibrary

/// Everything the sidebar lists: samples, opened files, and archives found on this Mac.
@MainActor
@Observable
final class SourceLibrary {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All Files"
        case timelines = "Timelines"
        case activities = "Live Activities"
        case placeholders = "Placeholders"
        case other = "Other"

        var id: Self { self }

        func includes(_ kind: ChronoDiscoveredItem.ArtifactKind) -> Bool {
            switch self {
            case .all: true
            case .timelines: kind == .timeline || kind == .standaloneArchive
            case .activities: kind == .liveActivity
            case .placeholders: kind == .placeholder
            case .other: ![.timeline, .liveActivity, .standaloneArchive, .placeholder].contains(kind)
            }
        }
    }

    var searchText = ""
    var filter: Filter = .all
    private(set) var isScanning = false
    private(set) var samples: [ChronoDiscoveredItem] = []
    private(set) var openedItems: [ChronoDiscoveredItem] = []
    private(set) var discoveredGroups: [ChronoSourceGroup] = []

    var visibleGroups: [ChronoSourceGroup] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return allGroups.compactMap { group in
            var group = group
            group.widgetGroups = group.widgetGroups.compactMap { widget in
                var widget = widget
                widget.items = widget.items.filter { item in
                    filter.includes(item.artifactKind) && (query.isEmpty || Self.matches(item, in: widget, query: query))
                }
                return widget.items.isEmpty ? nil : widget
            }
            return group.widgetGroups.isEmpty ? nil : group
        }
    }

    func database(containing item: ChronoDiscoveredItem) -> ChronoDatabaseSummary? {
        discoveredGroups.first { group in
            group.widgetGroups.contains { $0.items.contains(item) }
        }?.databaseSummary
    }

    func loadSamples() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChronoExplorerSamples", isDirectory: true)
        var items: [ChronoDiscoveredItem] = []
        for sample in SampleArchive.all {
            var item = ChronoDiscoveryService.makeItem(for: try sample.write(to: directory))
            item.widgetKind = sample.identity.widgetKind
            item.extensionBundleIdentifier = sample.identity.extensionBundleID
            item.displayName = sample.name
            items.append(item)
            // Archiving runs on the main actor, so let the window draw between samples.
            await Task.yield()
        }
        samples = items
    }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        discoveredGroups = await Task.detached(priority: .userInitiated) {
            ChronoDiscoveryService.discoverAll()
        }.value
    }

    /// Adds files, or the archives inside folders, and returns the first one.
    func add(_ urls: [URL]) -> ChronoDiscoveredItem? {
        let items = urls.flatMap { url -> [ChronoDiscoveredItem] in
            if url.hasDirectoryPath {
                return ChronoDiscoveryService.scanArbitraryDirectory(url, maxDepth: 6)
            }
            return ["sql", "sqlite"].contains(url.pathExtension.lowercased()) ? [] : [ChronoDiscoveryService.makeItem(for: url)]
        }
        // A folder and a file inside it can be opened together, so skip repeats within `items` too.
        var seen = Set(openedItems.map(Self.resolvedPath))
        openedItems.insert(contentsOf: items.filter { seen.insert(Self.resolvedPath($0)).inserted }, at: 0)
        guard let first = items.first.map(Self.resolvedPath) else { return nil }
        return openedItems.first { Self.resolvedPath($0) == first }
    }

    /// Folder scans and direct opens can spell the same file differently, such as `/tmp` and `/private/tmp`.
    private static func resolvedPath(_ item: ChronoDiscoveredItem) -> String {
        item.fileURL.resolvingSymlinksInPath().path
    }

    private var allGroups: [ChronoSourceGroup] {
        [
            Self.group(id: "opened", name: "Opened", type: .customSelection, items: openedItems),
            Self.group(id: "samples", name: "Samples", type: .samples, items: samples),
        ].compactMap { $0 } + discoveredGroups
    }

    private static func group(
        id: String,
        name: String,
        type: ChronoSourceGroup.SourceType,
        items: [ChronoDiscoveredItem]
    ) -> ChronoSourceGroup? {
        guard !items.isEmpty else { return nil }
        var kinds: [String] = []
        for item in items where !kinds.contains(item.widgetKind) {
            kinds.append(item.widgetKind)
        }
        return ChronoSourceGroup(
            id: id,
            name: name,
            subtitle: "",
            sourceType: type,
            widgetGroups: kinds.map { kind in
                let matching = items.filter { $0.widgetKind == kind }
                return .init(
                    id: "\(id)::\(kind)",
                    widgetKind: kind,
                    displayName: matching[0].displayName,
                    extensionBundleIdentifier: matching[0].extensionBundleIdentifier,
                    items: matching
                )
            }
        )
    }

    private static func matches(
        _ item: ChronoDiscoveredItem,
        in widget: ChronoSourceGroup.WidgetGroup,
        query: String
    ) -> Bool {
        [
            widget.widgetKind,
            widget.displayName,
            widget.extensionBundleIdentifier,
            item.fileURL.lastPathComponent,
        ].contains { $0?.localizedCaseInsensitiveContains(query) == true }
    }
}
