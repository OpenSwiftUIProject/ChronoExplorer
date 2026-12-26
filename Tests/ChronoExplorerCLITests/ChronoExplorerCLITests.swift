import ChronoExplorerCore
import ChronoSampleArchives
import Foundation
import Testing

@Suite("ChronoExplorerCLI Workflow Tests")
struct ChronoExplorerCLITests {
    @Test("Written sample archives are discovered by a directory scan")
    @MainActor
    func discoversWrittenSamples() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChronoExplorerCLITests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let samples = SampleArchive.all
        let urls = try samples.map { try $0.write(to: tempDir) }
        let items = ChronoDiscoveryService.scanArbitraryDirectory(tempDir)
        #expect(Set(items.map(\.fileURL.standardizedFileURL)) == Set(urls.map(\.standardizedFileURL)))
        #expect(items.allSatisfy { $0.metrics.family != nil && $0.metrics.size != nil })
    }
}
