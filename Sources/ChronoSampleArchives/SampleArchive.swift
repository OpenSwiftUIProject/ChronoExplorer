import ChronoArchiveSamples
import Foundation

// MARK: - SampleArchive

/// A `.chrono-timeline` or `.activity-archive` built on demand, used to try the explorer without a Simulator.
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
    public let isLiveActivity: Bool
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
        SampleArchive.deliveryLiveActivity,
    ] + ChronoSample.all().map(SampleArchive.init)

    public static let deliveryLiveActivity = SampleArchive(
        id: DeliveryActivity.id,
        name: DeliveryActivity.name,
        producer: .openSwiftUI,
        family: .systemMedium,
        isLiveActivity: true,
        build: { try DeliveryActivity.archive(identity: $0) }
    )

    public func makeData() throws -> Data {
        try build(identity)
    }

    /// Writes the archive into its own folder in `directory`, named the way `chronod` names timelines and activities.
    public func write(to directory: URL) throws -> URL {
        let folder = directory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let filename: String
        if isLiveActivity {
            let bannerSize = DeliveryActivity.surfaces[0].size
            filename = String(
                format: "%@-w:fix-%.2f-h:dyn-64.00-%.2f-cr:23.5-s:1.0.fam:medium.activity-archive",
                DeliveryActivity.activityUUID,
                bannerSize.width,
                bannerSize.height
            )
        } else {
            let size = family.defaultPointSize
            filename = String(
                format: "%@----%.2fw--%.2fh--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline",
                "\(family)",
                size.width,
                size.height
            )
        }
        let url = folder.appendingPathComponent(filename)
        try makeData().write(to: url, options: .atomic)
        return url
    }

    private init(
        id: String,
        name: String,
        producer: Producer,
        family: ChronoWidgetFamily,
        isLiveActivity: Bool,
        build: @escaping @MainActor (Identity) throws -> Data
    ) {
        self.id = id
        self.name = name
        self.producer = producer
        self.family = family
        self.isLiveActivity = isLiveActivity
        self.build = build
    }

    init<Widget: SampleWidget>(_ widget: Widget.Type) {
        id = widget.id
        name = widget.name
        producer = .openSwiftUI
        family = widget.family
        isLiveActivity = false
        build = { try SampleWidgetArchiver.archive(widget, identity: $0) }
    }

    init(_ sample: ChronoSample) {
        id = sample.id
        name = sample.name
        producer = .chronoArchiveKit
        family = .systemMedium
        isLiveActivity = false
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
