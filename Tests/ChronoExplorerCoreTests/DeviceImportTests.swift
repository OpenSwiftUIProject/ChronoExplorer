@testable import ChronoExplorerCore
import Foundation
import Testing

@Suite("Physical iPhone imports")
struct DeviceImportTests {
    private let phone = ChronoDeviceImporter.Phone(id: "phone", name: "Development iPhone", version: "26.0")
    private let app = ChronoDeviceImporter.Container(identifier: "example.app", isAppGroup: false)

    @Test("Only paired, reachable physical iPhones and their accessible app containers are offered")
    func listsPhonesAndContainers() throws {
        let importer = ChronoDeviceImporter { args in
            if args.starts(with: ["list", "devices"]) {
                return Data("""
                    {"result":{"devices":[
                        {"identifier":"sim","hardwareProperties":{"reality":"simulated","deviceType":"iPhone"}},
                        {"identifier":"unavailable","hardwareProperties":{"reality":"physical","deviceType":"iPhone"},
                         "connectionProperties":{"pairingState":"paired","tunnelState":"unavailable"}},
                        {"identifier":"pad","hardwareProperties":{"reality":"physical","deviceType":"iPad"},
                         "connectionProperties":{"pairingState":"paired","tunnelState":"connected"}},
                        {"identifier":"phone","hardwareProperties":{"reality":"physical","deviceType":"iPhone"},
                         "connectionProperties":{"pairingState":"paired","tunnelState":"connected"},
                         "deviceProperties":{"name":"Development iPhone","osVersionNumber":"26.0"}}
                    ]}}
                    """.utf8)
            }
            #expect(args.contains("--require-container-access"))
            #expect(args.contains("--include-app-group-identifiers"))
            return Data("""
                {"result":{"apps":[
                    {"bundleIdentifier":"example.app","containerAccessible":true,"appGroupIdentifiers":["group.example","group.example"]},
                    {"bundleIdentifier":"blocked","containerAccessible":false,"appGroupIdentifiers":["group.blocked"]}
                ]}}
                """.utf8)
        }
        #expect(try importer.phones() == [phone])
        let containers = try importer.containers(on: phone)
        #expect(containers.map(\.identifier) == ["example.app", "group.example"])
        #expect(containers.last?.defaultFolder == "Library/Caches/ChronoExplorer")
    }

    @Test("A failed refresh preserves the previous import, a successful refresh removes stale files")
    func refresh() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }

        let importer = makeImporter(files: ["timelines/clock/systemSmall.chrono-timeline", "Flight.activity-archive", "private.txt"])
        let first = try importer.importArchives(from: phone, container: app, homeDirectory: home)
        #expect(first.totalItemCount == 2)
        #expect(first.sourceType == .iPhoneImport(deviceIdentifier: phone.id, container: app.identifier))
        #expect(first.widgetGroups.contains { $0.widgetKind == "clock" })
        let interrupted = makeImporter(files: ["New.chrono-timeline", "error.snapshot"])
        #expect(throws: CocoaError.self) {
            try interrupted.importArchives(from: phone, container: app, homeDirectory: home)
        }
        #expect(ChronoDiscoveryService.discover(.device, homeDirectory: home) == [first])

        let next = try makeImporter(files: ["New.chrono-timeline"]).importArchives(from: phone, container: app, homeDirectory: home)
        #expect(first.id == next.id)
        #expect(next.totalItemCount == 1)
        #expect(next.widgetGroups.first?.widgetKind == "New")
        #expect(ChronoDiscoveryService.discoverAll(homeDirectory: home) == [next])
    }

    @Test("App Group import keeps paths relative to the selected export and skips links")
    func sharedGroup() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let importer = makeImporter(files: ["link", "link/secret.chrono-timeline", "snapshots/Clock/Face 1.chrono-timeline"], group: true)
        let group = ChronoDeviceImporter.Container(identifier: "group.example", isAppGroup: true)
        let result = try importer.importArchives(from: phone, container: group, homeDirectory: home)
        #expect(result.totalItemCount == 1)
        #expect(result.widgetGroups.first?.items.first?.artifactKind == .snapshotArchive)
    }

    @Test("Invalid paths and empty exports are rejected", arguments: ["../Escape.snapshot", "/bad.snapshot", "no.txt", "folder/../file.snapshot"])
    func rejectsPaths(_ path: String) {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let importer = makeImporter(files: [path])
        #expect(throws: ChronoDeviceImporter.ImportError.self) {
            try importer.importArchives(from: phone, container: app, homeDirectory: home)
        }
        #expect(ChronoDiscoveryService.discover(.device, homeDirectory: home).isEmpty)
    }

    private func makeImporter(files: [String], group: Bool = false) -> ChronoDeviceImporter {
        ChronoDeviceImporter { args in
            #expect(args.contains(group ? "appGroupDataContainer" : "appDataContainer"))
            let prefix = group ? "Library/Caches/ChronoExplorer" : "Documents/ChronoExplorer"
            if args.starts(with: ["device", "info", "files"]) {
                #expect(args.contains(prefix))
                let records: [[String: Any]] = files.map {
                    ["relativePath": $0, "resources": ["isDirectory": false, "isSymbolicLink": $0 == "link"]]
                }
                return try JSONSerialization.data(withJSONObject: ["result": ["files": records]])
            }
            #expect(args.starts(with: ["device", "copy", "from"]))
            let source = try #require(args.firstIndex(of: "--source"))
            let path = args[source + 1]
            #expect(path.hasPrefix(prefix + "/"))
            #expect(!path.contains("private.txt") && !path.contains("link/"))
            if path.contains("error.snapshot") { throw CocoaError(.fileReadUnknown) }
            let destination = try #require(args.firstIndex(of: "--destination"))
            try Data("archive".utf8).write(to: URL(fileURLWithPath: args[destination + 1]))
            return Data()
        }
    }
}
