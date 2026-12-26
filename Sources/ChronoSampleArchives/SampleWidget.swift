import ChronoArchiveCore
import CoreGraphics
import Foundation
@_spi(Private) import OpenSwiftUI
@_spi(Private) import OpenSwiftUICore
import UniformTypeIdentifiers

// MARK: - SampleWidget

/// A widget timeline whose entries are archived from OpenSwiftUI views.
@MainActor
protocol SampleWidget {
    associatedtype Entry: SampleEntry
    associatedtype Content: View

    static var id: String { get }
    static var name: String { get }
    static var family: ChronoWidgetFamily { get }
    static var containsPrivacySensitiveContent: Bool { get }
    static var entries: [Entry] { get }

    static func content(for entry: Entry) -> Content
}

extension SampleWidget {
    static var containsPrivacySensitiveContent: Bool { false }
}

protocol SampleEntry {
    var date: Date { get }
}

/// Every sample timeline covers the same day, in the reader's time zone.
enum SampleDay {
    /// Matches the English copy in the samples, whatever the reader's language.
    static let locale = Locale(identifier: "en_GB")

    static func time(_ hour: Int, _ minute: Int = 0) -> Date {
        let components = DateComponents(year: 2026, month: 3, day: 12, hour: hour, minute: minute)
        return Calendar.current.date(from: components) ?? .distantPast
    }
}

// MARK: - SampleWidgetArchiver

/// Archives each timeline entry in light and dark appearance, in the state order `chronod` expects.
@MainActor
enum SampleWidgetArchiver {
    private static let colorSchemes: [ColorScheme] = [.light, .dark]

    static func archive<Widget: SampleWidget>(
        _ widget: Widget.Type,
        identity: SampleArchive.Identity
    ) throws -> Data {
        let entries = widget.entries
        let host = _ArchivedViewHost(content: widget.content(for: entries[0]), delegate: ArchiveDelegate())
        host.size = widget.family.defaultPointSize
        host.encodesStableDisplayListIdentifiers = true
        host.auxiliaryData = try auxiliaryData(for: widget, entryDates: entries.map(\.date), identity: identity)

        return try host.archiveStates(count: entries.count * colorSchemes.count) { state in
            var environment = EnvironmentValues()
            environment.colorScheme = colorSchemes[state % colorSchemes.count]
            environment.displayScale = 2
            host.environment = environment
            host.content = widget.content(for: entries[state / colorSchemes.count])
        }
    }

    private static func auxiliaryData<Widget: SampleWidget>(
        for widget: Widget.Type,
        entryDates: [Date],
        identity: SampleArchive.Identity
    ) throws -> Data {
        let viewMetadata: [[String: Any]] = entryDates.indices.flatMap { entry in
            colorSchemes.map { _ in
                [
                    "containsInteractiveControls": false,
                    "containsPrivacyRedactions": widget.containsPrivacySensitiveContent,
                    "supportsForeground": false,
                    "url": ["relative": "openswiftui-sample://\(widget.id)/\(entry)"],
                ]
            }
        }
        let bundleIdentifiers: [String: Any] = [
            "containerBundleIdentifier": identity.containerBundleID,
            "extensionBundleIdentifier": identity.extensionBundleID,
        ]
        let plist: [String: Any] = [
            "archiveVersion": 1,
            "creationDate": entryDates[0],
            "systemVersion": ["platform": 2, "sdk": 0x120500],
            "extensionBundle": ["identifier": bundleIdentifiers, "version": "1.0"],
            "widget": bundleIdentifiers.merging([
                "kind": identity.widgetKind,
                "family": widget.family.rawValue,
            ]) { $1 },
            "entryMetadata": entryDates.map { ["date": $0] },
            "environment": [
                "colorScheme": ["light", "dark"],
                "widgetRenderScheme": [
                    ["backgroundViewPolicy": 0, "renderingMode": ["mode": 0]],
                ],
            ],
            "viewMetadata": viewMetadata,
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }
}

private struct ArchiveDelegate: _ArchivedViewHostDelegate {
    func viewDataNeedsUpdate() {}

    func preferredImageType(for image: CGImage) -> UTType? { .png }
}

// MARK: - ArchivedText

/// Text that survives archiving.
///
/// OpenSwiftUI lays out `Text` in an archive but does not record its content yet, so this draws
/// the same text through a `Canvas` on top. Replace it with plain `Text` once that is supported.
struct ArchivedText: View {
    private let text: Text

    init(_ string: String, size: CGFloat, weight: Font.Weight = .regular, color: Color) {
        text = Text(verbatim: string)
            .font(.system(size: size, weight: weight))
            .foregroundColor(color)
    }

    var body: some View {
        text
            .lineLimit(1)
            .hidden()
            .overlay(Canvas { context, size in
                context.draw(text, in: CGRect(origin: .zero, size: size))
            })
    }
}
