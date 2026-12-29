import Foundation

/// One index per device. A kind is only unique within a widget extension.
struct ChronoArchiveIndex {
    private typealias Descriptor = ChronoDatabaseSummary.DescriptorRecord

    private struct Key: Hashable {
        let bundle: String?
        let kind: String
    }

    private let database: ChronoDatabaseSummary?
    private let descriptors: [String: [Descriptor]]
    private var items: [Key: [ChronoDiscoveredItem]] = [:]
    private var snapshots: [Key: [URL]] = [:]

    init(database: ChronoDatabaseSummary?) {
        self.database = database
        descriptors = Dictionary(grouping: database?.descriptors ?? [], by: \.cleanBundleIdentifier)
    }

    mutating func addSnapshotCache(_ root: URL) {
        for ext in ChronoDiscoveryService.directories(in: root) {
            for kind in ChronoDiscoveryService.directories(in: ext) {
                let bundle = ext.lastPathComponent
                let name = kind.lastPathComponent
                let key = Key(bundle: bundle, kind: descriptor(for: name, bundle: bundle)?.kind ?? name)
                let files = ChronoDiscoveryService.files(in: kind).filter { $0.pathExtension == "snapshot" }
                if !files.isEmpty {
                    snapshots[key, default: []] += files
                }
            }
        }
    }

    private func descriptor(for kind: String, bundle: String?) -> Descriptor? {
        let candidates = bundle.map { descriptors[$0] ?? [] } ?? database?.descriptors ?? []
        let exact = candidates.filter { $0.kind == kind }
        if !exact.isEmpty { return exact.count == 1 ? exact[0] : nil }
        // chronod can truncate a long kind. Only expand an unambiguous suffix.
        guard kind.count >= 45 else { return nil }
        let suffix = candidates.filter { $0.kind?.hasSuffix(kind) == true }
        return suffix.count == 1 ? suffix[0] : nil
    }

    /// Shared by Simulator plug-ins, Mac extension containers, and Continuity.
    mutating func addContainer(_ root: URL, bundle: String?) {
        let candidates = bundle.flatMap { descriptors[$0] } ?? []
        for folder in ChronoDiscoveryService.directories(in: root) {
            let type: ChronoDiscoveredItem.ArtifactKind
            switch folder.lastPathComponent {
            case "timelines": type = .timeline
            case "activities": type = .liveActivity
            case "placeholders": type = .placeholder
            case "snapshots": type = .snapshotArchive
            case "controlPlaceholders", "controls": type = .controls
            case "relevance": type = .relevance
            default: continue
            }
            // Live Activities may add a target and variant directory.
            for var item in ChronoDiscoveryService.scanArbitraryDirectory(folder, maxDepth: type == .liveActivity ? 4 : 2) {
                let url = item.fileURL
                let components = url.pathComponents.dropFirst(folder.pathComponents.count)
                let stem = url.deletingPathExtension().lastPathComponent
                let rawKind = components.dropLast().first ?? stem
                item.artifactKind = type
                item.extensionBundleIdentifier = bundle
                if type == .liveActivity && components.count == 1 {
                    let descriptor = candidates.first { $0.descriptorType == 1 }
                    let shortName = bundle?.split(separator: ".").dropLast().last.map(String.init)
                    item.widgetKind = descriptor?.kind ?? (stem.contains("-w:") ? shortName ?? "LiveActivity" : stem)
                    item.displayName = descriptor?.displayName
                } else {
                    let match = descriptor(for: rawKind, bundle: bundle)
                    item.widgetKind = match?.kind ?? rawKind
                    item.displayName = match?.displayName
                    item.extensionBundleIdentifier = bundle ?? match?.cleanBundleIdentifier
                    if item.extensionBundleIdentifier == nil, database == nil {
                        // A partially copied Simulator may lack both its DB and plug-in metadata.
                        let keys = snapshots.keys.filter { $0.kind == rawKind }
                        if keys.count == 1 { item.extensionBundleIdentifier = keys[0].bundle }
                    }
                }
                add(item)
            }
        }
    }

    mutating func add(_ item: ChronoDiscoveredItem) {
        let key = Key(bundle: item.extensionBundleIdentifier, kind: item.widgetKind)
        items[key, default: []].append(item)
    }

    func group(id: String, name: String, subtitle: String, type: ChronoSourceGroup.SourceType) -> ChronoSourceGroup? {
        let groups = Set(items.keys).union(snapshots.keys).compactMap { key -> ChronoSourceGroup.WidgetGroup? in
            let descriptor = descriptor(for: key.kind, bundle: key.bundle)
            let bitmaps = (snapshots[key] ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
            var files = items[key] ?? []
            if files.isEmpty {
                files = bitmaps.map(ChronoDiscoveryService.makeItem)
            }
            guard !files.isEmpty else { return nil }
            for index in files.indices {
                files[index].extensionBundleIdentifier = key.bundle
                if files[index].displayName == nil {
                    files[index].displayName = descriptor?.displayName
                }
                if !bitmaps.isEmpty, files[index].artifactKind != .snapshotBitmap {
                    let family = files[index].metrics.family
                    files[index].pairedSnapshotURLs = bitmaps.filter { url in
                        family.map { url.lastPathComponent.hasPrefix($0) } ?? true
                    }
                }
            }
            files.sort {
                if $0.artifactKind.sortRank != $1.artifactKind.sortRank {
                    return $0.artifactKind.sortRank < $1.artifactKind.sortRank
                }
                if $0.fileSize != $1.fileSize { return $0.fileSize > $1.fileSize }
                return $0.fileURL.path < $1.fileURL.path
            }
            let title = descriptor?.displayName ?? files.first?.displayName
                ?? ChronoDiscoveryService.friendlyWidgetName(for: key.kind)
            return .init(
                id: "\(id)::\(key.bundle ?? "")::\(key.kind)",
                widgetKind: key.kind,
                displayName: title == key.kind ? nil : title,
                widgetDescription: descriptor?.widgetDescription,
                extensionBundleIdentifier: key.bundle,
                items: files
            )
        }.sorted { lhs, rhs in
            let left = lhs.items.first
            let right = rhs.items.first
            let hasTimeline = left?.artifactKind.sortRank == 0
            if hasTimeline != (right?.artifactKind.sortRank == 0) { return hasTimeline }
            if hasTimeline, let a = left?.fileSize, let b = right?.fileSize, a != b { return a > b }
            let a = lhs.displayName ?? lhs.widgetKind
            let b = rhs.displayName ?? rhs.widgetKind
            return a == b ? lhs.id < rhs.id : a < b
        }
        guard !groups.isEmpty else { return nil }
        return ChronoSourceGroup(
            id: id, name: name, subtitle: subtitle, sourceType: type,
            databaseURL: database?.databaseURL, databaseSummary: database, widgetGroups: groups
        )
    }
}
