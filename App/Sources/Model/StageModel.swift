import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import ChronoWidgetAccess
import Observation

// MARK: - StageModel

/// The opened file, the state being shown, and how it is displayed.
@MainActor
@Observable
final class StageModel {
    enum Content {
        case empty
        case loading
        case accessRequired
        case archive(LoadedArchive)
        case propertyList(PlistValue)
        case snapshot(NSImage)
        case failed(String)
    }

    struct LoadedArchive {
        var session: ChronoArchiveSession
        var snapshots: [Snapshot]
        var audit: ChronoArchiveAuditReport

        var binary: ChronoBinaryArchive { session.binaryArchive }
        var auxiliary: ChronoAuxiliaryData? { binary.auxiliaryData }

        /// Names a state by what sets it apart, such as “Entry 1, Dark” or “Lock Screen Banner · Light”.
        func name(ofState index: Int) -> String {
            guard let auxiliary, auxiliary.stateCoordinates.indices.contains(index) else {
                return "State \(index + 1)"
            }
            let coordinate = auxiliary.stateCoordinates[index]
            if binary.isLiveActivity {
                return coordinate.summaryLabel
            }
            let values = auxiliary.multiValuedAxes.compactMap { axis -> String? in
                guard let value = coordinate.axisValueIndices[axis.key], axis.displayValues.indices.contains(value) else {
                    return nil
                }
                return axis.displayValues[value]
            }
            return (["Entry \(coordinate.entryIndex + 1)"] + values).joined(separator: ", ")
        }
    }

    struct Snapshot: Identifiable {
        var url: URL
        var image: NSImage

        var id: URL { url }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    enum Renderer: String, CaseIterable, Identifiable {
        case live = "Live"
        case image = "Image"
        case matrix = "Matrix"
        case comparison = "Compare"

        var id: Self { self }
    }

    enum Backdrop: String, CaseIterable, Identifiable {
        case automatic = "Automatic"
        case light = "Light"
        case dark = "Dark"
        case checkerboard = "Checkerboard"

        var id: Self { self }
    }

    struct DisplayOptions: Equatable {
        var backdrop: Backdrop = .automatic
        var showsPlatter = true
        var clipsCorners = true
        var showsBounds = false
        var showsHitMap = false
        var hidesRemovableBackground = false
        var redactsPrivateContent = false
    }

    static let zoomRange: ClosedRange<CGFloat> = 0.5...4

    private(set) var item: ChronoDiscoveredItem?
    private(set) var content: Content = .empty
    private(set) var stateIndex = 0
    private(set) var hitRegions: [ChronoHitRegion] = []
    var hoveredHitRegionID: String?
    var selectedHitRegionID: String?
    private(set) var matrixReport: ChronoMatrixReport?
    private(set) var matrixError: String?
    private var darkAppearanceOverride: Bool?
    var renderer: Renderer = .live {
        didSet {
            if renderer == .matrix {
                refreshMatrixIfNeeded()
            }
        }
    }
    var options = DisplayOptions()
    var snapshotID: Snapshot.ID?
    var attachmentIndex: Int?
    private var clampedZoomScale: CGFloat = 1.5

    var zoomScale: CGFloat {
        get { clampedZoomScale }
        set {
            guard newValue.isFinite else { return }
            clampedZoomScale = min(max(newValue, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        }
    }

    // MARK: Loading

    @ObservationIgnored private var pendingRead: Task<Void, Never>?

    var deniedFile: URL? {
        guard case .accessRequired = content else { return nil }
        return item?.fileURL
    }

    func load(_ item: ChronoDiscoveredItem, useReader: Bool = false) {
        pendingRead?.cancel()
        self.item = item
        stateIndex = 0
        hitRegions = []
        hoveredHitRegionID = nil
        selectedHitRegionID = nil
        matrixReport = nil
        matrixError = nil
        darkAppearanceOverride = nil
        snapshotID = nil
        attachmentIndex = nil
        if useReader && WidgetReader().contains(item.fileURL) {
            content = .loading
            pendingRead = Task { [weak self] in
                let request = WidgetRequest.read(item.fileURL, snapshots: item.pairedSnapshotURLs)
                do {
                    let reply = try await WidgetReaderApp.send(request)
                    guard let self, !Task.isCancelled else { return }
                    switch reply {
                    case .file(let file):
                        finishLoading(item, file: file)
                    case .denied:
                        finishLoading(item)
                    case .unavailable(let reason):
                        content = .failed(reason)
                    default:
                        content = .failed("Unexpected response from ChronoExplorer Reader.")
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.finishLoading(item)
                }
            }
        } else {
            finishLoading(item)
        }
    }

    private func finishLoading(_ item: ChronoDiscoveredItem, file: WidgetFile? = nil) {
        do {
            content = try Self.content(of: item, file: file)
        } catch {
            if ChronoDiscoveryService.isPermissionError(error), WidgetReader().contains(item.fileURL) {
                content = .accessRequired
            } else {
                content = .failed(error.localizedDescription)
            }
        }
        guard let archive else { return }
        attachmentIndex = archive.binary.metadata.dataAttachment
        snapshotID = archive.snapshots.first?.id
        if renderer == .comparison && archive.snapshots.isEmpty {
            renderer = .live
        }
        selectState(archive.auxiliary?.preferredInitialStateIndex ?? 0)
        if renderer == .matrix {
            refreshMatrixIfNeeded()
        }
    }

    private static func content(of item: ChronoDiscoveredItem, file: WidgetFile?) throws -> Content {
        let url = item.fileURL
        // Decode the returned bytes in the main app. Reopening their URL here
        // would lose access to a file that only the Reader is allowed to read.
        let data = try file?.data ?? Data(contentsOf: url, options: [.mappedIfSafe])
        func propertyList() throws -> Content {
            .propertyList(try KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true))
        }
        switch url.pathExtension.lowercased() {
        case "snapshot":
            guard let image = snapshot(at: url, data: data) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
            }
            return .snapshot(image.image)
        case "chrono-relevance", "plist":
            return try propertyList()
        default:
            do {
                let session = try ChronoArchiveSession(data: data, fileURL: url)
                let snapshots = item.pairedSnapshotURLs.compactMap { url -> Snapshot? in
                    if let file, file.snapshots[url] == nil { return nil }
                    return snapshot(at: url, data: file?.snapshots[url])
                }
                return .archive(LoadedArchive(
                    session: session,
                    snapshots: snapshots,
                    audit: ChronoArchiveAuditor.audit(archive: session.binaryArchive)
                ))
            } catch {
                // Some chronod files keep an archive extension but contain a plain property list.
                guard let plist = try? propertyList() else { throw error }
                return plist
            }
        }
    }

    private static func snapshot(at url: URL, data: Data?) -> Snapshot? {
        let image: ChronoSnapshotBitmapLoader.SnapshotInfo?
        if let data {
            image = ChronoSnapshotBitmapLoader.loadSnapshot(data: data, at: url)
        } else {
            image = ChronoSnapshotBitmapLoader.loadSnapshot(at: url)
        }
        guard let info = image else { return nil }
        let size = ChronoFilenameMetrics.parse(filename: url.lastPathComponent).size
            ?? CGSize(width: info.pixelWidth, height: info.pixelHeight)
        return Snapshot(url: url, image: NSImage(cgImage: info.cgImage, size: size))
    }

    // MARK: State

    var archive: LoadedArchive? {
        if case .archive(let archive) = content { archive } else { nil }
    }

    var hasMultipleStates: Bool {
        (archive?.session.stateCount ?? 0) > 1
    }

    /// The timeline entry and environment values of the current state.
    var coordinate: ChronoAuxiliaryData.StateCoordinate? {
        guard let coordinates = archive?.auxiliary?.stateCoordinates, coordinates.indices.contains(stateIndex) else {
            return nil
        }
        return coordinates[stateIndex]
    }

    func selectState(_ index: Int) {
        guard let archive, (0..<archive.session.stateCount).contains(index) else { return }
        stateIndex = index
        let regions = ChronoHitMapExtractor.extractRegions(in: archive.binary, stateIndex: index)
        hitRegions = regions
        hoveredHitRegionID = nil
        if let current = selectedHitRegionID, regions.contains(where: { $0.id == current }) {
            return
        }
        selectedHitRegionID = regions.first(where: { $0.category == .interactive })?.id ?? regions.first?.id
    }

    func selectMatrixVariant(_ variant: ChronoMatrixVariant) {
        darkAppearanceOverride = variant.configuration.isDarkAppearance
        options.redactsPrivateContent = variant.configuration.isPrivacyRedacted
        options.hidesRemovableBackground = variant.configuration.hideRemovableBackground
        selectState(variant.stateIndex)
        renderer = .live
    }

    func stepState(by delta: Int) {
        guard let count = archive?.session.stateCount, count > 0 else { return }
        darkAppearanceOverride = nil
        selectState((stateIndex + delta + count) % count)
    }

    func selectEntry(_ entry: Int) {
        darkAppearanceOverride = nil
        selectState(entry: entry, axes: coordinate?.axisValueIndices ?? [:])
    }

    func selectValue(_ value: Int, forAxis key: String) {
        guard let coordinate else { return }
        darkAppearanceOverride = nil
        selectState(entry: coordinate.entryIndex, axes: coordinate.axisValueIndices.merging([key: value]) { $1 })
    }

    private func selectState(entry: Int, axes: [String: Int]) {
        guard let index = archive?.auxiliary?.stateIndex(entryIndex: entry, selectedAxisIndices: axes) else { return }
        selectState(index)
    }

    // MARK: Rendering

    var isLiveActivity: Bool {
        archive?.binary.isLiveActivity == true
    }

    var liveActivitySurface: ChronoAuxiliaryData.LiveActivitySurfaceInfo? {
        archive?.auxiliary?.liveActivitySurface(forState: stateIndex)
    }

    var isDynamicIslandSurface: Bool {
        liveActivitySurface?.surface.isDynamicIsland == true
    }

    var activeHitRegion: ChronoHitRegion? {
        if let hovered = hoveredHitRegionID,
           let region = hitRegions.first(where: { $0.id == hovered }) {
            return region
        }
        if let selected = selectedHitRegionID,
           let region = hitRegions.first(where: { $0.id == selected }) {
            return region
        }
        return nil
    }

    var isDarkAppearance: Bool {
        if let darkAppearanceOverride {
            return darkAppearanceOverride
        }
        if isDynamicIslandSurface {
            return true
        }
        return archive?.auxiliary?.isDarkAppearance(stateIndex: stateIndex) ?? false
    }

    var isAccessoryOrVibrant: Bool {
        guard let archive else { return false }
        return isDynamicIslandSurface
            || archive.auxiliary?.isVibrantMode(stateIndex: stateIndex) == true
            || archive.binary.filenameMetrics?.family?.hasPrefix("accessory") == true
    }

    var cornerRadius: CGFloat {
        guard options.clipsCorners else { return 0 }
        return archive?.session.defaultCornerRadius(forState: stateIndex)
            ?? archive?.binary.filenameMetrics?.cornerRadius
            ?? 21.6
    }

    var configuration: ChronoRenderConfiguration {
        ChronoRenderConfiguration(
            stateIndex: stateIndex,
            targetSize: archive?.session.defaultSize(forState: stateIndex),
            isDarkAppearance: isDarkAppearance,
            isPrivacyRedacted: options.redactsPrivateContent,
            hideRemovableBackground: options.hidesRemovableBackground
        )
    }

    func renderBitmap() throws -> ChronoRenderedBitmap? {
        try archive?.session.renderBitmap(configuration: configuration, scale: 2)
    }

    func refreshMatrixIfNeeded() {
        guard matrixReport == nil else { return }
        refreshMatrix()
    }

    func refreshMatrix() {
        guard let session = archive?.session else {
            matrixReport = nil
            matrixError = nil
            return
        }
        do {
            matrixReport = try ChronoMatrixRenderer.renderMatrix(session: session, scale: 2)
            matrixError = nil
        } catch {
            matrixReport = nil
            matrixError = error.localizedDescription
        }
    }

    func zoom(by steps: CGFloat) {
        zoomScale += steps * 0.25
    }
}
