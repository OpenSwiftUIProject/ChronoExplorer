import ChronoArchiveSamples
import Foundation

// MARK: - SampleArchive

/// A `.chrono-timeline` archive built on demand, used to try the explorer without a Simulator.
@MainActor
public struct SampleArchive: Identifiable {
    /// The library that produces the archive.
    public enum Producer: String, Sendable, CaseIterable {
        case openSwiftUI = "OpenSwiftUI"
        case chronoArchiveKit = "ChronoArchiveKit"
    }

    public let id: String
    public let name: String
    public let producer: Producer
    public let family: ChronoWidgetFamily
    private let build: @MainActor (Identity) throws -> Data

    /// The bundle and widget identifiers recorded in the archive.
    public struct Identity: Sendable {
        public var widgetKind: String
        public var extensionBundleID: String
        public var containerBundleID: String
    }

    public var identity: Identity {
        let container = "org.openswiftuiproject.samples"
        return Identity(
            widgetKind: "\(container).\(id)",
            extensionBundleID: "\(container).widgets",
            containerBundleID: container
        )
    }

    public static let all: [SampleArchive] = [
        SampleArchive(WeatherWidget.self),
        SampleArchive(ActivityWidget.self),
        SampleArchive(AgendaWidget.self),
    ] + ChronoSample.all().map(SampleArchive.init)

    public func makeData() throws -> Data {
        try build(identity)
    }

    /// Writes the archive into its own folder in `directory`, named the way `chronod` names timelines.
    public func write(to directory: URL) throws -> URL {
        let folder = directory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = family.defaultPointSize
        let filename = String(
            format: "%@----%.2fw--%.2fh--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline",
            "\(family)",
            size.width,
            size.height
        )
        let url = folder.appendingPathComponent(filename)
        try makeData().write(to: url, options: .atomic)
        return url
    }

    init<Widget: SampleWidget>(_ widget: Widget.Type) {
        id = widget.id
        name = widget.name
        producer = .openSwiftUI
        family = widget.family
        build = { try SampleWidgetArchiver.archive(widget, identity: $0) }
    }

    init(_ sample: ChronoSample) {
        id = sample.id
        name = sample.name
        producer = .chronoArchiveKit
        family = .systemMedium
        build = { identity in
            try ChronoArchiveCompiler.compile(
                document: sample.document,
                request: .init(
                    family: .systemMedium,
                    widgetKind: identity.widgetKind,
                    extensionBundleID: identity.extensionBundleID,
                    containerBundleID: identity.containerBundleID
                )
            ).archiveData
        }
    }
}
