import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import ChronoSampleArchives
import CoreGraphics
import Foundation
import Testing

@Suite("ChronoOpenSwiftUIRenderer Tests")
struct ChronoOpenSwiftUIRendererTests {
    @Test("Every sample archive decodes, hosts, and rasterizes in each state")
    @MainActor
    func playsBackSampleArchives() throws {
        for sample in SampleArchive.all {
            let session = try ChronoArchiveSession(data: sample.makeData())
            let auxiliary = try #require(session.binaryArchive.auxiliaryData)
            #expect(auxiliary.multiValuedAxes.map(\.key) == ["colorScheme"])
            #expect(session.stateCount == auxiliary.entries.count * 2)

            for state in 0..<session.stateCount {
                let diagnostics = session.diagnostics(forState: state)
                #expect(diagnostics.decodeError == nil)
                #expect(diagnostics.resolvedSize == sample.family.defaultPointSize)
                #expect(session.binaryArchive.hasDrawablePrimitives(forState: state))
                #expect(auxiliary.isDarkAppearance(stateIndex: state) == !state.isMultiple(of: 2))

                let bitmap = try session.renderBitmap(configuration: .init(stateIndex: state), scale: 2)
                #expect(bitmap.cgImage.width == Int(sample.family.defaultPointSize.width) * 2)
                #expect(bitmap.pngData.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))
            }

            let view = session.makeHostedNSView(configuration: .init(stateIndex: 0))
            session.updateHostedNSView(view, configuration: .init(stateIndex: 1, isDarkAppearance: true))
            view.layoutSubtreeIfNeeded()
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
