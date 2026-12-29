import ChronoExplorerCore
@testable import ChronoWidgetAccess
import Foundation
import Testing

@Suite("Widget reader")
struct WidgetAccessTests {
    private let mac = "Library/Containers/example.widget/Data/SystemData/com.apple.chrono"
    private let daemon = "Library/Group Containers/group.com.apple.chronod/chronod"
    private let cache = "Library/Caches/com.apple.chrono/snapshot-cache/example.widget/status"

    @Test("A listed file can be denied, granted and revoked while the parent remains open")
    func permissions() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = try write(home, "\(mac)/timelines/status/systemSmall----A#B=.chrono-timeline")
        let reader = WidgetReader(home: home)
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        guard case .index(let scan) = reader.respond(to: .indexMac) else { Issue.record("Missing Mac index"); return }
        #expect(scan.groups.first?.totalItemCount == 1)
        guard case .denied = reader.respond(to: .check(file)) else { Issue.record("Expected read denial"); return }

        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        guard case .accessible = reader.respond(to: .check(file)),
              case .file(let result) = reader.respond(to: .read(file, snapshots: []))
        else { Issue.record("Access did not recover"); return }
        #expect(result.data == Data([1, 2, 3]))
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        guard case .denied = reader.respond(to: .read(file, snapshots: [])) else {
            Issue.record("Reused protected bytes after access was revoked")
            return
        }
        try fm.removeItem(at: file)
        guard case .unavailable = reader.respond(to: .check(file)) else {
            Issue.record("An expired archive is not a permission failure")
            return
        }
    }

    @Test("The binary channel preserves file names, paired snapshots and separate host indexes")
    func identity() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = try write(home, "\(mac)/timelines/status/systemSmall----A#B=.chrono-timeline")
        let bitmap = try write(home, "\(cache)/systemSmall.light.snapshot", Data([9]))
        let folder = "\(daemon)/remoteArchives/peer/example.widget/com.apple.chrono"
        let phone = try write(home, "\(folder)/snapshots/status/systemSmall.chrono-timeline", Data([4]))
        try write(home, "\(folder)/relevance/status.chrono-relevance")
        try write(home, "Documents/widget.chrono-timeline")
        let reader = WidgetReader(home: home)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        func send(_ request: WidgetRequest) throws -> WidgetReply {
            let decoder = PropertyListDecoder()
            let decoded = try decoder.decode(WidgetRequest.self, from: encoder.encode(request))
            return try decoder.decode(WidgetReply.self, from: encoder.encode(reader.respond(to: decoded)))
        }

        guard case .accessible = try send(.check(nil)),
              case .index(let local) = try send(.indexMac),
              case .index(let remote) = try send(.indexContinuity),
              case .file(let payload) = try send(.read(file, snapshots: [bitmap])),
              case .file(let remoteFile) = try send(.read(phone, snapshots: []))
        else { Issue.record("Missing index or file"); return }
        #expect(local.groups.first?.sourceType == .macOSLocal)
        #expect(local.groups.first?.widgetGroups.first?.items.first?.fileURL == file)
        #expect(local.groups.first?.totalItemCount == 1)
        #expect(remote.groups.first?.sourceType == .continuity(deviceIdentifier: "peer"))
        #expect(remote.groups.first?.totalItemCount == 2)
        #expect(payload.snapshots[bitmap] == Data([9]))
        #expect(remoteFile.data == Data([4]))
    }

    @Test("The Reader cannot act as a general file reader, including through links and special files")
    func confinement() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fm = FileManager.default
        let reader = WidgetReader(home: home)
        let outside = try write(home, "Other/secret.chrono-timeline")
        let folder = home.appendingPathComponent("\(mac)/timelines")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let redirected = folder.appendingPathComponent("link")
        try fm.createSymbolicLink(at: redirected, withDestinationURL: outside.deletingLastPathComponent())
        let symlink = folder.appendingPathComponent("symlink.chrono-timeline")
        try fm.createSymbolicLink(at: symlink, withDestinationURL: outside)
        let link = folder.appendingPathComponent("hardlink.chrono-timeline")
        try fm.linkItem(at: outside, to: link)
        let pipe = folder.appendingPathComponent("pipe.chrono-timeline")
        try #require(mkfifo(pipe.path, 0o600) == 0)
        let bad = [
            outside, link, symlink, redirected.appendingPathComponent(outside.lastPathComponent), pipe,
            try write(home, "\(mac)/timelines/data.txt"),
            try write(home, "\(daemon)/chrono.sql"),
            try write(home, "\(daemon)/remoteArchives/peer/bundle/Documents/snapshots/test.chrono-timeline"),
            try write(home, "\(mac)/../../bad.chrono-timeline"),
            try write(home, "\(mac)/other/status/test.chrono-timeline"),
            try write(home, "Library/Containers/example.widget/Data/Documents/test.chrono-timeline"),
        ]
        for url in bad {
            if case .file = reader.respond(to: .read(url, snapshots: [])) {
                Issue.record("Unexpected Reader access to \(url.lastPathComponent)")
            }
        }
        let safe = try write(home, "\(mac)/timelines/good.chrono-timeline")
        guard case .file(let result) = reader.respond(to: .read(safe, snapshots: bad)) else {
            Issue.record("Expected valid widget")
            return
        }
        #expect(result.snapshots.isEmpty)
    }

    @Test("A missing database and malformed cache are not privacy denials")
    func errors() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = WidgetReader(home: home)
        guard case .unavailable = reader.respond(to: .check(nil)) else {
            Issue.record("No widget cache exists")
            return
        }
        try write(home, "\(daemon)/remoteArchives")
        guard case .index(let scan) = reader.respond(to: .indexContinuity) else {
            Issue.record("Missing scan")
            return
        }
        #expect(!scan.accessDenied)
        #expect(scan.continuityError != nil)
        #expect(ChronoDiscoveryService.isPermissionError(CocoaError(.fileReadNoPermission)))
        #expect(ChronoDiscoveryService.isPermissionError(POSIXError(.EPERM)))
        #expect(!ChronoDiscoveryService.isPermissionError(CocoaError(.fileReadCorruptFile)))
    }

    private func makeHome() throws -> URL {
        let home = ChronoDiscoveryService.canonicalHome(FileManager.default.temporaryDirectory)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        return home
    }

    @discardableResult
    private func write(_ home: URL, _ name: String, _ data: Data = Data([1, 2, 3])) throws -> URL {
        let url = home.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }
}
