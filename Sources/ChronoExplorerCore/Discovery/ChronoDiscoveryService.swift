import CoreGraphics
import Foundation
import ImageIO

// MARK: - ChronoDiscoveredItem

public struct ChronoDiscoveredItem: Sendable, Equatable, Identifiable, Hashable {
    public enum ArtifactKind: String, Sendable, Equatable, Hashable, CaseIterable {
        case timeline = "Timeline"
        case placeholder = "Placeholder"
        case snapshotArchive = "Snapshot Archive"
        case controls = "Controls"
        case relevance = "Relevance"
        case snapshotBitmap = "Snapshot Bitmap (ATX)"
        case standaloneArchive = "Archive File"

        public var sortRank: Int {
            switch self {
            case .timeline, .standaloneArchive: return 0
            case .snapshotArchive: return 1
            case .controls: return 2
            case .snapshotBitmap: return 3
            case .placeholder: return 4
            case .relevance: return 5
            }
        }

        public var symbolName: String {
            switch self {
            case .timeline: return "clock.arrow.circlepath"
            case .placeholder: return "rectangle.dashed"
            case .snapshotArchive: return "camera.viewfinder"
            case .controls: return "switch.2"
            case .relevance: return "sparkles"
            case .snapshotBitmap: return "photo.on.rectangle"
            case .standaloneArchive: return "shippingbox.fill"
            }
        }
    }

    public var id: String { fileURL.path }
    public var fileURL: URL
    public var artifactKind: ArtifactKind
    public var widgetKind: String
    public var extensionBundleIdentifier: String?
    public var displayName: String?
    public var metrics: ChronoFilenameMetrics
    public var fileSize: Int64
    public var modificationDate: Date?
    public var pairedSnapshotURLs: [URL]

    public var title: String {
        if let family = metrics.family {
            if let size = metrics.size {
                return String(format: "%@ (%.0f×%.0f)", family, size.width, size.height)
            }
            return family
        }
        return fileURL.lastPathComponent
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(fileURL.path)
    }
}

// MARK: - ChronoSourceGroup

public struct ChronoSourceGroup: Sendable, Equatable, Identifiable {
    public enum SourceType: Sendable, Equatable {
        case showcase
        case featuredTimelines
        case simulator(udid: String, runtime: String, isBooted: Bool)
        case macOSLocal
        case customSelection
    }

    public struct WidgetGroup: Sendable, Equatable, Identifiable {
        public var id: String
        public var widgetKind: String
        public var displayName: String?
        public var widgetDescription: String?
        public var extensionBundleIdentifier: String?
        public var items: [ChronoDiscoveredItem]

        public init(
            id: String,
            widgetKind: String,
            displayName: String? = nil,
            widgetDescription: String? = nil,
            extensionBundleIdentifier: String? = nil,
            items: [ChronoDiscoveredItem]
        ) {
            self.id = id
            self.widgetKind = widgetKind
            self.displayName = displayName
            self.widgetDescription = widgetDescription
            self.extensionBundleIdentifier = extensionBundleIdentifier
            self.items = items
        }
    }

    public var id: String
    public var name: String
    public var subtitle: String
    public var sourceType: SourceType
    public var databaseURL: URL?
    public var databaseSummary: ChronoDatabaseSummary?
    public var widgetGroups: [WidgetGroup]

    public init(
        id: String,
        name: String,
        subtitle: String,
        sourceType: SourceType,
        databaseURL: URL? = nil,
        databaseSummary: ChronoDatabaseSummary? = nil,
        widgetGroups: [WidgetGroup]
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.sourceType = sourceType
        self.databaseURL = databaseURL
        self.databaseSummary = databaseSummary
        self.widgetGroups = widgetGroups
    }

    public var totalItemCount: Int {
        widgetGroups.reduce(0) { $0 + $1.items.count }
    }
}

// MARK: - ChronoSnapshotBitmapLoader

public enum ChronoSnapshotBitmapLoader {
    public struct SnapshotInfo: Sendable {
        public var url: URL
        public var utType: String?
        public var pixelWidth: Int
        public var pixelHeight: Int
        public var cgImage: CGImage
    }

    public static func loadSnapshot(at url: URL) -> SnapshotInfo? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return nil
        }
        let utType = CGImageSourceGetType(src) as String?
        return SnapshotInfo(
            url: url,
            utType: utType,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            cgImage: cgImage
        )
    }
}

// MARK: - ChronoDiscoveryService

public enum ChronoDiscoveryService {
    public static func discoverAll(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [ChronoSourceGroup] {
        var groups: [ChronoSourceGroup] = []
        groups.append(contentsOf: discoverSimulators(homeDirectory: homeDirectory))
        if let macGroup = discoverMacOSLocal(homeDirectory: homeDirectory), macGroup.totalItemCount > 0 {
            groups.append(macGroup)
        }
        return groups
    }

    public static func discoverSimulators(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [ChronoSourceGroup] {
        let fm = FileManager.default
        let devicesRoot = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator/Devices", isDirectory: true)
        guard let deviceDirs = try? fm.contentsOfDirectory(
            at: devicesRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [ChronoSourceGroup] = []

        for deviceDir in deviceDirs {
            let plistURL = deviceDir.appendingPathComponent("device.plist")
            guard let plistData = try? Data(contentsOf: plistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
                continue
            }

            let deviceName = (plist["name"] as? String) ?? deviceDir.lastPathComponent
            let udid = (plist["UDID"] as? String) ?? deviceDir.lastPathComponent
            let rawRuntime = (plist["runtime"] as? String) ?? ""
            let runtimeLabel = formatRuntimeIdentifier(rawRuntime)
            let stateInt = (plist["state"] as? Int) ?? 0
            let isBooted = (stateInt == 3)

            let dataDir = deviceDir.appendingPathComponent("data", isDirectory: true)
            let sqlURL = dataDir.appendingPathComponent("Library/chronod/chrono.sql")
            let dbSummary = fm.fileExists(atPath: sqlURL.path) ? (try? ChronoDatabaseReader.readDatabase(at: sqlURL)) : nil

            var descriptorByKind: [String: ChronoDatabaseSummary.DescriptorRecord] = [:]
            if let dbSummary {
                for desc in dbSummary.descriptors {
                    if let kind = desc.kind, descriptorByKind[kind] == nil {
                        descriptorByKind[kind] = desc
                    }
                }
            }

            // Collect cached .snapshot ATX bitmaps indexed by widgetKind
            var snapshotsByKind: [String: [URL]] = [:]
            let snapshotCacheRoot = dataDir.appendingPathComponent("Library/Caches/com.apple.chrono/snapshot-cache", isDirectory: true)
            if let extDirs = try? fm.contentsOfDirectory(at: snapshotCacheRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for extDir in extDirs {
                    guard let kindDirs = try? fm.contentsOfDirectory(at: extDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                    for kindDir in kindDirs {
                        let kind = kindDir.lastPathComponent
                        if let files = try? fm.contentsOfDirectory(at: kindDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                            let snaps = files.filter { $0.pathExtension == "snapshot" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                            if !snaps.isEmpty {
                                snapshotsByKind[kind, default: []].append(contentsOf: snaps)
                            }
                        }
                    }
                }
            }

            // Scan PluginKitPlugin containers for SystemData/com.apple.chrono
            var itemsByKind: [String: [ChronoDiscoveredItem]] = [:]
            let pluginsRoot = dataDir.appendingPathComponent("Containers/Data/PluginKitPlugin", isDirectory: true)
            if let pluginContainers = try? fm.contentsOfDirectory(at: pluginsRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for container in pluginContainers {
                    let chronoRoot = container.appendingPathComponent("SystemData/com.apple.chrono", isDirectory: true)
                    guard fm.fileExists(atPath: chronoRoot.path) else { continue }

                    let extBundleID = readContainerBundleID(at: container)
                    scanChronoSystemDataDirectory(
                        chronoRoot,
                        extensionBundleID: extBundleID,
                        descriptorByKind: descriptorByKind,
                        snapshotsByKind: snapshotsByKind,
                        into: &itemsByKind
                    )
                }
            }

            // Include any standalone snapshot bitmaps whose kind had no archive file
            for (kind, snapURLs) in snapshotsByKind where itemsByKind[kind] == nil {
                let desc = descriptorByKind[kind]
                for snapURL in snapURLs {
                    let attrs = try? fm.attributesOfItem(atPath: snapURL.path)
                    itemsByKind[kind, default: []].append(ChronoDiscoveredItem(
                        fileURL: snapURL,
                        artifactKind: .snapshotBitmap,
                        widgetKind: kind,
                        extensionBundleIdentifier: desc?.cleanBundleIdentifier,
                        displayName: desc?.displayName,
                        metrics: ChronoFilenameMetrics.parse(filename: snapURL.lastPathComponent),
                        fileSize: (attrs?[.size] as? Int64) ?? 0,
                        modificationDate: attrs?[.modificationDate] as? Date,
                        pairedSnapshotURLs: [snapURL]
                    ))
                }
            }

            guard !itemsByKind.isEmpty || (dbSummary?.descriptors.isEmpty == false) else {
                continue
            }

            let widgetGroups: [ChronoSourceGroup.WidgetGroup] = itemsByKind.keys.compactMap { kind in
                guard let items = itemsByKind[kind], !items.isEmpty else { return nil }
                let desc = descriptorByKind[kind]
                let extID = items.compactMap(\.extensionBundleIdentifier).first ?? desc?.cleanBundleIdentifier
                let sortedItems = items.sorted { lhs, rhs in
                    if lhs.artifactKind.sortRank != rhs.artifactKind.sortRank {
                        return lhs.artifactKind.sortRank < rhs.artifactKind.sortRank
                    }
                    if lhs.fileSize != rhs.fileSize {
                        return lhs.fileSize > rhs.fileSize
                    }
                    return lhs.fileURL.lastPathComponent < rhs.fileURL.lastPathComponent
                }
                return ChronoSourceGroup.WidgetGroup(
                    id: "\(udid)::\(kind)",
                    widgetKind: kind,
                    displayName: desc?.displayName,
                    widgetDescription: desc?.widgetDescription,
                    extensionBundleIdentifier: extID,
                    items: sortedItems
                )
            }.sorted { lhs, rhs in
                let lhsHasTimeline = lhs.items.contains { $0.artifactKind == .timeline }
                let rhsHasTimeline = rhs.items.contains { $0.artifactKind == .timeline }
                if lhsHasTimeline != rhsHasTimeline {
                    return lhsHasTimeline && !rhsHasTimeline
                }
                let lhsMax = lhs.items.map(\.fileSize).max() ?? 0
                let rhsMax = rhs.items.map(\.fileSize).max() ?? 0
                if lhsHasTimeline && lhsMax != rhsMax {
                    return lhsMax > rhsMax
                }
                return (lhs.displayName ?? lhs.widgetKind) < (rhs.displayName ?? rhs.widgetKind)
            }

            guard !widgetGroups.isEmpty else { continue }

            results.append(ChronoSourceGroup(
                id: udid,
                name: deviceName,
                subtitle: isBooted ? "\(runtimeLabel) · Booted" : runtimeLabel,
                sourceType: .simulator(udid: udid, runtime: runtimeLabel, isBooted: isBooted),
                databaseURL: fm.fileExists(atPath: sqlURL.path) ? sqlURL : nil,
                databaseSummary: dbSummary,
                widgetGroups: widgetGroups
            ))
        }

        return results.sorted { lhs, rhs in
            let lhsTimelines = lhs.widgetGroups.flatMap(\.items).filter { $0.artifactKind == .timeline }.count
            let rhsTimelines = rhs.widgetGroups.flatMap(\.items).filter { $0.artifactKind == .timeline }.count
            if case .simulator(_, _, let lb) = lhs.sourceType,
               case .simulator(_, _, let rb) = rhs.sourceType,
               lb != rb {
                return lb && !rb
            }
            if lhsTimelines != rhsTimelines {
                return lhsTimelines > rhsTimelines
            }
            if lhs.totalItemCount != rhs.totalItemCount {
                return lhs.totalItemCount > rhs.totalItemCount
            }
            return lhs.name < rhs.name
        }
    }

    /// Builds a curated group of deduplicated live `.chrono-timeline` widgets across all discovered Simulators,
    /// prioritizing rich drawable SwiftUI DisplayList archives over empty external leaf wrappers.
    public static func makeFeaturedTimelinesGroup(from groups: [ChronoSourceGroup]) -> ChronoSourceGroup? {
        var bestByKind: [String: (wg: ChronoSourceGroup.WidgetGroup, bestItem: ChronoDiscoveredItem, simName: String)] = [:]

        for group in groups {
            for wg in group.widgetGroups {
                let timelineItems = wg.items.filter { $0.artifactKind == .timeline && $0.fileSize >= 6_000 }
                guard let richest = timelineItems.max(by: { $0.fileSize < $1.fileSize }) else {
                    continue
                }
                if let existing = bestByKind[wg.widgetKind] {
                    if richest.fileSize > existing.bestItem.fileSize {
                        bestByKind[wg.widgetKind] = (wg, richest, group.name)
                    }
                } else {
                    bestByKind[wg.widgetKind] = (wg, richest, group.name)
                }
            }
        }

        guard !bestByKind.isEmpty else { return nil }

        let sortedEntries = bestByKind.values.sorted { lhs, rhs in
            lhs.bestItem.fileSize > rhs.bestItem.fileSize
        }

        let featuredWidgets: [ChronoSourceGroup.WidgetGroup] = sortedEntries.map { entry in
            let timelineOnly = entry.wg.items.filter { $0.artifactKind == .timeline }
            return ChronoSourceGroup.WidgetGroup(
                id: "featured::\(entry.wg.widgetKind)",
                widgetKind: entry.wg.widgetKind,
                displayName: entry.wg.displayName ?? Self.friendlyWidgetName(for: entry.wg.widgetKind),
                widgetDescription: entry.wg.widgetDescription,
                extensionBundleIdentifier: entry.wg.extensionBundleIdentifier,
                items: timelineOnly
            )
        }

        return ChronoSourceGroup(
            id: "featured-live-timelines",
            name: "Featured Live Timelines",
            subtitle: "Ready-to-render Simulator timelines",
            sourceType: .featuredTimelines,
            databaseURL: nil,
            databaseSummary: nil,
            widgetGroups: featuredWidgets
        )
    }

    public static func friendlyWidgetName(for kind: String) -> String {
        switch kind {
        case "com.apple.Maps": return "Apple Maps"
        case "com.apple.mobileslideshow.PhotosReliveWidget": return "Photos Memories"
        case "today": return "Apple News Today"
        case "com.apple.CalendarWidget.CalendarUpNextWidget": return "Calendar Up Next"
        case "com.apple.ScreenTimeWidgetApplication": return "Screen Time Activity"
        case "com.apple.reminders.widget": return "Reminders"
        default: return kind
        }
    }

    public static func discoverMacOSLocal(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> ChronoSourceGroup? {
        let roots = [
            homeDirectory.appendingPathComponent("Library/Caches/com.apple.chrono", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Group Containers/group.com.apple.chronod", isDirectory: true),
        ]
        var items: [ChronoDiscoveredItem] = []
        for root in roots where FileManager.default.fileExists(atPath: root.path) {
            items.append(contentsOf: scanArbitraryDirectory(root, maxDepth: 5))
        }
        guard !items.isEmpty else { return nil }

        let grouped = Dictionary(grouping: items, by: \.widgetKind)
        let widgetGroups = grouped.keys.sorted().map { kind in
            ChronoSourceGroup.WidgetGroup(
                id: "macos::\(kind)",
                widgetKind: kind,
                displayName: nil,
                widgetDescription: nil,
                extensionBundleIdentifier: grouped[kind]?.compactMap(\.extensionBundleIdentifier).first,
                items: grouped[kind] ?? []
            )
        }
        return ChronoSourceGroup(
            id: "macos-local",
            name: "This Mac",
            subtitle: "Local Chrono Cache",
            sourceType: .macOSLocal,
            databaseURL: nil,
            databaseSummary: nil,
            widgetGroups: widgetGroups
        )
    }

    public static func makeItem(for url: URL) -> ChronoDiscoveredItem {
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let ext = url.pathExtension
        let kind: ChronoDiscoveredItem.ArtifactKind = switch ext {
        case "chrono-timeline":
            if url.path.contains("/placeholders/") { .placeholder }
            else if url.path.contains("/snapshots/") { .snapshotArchive }
            else { .timeline }
        case "chrono-controls":
            .controls
        case "chrono-relevance":
            .relevance
        case "snapshot":
            .snapshotBitmap
        default:
            .standaloneArchive
        }
        let parentName = url.deletingLastPathComponent().lastPathComponent
        return ChronoDiscoveredItem(
            fileURL: url,
            artifactKind: kind,
            widgetKind: parentName.isEmpty ? url.lastPathComponent : parentName,
            extensionBundleIdentifier: nil,
            displayName: nil,
            metrics: ChronoFilenameMetrics.parse(filename: url.lastPathComponent),
            fileSize: (attrs?[.size] as? Int64) ?? 0,
            modificationDate: attrs?[.modificationDate] as? Date,
            pairedSnapshotURLs: kind == .snapshotBitmap ? [url] : []
        )
    }

    public static func scanArbitraryDirectory(_ directory: URL, maxDepth: Int = 5) -> [ChronoDiscoveredItem] {
        let fm = FileManager.default
        let supportedExts: Set<String> = [
            "chrono-timeline", "chrono-controls", "chrono-relevance", "snapshot", "caar",
        ]
        var found: [ChronoDiscoveredItem] = []
        let baseComponents = directory.standardizedFileURL.pathComponents.count

        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let fileURL as URL in enumerator {
            let depth = fileURL.standardizedFileURL.pathComponents.count - baseComponents
            if depth > maxDepth {
                enumerator.skipDescendants()
                continue
            }
            if supportedExts.contains(fileURL.pathExtension) {
                found.append(makeItem(for: fileURL))
            }
        }
        return found
    }

    // MARK: - Helpers

    private static func scanChronoSystemDataDirectory(
        _ chronoRoot: URL,
        extensionBundleID: String?,
        descriptorByKind: [String: ChronoDatabaseSummary.DescriptorRecord],
        snapshotsByKind: [String: [URL]],
        into itemsByKind: inout [String: [ChronoDiscoveredItem]]
    ) {
        let fm = FileManager.default
        let subdirs: [(String, ChronoDiscoveredItem.ArtifactKind)] = [
            ("timelines", .timeline),
            ("placeholders", .placeholder),
            ("snapshots", .snapshotArchive),
            ("controls", .controls),
        ]

        for (folder, artifactKind) in subdirs {
            let folderURL = chronoRoot.appendingPathComponent(folder, isDirectory: true)
            guard let kindDirs = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for kindDir in kindDirs {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: kindDir.path, isDirectory: &isDir), isDir.boolValue {
                    let widgetKind = kindDir.lastPathComponent
                    let desc = descriptorByKind[widgetKind]
                    let pairedSnaps = snapshotsByKind[widgetKind] ?? []
                    guard let files = try? fm.contentsOfDirectory(at: kindDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                        continue
                    }
                    for file in files where file.pathExtension.hasPrefix("chrono-") {
                        let attrs = try? fm.attributesOfItem(atPath: file.path)
                        let metrics = ChronoFilenameMetrics.parse(filename: file.lastPathComponent)
                        let matchingSnaps = pairedSnaps.filter { snap in
                            guard let fam = metrics.family else { return true }
                            return snap.lastPathComponent.hasPrefix(fam)
                        }
                        itemsByKind[widgetKind, default: []].append(ChronoDiscoveredItem(
                            fileURL: file,
                            artifactKind: artifactKind,
                            widgetKind: widgetKind,
                            extensionBundleIdentifier: extensionBundleID ?? desc?.cleanBundleIdentifier,
                            displayName: desc?.displayName,
                            metrics: metrics,
                            fileSize: (attrs?[.size] as? Int64) ?? 0,
                            modificationDate: attrs?[.modificationDate] as? Date,
                            pairedSnapshotURLs: matchingSnaps
                        ))
                    }
                } else if kindDir.pathExtension.hasPrefix("chrono-") {
                    let widgetKind = kindDir.deletingPathExtension().lastPathComponent
                    let attrs = try? fm.attributesOfItem(atPath: kindDir.path)
                    itemsByKind[widgetKind, default: []].append(ChronoDiscoveredItem(
                        fileURL: kindDir,
                        artifactKind: artifactKind,
                        widgetKind: widgetKind,
                        extensionBundleIdentifier: extensionBundleID,
                        displayName: descriptorByKind[widgetKind]?.displayName,
                        metrics: ChronoFilenameMetrics.parse(filename: kindDir.lastPathComponent),
                        fileSize: (attrs?[.size] as? Int64) ?? 0,
                        modificationDate: attrs?[.modificationDate] as? Date,
                        pairedSnapshotURLs: []
                    ))
                }
            }
        }

        let relevanceFolder = chronoRoot.appendingPathComponent("relevance", isDirectory: true)
        if let relFiles = try? fm.contentsOfDirectory(at: relevanceFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for file in relFiles where file.pathExtension == "chrono-relevance" {
                let widgetKind = file.deletingPathExtension().lastPathComponent
                let desc = descriptorByKind[widgetKind]
                let attrs = try? fm.attributesOfItem(atPath: file.path)
                itemsByKind[widgetKind, default: []].append(ChronoDiscoveredItem(
                    fileURL: file,
                    artifactKind: .relevance,
                    widgetKind: widgetKind,
                    extensionBundleIdentifier: extensionBundleID ?? desc?.cleanBundleIdentifier,
                    displayName: desc?.displayName,
                    metrics: ChronoFilenameMetrics(),
                    fileSize: (attrs?[.size] as? Int64) ?? 0,
                    modificationDate: attrs?[.modificationDate] as? Date,
                    pairedSnapshotURLs: snapshotsByKind[widgetKind] ?? []
                ))
            }
        }
    }

    private static func readContainerBundleID(at containerURL: URL) -> String? {
        let metaURL = containerURL.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        guard let data = try? Data(contentsOf: metaURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return dict["MCMMetadataIdentifier"] as? String
    }

    private static func formatRuntimeIdentifier(_ raw: String) -> String {
        // e.g. "com.apple.CoreSimulator.SimRuntime.iOS-18-5" -> "iOS 18.5"
        let prefix = "com.apple.CoreSimulator.SimRuntime."
        let stripped = raw.hasPrefix(prefix) ? String(raw.dropFirst(prefix.count)) : raw
        let parts = stripped.split(separator: "-").map(String.init)
        guard let osName = parts.first, parts.count >= 2 else {
            return stripped.isEmpty ? "Simulator" : stripped
        }
        let version = parts.dropFirst().joined(separator: ".")
        return "\(osName) \(version)"
    }
}
