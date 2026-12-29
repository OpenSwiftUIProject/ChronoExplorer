import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import Observation
import UniformTypeIdentifiers

// MARK: - ExplorerModel

/// Window state: connects the source library to the stage and performs file commands.
@MainActor
@Observable
final class ExplorerModel {
    enum InspectorTab: String, CaseIterable, Identifiable {
        case states = "States"
        case audit = "Audit"
        case displayList = "Display List"
        case attachments = "Attachments"
        case database = "Database"

        var id: Self { self }
    }

    let library = SourceLibrary()
    @ObservationIgnored private let accessGuide = WidgetAccessGuide()
    var stage = StageModel()

    /// The highlighted sidebar row. Clearing it leaves the current file on the stage.
    var selection: ChronoDiscoveredItem? {
        didSet {
            guard let selection, selection != stage.item else { return }
            stage.load(selection, useReader: library.useReader)
            database = library.database(containing: selection)
        }
    }

    var database: ChronoDatabaseSummary?
    var inspectorTab: InspectorTab = .states
    var isInspectorPresented = true
    var isImportPresented = false
    var errorMessage: String?

    var title: String {
        guard let item = stage.item else { return "Chrono Explorer" }
        return item.displayName ?? ChronoDiscoveryService.friendlyWidgetName(for: item.widgetKind)
    }

    var subtitle: String {
        guard let archive = stage.archive else {
            return stage.item?.fileURL.lastPathComponent ?? ""
        }
        let size = archive.session.defaultSize(forState: stage.stateIndex)
        let label: String?
        if archive.binary.isLiveActivity {
            label = stage.liveActivitySurface?.surface.displayName ?? "Live Activity"
        } else {
            label = archive.binary.filenameMetrics?.family ?? archive.auxiliary?.widget?.familyName
        }
        return [label, String(format: "%.0f × %.0f", size.width, size.height)]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    func start(opening urls: [URL]) async {
        do {
            try await library.loadSamples()
        } catch {
            errorMessage = "The sample archives couldn’t be created. \(error.localizedDescription)"
        }
        if !urls.isEmpty {
            open(urls)
        } else if stage.item == nil {
            selection = library.samples.first
        }
        await library.scan()
    }

    func showWidgetAccess() {
        accessGuide.show(file: stage.deniedFile) { [weak self] in
            guard let self else { return }
            // The user may have selected another row while Settings was open.
            if let item = stage.item, stage.deniedFile != nil {
                stage.load(item, useReader: true)
            }
            Task {
                await self.library.enableReader()
                if let item = self.stage.item {
                    self.database = self.library.database(containing: item)
                }
            }
        }
    }

    func retryCurrentFile() {
        guard let item = stage.item else { return }
        stage.load(item, useReader: library.useReader)
    }

    // MARK: Files

    func open(_ urls: [URL]) {
        var ordinary: [URL] = []
        for url in urls {
            if url.hasDirectoryPath, url.lastPathComponent == "remoteArchives" {
                do {
                    if let first = try library.openPhoneFolder(url) {
                        selection = first
                        continue
                    }
                } catch {
                    errorMessage = error.localizedDescription
                    continue
                }
            }
            ordinary.append(url)
        }
        if let first = library.add(ordinary) {
            selection = first
        }
        // A database explicitly opened alongside an archive takes precedence.
        for url in urls where ["sql", "sqlite"].contains(url.pathExtension.lowercased()) {
            do {
                showDatabase(try ChronoDatabaseReader.readDatabase(at: url))
            } catch {
                errorMessage = "“\(url.lastPathComponent)” couldn’t be read. \(error.localizedDescription)"
            }
        }
    }

    func showImport(_ group: ChronoSourceGroup) {
        library.showImport(group)
        if let first = group.widgetGroups.first?.items.first {
            if first == stage.item {
                stage.load(first)
                database = nil
            }
            selection = first
        }
        inspectorTab = .states
        isImportPresented = false
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose archives, a chrono.sql database, or a folder to search."
        if panel.runModal() == .OK {
            open(panel.urls)
        }
    }

    func revealFile() {
        guard let item = stage.item else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.fileURL])
    }

    func showDatabase(_ summary: ChronoDatabaseSummary) {
        database = summary
        inspectorTab = .database
        isInspectorPresented = true
    }

    func inspectHitRegion(_ region: ChronoHitRegion) {
        stage.selectedHitRegionID = region.id
        inspectorTab = .displayList
        isInspectorPresented = true
    }

    // MARK: Export

    func copyImage() {
        perform {
            guard let bitmap = try stage.renderBitmap() else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([NSImage(cgImage: bitmap.cgImage, size: bitmap.pointSize)])
        }
    }

    func exportImage() {
        perform {
            guard let bitmap = try stage.renderBitmap() else { return }
            try save(bitmap.pngData, named: "\(title) \(stage.stateIndex + 1).png", type: .png)
        }
    }

    func exportMatrixImages() {
        perform {
            guard let archive = stage.archive else { return }
            let matrix = try stage.matrixReport ?? ChronoMatrixRenderer.renderMatrix(session: archive.session, scale: 2)
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Export Here"
            panel.message = "Choose a folder to write rendered matrix PNGs and audit.json."
            guard panel.runModal() == .OK, let folder = panel.url else { return }

            for (index, variant) in matrix.variants.enumerated() {
                let slug = variant.title
                    .lowercased()
                    .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                let filename = String(format: "%02d-%@.png", index, slug.isEmpty ? "state-\(variant.stateIndex)" : slug)
                try variant.bitmap.pngData.write(to: folder.appendingPathComponent(filename), options: .atomic)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let auditData = try encoder.encode(archive.audit)
            try auditData.write(to: folder.appendingPathComponent("audit.json"), options: .atomic)
        }
    }

    func exportHTMLReport() {
        perform {
            guard let archive = stage.archive else { return }
            let matrix = try stage.matrixReport ?? ChronoMatrixRenderer.renderMatrix(session: archive.session, scale: 2)
            let html = ChronoHTMLReportGenerator.makeSelfContainedHTML(
                session: archive.session,
                matrix: matrix,
                audit: archive.audit,
                title: title
            )
            let slug = title
                .replacingOccurrences(of: "[^a-zA-Z0-9._-]+", with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            try save(Data(html.utf8), named: "\(slug.isEmpty ? "archive" : slug)-qa-report.html", type: .html)
        }
    }

    func export(_ attachment: ChronoAttachmentInfo) {
        let fileExtension = switch attachment.kind {
        case .metadataJSON, .auxiliaryDataJSON: "json"
        case .auxiliaryDataPlist, .binaryPlist: "plist"
        case .image(let type, _, _): UTType(type)?.preferredFilenameExtension ?? "png"
        case .renderBoxDisplayList: "rbdl"
        default: "bin"
        }
        perform {
            try save(attachment.data, named: "attachment-\(attachment.index).\(fileExtension)", type: nil)
        }
    }

    private func save(_ data: Data, named name: String, type: UTType?) throws {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if let type {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            try data.write(to: url, options: .atomic)
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
