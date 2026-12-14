import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import Foundation
import Testing

@Suite("ChronoExplorerCLI Workflow Tests")
struct ChronoExplorerCLITests {
    @Test("Writes sample archive to disk and discovers it via directory scan")
    @MainActor
    func writesAndDiscoversSampleArchive() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChronoExplorerCLITests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let archiveURL = try ChronoSampleArchiveBuilder.writeSampleTimelineArchive(to: tempDir)
        let items = ChronoDiscoveryService.scanArbitraryDirectory(tempDir)
        #expect(items.count == 1)
        #expect(items.first?.fileURL.standardizedFileURL == archiveURL.standardizedFileURL)
        #expect(items.first?.metrics.family == "systemMedium")
    }
}
