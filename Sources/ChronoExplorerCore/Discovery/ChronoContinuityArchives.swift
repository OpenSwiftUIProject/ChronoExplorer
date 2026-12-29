import Foundation

/// A live chronod remoteArchives tree or an explicit, filtered copy of it.
package enum ChronoContinuityArchives {
    package static func daemon(in home: URL) -> URL {
        home.appendingPathComponent("Library/Group Containers/group.com.apple.chronod/chronod")
    }

    package static func read(
        at directory: URL,
        database: ChronoDatabaseSummary? = nil,
        opened: Bool = false
    ) throws -> [ChronoSourceGroup] {
        // Don't turn a macOS privacy denial into an empty widget gallery.
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        )
        let devices = entries.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        return devices.sorted { $0.path < $1.path }.compactMap { peer in
            let id = peer.lastPathComponent
            var index = ChronoArchiveIndex(database: database?.scoped(to: id))
            for ext in ChronoDiscoveryService.directories(in: peer) {
                index.addContainer(ext.appendingPathComponent("com.apple.chrono"), bundle: ext.lastPathComponent)
            }
            let suffix = devices.count > 1 ? " · \(id.prefix(6))" : ""
            return index.group(
                id: opened ? "opened-\(peer.path)" : "continuity-\(id)",
                name: "iPhone Widgets\(suffix)", subtitle: opened ? "Opened Folder" : "Via Mac",
                type: .continuity(deviceIdentifier: id)
            )
        }
    }

    /// Preserve the per-device layout for File > Open without copying chrono.sql
    /// or unrelated caches. Never merge into an existing export.
    package static func export(
        _ groups: [ChronoSourceGroup],
        to directory: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> URL {
        let fm = FileManager.default
        let source = daemon(in: homeDirectory).appendingPathComponent("remoteArchives").resolvingSymlinksInPath()
        let destination = directory.appendingPathComponent("remoteArchives")
        let staging = directory.appendingPathComponent(".export-\(UUID())")
        guard !groups.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        guard !fm.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        for group in groups {
            guard case .continuity(let id) = group.sourceType else { throw CocoaError(.fileReadInvalidFileName) }
            let peer = source.appendingPathComponent(id)
            for item in group.widgetGroups.flatMap(\.items) {
                let url = item.fileURL.resolvingSymlinksInPath()
                guard url.pathComponents.starts(with: peer.pathComponents),
                      try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileReadNoPermission)
                }
                let relative = url.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
                let copy = staging.appendingPathComponent(relative)
                try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: copy)
            }
        }
        try fm.moveItem(at: staging, to: destination)
        return destination
    }
}
