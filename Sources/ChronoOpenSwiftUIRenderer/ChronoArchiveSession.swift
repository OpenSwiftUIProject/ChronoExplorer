import AppKit
import ChronoExplorerCore
import CoreGraphics
import Foundation
import ImageIO
@_spi(Private) import OpenSwiftUI
@_spi(Private) import OpenSwiftUICore
import UniformTypeIdentifiers

// MARK: - ChronoRenderConfiguration

public struct ChronoRenderConfiguration: Sendable, Equatable {
    public var stateIndex: Int
    public var targetSize: CGSize?
    public var isDarkAppearance: Bool
    public var isPrivacyRedacted: Bool
    public var hideRemovableBackground: Bool

    public init(
        stateIndex: Int = 0,
        targetSize: CGSize? = nil,
        isDarkAppearance: Bool = false,
        isPrivacyRedacted: Bool = false,
        hideRemovableBackground: Bool = false
    ) {
        self.stateIndex = stateIndex
        self.targetSize = targetSize
        self.isDarkAppearance = isDarkAppearance
        self.isPrivacyRedacted = isPrivacyRedacted
        self.hideRemovableBackground = hideRemovableBackground
    }
}

// MARK: - ChronoStateDiagnostics

public struct ChronoStateDiagnostics: Sendable, Equatable {
    public var stateIndex: Int
    public var resolvedSize: CGSize
    public var containsForegroundLayers: Bool
    public var containsPrivacySensitive: Bool
    public var containsInteractiveControls: Bool
    public var decodeError: String?
}

// MARK: - ChronoRenderedBitmap

public struct ChronoRenderedBitmap: Sendable {
    public var cgImage: CGImage
    public var pointSize: CGSize
    public var scale: CGFloat
    public var pngData: Data
}

// MARK: - ChronoArchiveSession

@MainActor
public final class ChronoArchiveSession {
    nonisolated public let binaryArchive: ChronoBinaryArchive
    nonisolated public let stateCount: Int
    private let states: _ArchivedViewStates
    private var diagnosticsByState: [Int: ChronoStateDiagnostics] = [:]

    public convenience init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: [.mappedIfSafe]), fileURL: url)
    }

    public init(data: Data, fileURL: URL? = nil) throws {
        let archive = try ChronoBinaryArchive(data: data, fileURL: fileURL)
        let playbackData = ChronoCompatibilityDecoders.normalizeArchiveForPlayback(data)
        let loadedStates = try _ArchivedViewStates(data: playbackData, delegate: FallbackArchivedViewDelegate())
        self.binaryArchive = archive
        self.stateCount = loadedStates.count
        self.states = loadedStates
    }

    public func diagnostics(forState index: Int) -> ChronoStateDiagnostics {
        if let cached = diagnosticsByState[index] {
            return cached
        }
        let diagnostics = makeDiagnostics(forState: index)
        diagnosticsByState[index] = diagnostics
        return diagnostics
    }

    private func makeDiagnostics(forState index: Int) -> ChronoStateDiagnostics {
        let fallbackSize = binaryArchive.inspectedStates[index]?.size
            ?? binaryArchive.filenameMetrics?.size
            ?? CGSize(width: 158, height: 158)

        guard index >= 0, index < states.count else {
            return ChronoStateDiagnostics(
                stateIndex: index,
                resolvedSize: fallbackSize,
                containsForegroundLayers: false,
                containsPrivacySensitive: false,
                containsInteractiveControls: false,
                decodeError: "State index \(index) out of bounds (0..<\(states.count))."
            )
        }

        do {
            let view = try states.state(at: index)
            return ChronoStateDiagnostics(
                stateIndex: index,
                resolvedSize: fallbackSize,
                containsForegroundLayers: view.containsForegroundLayers,
                containsPrivacySensitive: view.containsPrivacySensitive,
                containsInteractiveControls: view.containsInteractiveControls,
                decodeError: nil
            )
        } catch {
            return ChronoStateDiagnostics(
                stateIndex: index,
                resolvedSize: fallbackSize,
                containsForegroundLayers: false,
                containsPrivacySensitive: false,
                containsInteractiveControls: false,
                decodeError: String(describing: error)
            )
        }
    }

    public func defaultSize(forState index: Int) -> CGSize {
        if let inspected = binaryArchive.inspectedStates[index]?.size,
           inspected.width > 0, inspected.height > 0 {
            return inspected
        }
        if let metricsSize = binaryArchive.filenameMetrics?.size,
           metricsSize.width > 0, metricsSize.height > 0 {
            return metricsSize
        }
        return CGSize(width: 158, height: 158)
    }

    public func makeHostedNSView(configuration: ChronoRenderConfiguration) -> NSView {
        let hostView = HostedArchivedStageNSView(session: self, configuration: configuration)
        return hostView
    }

    public func updateHostedNSView(_ view: NSView, configuration: ChronoRenderConfiguration) {
        guard let stageView = view as? HostedArchivedStageNSView else { return }
        stageView.apply(session: self, configuration: configuration)
    }

    public func renderBitmap(
        configuration: ChronoRenderConfiguration,
        scale: CGFloat = 2.0
    ) throws -> ChronoRenderedBitmap {
        guard configuration.stateIndex >= 0, configuration.stateIndex < states.count else {
            throw NSError(
                domain: "ChronoArchiveSession",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "State index \(configuration.stateIndex) is out of range (0..<\(states.count))."]
            )
        }

        let archivedView = try states.state(at: configuration.stateIndex)
        let size = configuration.targetSize ?? defaultSize(forState: configuration.stateIndex)
        let rootView = ConfiguredArchivedRootView(
            archivedView: archivedView,
            size: size,
            configuration: configuration
        )

        let renderer = ImageRenderer(content: rootView)
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        renderer.scale = max(1.0, scale)

        guard let cgImage = renderer.cgImage else {
            throw NSError(
                domain: "ChronoArchiveSession",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "OpenSwiftUI ImageRenderer returned nil CGImage for state #\(configuration.stateIndex)."]
            )
        }

        let pngData = try Self.encodePNG(cgImage: cgImage, scale: scale)
        return ChronoRenderedBitmap(
            cgImage: cgImage,
            pointSize: size,
            scale: scale,
            pngData: pngData
        )
    }

    fileprivate func archivedView(at index: Int) -> _ArchivedView {
        guard index >= 0, index < states.count else {
            return _ArchivedView()
        }
        return (try? states.state(at: index)) ?? _ArchivedView()
    }

    private static func encodePNG(cgImage: CGImage, scale: CGFloat) throws -> Data {
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(
                domain: "ChronoArchiveSession",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG image destination."]
            )
        }
        let dpi = 72.0 * Double(max(1.0, scale))
        let props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(
                domain: "ChronoArchiveSession",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG encoding."]
            )
        }
        return mutableData as Data
    }
}

// MARK: - ConfiguredArchivedRootView

private struct ConfiguredArchivedRootView: View {
    var archivedView: _ArchivedView
    var size: CGSize
    var configuration: ChronoRenderConfiguration

    var body: some View {
        archivedView
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, configuration.isDarkAppearance ? .dark : .light)
            .environment(\.redactionReasons, configuration.isPrivacyRedacted ? .privacy : [])
            .environment(\.chronoHideRemovableBackground, configuration.hideRemovableBackground)
    }
}

// MARK: - HostedArchivedStageNSView

@MainActor
private final class HostedArchivedStageNSView: NSView {
    private var hostingView: NSHostingView<ConfiguredArchivedRootView>?
    private var currentConfiguration: ChronoRenderConfiguration?
    private weak var currentSession: ChronoArchiveSession?

    init(session: ChronoArchiveSession, configuration: ChronoRenderConfiguration) {
        super.init(frame: .zero)
        wantsLayer = true
        apply(session: session, configuration: configuration)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(session: ChronoArchiveSession, configuration: ChronoRenderConfiguration) {
        if currentSession === session, currentConfiguration == configuration {
            return
        }
        currentSession = session
        currentConfiguration = configuration

        let size = configuration.targetSize ?? session.defaultSize(forState: configuration.stateIndex)
        let root = ConfiguredArchivedRootView(
            archivedView: session.archivedView(at: configuration.stateIndex),
            size: size,
            configuration: configuration
        )

        appearance = NSAppearance(named: configuration.isDarkAppearance ? .darkAqua : .aqua)

        if let hostingView {
            hostingView.rootView = root
            hostingView.frame = CGRect(origin: .zero, size: size)
        } else {
            let hv = NSHostingView(rootView: root)
            hv.sizingOptions = []
            hv.translatesAutoresizingMaskIntoConstraints = false
            addSubview(hv)
            NSLayoutConstraint.activate([
                hv.leadingAnchor.constraint(equalTo: leadingAnchor),
                hv.trailingAnchor.constraint(equalTo: trailingAnchor),
                hv.topAnchor.constraint(equalTo: topAnchor),
                hv.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            hostingView = hv
        }
        needsLayout = true
    }
}

// MARK: - FallbackArchivedViewDelegate

private struct FallbackArchivedViewDelegate: ArchivedViewDelegate {
    mutating func resolveImage(uuid: UUID) throws -> Image.ResolvedUUID {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        if let ctx = CGContext(
            data: nil,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let img = ctx.makeImage() {
            return .init(cgImage: img, scale: 1, orientation: .up)
        }
        throw NSError(domain: "FallbackArchivedViewDelegate", code: 1)
    }
}
