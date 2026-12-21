import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import CoreGraphics
import Foundation
import Testing

@Suite("ChronoOpenSwiftUIRenderer Tests")
struct ChronoOpenSwiftUIRendererTests {
    @Test("Synthesizes, inspects, hosts, and rasterizes OpenSwiftUI sample widget archive")
    @MainActor
    func roundTripsSampleWidgetArchive() throws {
        let archiveData = try ChronoSampleArchiveBuilder.makeSampleTimelineArchiveData()
        let session = try ChronoArchiveSession(data: archiveData)

        #expect(session.stateCount == 6)
        #expect(session.binaryArchive.metadata.majorVersion == 13)
        #expect(session.binaryArchive.auxiliaryData?.entries.count == 3)
        #expect(session.binaryArchive.auxiliaryData?.multiValuedAxes.map(\.key) == ["colorScheme"])

        for idx in 0..<session.stateCount {
            let diag = session.diagnostics(forState: idx)
            #expect(diag.decodeError == nil)
            #expect(diag.resolvedSize == CGSize(width: 338, height: 158))
            #expect(session.binaryArchive.auxiliaryData?.viewMetadata[idx].containsPrivacyRedactions == true)
        }

        let bitmap = try session.renderBitmap(
            configuration: ChronoRenderConfiguration(stateIndex: 1, isDarkAppearance: true),
            scale: 2.0
        )
        #expect(bitmap.cgImage.width == 676)
        #expect(bitmap.cgImage.height == 316)
        #expect(bitmap.pngData.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))

        let nsView = session.makeHostedNSView(configuration: ChronoRenderConfiguration(stateIndex: 0))
        session.updateHostedNSView(nsView, configuration: ChronoRenderConfiguration(stateIndex: 1, isDarkAppearance: true))

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChronoShowcaseTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let showcases = try ChronoSampleArchiveBuilder.writeShowcaseArchives(to: tempRoot)
        #expect(showcases.count == 7)
        for showcase in showcases {
            let s = try ChronoArchiveSession(contentsOf: showcase.fileURL)
            #expect(s.stateCount >= 2)
            #expect(s.diagnostics(forState: 0).decodeError == nil)
            #expect(s.binaryArchive.hasDrawablePrimitives(forState: 0))
            let hosted = s.makeHostedNSView(configuration: ChronoRenderConfiguration(stateIndex: 0))
            hosted.layoutSubtreeIfNeeded()
            let img = try s.renderBitmap(configuration: ChronoRenderConfiguration(stateIndex: 0), scale: 2.0)
            #expect(img.pngData.count > 4_000)
        }
    }

    @Test("Decodes and renders real Simulator .chrono-timeline archives when available")
    @MainActor
    func decodesSimulatorChronoTimelinesIfPresent() throws {
        let groups = ChronoDiscoveryService.discoverSimulators()
        let candidates = groups
            .flatMap(\.widgetGroups)
            .flatMap(\.items)
            .filter { $0.artifactKind == .timeline || $0.artifactKind == .placeholder }
            .prefix(5)

        guard !candidates.isEmpty else {
            return
        }

        for candidate in candidates {
            let session = try ChronoArchiveSession(contentsOf: candidate.fileURL)
            #expect(session.stateCount > 0)
            let diag = session.diagnostics(forState: 0)
            #expect(diag.decodeError == nil)
            let rendered = try session.renderBitmap(
                configuration: ChronoRenderConfiguration(stateIndex: 0),
                scale: 1.0
            )
            #expect(rendered.cgImage.width > 0)
            #expect(rendered.cgImage.height > 0)
        }
    }
}
