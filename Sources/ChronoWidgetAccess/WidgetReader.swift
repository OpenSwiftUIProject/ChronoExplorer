import ChronoExplorerCore
import Darwin
import Foundation

/// The Reader has no command to open an arbitrary file, write a cache or contact a phone.
package enum WidgetRequest: Codable, Sendable {
    case check(URL?)
    case indexMac
    case indexContinuity
    case read(URL, snapshots: [URL])
}

package enum WidgetReply: Codable, Sendable {
    case accessible
    case index(ChronoDiscoveryService.HostScan)
    case file(WidgetFile)
    case denied
    case unavailable(String)
}

package struct WidgetFile: Codable, Sendable {
    package let data: Data
    package let snapshots: [URL: Data]
}

package struct WidgetReader {
    let home: URL

    package init() {
        home = FileManager.default.homeDirectoryForCurrentUser
    }

    init(home: URL) {
        self.home = home
    }

    /// Match only the layouts scanned by ChronoDiscoveryService. Never resolve
    /// caller-supplied links into other locations, even under the same home.
    package func contains(_ url: URL) -> Bool {
        guard url.isFileURL, url.host == nil || url.host == "",
              url.query == nil, url.fragment == nil,
              ChronoDiscoveryService.supportedExtensions.contains(url.pathExtension.lowercased()),
              url.pathComponents.starts(with: home.pathComponents) else { return false }
        let parts = Array(url.pathComponents.dropFirst(home.pathComponents.count))
        guard !parts.contains(where: { $0.hasPrefix(".") || $0.contains("\0") }) else { return false }
        if parts.starts(with: ["Library", "Caches", "com.apple.chrono"]) {
            return (4...8).contains(parts.count)
        }
        let container: ArraySlice<String>
        if parts.starts(with: ["Library", "Containers"]),
           parts.dropFirst(3).starts(with: ["Data", "SystemData", "com.apple.chrono"]) {
            container = parts.dropFirst(6)
        } else if parts.starts(with: ["Library", "Group Containers", "group.com.apple.chronod", "chronod", "remoteArchives"]),
                  parts.dropFirst(7).first == "com.apple.chrono" {
            container = parts.dropFirst(8)
        } else {
            return false
        }
        guard let folder = container.first else { return false }
        switch folder {
        case "activities": return (2...5).contains(container.count)
        case "timelines", "snapshots", "placeholders", "controls", "controlPlaceholders", "relevance":
            return (2...3).contains(container.count)
        default: return false
        }
    }

    package func respond(to request: WidgetRequest) -> WidgetReply {
        do {
            switch request {
            case .check(let url):
                if let url {
                    guard contains(url) else { throw CocoaError(.fileReadInvalidFileName) }
                    try probe(url)
                } else {
                    let daemon = ChronoContinuityArchives.daemon(in: home)
                    do {
                        try probe(daemon.appendingPathComponent("chrono.sql"))
                    } catch POSIXError.ENOENT {
                        // The Mac may have a cache without a current database.
                        let directory = daemon.appendingPathComponent("remoteArchives")
                        let handle = try openFile(directory, directory: true)
                        try handle.close()
                    }
                }
                return .accessible
            case .indexMac, .indexContinuity:
                let scope: ChronoDiscoveryScope = if case .indexMac = request { .mac } else { .iphone }
                return .index(ChronoDiscoveryService.discoverHostSources(scope, homeDirectory: home))
            case .read(let url, let snapshots):
                guard contains(url), snapshots.count <= 256 else { throw CocoaError(.fileReadInvalidFileName) }
                var remaining = 128 * 1024 * 1024
                let data = try read(url, remaining: &remaining)
                var bitmaps: [URL: Data] = [:]
                for snapshot in snapshots where snapshot != url && snapshot.pathExtension == "snapshot" && contains(snapshot) {
                    // An expired optional comparison image must not hide a valid timeline.
                    bitmaps[snapshot] = try? read(snapshot, remaining: &remaining)
                }
                return .file(WidgetFile(data: data, snapshots: bitmaps))
            }
        } catch {
            if ChronoDiscoveryService.isPermissionError(error) { return .denied }
            return .unavailable(error.localizedDescription)
        }
    }

    private func probe(_ url: URL) throws {
        let handle = try openFile(url)
        defer { try? handle.close() }
        _ = try handle.read(upToCount: 1)
    }

    private func read(_ url: URL, remaining: inout Int) throws -> Data {
        let handle = try openFile(url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: remaining + 1) ?? Data()
        guard data.count <= remaining else { throw CocoaError(.fileReadTooLarge) }
        remaining -= data.count
        return data
    }

    private func openFile(_ url: URL, directory: Bool = false) throws -> FileHandle {
        // O_NOFOLLOW_ANY covers intermediate symlinks atomically. Don't block on
        // a pipe or let an apparent archive refer to a device or a hard link.
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY | (directory ? O_DIRECTORY : 0)
        let root = ChronoDiscoveryService.canonicalHome(home)
        let path = url.pathComponents.dropFirst(home.pathComponents.count).joined(separator: "/")
        let fd = open(root.appendingPathComponent(path).path, flags)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(),
              directory || ((info.st_mode & S_IFMT) == S_IFREG && info.st_nlink == 1) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return handle
    }
}
