import ArgumentParser
import ChronoExplorerCore
import Foundation

private func selectedPhone(_ selector: String, in phones: [ChronoDeviceImporter.Phone]) throws -> ChronoDeviceImporter.Phone {
    let matches = phones.filter { $0.id == selector || $0.name == selector }
    guard let phone = matches.first else {
        throw ValidationError("No available iPhone matches “\(selector)”. Check pairing and run ‘chrono-explorer devices’.")
    }
    guard matches.count == 1 else {
        throw ValidationError("Multiple phones have this name. Use the identifier from ‘chrono-explorer devices’.")
    }
    return phone
}

struct DevicesCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "devices",
        abstract: "List available paired iPhones, or the accessible development containers on one phone."
    )

    @Option(help: "Phone name or CoreDevice identifier.")
    var device: String?

    @Flag(help: "Emit JSON.")
    var json = false

    func run() throws {
        let importer = ChronoDeviceImporter()
        let phones = try importer.phones()
        if let device {
            let containers = try importer.containers(on: selectedPhone(device, in: phones))
            if json {
                print(String(decoding: try JSONEncoder().encode(containers), as: UTF8.self))
            } else if containers.isEmpty {
                print("No accessible containers. Install a development build with Xcode.")
            } else {
                for container in containers {
                    print("\(container.isAppGroup ? "--app-group" : "--app") \(container.identifier)")
                }
            }
        } else if json {
            print(String(decoding: try JSONEncoder().encode(phones), as: UTF8.self))
        } else if phones.isEmpty {
            print("No paired iPhone available. Connect and unlock your phone, then check Xcode’s Devices and Simulators.")
        } else {
            for phone in phones {
                print("\(phone.name) · iOS \(phone.version) · \(phone.id)")
            }
        }
    }
}

struct ImportDeviceCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "import-device",
        abstract: "Import exported archives from one development app or App Group on a paired iPhone."
    )

    @Option(help: "Phone name or CoreDevice identifier from ‘devices’.")
    var device: String

    @Option(help: "Accessible developer app bundle identifier.")
    var app: String?

    @Option(help: "Accessible shared App Group identifier.")
    var appGroup: String?

    @Option(help: "Relative export path. Defaults to Documents/ChronoExplorer for apps or Library/Caches/ChronoExplorer for groups.")
    var folder: String?

    @Flag(help: "Emit JSON including the imported local file paths.")
    var json = false

    func run() throws {
        guard (app == nil) != (appGroup == nil), let identifier = app ?? appGroup else {
            throw ValidationError("Choose exactly one of --app or --app-group.")
        }
        let importer = ChronoDeviceImporter()
        let phone = try selectedPhone(device, in: importer.phones())
        guard let container = try importer.containers(on: phone).first(where: {
            $0.identifier == identifier && $0.isAppGroup == (appGroup != nil)
        }) else {
            throw ValidationError("Container unavailable. List accessible containers with ‘devices --device <id>’.")
        }
        let group = try importer.importArchives(from: phone, container: container, folder: folder)
        try DiscoverCommand.printGroups([group], json: json)
        if !json, let first = group.widgetGroups.first?.items.first {
            print("First archive: \(first.fileURL.path)")
        }
    }
}
