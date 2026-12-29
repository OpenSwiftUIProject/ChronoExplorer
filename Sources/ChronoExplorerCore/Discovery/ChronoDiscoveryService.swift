import CoreGraphics
import Foundation
import ImageIO

// MARK: - ChronoDiscoveredItem

public struct ChronoDiscoveredItem: Sendable, Equatable, Codable, Identifiable, Hashable {
    public enum ArtifactKind: String, Sendable, Equatable, Codable, Hashable, CaseIterable {
        case timeline = "Timeline"
        case liveActivity = "Live Activity"
        case placeholder = "Placeholder"
        case snapshotArchive = "Snapshot Archive"
        case controls = "Controls"
        case relevance = "Relevance"
        case snapshotBitmap = "Snapshot Bitmap (ATX)"
        case standaloneArchive = "Archive File"

        public var sortRank: Int {
            switch self {
            case .timeline, .liveActivity, .standaloneArchive: return 0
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
            case .liveActivity: return "bolt.badge.clock.fill"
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
        if artifactKind == .liveActivity {
            if let size = metrics.size {
                return String(format: "Banner + Dynamic Island (%.0f pt)", size.width)
            }
            let base = fileURL.deletingPathExtension().lastPathComponent
            if base.isEmpty || base.contains("-w:") {
                return "Banner + Dynamic Island"
            }
            return base
        }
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

public enum ChronoDiscoveryScope: String, CaseIterable, Sendable {
    case all, mac, iphone, device, simulator
}

public struct ChronoSourceGroup: Sendable, Equatable, Codable, Identifiable {
    public enum SourceType: Sendable, Equatable, Codable {
        case samples
        case simulator(udid: String, runtime: String, isBooted: Bool)
        case macOSLocal
        case continuity(deviceIdentifier: String)
        case iPhoneImport(deviceIdentifier: String, container: String)
        case customSelection

        public var scope: ChronoDiscoveryScope? {
            switch self {
            case .macOSLocal: .mac
            case .continuity: .iphone
            case .iPhoneImport: .device
            case .simulator: .simulator
            case .samples, .customSelection: nil
            }
        }
    }

    public struct WidgetGroup: Sendable, Equatable, Codable, Identifiable {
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
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return snapshot(from: src, at: url)
    }

    package static func loadSnapshot(data: Data, at url: URL) -> SnapshotInfo? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return snapshot(from: src, at: url)
    }

    private static func snapshot(from src: CGImageSource, at url: URL) -> SnapshotInfo? {
        guard let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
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
        discover(.all, homeDirectory: homeDirectory)
    }

    /// Only reads files already on this Mac. Contacting a phone requires an explicit import.
    public static func discover(
        _ scope: ChronoDiscoveryScope,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [ChronoSourceGroup] {
        var result = discoverHostSources(scope, homeDirectory: homeDirectory).groups
        if scope == .all || scope == .simulator {
            result += discoverSimulators(homeDirectory: homeDirectory)
        }
        return result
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

            var index = ChronoArchiveIndex(database: dbSummary)
            index.addSnapshotCache(dataDir.appendingPathComponent("Library/Caches/com.apple.chrono/snapshot-cache"))
            let pluginsRoot = dataDir.appendingPathComponent("Containers/Data/PluginKitPlugin")
            for container in directories(in: pluginsRoot) {
                let root = container.appendingPathComponent("SystemData/com.apple.chrono")
                guard fm.fileExists(atPath: root.path) else { continue }
                index.addContainer(root, bundle: readContainerBundleID(at: container))
            }
            let replicator = dataDir.appendingPathComponent("Library/chronod/replicator")
            for item in scanArbitraryDirectory(replicator) where item.artifactKind == .liveActivity {
                index.add(item)
            }
            if let group = index.group(
                id: udid,
                name: deviceName,
                subtitle: isBooted ? "\(runtimeLabel) · Booted" : runtimeLabel,
                type: .simulator(udid: udid, runtime: runtimeLabel, isBooted: isBooted)
            ) {
                results.append(group)
            }
        }

        return results.sorted { lhs, rhs in
            let lhsTimelines = lhs.widgetGroups.flatMap(\.items).filter { $0.artifactKind == .timeline || $0.artifactKind == .liveActivity }.count
            let rhsTimelines = rhs.widgetGroups.flatMap(\.items).filter { $0.artifactKind == .timeline || $0.artifactKind == .liveActivity }.count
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

    public static func friendlyWidgetName(for kind: String) -> String {
        switch kind {
        case "com.apple.Maps": return "Apple Maps"
        case "com.apple.mobileslideshow.PhotosReliveWidget": return "Photos Memories"
        case "today": return "Apple News Today"
        case "com.apple.CalendarWidget.CalendarUpNextWidget": return "Calendar Up Next"
        case "com.apple.ScreenTimeWidgetApplication": return "Screen Time Activity"
        case "com.apple.reminders.widget": return "Reminders"
        case "liveactivitylab": return "Live Activity Lab"
        default:
            if let activityTitle = humanizeActivityAttributesName(kind) {
                return activityTitle
            }
            if let reverseDNSTitle = humanizeReverseDNSIdentifier(kind) {
                return reverseDNSTitle
            }
            return kind
        }
    }

    private static func humanizeReverseDNSIdentifier(_ raw: String) -> String? {
        guard raw.contains(".") else { return nil }
        let ignored: Set<String> = [
            "com", "org", "net", "io", "app", "dev", "apple",
            "openswiftuiproject", "openswiftui", "project", "rg", "g",
            "widget", "widgets", "widgetextension", "extension", "example", "examples",
        ]
        let rawParts = raw.split(separator: ".").map(String.init)
        let meaningful = rawParts.filter { !ignored.contains($0.lowercased()) }
        let chosen = meaningful.isEmpty ? Array(rawParts.suffix(2)) : Array(meaningful.suffix(2))
        let formatted = chosen.map { token -> String in
            let lower = token.lowercased()
            if lower == "chronoarchivekit" { return "ChronoArchiveKit" }
            if lower == "wishwidget" { return "Wish Widget" }
            if lower == "liveactivitylab" { return "Live Activity Lab" }
            let spaced = token
                .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
                .replacingOccurrences(of: "([A-Za-z])([0-9]+)", with: "$1 $2", options: .regularExpression)
                .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
            if spaced.first?.isLowercase == true {
                return spaced.prefix(1).uppercased() + spaced.dropFirst()
            }
            return spaced
        }
        let joined = formatted.joined(separator: " · ")
        return joined.isEmpty ? nil : joined
    }

    private static func humanizeActivityAttributesName(_ raw: String) -> String? {
        var trimmed = raw
        if trimmed.hasSuffix("ActivityAttributes") && trimmed.count > "ActivityAttributes".count {
            trimmed.removeLast("ActivityAttributes".count)
        } else if trimmed.hasSuffix("Attributes") && trimmed.count > "Attributes".count {
            trimmed.removeLast("Attributes".count)
        } else {
            return nil
        }
        let spaced = trimmed.replacingOccurrences(
            of: "([a-z0-9])([A-Z])",
            with: "$1 $2",
            options: .regularExpression
        )
        return spaced.isEmpty ? nil : spaced
    }

    public static func discoverMacOSLocal(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> ChronoSourceGroup? {
        discoverHostSources(.mac, homeDirectory: homeDirectory).groups.first
    }

    package struct HostScan: Codable, Sendable {
        package var groups: [ChronoSourceGroup]
        package var continuityError: String?
        package var accessDenied: Bool

        package init(groups: [ChronoSourceGroup], continuityError: String? = nil, accessDenied: Bool = false) {
            self.groups = groups
            self.continuityError = continuityError
            self.accessDenied = accessDenied
        }
    }

    /// Read host archives before starting a potentially slow Simulator scan.
    package static func discoverHostSources(
        _ scope: ChronoDiscoveryScope = .all,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> HostScan {
        var result: [ChronoSourceGroup] = []
        if scope == .all || scope == .device {
            result += ChronoDeviceImporter.importedGroups(homeDirectory: homeDirectory)
        }
        guard scope != .simulator, scope != .device else { return HostScan(groups: result) }
        let library = homeDirectory.appendingPathComponent("Library")
        let daemon = ChronoContinuityArchives.daemon(in: homeDirectory)
        let shared = daemon.deletingLastPathComponent()
        // Canonicalize only the trusted home (e.g. /var → /private/var). Never
        // follow a substituted database or directory inside the widget store.
        let databaseURL = ChronoContinuityArchives.daemon(in: canonicalHome(homeDirectory))
            .appendingPathComponent("chrono.sql")
        let database: ChronoDatabaseSummary?
        let accessDenied: Bool
        // SQLite reports CANTOPEN for both a missing DB and denied access.
        let fd = open(databaseURL.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        if fd >= 0 {
            var info = stat()
            let regular = fstat(fd, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG && info.st_nlink == 1
            close(fd)
            database = regular ? try? ChronoDatabaseReader.readDatabase(at: databaseURL, followLinks: false) : nil
            accessDenied = false
        } else {
            accessDenied = errno == EPERM || errno == EACCES
            database = nil
        }

        if scope != .iphone {
            var index = ChronoArchiveIndex(database: database?.scoped(to: nil))
            for container in directories(in: library.appendingPathComponent("Containers")) {
                let root = container.appendingPathComponent("Data/SystemData/com.apple.chrono")
                guard FileManager.default.fileExists(atPath: root.path) else { continue }
                index.addContainer(root, bundle: container.lastPathComponent)
            }
            let cache = library.appendingPathComponent("Caches/com.apple.chrono")
            index.addSnapshotCache(cache.appendingPathComponent("snapshot-cache"))
            // Preserve loose cache files, without picking up other devices or paired bitmaps.
            for root in [cache, shared] {
                for item in scanArbitraryDirectory(root, excluding: ["remoteArchives", "snapshot-cache"]) {
                    index.add(item)
                }
            }
            if let local = index.group(id: "macos-local", name: "This Mac", subtitle: "macOS", type: .macOSLocal) {
                result.append(local)
            }
        }

        if scope != .mac {
            do {
                result += try ChronoContinuityArchives.read(
                    at: daemon.appendingPathComponent("remoteArchives"), database: database
                )
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                // Continuity hasn't cached any widgets on this Mac yet.
            } catch {
                return HostScan(
                    groups: result, continuityError: error.localizedDescription,
                    accessDenied: accessDenied || isPermissionError(error)
                )
            }
        }
        return HostScan(groups: result, accessDenied: accessDenied)
    }

    // Foundation may normalize /private/var back to /var. Use the kernel's
    // canonical root so O_NOFOLLOW_ANY can reject every link below it.
    package static func canonicalHome(_ home: URL) -> URL {
        guard let path = realpath(home.path, nil) else { return home }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }

    package static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError { return true }
        if nsError.domain == NSPOSIXErrorDomain { return nsError.code == EPERM || nsError.code == EACCES }
        return (nsError.userInfo[NSUnderlyingErrorKey] as? Error).map(isPermissionError) ?? false
    }

    public static func makeItem(for url: URL) -> ChronoDiscoveredItem {
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let ext = url.pathExtension.lowercased()
        let kind: ChronoDiscoveredItem.ArtifactKind = switch ext {
        case "chrono-timeline":
            if url.path.contains("/placeholders/") { .placeholder }
            else if url.path.contains("/snapshots/") { .snapshotArchive }
            else { .timeline }
        case "activity-archive":
            .liveActivity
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
        scanArbitraryDirectory(directory, maxDepth: maxDepth, excluding: [])
    }

    package static let supportedExtensions: Set<String> = [
        "chrono-timeline", "activity-archive", "chrono-controls", "chrono-relevance", "snapshot", "caar",
    ]

    private static func scanArbitraryDirectory(
        _ directory: URL, maxDepth: Int = 5, excluding: Set<String>
    ) -> [ChronoDiscoveredItem] {
        let fm = FileManager.default
        var found: [ChronoDiscoveredItem] = []

        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let fileURL as URL in enumerator {
            // URL aliases such as /var vs /private/var have different component counts.
            if enumerator.level > maxDepth || excluding.contains(fileURL.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            if supportedExtensions.contains(fileURL.pathExtension.lowercased()),
               (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                found.append(makeItem(for: fileURL))
            }
        }
        return found
    }

    // MARK: - Helpers

    static func directories(in root: URL) -> [URL] {
        children(of: root, matching: .isDirectoryKey)
    }

    static func files(in root: URL) -> [URL] {
        children(of: root, matching: .isRegularFileKey)
    }

    private static func children(of root: URL, matching key: URLResourceKey) -> [URL] {
        let children = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [key], options: [.skipsHiddenFiles]
        )
        return children?.filter { (try? $0.resourceValues(forKeys: [key]).allValues[key] as? Bool) == true } ?? []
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
