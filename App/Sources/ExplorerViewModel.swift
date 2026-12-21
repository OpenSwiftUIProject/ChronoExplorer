import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import Observation
import UniformTypeIdentifiers

// MARK: - ExplorerViewModel

@MainActor
@Observable
final class ExplorerViewModel {
    enum ArtifactFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case timelines = "Timelines"
        case placeholders = "Placeholders"
        case other = "Snapshots & Plists"

        var id: String { rawValue }
    }

    enum BackdropStyle: String, CaseIterable, Identifiable {
        case slate = "Slate"
        case wallpaperLight = "Daylight"
        case wallpaperDark = "Midnight"
        case checkerboard = "Checker"

        var id: String { rawValue }
    }

    enum RenderMode: String, CaseIterable, Identifiable {
        case rasterImage = "OpenSwiftUI 2x"
        case liveHosting = "NSHostingView"
        case compareSnapshot = "Compare .snapshot"

        var id: String { rawValue }
    }

    enum InspectorTab: String, CaseIterable, Identifiable {
        case overview = "States"
        case displayList = "DisplayList"
        case attachments = "Attachments"
        case database = "Chrono DB"

        var id: String { rawValue }
    }

    // Discovery & Sidebar
    var showcaseGroup: ChronoSourceGroup?
    var featuredTimelinesGroup: ChronoSourceGroup?
    var discoveredGroups: [ChronoSourceGroup] = []
    var customOpenedItems: [ChronoDiscoveredItem] = []
    var searchText: String = ""
    var artifactFilter: ArtifactFilter = .all
    var isScanning: Bool = false

    // Active Selection
    var selectedItem: ChronoDiscoveredItem?
    private var loadedItemID: String?
    var activeDatabaseSummary: ChronoDatabaseSummary?
    var loadError: String?

    // Loaded Payload Variants
    var activeSession: ChronoArchiveSession?
    var activePlistDocument: PlistValue?
    var activeStandaloneSnapshot: NSImage?
    var activeStandaloneSnapshotInfo: ChronoSnapshotBitmapLoader.SnapshotInfo?

    // Timeline & Environment Controls
    var selectedStateIndex: Int = 0
    var selectedEntryIndex: Int = 0
    var selectedAxisIndices: [String: Int] = [:]

    // Stage & Render Overrides (Default to live 1:1 OpenSwiftUI NSHostingView playback via #1334)
    var renderMode: RenderMode = .liveHosting {
        didSet { refreshRasterPreviewIfNeeded() }
    }
    var backdropStyle: BackdropStyle = .slate
    var zoomScale: CGFloat = 1.0
    var clipToCornerRadius: Bool = true
    var showSystemPlatter: Bool = true
    var showWireframeBounds: Bool = false
    var forcePrivacyRedacted: Bool = false {
        didSet { refreshRasterPreviewIfNeeded() }
    }
    var hideRemovableBackground: Bool = false {
        didSet { refreshRasterPreviewIfNeeded() }
    }
    var overrideDarkAppearance: Bool? = nil {
        didSet { refreshRasterPreviewIfNeeded() }
    }
    var selectedPairedSnapshotIndex: Int = 0

    // Cached Raster Output
    var currentRasterImage: NSImage?
    var currentRasterError: String?

    // Inspector State
    var inspectorTab: InspectorTab = .overview
    var selectedAttachmentIndex: Int?
    var showAttachmentHex: Bool = false
    var statusBannerMessage: String?

    var allSourceGroups: [ChronoSourceGroup] {
        var list: [ChronoSourceGroup] = []
        if !customOpenedItems.isEmpty {
            let grouped = Dictionary(grouping: customOpenedItems, by: \.widgetKind)
            let wgs = grouped.keys.sorted().map { kind in
                ChronoSourceGroup.WidgetGroup(
                    id: "custom::\(kind)",
                    widgetKind: kind,
                    displayName: grouped[kind]?.compactMap(\.displayName).first,
                    widgetDescription: nil,
                    extensionBundleIdentifier: grouped[kind]?.compactMap(\.extensionBundleIdentifier).first,
                    items: grouped[kind] ?? []
                )
            }
            list.append(ChronoSourceGroup(
                id: "custom-opened",
                name: "Opened Files",
                subtitle: "\(customOpenedItems.count) files",
                sourceType: .customSelection,
                databaseURL: nil,
                databaseSummary: nil,
                widgetGroups: wgs
            ))
        }
        if let showcaseGroup {
            list.append(showcaseGroup)
        }
        if let featuredTimelinesGroup {
            list.append(featuredTimelinesGroup)
        }
        list.append(contentsOf: discoveredGroups)
        return list
    }

    var filteredSourceGroups: [ChronoSourceGroup] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allSourceGroups.compactMap { group in
            let filteredWidgets: [ChronoSourceGroup.WidgetGroup] = group.widgetGroups.compactMap { wg in
                let filteredItems = wg.items.filter { item in
                    switch artifactFilter {
                    case .all:
                        break
                    case .timelines:
                        guard item.artifactKind == .timeline || item.artifactKind == .standaloneArchive else { return false }
                    case .placeholders:
                        guard item.artifactKind == .placeholder else { return false }
                    case .other:
                        guard item.artifactKind != .timeline && item.artifactKind != .placeholder else { return false }
                    }
                    guard !needle.isEmpty else { return true }
                    let hay = [
                        wg.widgetKind,
                        wg.displayName ?? "",
                        wg.extensionBundleIdentifier ?? "",
                        item.fileURL.lastPathComponent,
                        item.metrics.family ?? "",
                    ].joined(separator: " ").lowercased()
                    return hay.contains(needle)
                }
                guard !filteredItems.isEmpty else { return nil }
                var copy = wg
                copy.items = filteredItems
                return copy
            }
            guard !filteredWidgets.isEmpty else { return nil }
            var groupCopy = group
            groupCopy.widgetGroups = filteredWidgets
            return groupCopy
        }
    }

    var effectiveIsDarkAppearance: Bool {
        if let overrideDarkAppearance {
            return overrideDarkAppearance
        }
        if let aux = activeSession?.binaryArchive.auxiliaryData,
           aux.stateCoordinates.indices.contains(selectedStateIndex) {
            let coord = aux.stateCoordinates[selectedStateIndex]
            if let csAxis = aux.environmentAxes.first(where: { $0.key == "colorScheme" }),
               let idx = coord.axisValueIndices["colorScheme"],
               csAxis.values.indices.contains(idx) {
                return csAxis.values[idx].stringValue?.lowercased() == "dark"
            }
        }
        return false
    }

    var isCurrentStateVibrantOrAccessory: Bool {
        if let aux = activeSession?.binaryArchive.auxiliaryData,
           aux.isVibrantMode(stateIndex: selectedStateIndex) {
            return true
        }
        if let family = activeSession?.binaryArchive.filenameMetrics?.family,
           family.hasPrefix("accessory") {
            return true
        }
        return false
    }

    var activeExternalLeafFactories: [String] {
        guard let archive = activeSession?.binaryArchive else { return [] }
        return archive.externalLeafViewFactories(forState: selectedStateIndex)
    }

    var activeStateHasDrawablePrimitives: Bool {
        guard let archive = activeSession?.binaryArchive else { return true }
        return archive.hasDrawablePrimitives(forState: selectedStateIndex)
    }

    var currentRenderConfiguration: ChronoRenderConfiguration {
        let size = activeSession?.defaultSize(forState: selectedStateIndex)
        return ChronoRenderConfiguration(
            stateIndex: selectedStateIndex,
            targetSize: size,
            isDarkAppearance: effectiveIsDarkAppearance,
            isPrivacyRedacted: forcePrivacyRedacted,
            hideRemovableBackground: hideRemovableBackground
        )
    }

    var activeCornerRadius: CGFloat {
        guard clipToCornerRadius else { return 0 }
        if let r = activeSession?.binaryArchive.filenameMetrics?.cornerRadius {
            return r
        }
        if let r = selectedItem?.metrics.cornerRadius {
            return r
        }
        return 21.6
    }

    var pairedSnapshotImages: [(url: URL, image: NSImage, metrics: ChronoFilenameMetrics)] {
        guard let item = selectedItem else { return [] }
        return item.pairedSnapshotURLs.compactMap { url in
            guard let info = ChronoSnapshotBitmapLoader.loadSnapshot(at: url) else { return nil }
            let m = ChronoFilenameMetrics.parse(filename: url.lastPathComponent)
            let ptSize = m.size ?? CGSize(width: info.pixelWidth, height: info.pixelHeight)
            let nsImg = NSImage(cgImage: info.cgImage, size: ptSize)
            return (url, nsImg, m)
        }
    }

    func ensureShowcaseInitialized() {
        guard showcaseGroup == nil else { return }
        let showcaseRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChronoExplorerShowcase", isDirectory: true)
        guard let built = try? ChronoSampleArchiveBuilder.writeShowcaseArchives(to: showcaseRoot) else {
            return
        }
        let wgs: [ChronoSourceGroup.WidgetGroup] = built.map { entry in
            var item = ChronoDiscoveryService.makeItem(for: entry.fileURL)
            item.artifactKind = .timeline
            item.widgetKind = entry.widgetKind
            item.displayName = entry.displayName
            item.extensionBundleIdentifier = entry.extensionBundleID
            return ChronoSourceGroup.WidgetGroup(
                id: "showcase::\(entry.widgetKind)",
                widgetKind: entry.widgetKind,
                displayName: entry.displayName,
                widgetDescription: "Synthesized with OpenSwiftUI._ArchivedViewHost",
                extensionBundleIdentifier: entry.extensionBundleID,
                items: [item]
            )
        }
        showcaseGroup = ChronoSourceGroup(
            id: "openswiftui-showcase",
            name: "OpenSwiftUI Showcase",
            subtitle: "Multi-entry timelines built with OpenSwiftUI",
            sourceType: .showcase,
            databaseURL: nil,
            databaseSummary: nil,
            widgetGroups: wgs
        )
    }

    func refreshDiscovery() {
        isScanning = true
        ensureShowcaseInitialized()
        let groups = ChronoDiscoveryService.discoverAll()
        discoveredGroups = groups
        featuredTimelinesGroup = ChronoDiscoveryService.makeFeaturedTimelinesGroup(from: groups)
        isScanning = false

        if activeDatabaseSummary == nil {
            activeDatabaseSummary = groups.compactMap(\.databaseSummary).first
        }

        if selectedItem == nil {
            // Prefer a rich Featured Live Timeline (e.g. CalendarUpNext, Maps, Reminders, News) or OpenSwiftUI Showcase Weather
            let featuredItems = featuredTimelinesGroup?.widgetGroups.flatMap(\.items) ?? []
            let preferredSimulatorItem = featuredItems.first { item in
                item.widgetKind.contains("CalendarUpNext") || item.widgetKind.contains("Maps") || item.widgetKind.contains("reminders")
            } ?? featuredItems.first

            let initialSelection: ChronoDiscoveredItem?
            if let preferredSimulatorItem {
                initialSelection = preferredSimulatorItem
            } else if let firstShowcase = showcaseGroup?.widgetGroups.first?.items.first {
                initialSelection = firstShowcase
            } else {
                initialSelection = groups.flatMap(\.widgetGroups).flatMap(\.items).first
            }

            if let initialSelection {
                Task { @MainActor in
                    self.selectItem(initialSelection)
                }
            }
        }
    }

    func selectItem(_ item: ChronoDiscoveredItem, inGroup group: ChronoSourceGroup? = nil) {
        loadedItemID = nil
        selectedItem = item
        handleSelectedItemChanged(item, inGroup: group)
    }

    func handleSelectedItemChanged(_ item: ChronoDiscoveredItem, inGroup group: ChronoSourceGroup? = nil) {
        guard loadedItemID != item.id else { return }
        loadedItemID = item.id
        if let db = group?.databaseSummary {
            activeDatabaseSummary = db
        } else if let matchingGroup = discoveredGroups.first(where: { g in
            g.widgetGroups.contains { $0.items.contains(item) }
        }), let db = matchingGroup.databaseSummary {
            activeDatabaseSummary = db
        }

        loadSelectedURL(item.fileURL)
    }

    func openURLs(_ urls: [URL]) {
        var newlyAdded: [ChronoDiscoveredItem] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let scanned = ChronoDiscoveryService.scanArbitraryDirectory(url, maxDepth: 6)
                newlyAdded.append(contentsOf: scanned)
            } else if url.pathExtension.lowercased() == "sql" || url.pathExtension.lowercased() == "sqlite" {
                if let db = try? ChronoDatabaseReader.readDatabase(at: url) {
                    activeDatabaseSummary = db
                    inspectorTab = .database
                    statusBannerMessage = "Loaded database \(url.lastPathComponent) (\(db.descriptors.count) descriptors)"
                }
            } else {
                newlyAdded.append(ChronoDiscoveryService.makeItem(for: url))
            }
        }

        for item in newlyAdded where !customOpenedItems.contains(item) {
            customOpenedItems.insert(item, at: 0)
        }
        if let first = newlyAdded.first {
            selectItem(first)
        }
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Select .chrono-timeline, .chrono-controls, .chrono-relevance, .snapshot, chrono.sql, or a Chrono container folder."
        if panel.runModal() == .OK {
            openURLs(panel.urls)
        }
    }

    func generateAndOpenSampleArchive() {
        showcaseGroup = nil
        ensureShowcaseInitialized()
        let count = showcaseGroup?.totalItemCount ?? 0
        if let firstShowcase = showcaseGroup?.widgetGroups.first?.items.first {
            selectItem(firstShowcase)
            statusBannerMessage = "Refreshed \(count) OpenSwiftUI & ChronoArchiveKit showcase archives"
        }
    }

    func selectState(_ index: Int) {
        guard let session = activeSession, (0..<session.stateCount).contains(index) else { return }
        selectedStateIndex = index
        if let aux = session.binaryArchive.auxiliaryData,
           aux.stateCoordinates.indices.contains(index) {
            let coord = aux.stateCoordinates[index]
            selectedEntryIndex = coord.entryIndex
            selectedAxisIndices = coord.axisValueIndices
        }
        refreshRasterPreviewIfNeeded()
    }

    func selectEntry(_ entryIdx: Int) {
        selectedEntryIndex = entryIdx
        syncStateFromEntryAndAxes()
    }

    func selectAxisValue(key: String, valueIndex: Int) {
        selectedAxisIndices[key] = valueIndex
        syncStateFromEntryAndAxes()
    }

    func stepState(by delta: Int) {
        guard let session = activeSession, session.stateCount > 0 else { return }
        let next = (selectedStateIndex + delta + session.stateCount) % session.stateCount
        selectState(next)
    }

    func jumpToAttachment(_ index: Int) {
        guard let archive = activeSession?.binaryArchive,
              archive.attachments.indices.contains(index) else { return }
        selectedAttachmentIndex = index
        inspectorTab = .attachments
    }

    func refreshRasterPreviewIfNeeded() {
        guard renderMode != .liveHosting else {
            currentRasterImage = nil
            currentRasterError = nil
            return
        }
        refreshRasterPreview()
    }

    func refreshRasterPreview() {
        guard let session = activeSession else {
            currentRasterImage = nil
            currentRasterError = nil
            return
        }
        do {
            let rendered = try session.renderBitmap(configuration: currentRenderConfiguration, scale: 2.0)
            currentRasterImage = NSImage(cgImage: rendered.cgImage, size: rendered.pointSize)
            currentRasterError = nil
        } catch {
            currentRasterImage = nil
            currentRasterError = error.localizedDescription
        }
    }

    func copyCurrentPNGToPasteboard() {
        guard let session = activeSession else { return }
        do {
            let rendered = try session.renderBitmap(configuration: currentRenderConfiguration, scale: 2.0)
            let image = NSImage(cgImage: rendered.cgImage, size: rendered.pointSize)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
            statusBannerMessage = "Copied state #\(selectedStateIndex) (\(rendered.cgImage.width)×\(rendered.cgImage.height) px) to clipboard"
        } catch {
            statusBannerMessage = "Copy failed: \(error.localizedDescription)"
        }
    }

    func exportCurrentPNG() {
        guard let session = activeSession else { return }
        do {
            let rendered = try session.renderBitmap(configuration: currentRenderConfiguration, scale: 2.0)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            let base = selectedItem?.widgetKind ?? "widget"
            panel.nameFieldStringValue = "\(base)-state-\(selectedStateIndex).png"
            if panel.runModal() == .OK, let url = panel.url {
                try rendered.pngData.write(to: url, options: .atomic)
                statusBannerMessage = "Saved PNG to \(url.lastPathComponent)"
            }
        } catch {
            statusBannerMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    func exportAttachment(_ attachment: ChronoAttachmentInfo) {
        let panel = NSSavePanel()
        let defaultExt: String = switch attachment.kind {
        case .metadataJSON: "json"
        case .auxiliaryDataPlist, .binaryPlist: "plist"
        case .renderBoxDisplayList: "rbdl"
        case .image: "png"
        default: "bin"
        }
        panel.nameFieldStringValue = "attachment-\(attachment.index).\(defaultExt)"
        if panel.runModal() == .OK, let url = panel.url {
            try? attachment.data.write(to: url, options: .atomic)
            statusBannerMessage = "Exported attachment #\(attachment.index) (\(attachment.size) B)"
        }
    }

    func revealSelectedInFinder() {
        guard let url = selectedItem?.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Private

    private func syncStateFromEntryAndAxes() {
        guard let aux = activeSession?.binaryArchive.auxiliaryData else { return }
        if let matched = aux.stateIndex(entryIndex: selectedEntryIndex, selectedAxisIndices: selectedAxisIndices) {
            selectedStateIndex = matched
            refreshRasterPreviewIfNeeded()
        }
    }

    private func loadSelectedURL(_ url: URL) {
        loadError = nil
        activeSession = nil
        activePlistDocument = nil
        activeStandaloneSnapshot = nil
        activeStandaloneSnapshotInfo = nil
        currentRasterImage = nil
        currentRasterError = nil
        overrideDarkAppearance = nil
        selectedPairedSnapshotIndex = 0

        let ext = url.pathExtension.lowercased()
        do {
            if ext == "snapshot" {
                guard let info = ChronoSnapshotBitmapLoader.loadSnapshot(at: url) else {
                    throw NSError(
                        domain: "ChronoExplorer",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Unable to decode ATX snapshot image."]
                    )
                }
                let metrics = ChronoFilenameMetrics.parse(filename: url.lastPathComponent)
                let ptSize = metrics.size ?? CGSize(width: info.pixelWidth, height: info.pixelHeight)
                activeStandaloneSnapshotInfo = info
                activeStandaloneSnapshot = NSImage(cgImage: info.cgImage, size: ptSize)
                return
            }

            if ext == "chrono-relevance" || ext == "plist" {
                let data = try Data(contentsOf: url)
                activePlistDocument = try KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true)
                return
            }

            let session = try ChronoArchiveSession(contentsOf: url)
            activeSession = session
            selectedAttachmentIndex = session.binaryArchive.metadata.dataAttachment
                ?? session.binaryArchive.attachments.indices.last
            if renderMode == .compareSnapshot && pairedSnapshotImages.isEmpty {
                renderMode = .rasterImage
            }
            let initialIdx = session.binaryArchive.auxiliaryData?.preferredInitialStateIndex ?? 0
            selectState(min(max(0, initialIdx), max(0, session.stateCount - 1)))
        } catch {
            if let data = try? Data(contentsOf: url),
               data.starts(with: Data("bplist00".utf8)),
               let plist = try? KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true) {
                activePlistDocument = plist
                return
            }
            loadError = error.localizedDescription
        }
    }
}
