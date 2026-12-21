import ChronoArchiveCore
import Foundation
@_spi(Private) import OpenSwiftUI
@_spi(Private) import OpenSwiftUICore

// MARK: - ChronoRenderEnvironment

enum ChronoHideRemovableBackgroundKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

enum ChronoSimulateAccentedModeKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

extension EnvironmentValues {
    var chronoHideRemovableBackground: Bool {
        get { self[ChronoHideRemovableBackgroundKey.self] }
        set { self[ChronoHideRemovableBackgroundKey.self] = newValue }
    }

    var chronoSimulateAccentedMode: Bool {
        get { self[ChronoSimulateAccentedModeKey.self] }
        set { self[ChronoSimulateAccentedModeKey.self] = newValue }
    }
}

// MARK: - ChronoCompatibilityDecoders

public enum ChronoCompatibilityDecoders {
    nonisolated(unsafe) private static var isRegistered = false
    private static let lock = NSLock()

    private static let widgetURLModifierID = _typeName(CompatWidgetURLModifier.self)
    private static let widgetContentLayerTagID = _typeName(CompatWidgetContentLayerTag.self)
    private static let widgetAccentedDesaturatedID = _typeName(CompatWidgetAccentedDesaturatedModifier.self)
    private static let accessoryBackgroundID = _typeName(CompatAccessoryWidgetBackground.self)
    private static let passthroughModifierID = _typeName(CompatPassthroughModifier.self)

    public static func registerAllIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !isRegistered else { return }
        isRegistered = true

        CompatWidgetURLModifier.registerDecoder()
        CompatWidgetContentLayerTag.registerDecoder()
        CompatWidgetAccentedDesaturatedModifier.registerDecoder()
        CompatAccessoryWidgetBackground.registerDecoder()
        CompatPassthroughModifier.registerDecoder()
    }

    /// Normalizes cross-module `SwiftUI.*` and `WidgetKit.*` archivable factory identifiers in `archiveData`
    /// so unmodified `OpenSwiftUI` `main` (`#1334`) decodes and hosts every state cleanly.
    public static func normalizeArchiveForPlayback(_ archiveData: Data) -> Data {
        registerAllIfNeeded()
        return (try? ChronoArchiveFactoryNormalizer.rewriteFactoryIdentifiers(in: archiveData) { rawID, role in
            mapFactoryIdentifier(rawID, role: role)
        }) ?? archiveData
    }

    private static func mapFactoryIdentifier(
        _ rawID: String,
        role: ChronoArchiveFactoryNormalizer.FactoryRole
    ) -> String {
        if rawID.hasPrefix("OpenSwiftUI.") || rawID.hasPrefix("OpenSwiftUICore.") {
            return rawID
        }
        if rawID.hasPrefix("SwiftUI.") {
            let suffix = String(rawID.dropFirst("SwiftUI.".count))
            if ChronoArchiveFactoryNormalizer.openSwiftUIStandardTypeNames.contains(suffix)
                || suffix.hasPrefix("TimelineProgressView<")
                || suffix.hasPrefix("HandGestureShortcutInteractiveControl.") {
                return "OpenSwiftUI." + suffix
            }
        }
        switch rawID {
        case "WidgetKit.WidgetURLModifier":
            return widgetURLModifierID
        case "WidgetKit.WidgetContentLayerTag":
            return widgetContentLayerTagID
        case "WidgetKit.WidgetAccentedDesaturatedViewModifier":
            return widgetAccentedDesaturatedID
        case "WidgetKit._AccessoryWidgetBackground":
            return accessoryBackgroundID
        default:
            switch role {
            case .contentView:
                return accessoryBackgroundID
            case .effectModifier:
                return passthroughModifierID
            }
        }
    }
}

// MARK: - Compatibility Types Registered via Stock OpenSwiftUI SPI

private struct CompatWidgetURLModifier: _ArchivableViewModifier {
    var url: URL?

    private enum CodingKeys: String, CodingKey {
        case url
    }

    init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        self.url = try? container?.decodeIfPresent(URL.self, forKey: .url)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(url, forKey: .url)
    }

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}

private struct CompatWidgetContentLayerTag: _ArchivableViewModifier {
    var contentLayer: Int = 0
    @Environment(\.chronoHideRemovableBackground) private var hideBackground

    private enum CodingKeys: String, CodingKey {
        case contentLayer
    }

    init(from decoder: any Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           let layer = try? container.decodeIfPresent(Int.self, forKey: .contentLayer) {
            self.contentLayer = layer
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(contentLayer, forKey: .contentLayer)
    }

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content.opacity(hideBackground && contentLayer == 1 ? 0 : 1)
    }
}

private struct CompatWidgetAccentedDesaturatedModifier: _ArchivableViewModifier {
    var accented: Bool = false

    private enum CodingKeys: String, CodingKey {
        case accented
    }

    init(from decoder: any Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           let val = try? container.decodeIfPresent(Bool.self, forKey: .accented) {
            self.accented = val
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accented, forKey: .accented)
    }

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}

private struct CompatAccessoryWidgetBackground: _ArchivableView {
    init() {}

    init(from decoder: any Decoder) throws {}

    func encode(to encoder: any Encoder) throws {}

    var body: some View {
        Color.gray.opacity(0.22)
    }
}

private struct CompatPassthroughModifier: _ArchivableViewModifier {
    init(from decoder: any Decoder) throws {}
    func encode(to encoder: any Encoder) throws {}

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}
