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

    public static func registerAllIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !isRegistered else { return }
        isRegistered = true

        // WidgetKit archivable modifiers & views found in iOS 18.5 .chrono-timeline archives
        CompatWidgetURLModifier.registerDecoder(forID: "WidgetKit.WidgetURLModifier")
        CompatWidgetContentLayerTag.registerDecoder(forID: "WidgetKit.WidgetContentLayerTag")
        CompatWidgetAccentedDesaturatedModifier.registerDecoder(forID: "WidgetKit.WidgetAccentedDesaturatedViewModifier")
        CompatAccessoryWidgetBackground.registerDecoder(forID: "WidgetKit._AccessoryWidgetBackground")
        CompatClockHandRotationModifier.registerDecoder(forID: "WidgetKit._ClockHandRotationEffect")
        CompatHideViewOnSnapshotModifier.registerDecoder(forID: "WidgetKit.HideViewOnSnapshotModifier")

        // Additional SwiftUI archivable modifiers found in system widget archives
        CompatButtonAppIntentModifier.registerDecoder(forID: "SwiftUI.ArchivableButtonAppIntentModifier")
        CompatButtonAppIntentModifier.registerDecoder(forID: "OpenSwiftUI.ArchivableButtonAppIntentModifier")
        CompatInvalidatableContentModifier.registerDecoder(forID: "SwiftUI.InvalidatableContentModifier")
        CompatInvalidatableContentModifier.registerDecoder(forID: "OpenSwiftUI.InvalidatableContentModifier")

        // Fallback passthrough for any unknown future or third-party archivable view modifier
        CompatPassthroughModifier.registerFallbackPassthroughDecoder()
    }
}

// MARK: - Compatibility Types

private struct FlexibleCodablePayload: Codable {
    init() {}

    init(from decoder: any Decoder) throws {
        // Accept any keyed, unkeyed, or single-value payload without failing
        _ = try? decoder.singleValueContainer()
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encodeNil()
    }
}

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

private struct CompatClockHandRotationModifier: _ArchivableViewModifier {
    init(from decoder: any Decoder) throws {
        _ = try? FlexibleCodablePayload(from: decoder)
    }

    func encode(to encoder: any Encoder) throws {}

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}

private struct CompatHideViewOnSnapshotModifier: _ArchivableViewModifier {
    init(from decoder: any Decoder) throws {
        _ = try? FlexibleCodablePayload(from: decoder)
    }

    func encode(to encoder: any Encoder) throws {}

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}

private struct CompatButtonAppIntentModifier: _ArchivableViewModifier {
    var isEnabled: Bool = true

    private enum CodingKeys: String, CodingKey {
        case isEnabled
    }

    init(from decoder: any Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           let enabled = try? container.decodeIfPresent(Bool.self, forKey: .isEnabled) {
            self.isEnabled = enabled
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
    }

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content.opacity(isEnabled ? 1.0 : 0.45)
    }
}

private struct CompatInvalidatableContentModifier: _ArchivableViewModifier {
    init(from decoder: any Decoder) throws {
        _ = try? FlexibleCodablePayload(from: decoder)
    }

    func encode(to encoder: any Encoder) throws {}

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}

private struct CompatPassthroughModifier: _ArchivableViewModifier {
    init(from decoder: any Decoder) throws {}
    func encode(to encoder: any Encoder) throws {}

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}
