import Foundation

/// Explicit, read-only imports from Xcode-accessible developer containers.
/// No device processes are started during normal library discovery.
public struct ChronoDeviceImporter: Sendable {
    public struct Phone: Codable, Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let version: String
    }

    public struct Container: Codable, Identifiable, Hashable, Sendable {
        public let identifier: String
        public let isAppGroup: Bool

        public var id: String { "\(domain):\(identifier)" }
        public var defaultFolder: String { isAppGroup ? "Library/Caches/ChronoExplorer" : "Documents/ChronoExplorer" }
        var domain: String { isAppGroup ? "appGroupDataContainer" : "appDataContainer" }
    }

    public enum ImportError: LocalizedError {
        case invalidPath(String)
        case noArchives(String)
        case device(String)

        public var errorDescription: String? {
            switch self {
            case .invalidPath(let path): "Expected a relative folder or file path without hidden or parent components. Received “\(path)”."
            case .noArchives(let folder): "No Chrono archives found in “\(folder)”. Export archives from the development build first."
            case .device(let message): message
            }
        }
    }

    private let run: @Sendable ([String]) throws -> Data

    public init() {
        run = Self.deviceControl
    }

    init(run: @escaping @Sendable ([String]) throws -> Data) {
        self.run = run
    }

    public func phones() throws -> [Phone] {
        struct Output: Decodable {
            struct Device: Decodable {
                struct Hardware: Decodable { let deviceType, reality: String? }
                struct Connection: Decodable { let tunnelState, pairingState: String? }
                struct Properties: Decodable { let name, osVersionNumber: String? }
                let identifier: String
                let hardwareProperties: Hardware?
                let connectionProperties: Connection?
                let deviceProperties: Properties?
            }
            let devices: [Device]
        }
        let output: Output = try query(["list", "devices"])
        return output.devices.compactMap { device in
            guard device.hardwareProperties?.reality == "physical",
                  device.hardwareProperties?.deviceType == "iPhone",
                  device.connectionProperties?.pairingState == "paired",
                  ["connected", "disconnected"].contains(device.connectionProperties?.tunnelState)
            else { return nil }
            return Phone(
                id: device.identifier, name: device.deviceProperties?.name ?? "iPhone",
                version: device.deviceProperties?.osVersionNumber ?? ""
            )
        }.sorted { $0.name < $1.name }
    }

    public func containers(on phone: Phone) throws -> [Container] {
        struct Output: Decodable {
            struct App: Decodable {
                let bundleIdentifier: String
                let containerAccessible: Bool?
                let appGroupIdentifiers: [String]?
            }
            let apps: [App]
        }
        let output: Output = try query([
            "device", "info", "apps", "--device", phone.id,
            "--require-container-access", "--include-app-group-identifiers",
        ])
        var containers = Set<Container>()
        for app in output.apps where app.containerAccessible != false {
            containers.insert(Container(identifier: app.bundleIdentifier, isAppGroup: false))
            for group in app.appGroupIdentifiers ?? [] {
                containers.insert(Container(identifier: group, isAppGroup: true))
            }
        }
        return containers.sorted { $0.id < $1.id }
    }

    /// Copies only recognized files, preserving the export's relative paths.
    /// Failed or cancelled transfers leave any previous import intact.
    public func importArchives(
        from phone: Phone, container: Container, folder: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> ChronoSourceGroup {
        let folder = folder ?? container.defaultFolder
        try Self.validatePath(folder)
        let source = Source(phone: phone, container: container, folder: folder)
        let domain = ["--device", phone.id, "--domain-type", container.domain, "--domain-identifier", container.identifier]
        let listing: FileListing = try query(["device", "info", "files", "--subdirectory", folder] + domain)
        let paths = try listing.archivePaths()
        guard !paths.isEmpty else { throw ImportError.noArchives(folder) }

        let fm = FileManager.default
        let root = Self.cache(in: homeDirectory)
        let staging = root.appendingPathComponent(".import-\(UUID())")
        defer { try? fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for path in paths {
            try Task.checkCancellation()
            let file = staging.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard !fm.fileExists(atPath: file.path) else { throw ImportError.invalidPath(path) }
            _ = try run(["device", "copy", "from", "--source", "\(folder)/\(path)", "--destination", file.path] + domain)
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw ImportError.invalidPath(path)
            }
        }
        try JSONEncoder().encode(source).write(to: staging.appendingPathComponent("source.json"))
        try Task.checkCancellation()
        let destination: URL
        if let previous = Self.sources(in: root).first(where: { $0.source.matches(source) }) {
            destination = previous.url
            _ = try fm.replaceItemAt(destination, withItemAt: staging)
        } else {
            destination = root.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: staging, to: destination)
        }
        guard let group = source.group(at: destination) else { throw ImportError.noArchives(folder) }
        return group
    }

    static func importedGroups(homeDirectory: URL) -> [ChronoSourceGroup] {
        sources(in: cache(in: homeDirectory)).compactMap { $0.source.group(at: $0.url) }
            .sorted { $0.name == $1.name ? $0.subtitle < $1.subtitle : $0.name < $1.name }
    }

    private static func cache(in home: URL) -> URL {
        home.appendingPathComponent("Library/Caches/org.openswiftuiproject.openswiftui.chronoexplorer/DeviceImports")
    }

    private static func sources(in root: URL) -> [(url: URL, source: Source)] {
        ChronoDiscoveryService.directories(in: root).compactMap { directory in
            guard UUID(uuidString: directory.lastPathComponent) != nil,
                  let data = try? Data(contentsOf: directory.appendingPathComponent("source.json")),
                  let source = try? JSONDecoder().decode(Source.self, from: data) else { return nil }
            return (directory, source)
        }
    }

    private struct Source: Codable {
        let phone: Phone
        let container: Container
        let folder: String

        func matches(_ other: Source) -> Bool {
            phone.id == other.phone.id && container == other.container && folder == other.folder
        }

        func group(at url: URL) -> ChronoSourceGroup? {
            var index = ChronoArchiveIndex(database: nil)
            for var item in ChronoDiscoveryService.scanArbitraryDirectory(url, maxDepth: .max) {
                if item.fileURL.deletingLastPathComponent().lastPathComponent == url.lastPathComponent {
                    item.widgetKind = item.fileURL.deletingPathExtension().lastPathComponent
                }
                // Flat exports have no kind or extension directory. Read just the
                // auxiliary attachment, without instantiating a renderer.
                if let data = try? Data(contentsOf: item.fileURL, options: .mappedIfSafe),
                   let archive = try? ChronoArchiveReader(data: data),
                   let metadata = try? archive.decodeMetadata(), let slot = metadata.dataAttachment,
                   let auxiliary = try? archive.attachmentData(at: slot),
                   let info = try? ChronoAuxiliaryData.parse(from: auxiliary, totalStates: metadata.stateAttachments.count) {
                    if let kind = info.widget?.kind, kind != info.liveActivity?.payloadID {
                        item.widgetKind = kind
                    }
                    item.extensionBundleIdentifier = info.widget?.extensionBundleIdentifier ?? info.extensionBundle?.extensionBundleIdentifier
                }
                index.add(item)
            }
            return index.group(
                id: "device-\(url.lastPathComponent)", name: phone.name,
                subtitle: "Imported · iOS \(phone.version) · \(container.identifier) · \(folder)",
                type: .iPhoneImport(deviceIdentifier: phone.id, container: container.identifier)
            )
        }
    }

    private struct FileListing: Decodable {
        struct File: Decodable {
            struct Resources: Decodable {
                let isDirectory, isSymbolicLink, isReadable, isHidden: Bool?
            }
            let relativePath: String
            let resources: Resources
        }
        let files: [File]

        func archivePaths() throws -> [String] {
            let links = files.filter { $0.resources.isSymbolicLink == true }.map { $0.relativePath + "/" }
            return try files.compactMap { file in
                let path = file.relativePath
                guard file.resources.isDirectory == false, file.resources.isSymbolicLink == false,
                      file.resources.isReadable != false, file.resources.isHidden != true,
                      ChronoDiscoveryService.supportedExtensions.contains((path as NSString).pathExtension.lowercased()),
                      !links.contains(where: { path.hasPrefix($0) }) else { return nil }
                try validatePath(path)
                return path
            }
        }
    }

    private static func validatePath(_ path: String) throws {
        guard !path.isEmpty, !path.contains("\0"),
              path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") })
        else { throw ImportError.invalidPath(path) }
    }

    private struct Response<T: Decodable>: Decodable { let result: T }

    private func query<T: Decodable>(_ arguments: [String]) throws -> T {
        try JSONDecoder().decode(Response<T>.self, from: run(arguments)).result
    }

    private static func deviceControl(_ arguments: [String]) throws -> Data {
        let fm = FileManager.default
        let json = fm.temporaryDirectory.appendingPathComponent("ChronoExplorer-\(UUID()).json")
        defer { try? fm.removeItem(at: json) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["devicectl"] + arguments + ["--quiet", "--timeout", "30", "--json-output", json.path]
        let diagnostics = Pipe()
        process.standardError = diagnostics
        process.standardOutput = diagnostics
        try process.run()
        let output = diagnostics.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if message.contains("11007") {
                throw ImportError.device("iOS blocks this directory. Select an export in your app’s Documents or shared App Group.")
            }
            if message.contains("NSCocoaErrorDomain error 260") {
                throw ImportError.device("Export folder not found. Check the relative path in the selected app or App Group.")
            }
            throw ImportError.device(message.isEmpty ? "devicectl failed. Check Xcode, pairing and Developer Mode." : message)
        }
        return try Data(contentsOf: json)
    }
}
