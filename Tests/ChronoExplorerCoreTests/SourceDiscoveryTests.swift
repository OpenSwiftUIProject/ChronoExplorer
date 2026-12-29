import ChronoExplorerCore
import Foundation
import SQLite3
import Testing

@Suite("Chrono source discovery")
struct SourceDiscoveryTests {
    @Test("Mac, Continuity peers and extensions with the same kind keep their own descriptors and snapshots")
    func sourceBoundaries() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let shared = "Library/Group Containers/group.com.apple.chronod/chronod"
        let local = "Library/Containers/example.widget/Data/SystemData/com.apple.chrono"
        let cache = "Library/Caches/com.apple.chrono/snapshot-cache"
        try write(home, "\(local)/timelines/status/systemSmall.chrono-timeline")
        try write(home, "\(local)/placeholders/status/systemSmall.chrono-timeline")
        try write(home, "\(local)/relevance/status.chrono-relevance")
        try write(home, "\(cache)/example.widget/status/systemSmall.light.snapshot")
        try write(home, "\(cache)/example.widget/status/systemLarge.dark.snapshot")
        try write(home, "\(cache)/another.widget/status/systemSmall.light.snapshot")
        try write(home, "\(shared)/remoteArchives/peer-one/example.widget/com.apple.chrono/snapshots/status/systemSmall.chrono-timeline")
        try write(home, "\(shared)/remoteArchives/peer-one/another.widget/com.apple.chrono/placeholders/status/systemSmall.chrono-timeline")
        try write(home, "\(shared)/remoteArchives/peer-two/example.widget/com.apple.chrono/timelines/status/systemSmall.chrono-timeline")
        try write(home, "\(shared)/remoteArchives/peer-two/loose.chrono-timeline")
        try addDescriptors(home.appendingPathComponent("\(shared)/chrono.sql"))

        let groups = ChronoDiscoveryService.discoverAll(homeDirectory: home)
        #expect(groups.map(\.sourceType) == [.macOSLocal, .continuity(deviceIdentifier: "peer-one"), .continuity(deviceIdentifier: "peer-two")])
        let mac = try #require(ChronoDiscoveryService.discoverMacOSLocal(homeDirectory: home))
        #expect(mac.totalItemCount == 4)
        #expect(mac.databaseSummary?.descriptors.count == 1)
        #expect(mac.databaseSummary?.extensions.count == 1)
        let status = try #require(mac.widgetGroups.first { $0.extensionBundleIdentifier == "example.widget" })
        #expect(status.displayName == "Local Status")
        #expect(status.items.map(\.artifactKind) == [.timeline, .placeholder, .relevance])
        #expect(status.items.first?.pairedSnapshotURLs.map(\.lastPathComponent) == ["systemSmall.light.snapshot"])
        #expect(mac.widgetGroups.last?.items.first?.artifactKind == .snapshotBitmap)

        let peers = ChronoDiscoveryService.discover(.iphone, homeDirectory: home)
        let first = try #require(peers.first)
        #expect(first.databaseSummary?.extensions.count == 2)
        #expect(first.databaseSummary?.descriptors.count == 2)
        #expect(first.widgetGroups.compactMap(\.displayName).sorted() == ["Another Status", "Phone Status"])
        #expect(Set(first.widgetGroups.map(\.id)).count == 2)
        let widget = try #require(first.widgetGroups.first { $0.extensionBundleIdentifier == "example.widget" })
        #expect(widget.items.first?.artifactKind == .snapshotArchive)
        #expect(widget.items.first?.pairedSnapshotURLs.isEmpty == true)
        #expect(peers.last?.totalItemCount == 1)
        #expect(peers.last?.widgetGroups.first?.displayName == "Second Phone")
    }

    @Test("Archives remain discoverable without chrono.sql or a connected phone")
    func missingDatabase() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try write(home, "Library/Containers/app.widget/Data/SystemData/com.apple.chrono/controlPlaceholders/power/a.chrono-controls")
        try write(home, "Library/Caches/com.apple.chrono/loose/test.chrono-timeline")
        try write(home, "Library/Group Containers/group.com.apple.chronod/chronod/remoteArchives/peer/ext/com.apple.chrono/placeholders/test/sample.chrono-timeline")
        let local = try #require(ChronoDiscoveryService.discover(.mac, homeDirectory: home).first)
        #expect(local.databaseSummary == nil)
        #expect(local.totalItemCount == 2)
        let remote = try #require(ChronoDiscoveryService.discover(.iphone, homeDirectory: home).first)
        #expect(remote.widgetGroups.first?.extensionBundleIdentifier == "ext")
        #expect(remote.widgetGroups.first?.items.first?.artifactKind == .placeholder)
        #expect(ChronoDiscoveryService.discover(.device, homeDirectory: home).isEmpty)
    }

    @Test("Simulator plug-in metadata pairs only the right extension’s snapshots and retains nested activities")
    func simulator() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let sim = "Library/Developer/CoreSimulator/Devices/ID"
        let plugin = "\(sim)/data/Containers/Data/PluginKitPlugin/EX"
        let root = "\(plugin)/SystemData/com.apple.chrono"
        let plist: [String: Any] = ["name": "Test", "UDID": "ID", "state": 3, "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-18-5"]
        try write(home, "\(sim)/device.plist", try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0))
        let metadata = ["MCMMetadataIdentifier": "example.widget"]
        try write(home, "\(plugin)/.com.apple.mobile_container_manager.metadata.plist",
                  try PropertyListSerialization.data(fromPropertyList: metadata, format: .binary, options: 0))
        try write(home, "\(root)/activities/ride/variant/ride.activity-archive")
        try write(home, "\(root)/timelines/status/systemSmall.chrono-timeline")
        try write(home, "\(sim)/data/Library/Caches/com.apple.chrono/snapshot-cache/example.widget/status/systemSmall.light.snapshot")
        let simGroup = try #require(ChronoDiscoveryService.discover(.simulator, homeDirectory: home).first)
        #expect(simGroup.sourceType == .simulator(udid: "ID", runtime: "iOS 18.5", isBooted: true))
        #expect(simGroup.totalItemCount == 2)
        #expect(simGroup.widgetGroups.first { $0.widgetKind == "status" }?.items.first?.pairedSnapshotURLs.count == 1)
        #expect(simGroup.widgetGroups.first { $0.widgetKind == "ride" }?.items.first?.artifactKind == .liveActivity)
    }

    @Test("Missing Simulator metadata permits only an unambiguous fallback")
    func missingPluginMetadata() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let sim = "Library/Developer/CoreSimulator/Devices/ID"
        let root = "\(sim)/data/Containers/Data/PluginKitPlugin/EX/SystemData/com.apple.chrono"
        let cache = "\(sim)/data/Library/Caches/com.apple.chrono/snapshot-cache"
        try write(home, "\(sim)/device.plist", try PropertyListSerialization.data(
            fromPropertyList: ["UDID": "ID"], format: .binary, options: 0
        ))
        try write(home, "\(root)/timelines/status/systemSmall.chrono-timeline")
        try write(home, "\(cache)/first/status/systemSmall.light.snapshot")
        let single = try #require(ChronoDiscoveryService.discover(.simulator, homeDirectory: home).first)
        #expect(single.totalItemCount == 1)
        #expect(single.widgetGroups.first?.extensionBundleIdentifier == "first")
        try write(home, "\(cache)/second/status/systemSmall.light.snapshot")
        let ambiguous = try #require(ChronoDiscoveryService.discover(.simulator, homeDirectory: home).first)
        #expect(ambiguous.totalItemCount == 3)
        #expect(ambiguous.widgetGroups.first?.items.first?.pairedSnapshotURLs.isEmpty == true)
    }

    @Test("Opening a filtered copy keeps its device and kind, and never overwrites an existing export")
    func continuityExport() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let daemon = "Library/Group Containers/group.com.apple.chronod/chronod"
        let cache = "\(daemon)/remoteArchives/peer/example.widget/com.apple.chrono"
        try write(home, "\(cache)/placeholders/status/widget.chrono-timeline", Data([1, 2, 3]))
        try write(home, "\(cache)/snapshots/private/widget.chrono-timeline")
        try write(home, "\(cache)/other.txt")
        try addDescriptors(home.appendingPathComponent("\(daemon)/chrono.sql"))
        let scan = ChronoDiscoveryService.discoverHostSources(.iphone, homeDirectory: home)
        #expect(scan.continuityError == nil)
        var selected = try #require(scan.groups.first)
        selected.widgetGroups.removeAll { $0.widgetKind != "status" }
        let directory = home.appendingPathComponent("My Export")
        let copy = try ChronoContinuityArchives.export([selected], to: directory, homeDirectory: home)
        let offline = try #require(ChronoContinuityArchives.read(at: copy, opened: true).first)
        #expect(offline.id != selected.id)
        #expect(offline.sourceType == selected.sourceType)
        #expect(offline.databaseSummary == nil)
        #expect(offline.totalItemCount == 1)
        let item = try #require(offline.widgetGroups.first?.items.first)
        #expect(item.artifactKind == .placeholder)
        #expect(item.extensionBundleIdentifier == "example.widget")
        #expect(item.widgetKind == "status")
        #expect(throws: CocoaError.self) {
            try ChronoContinuityArchives.export(scan.groups, to: directory, homeDirectory: home)
        }
        #expect(try Data(contentsOf: item.fileURL) == Data([1, 2, 3]))
    }

    @Test("A missing Continuity cache and an unreadable cache give different scan results")
    func unavailableCache() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try write(home, "Library/Containers/app/Data/SystemData/com.apple.chrono/timelines/clock/face.chrono-timeline")
        #expect(ChronoDiscoveryService.discoverHostSources(homeDirectory: home).continuityError == nil)
        try write(home, "Library/Group Containers/group.com.apple.chronod/chronod/remoteArchives")
        let partial = ChronoDiscoveryService.discoverHostSources(homeDirectory: home)
        #expect(partial.continuityError != nil)
        #expect(partial.groups.map(\.sourceType) == [.macOSLocal])
    }

    private func write(_ home: URL, _ path: String, _ data: Data = Data([1])) throws {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    private func addDescriptors(_ url: URL) throws {
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func execute(_ statement: String) throws {
            try #require(sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK)
        }
        try execute("CREATE TABLE ExtensionMetadata(bundleIdentifier TEXT, version TEXT, ingestedByVersion TEXT)")
        try execute("CREATE TABLE Descriptors(bundleIdentifier TEXT, descriptorType INTEGER, data BLOB)")
        for (id, displayName) in [
            ("Ƭ\u{01}:::example.widget", "Local Status"),
            ("Ƭ\u{02}$:::peer-one::example.widget", "Phone Status"),
            ("Ƭ\u{02}$&::peer-one::another.widget", "Another Status"),
            ("Ƭ\u{02}$&::peer-two::example.widget", "Second Phone"),
        ] {
            let descriptor = ["kind": "status", "displayName": displayName]
            let data = try NSKeyedArchiver.archivedData(withRootObject: [descriptor], requiringSecureCoding: false)
            let hex = data.map { String(format: "%02x", $0) }.joined()
            try execute("INSERT INTO ExtensionMetadata VALUES ('\(id)', '1.0', NULL)")
            try execute("INSERT INTO Descriptors VALUES ('\(id)', 0, X'\(hex)')")
        }
    }
}
