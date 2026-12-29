import ChronoArchiveCore
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import ChronoSampleArchives
import CoreGraphics
import Foundation
import Testing

@Suite("ChronoOpenSwiftUIRenderer Tests")
struct ChronoOpenSwiftUIRendererTests {
    @Test("Every sample archive decodes, hosts, audits, and rasterizes in each state")
    @MainActor
    func playsBackSampleArchives() throws {
        for sample in SampleArchive.all {
            let session = try ChronoArchiveSession(data: sample.makeData())
            let auxiliary = try #require(session.binaryArchive.auxiliaryData)
            let audit = ChronoArchiveAuditor.audit(archive: session.binaryArchive)
            #expect(!audit.findings.contains { $0.severity == .error })

            if sample.isLiveActivity {
                #expect(audit.warningOrErrorCount == 0)
                #expect(session.binaryArchive.isLiveActivity)
                #expect(session.stateCount == (sample.id == "delivery" ? 7 : 6))
                #expect(auxiliary.liveActivity?.hasDynamicIsland == true)

                let regions = ChronoHitMapExtractor.extractRegions(in: session.binaryArchive, stateIndex: 0)
                let interactive = regions.filter { $0.category == .interactive }
                #expect(!interactive.isEmpty)
                if sample.id == "delivery" {
                    #expect(interactive.first?.actionTarget == "openswiftui-sample://delivery/ORD-2049/track")
                } else {
                    #expect(interactive.first?.actionTarget?.hasPrefix("chronoarchive://") == true)
                }

                let matrix = try ChronoMatrixRenderer.renderMatrix(session: session, scale: 2)
                #expect(matrix.variants.count >= 7)
                let html = ChronoHTMLReportGenerator.makeSelfContainedHTML(
                    session: session,
                    matrix: matrix,
                    audit: audit,
                    title: sample.name
                )
                #expect(html.contains("data:image/png;base64,"))
            } else {
                #expect(auxiliary.multiValuedAxes.map(\.key) == ["colorScheme"])
                #expect(session.stateCount == auxiliary.entries.count * 2)
            }

            for state in 0..<session.stateCount {
                let expectedSize = session.defaultSize(forState: state)
                let diagnostics = session.diagnostics(forState: state)
                #expect(diagnostics.decodeError == nil)
                #expect(diagnostics.resolvedSize == expectedSize)
                #expect(session.binaryArchive.hasDrawablePrimitives(forState: state))
                if !sample.isLiveActivity {
                    #expect(expectedSize == sample.family.defaultPointSize)
                    #expect(auxiliary.isDarkAppearance(stateIndex: state) == !state.isMultiple(of: 2))
                }

                let bitmap = try session.renderBitmap(configuration: .init(stateIndex: state), scale: 2)
                #expect(bitmap.cgImage.width == Int(expectedSize.width) * 2)
                #expect(bitmap.pngData.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))
            }

            let view = session.makeHostedNSView(configuration: .init(stateIndex: 0))
            session.updateHostedNSView(view, configuration: .init(stateIndex: 1, isDarkAppearance: true))
            view.layoutSubtreeIfNeeded()
        }
    }

    @Test("Foreign accessibility actions stay in the original archive but are inert during playback")
    func accessibilityActionPlayback() throws {
        let actions: [[String: Any]] = [
            ["kind": "foreign", "intent": ["lnAction": Data([0xFF])]],
            ["kind": "preserved"],
        ]
        let factories = [["attachment": ["actions": actions]]]
        let payload = try PropertyListSerialization.data(fromPropertyList: factories, format: .binary, options: 0)
        let writer = ChronoArchiveWriter()
        writer.addAttachment(payload, deduplicate: false)
        // State → display list → item → effect → value → view factory.
        let state = ChronoProtobufEncoder.encode { state in
            state.messageField(2) { list in
                list.messageField(1) { item in
                    item.messageField(2) { effect in
                        effect.messageField(1) { value in
                            value.messageField(12) {
                                $0.stringField(1, "SwiftUI.ArchivableAccessibilityViewModifier")
                            }
                        }
                    }
                }
            }
        }
        let slot = writer.addAttachment(state)
        let metadata = ChronoArchiveMetadata(stateAttachments: [slot])
        writer.addAttachment(try JSONEncoder().encode(metadata))
        let original = writer.finalize()
        let playback = ChronoCompatibilityDecoders.normalizeArchiveForPlayback(original)
        let reader = try ChronoArchiveReader(data: playback)
        #expect(try reader.decodeMetadata() == metadata)
        let copy = try reader.attachmentData(at: 0)
        let plist = try #require(try PropertyListSerialization.propertyList(from: copy, format: nil) as? [[String: Any]])
        let attachment = try #require(plist.first?["attachment"] as? [String: Any])
        let retained = try #require(attachment["actions"] as? [[String: String]])
        #expect(retained == [["kind": "preserved"]])
        #expect(try ChronoArchiveReader(data: original).attachmentData(at: 0) == payload)
    }

    @Test("Decodes and renders real Simulator .chrono-timeline archives when available")
    @MainActor
    func decodesSimulatorChronoTimelinesIfPresent() throws {
        let groups = ChronoDiscoveryService.discoverSimulators()
        let candidates = groups
            .flatMap(\.widgetGroups)
            .flatMap(\.items)
            .filter { $0.artifactKind == .timeline || $0.artifactKind == .liveActivity || $0.artifactKind == .placeholder }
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
