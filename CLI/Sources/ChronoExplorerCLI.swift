import ArgumentParser
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import ChronoSampleArchives
import CoreGraphics
import Foundation

@main
struct ChronoExplorerCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "chrono-explorer",
        abstract: "Discover, inspect, audit, unpack, and render Widget & Live Activity archives (.chrono-timeline, .activity-archive, .chrono-relevance, .snapshot, chrono.sql) with OpenSwiftUI.",
        version: "0.0.2",
        subcommands: [
            DiscoverCommand.self,
            DevicesCommand.self,
            ImportDeviceCommand.self,
            InspectCommand.self,
            AuditCommand.self,
            AttachmentsCommand.self,
            RenderCommand.self,
            SampleCommand.self,
        ],
        defaultSubcommand: DiscoverCommand.self
    )
}

extension ChronoDiscoveryScope: ExpressibleByArgument {}

struct SourceOptions: ParsableArguments {
    @Option(help: "Scan this Mac (mac), Continuity caches (iphone), imported iPhone archives (device), or Simulators (simulator).")
    var source: ChronoDiscoveryScope = .all

    @Option(name: .shortAndLong, help: "Match widget kind, display name, or extension bundle identifier.")
    var filter: String?

    func groups() throws -> [ChronoSourceGroup] {
        let groups: [ChronoSourceGroup]
        if source == .iphone {
            let scan = ChronoDiscoveryService.discoverHostSources(.iphone)
            if let error = scan.continuityError {
                throw ValidationError("Cannot read the Mac’s iPhone widget cache. \(error)")
            }
            groups = scan.groups
        } else {
            groups = ChronoDiscoveryService.discover(source)
        }
        guard let filter, !filter.isEmpty else { return groups }
        return groups.compactMap { group in
            var group = group
            group.widgetGroups = group.widgetGroups.filter { widget in
                [widget.widgetKind, widget.displayName, widget.extensionBundleIdentifier]
                    .contains { $0?.localizedCaseInsensitiveContains(filter) == true }
            }
            return group.widgetGroups.isEmpty ? nil : group
        }
    }
}

// MARK: - discover

struct DiscoverCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "discover",
        abstract: "Discover archives on this Mac, from iPhone, and in Simulators."
    )

    @OptionGroup var selection: SourceOptions

    @Flag(name: .long, help: "Emit JSON summary output.")
    var json: Bool = false

    @Option(help: "Copy matching --source iphone archives into a new remoteArchives folder at this destination.")
    var export: String?

    func run() throws {
        if export != nil && selection.source != .iphone {
            throw ValidationError("--export requires --source iphone.")
        }
        var groups = try selection.groups()
        if let export {
            guard !groups.isEmpty else { throw ValidationError("No matching iPhone widgets to export.") }
            let folder = try ChronoContinuityArchives.export(
                groups, to: URL(fileURLWithPath: (export as NSString).expandingTildeInPath, isDirectory: true)
            )
            groups = try ChronoContinuityArchives.read(at: folder, opened: true)
            if !json { print("Open this folder in ChronoExplorer: \(folder.path)") }
        }
        try Self.printGroups(groups, json: json)
    }

    static func printGroups(_ groups: [ChronoSourceGroup], json: Bool) throws {
        if json {
            struct JSONSource: Codable {
                var id: String
                var name: String
                var subtitle: String
                var source: String?
                var descriptorCount: Int
                var widgets: [JSONWidget]
            }
            struct JSONWidget: Codable {
                var kind: String
                var displayName: String?
                var extensionBundleIdentifier: String?
                var artifactCount: Int
                var files: [String]
            }

            let payload: [JSONSource] = groups.map { group in
                let widgets: [JSONWidget] = group.widgetGroups.map { wg in
                    return JSONWidget(
                        kind: wg.widgetKind,
                        displayName: wg.displayName,
                        extensionBundleIdentifier: wg.extensionBundleIdentifier,
                        artifactCount: wg.items.count,
                        files: wg.items.map(\.fileURL.path)
                    )
                }
                return JSONSource(
                    id: group.id,
                    name: group.name,
                    subtitle: group.subtitle,
                    source: group.sourceType.scope?.rawValue,
                    descriptorCount: group.databaseSummary?.descriptors.count ?? 0,
                    widgets: widgets
                )
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(payload)
            print(String(decoding: data, as: UTF8.self))
            return
        }

        if groups.isEmpty {
            print("No matching Chrono archives found.")
            return
        }

        var totalFiles = 0
        for group in groups {
            let matchingWidgets = group.widgetGroups
            let groupCount = matchingWidgets.reduce(0) { $0 + $1.items.count }
            totalFiles += groupCount
            print("[\(group.name)] \(group.subtitle) — \(matchingWidgets.count) widget kinds, \(groupCount) artifacts")
            if let db = group.databaseSummary {
                print("  chrono.sql: \(db.extensions.count) extensions, \(db.descriptors.count) descriptors, \(db.configuredWidgets.count) configured widgets")
            }
            for wg in matchingWidgets.prefix(25) {
                let title = wg.displayName.map { "\(wg.widgetKind) (\($0))" } ?? wg.widgetKind
                let ext = wg.extensionBundleIdentifier.map { " [\($0)]" } ?? ""
                let counts = Dictionary(grouping: wg.items, by: \.artifactKind)
                    .map { "\($0.value.count) \($0.key.rawValue.lowercased())" }
                    .sorted()
                    .joined(separator: ", ")
                print("  • \(title)\(ext): \(counts)")
            }
            if matchingWidgets.count > 25 {
                print("  … and \(matchingWidgets.count - 25) more widget kinds (use --filter to narrow)")
            }
            print("")
        }
        print("Total matched artifacts: \(totalFiles)")
    }
}

// MARK: - inspect

struct InspectCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "inspect",
        abstract: "Inspect a .chrono-timeline or .activity-archive file, .chrono-relevance plist, .snapshot ATX image, or chrono.sql database."
    )

    @Argument(help: "Path to the file to inspect.")
    var path: String

    @Option(name: .shortAndLong, help: "Inspect a specific state index in detail.")
    var state: Int?

    @Flag(name: .long, help: "Print the DisplayList Protobuf node hierarchy.")
    var displayList: Bool = false

    @Flag(name: .long, help: "Print extracted Select-to-Edit DisplayList hit-map regions and tap targets.")
    var hitMap: Bool = false

    func run() async throws {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ValidationError("File does not exist: \(url.path)")
        }

        let ext = url.pathExtension.lowercased()
        if ext == "sql" || ext == "sqlite" {
            let db = try ChronoDatabaseReader.readDatabase(at: url)
            print("SQLite Chrono Database: \(url.lastPathComponent)")
            print("Extensions: \(db.extensions.count)")
            print("Descriptors: \(db.descriptors.count)")
            print("Configured Widgets: \(db.configuredWidgets.count)")
            print("Host Configs: \(db.hostConfigCount)")
            print("Push Subscriptions: \(db.pushSubscriptionCount)\n")
            for desc in db.descriptors.prefix(40) {
                print("  [\(desc.descriptorTypeName)] \(desc.kind ?? "(nil)") — \(desc.displayName ?? "(no title)") (\(desc.cleanBundleIdentifier))")
                if let details = desc.widgetDescription, !details.isEmpty {
                    print("    \(details)")
                }
            }
            return
        }

        if ext == "snapshot" {
            guard let snap = ChronoSnapshotBitmapLoader.loadSnapshot(at: url) else {
                throw ValidationError("Unable to decode snapshot image at \(url.path)")
            }
            let metrics = ChronoFilenameMetrics.parse(filename: url.lastPathComponent)
            print("Snapshot Bitmap: \(url.lastPathComponent)")
            print("UTType: \(snap.utType ?? "unknown")")
            print("Pixel Dimensions: \(snap.pixelWidth) × \(snap.pixelHeight)")
            if let fam = metrics.family { print("Family: \(fam)") }
            if let pt = metrics.size { print(String(format: "Point Size: %.1f × %.1f pt", pt.width, pt.height)) }
            if let cr = metrics.cornerRadius { print(String(format: "Corner Radius: %.1f pt", cr)) }
            return
        }

        if ext == "chrono-relevance" {
            let data = try Data(contentsOf: url)
            let plist = try KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true)
            print("Chrono Relevance Archive: \(url.lastPathComponent)")
            print(plist.prettyPrinted())
            return
        }

        let (archive, allDiagnostics) = try await MainActor.run {
            let session = try ChronoArchiveSession(contentsOf: url)
            let diags = (0..<session.stateCount).map { session.diagnostics(forState: $0) }
            return (session.binaryArchive, diags)
        }

        let roleTag = archive.isLiveActivity ? " (Live Activity)" : ""
        print("Archive: \(url.lastPathComponent)\(roleTag)")
        print(String(format: "Magic: 0x%08X  |  Size: %d bytes  |  Attachments: %d", archive.magic, archive.fileSize, archive.attachments.count))
        print("Archive UUID: \(archive.metadata.archiveID.uuidString)")
        print("Major Version: \(archive.metadata.majorVersion)  |  Deployment: \(archive.metadata.deploymentVersion.map(String.init) ?? "default")")
        print("States: \(archive.stateCount) (\(archive.uniqueStateAttachmentCount) unique state attachments)")
        if let metrics = archive.filenameMetrics {
            var parts: [String] = []
            if let f = metrics.family { parts.append("family=\(f)") }
            if let s = metrics.size { parts.append(String(format: "size=%.1f×%.1f", s.width, s.height)) }
            if let r = metrics.cornerRadius { parts.append(String(format: "radius=%.1f", r)) }
            if !parts.isEmpty {
                print("Filename Metrics: \(parts.joined(separator: ", "))")
            }
        }
        if !archive.allFactoryIDs.isEmpty {
            print("Archivable Factories: \(archive.allFactoryIDs.joined(separator: ", "))")
        }

        if let aux = archive.auxiliaryData {
            if let live = aux.liveActivity {
                print("\n--- Live Activity Auxiliary Metadata ---")
                print("Payload ID: \(live.payloadID)  |  Alerting: \(live.isAlerting)  |  Chatty: \(live.isChatty)")
                if let aid = live.activityID {
                    print("Activity UUID: \(aid)")
                }
                print("Dynamic Island: \(live.hasDynamicIsland ? "Configured (Jindo starts at state #\(live.startViewIndexForJindo))" : "None")")
                if let jindoURL = live.jindoWidgetURL {
                    print("Jindo URL: \(jindoURL)")
                }
                let multiAxes = aux.multiValuedAxes
                if !multiAxes.isEmpty {
                    print("Environment Axes (\(aux.environmentPermutationCount) permutations):")
                    for axis in multiAxes {
                        print("  • \(axis.key): \(axis.displayValues.joined(separator: " | "))")
                    }
                }
            } else {
                print("\n--- Widget Auxiliary Metadata ---")
                if let w = aux.widget {
                    print("Widget Kind: \(w.kind ?? "unknown")  |  Family: \(w.familyName ?? "unknown")  |  Has Intent: \(w.hasIntent)")
                }
                if let extInfo = aux.extensionBundle {
                    print("Extension Bundle: \(extInfo.extensionBundleIdentifier ?? "unknown") (v\(extInfo.version ?? "?"))")
                    if let container = extInfo.containerBundleIdentifier {
                        print("Container App: \(container)")
                    }
                }
                if let sys = aux.systemVersion {
                    print("System SDK: \(sys.platformName) \(sys.formattedSDK ?? "?")")
                }
                if let created = aux.creationDate {
                    print("Created: \(ISO8601DateFormatter().string(from: created))")
                }
                print("Timeline Entries (\(aux.entries.count)):")
                for entry in aux.entries {
                    print("  [\(entry.index)] \(entry.formattedDate)")
                }
                let multiAxes = aux.multiValuedAxes
                if !multiAxes.isEmpty {
                    print("Environment Axes (\(aux.environmentPermutationCount) permutations per entry):")
                    for axis in multiAxes {
                        print("  • \(axis.key): \(axis.displayValues.joined(separator: " | "))")
                    }
                }
            }
        }

        let stateIndices: [Int]
        if let requested = state {
            guard (0..<archive.stateCount).contains(requested) else {
                throw ValidationError("State \(requested) out of bounds (0..<\(archive.stateCount))")
            }
            stateIndices = [requested]
        } else {
            stateIndices = Array(0..<archive.stateCount)
        }

        print("\n--- States (\(stateIndices.count)) ---")
        for idx in stateIndices {
            let diag = allDiagnostics[idx]
            let coord = archive.auxiliaryData?.stateCoordinates[safe: idx]
            let viewMeta = archive.auxiliaryData?.viewMetadata[safe: idx]
            let attIdx = archive.metadata.stateAttachments[idx]
            let label = coord?.summaryLabel ?? "State #\(idx)"
            let status = diag.decodeError.map { "ERROR: \($0)" } ?? "OK"
            var flags: [String] = []
            if diag.containsInteractiveControls || viewMeta?.containsInteractiveControls == true { flags.append("interactive") }
            if diag.containsPrivacySensitive || viewMeta?.containsPrivacyRedactions == true { flags.append("privacy") }
            if diag.containsForegroundLayers || viewMeta?.supportsForeground == true { flags.append("foreground") }
            if let cr = archive.resolvedCornerRadius(forState: idx) { flags.append(String(format: "r=%.1f", cr)) }
            if let urlStr = viewMeta?.url { flags.append("url=\(urlStr)") }
            let flagSuffix = flags.isEmpty ? "" : " [\(flags.joined(separator: ", "))]"
            print(String(
                format: "  #%02d (att#%d, %.0f×%.0f) %@ — %@%@",
                idx,
                attIdx,
                diag.resolvedSize.width,
                diag.resolvedSize.height,
                label,
                status,
                flagSuffix
            ))

            if hitMap {
                for region in ChronoHitMapExtractor.extractRegions(in: archive, stateIndex: idx) {
                    let targetSuffix = region.actionTarget.map { " -> \($0)" } ?? ""
                    print("      [Hit:\(region.category.rawValue)] \(region.title) @ \(region.formattedFrame)\(targetSuffix)")
                }
            }

            if displayList, let inspected = archive.inspectedStates[idx] {
                for node in inspected.rootNodes {
                    for line in node.prettyOutline(indent: 2).split(separator: "\n", omittingEmptySubsequences: false) {
                        print(line)
                    }
                }
            }
        }
    }
}

// MARK: - audit

struct AuditCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "audit",
        abstract: "Audit a Widget (.chrono-timeline) or Live Activity (.activity-archive) for HIG tap targets, 30 MB Jetsam budget, privacy redaction, and multi-surface coverage."
    )

    @Argument(help: "Path to an archive file (optional with --filter).")
    var path: String?

    @OptionGroup var selection: SourceOptions

    @Option(name: .long, help: "Render and export all matrix variant PNGs + audit.json into this directory.")
    var matrixDir: String?

    @Option(name: .long, help: "Export a self-contained interactive HTML QA report to this file path.")
    var html: String?

    @Flag(name: .long, help: "Emit machine-readable JSON audit report.")
    var json: Bool = false

    @Flag(name: .long, help: "Exit with non-zero code if any warning or error finding triggers.")
    var strict: Bool = false

    func run() async throws {
        let targetURL = try resolveTargetURL()
        let matrixOut = matrixDir.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let htmlOut = html.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let emitJSON = json

        let auditReport = try await MainActor.run { () -> ChronoArchiveAuditReport in
            let session = try ChronoArchiveSession(contentsOf: targetURL)
            let report = ChronoArchiveAuditor.audit(archive: session.binaryArchive)

            if matrixOut != nil || htmlOut != nil {
                let matrix = try ChronoMatrixRenderer.renderMatrix(session: session, scale: 2.0)

                if let matrixOut {
                    try FileManager.default.createDirectory(at: matrixOut, withIntermediateDirectories: true)
                    for (idx, variant) in matrix.variants.enumerated() {
                        let slug = variant.title
                            .lowercased()
                            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                        let file = String(format: "%02d-%@.png", idx, slug.isEmpty ? "state-\(variant.stateIndex)" : slug)
                        try variant.bitmap.pngData.write(to: matrixOut.appendingPathComponent(file), options: .atomic)
                    }
                    let enc = JSONEncoder()
                    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                    try enc.encode(report).write(to: matrixOut.appendingPathComponent("audit.json"), options: .atomic)
                    if !emitJSON {
                        print("Exported \(matrix.variants.count) matrix PNGs + audit.json to \(matrixOut.path)")
                    }
                }

                if let htmlOut {
                    try FileManager.default.createDirectory(
                        at: htmlOut.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    let htmlString = ChronoHTMLReportGenerator.makeSelfContainedHTML(
                        session: session,
                        matrix: matrix,
                        audit: report
                    )
                    try Data(htmlString.utf8).write(to: htmlOut, options: .atomic)
                    if !emitJSON {
                        print("Exported interactive HTML QA report to \(htmlOut.path)")
                    }
                }
            }
            return report
        }

        if emitJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(auditReport)
            print(String(decoding: data, as: UTF8.self))
        } else {
            let roleStr = auditReport.archiveRole == .liveActivity ? "Live Activity" : "Widget Timeline"
            print("Audit Target: \(targetURL.lastPathComponent) [\(roleStr)]")
            print(String(
                format: "Size: %.1f KB  |  States: %d (%d unique)  |  Attachments: %d  |  Hotspots: %d\n",
                Double(auditReport.archiveBytes) / 1024.0,
                auditReport.stateCount,
                auditReport.uniqueStateCount,
                auditReport.attachmentCount,
                auditReport.interactiveRegionCount
            ))
            for finding in auditReport.findings {
                print("  [\(finding.severity.badgeText)] \(finding.ruleID): \(finding.title)")
                print("         \(finding.detail)")
                if let rec = finding.recommendation {
                    print("         Fix: \(rec)")
                }
            }
        }

        if strict && auditReport.warningOrErrorCount > 0 {
            throw ExitCode(1)
        }
    }

    private func resolveTargetURL() throws -> URL {
        if let path {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ValidationError("Archive file does not exist: \(url.path)")
            }
            return url
        }
        guard let filter = selection.filter, !filter.isEmpty else {
            throw ValidationError("Provide an archive <path> or --filter <substring>.")
        }
        let candidates = try selection.groups()
            .flatMap(\.widgetGroups)
            .flatMap(\.items)
            .filter { [.timeline, .liveActivity, .snapshotArchive, .placeholder].contains($0.artifactKind) }
            .sorted { lhs, rhs in
                if lhs.artifactKind.sortRank != rhs.artifactKind.sortRank {
                    return lhs.artifactKind.sortRank < rhs.artifactKind.sortRank
                }
                return lhs.fileSize > rhs.fileSize
            }

        guard let best = candidates.first else {
            throw ValidationError("No Widget or Live Activity archive matched --filter '\(filter)'.")
        }
        return best.fileURL
    }
}

// MARK: - attachments

struct AttachmentsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "attachments",
        abstract: "List, decode, hex-dump, or extract raw attachments from a 0xD1561A71 archive."
    )

    @Argument(help: "Path to the archive file.")
    var path: String

    @Option(name: .shortAndLong, help: "Inspect or export a single attachment index.")
    var index: Int?

    @Flag(name: .long, help: "Print hex dump of the selected attachment.")
    var hex: Bool = false

    @Option(name: .shortAndLong, help: "Write the selected attachment's raw bytes to an output file.")
    var output: String?

    func run() throws {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let archive = try ChronoBinaryArchive(contentsOf: url)

        if let index {
            guard archive.attachments.indices.contains(index) else {
                throw ValidationError("Attachment index \(index) out of range (0..<\(archive.attachments.count)).")
            }
            let att = archive.attachments[index]
            if let output {
                let outURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
                try att.data.write(to: outURL, options: .atomic)
                print("Wrote attachment #\(index) (\(att.size) bytes, \(att.kind.label)) to \(outURL.path)")
                return
            }
            print("Attachment #\(att.index): \(att.kind.label)")
            print(String(format: "Offset: 0x%06llX (%llu)  |  Size: %llu bytes\n", att.offset, att.offset, att.size))
            if !hex, let preview = att.decodedTextPreview() {
                print(preview)
            } else {
                print(att.hexDump(maxBytes: 2048))
            }
            return
        }

        print("Attachments in \(url.lastPathComponent) (\(archive.attachments.count) total):")
        for att in archive.attachments {
            print(String(
                format: "  #%02d  offset=0x%06llX  size=%7llu B  %@",
                att.index,
                att.offset,
                att.size,
                att.kind.label
            ))
        }
    }
}

// MARK: - render

struct RenderCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "render",
        abstract: "Render one or all archived view states of a .chrono-timeline file to PNG using OpenSwiftUI."
    )

    @Argument(help: "Path to the .chrono-timeline or OpenSwiftUI archive file.")
    var path: String

    @Option(name: .shortAndLong, help: "State index to render (default: 0).")
    var state: Int = 0

    @Flag(name: .long, help: "Render every state into the output directory.")
    var allStates: Bool = false

    @Option(name: .long, help: "Rasterization scale factor (default: 2.0).")
    var scale: Double = 2.0

    @Flag(name: .long, help: "Render with Dark appearance environment.")
    var dark: Bool = false

    @Flag(name: .long, help: "Apply privacy redaction environment.")
    var redacted: Bool = false

    @Flag(name: .long, help: "Hide tagged removable widget background layer.")
    var hideBackground: Bool = false

    @Option(name: .shortAndLong, help: "Output PNG file path (or output directory when --all-states is set).")
    var output: String

    func run() async throws {
        let inputURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let outURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        let renderAll = allStates
        let requestedState = state
        let renderScale = scale
        let forceDark = dark
        let forceRedacted = redacted
        let forceHideBG = hideBackground

        try await MainActor.run {
            let session = try ChronoArchiveSession(contentsOf: inputURL)

            @MainActor func render(state: Int, to url: URL) throws -> ChronoRenderedBitmap {
                let archivedDark = session.binaryArchive.auxiliaryData?.isDarkAppearance(stateIndex: state) ?? false
                let bitmap = try session.renderBitmap(
                    configuration: ChronoRenderConfiguration(
                        stateIndex: state,
                        isDarkAppearance: forceDark || archivedDark,
                        isPrivacyRedacted: forceRedacted,
                        hideRemovableBackground: forceHideBG
                    ),
                    scale: CGFloat(renderScale)
                )
                try bitmap.pngData.write(to: url, options: .atomic)
                return bitmap
            }

            if renderAll {
                try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
                for state in 0..<session.stateCount {
                    _ = try render(state: state, to: outURL.appendingPathComponent(String(format: "state-%02d.png", state)))
                }
                print("Rendered \(session.stateCount) states to \(outURL.path)")
                return
            }

            guard (0..<session.stateCount).contains(requestedState) else {
                throw ValidationError("State index \(requestedState) out of bounds (0..<\(session.stateCount)).")
            }
            try FileManager.default.createDirectory(
                at: outURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let bitmap = try render(state: requestedState, to: outURL)
            print(String(
                format: "Rendered state #%d (%d×%d px @ %.1fx) to %@",
                requestedState,
                bitmap.cgImage.width,
                bitmap.cgImage.height,
                renderScale,
                outURL.path
            ))
        }
    }
}

// MARK: - sample

struct SampleCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "sample",
        abstract: "Write sample .chrono-timeline and .activity-archive files to a directory."
    )

    @Argument(help: "Samples to write (default: all). Use --list to see their names.")
    var names: [String] = []

    @Flag(name: .long, help: "List the available samples.")
    var list: Bool = false

    @Option(name: .shortAndLong, help: "Output directory.")
    var output: String?

    func validate() throws {
        if !list && output == nil {
            throw ValidationError("Pass an output directory with --output, or use --list.")
        }
    }

    func run() async throws {
        try await MainActor.run {
            let samples = SampleArchive.all
            if list {
                for sample in samples {
                    let kindSuffix = sample.isLiveActivity ? " · Live Activity" : ""
                    print("\(sample.id.padding(toLength: 18, withPad: " ", startingAt: 0))\(sample.name) (\(sample.producer.rawValue)\(kindSuffix))")
                }
                return
            }
            guard let output else { return }

            let unknown = names.filter { name in !samples.contains { $0.id == name } }
            guard unknown.isEmpty else {
                throw ValidationError("Unknown sample: \(unknown.joined(separator: ", ")). Use --list to see the available names.")
            }
            let directory = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
            for sample in samples where names.isEmpty || names.contains(sample.id) {
                print(try sample.write(to: directory).path)
            }
        }
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
