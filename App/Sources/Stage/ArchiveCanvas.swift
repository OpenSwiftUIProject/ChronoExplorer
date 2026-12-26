import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import SwiftUI

// MARK: - ArchiveCanvas

struct ArchiveCanvas: View {
    @Bindable var stage: StageModel
    let archive: StageModel.LoadedArchive
    let inspectRegion: (ChronoHitRegion) -> Void
    let inspectAttachment: (Int) -> Void

    @State private var zoomAtGestureStart: CGFloat?

    private var size: CGSize { archive.session.defaultSize(forState: stage.stateIndex) }

    private var snapshot: StageModel.Snapshot? {
        archive.snapshots.first { $0.id == stage.snapshotID }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    HStack(alignment: .top, spacing: 32) {
                        if stage.renderer == .comparison, let snapshot {
                            captioned { Text("OpenSwiftUI") } content: { widget }
                            captioned { snapshotCaption(snapshot) } content: {
                                card(showsHitOverlay: false) { Image(nsImage: snapshot.image).resizable() }
                            }
                        } else {
                            widget
                        }
                    }
                    .padding(40)
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
            }

            if stage.options.showsHitMap {
                hitMapBanner
                    .padding(12)
            }
        }
        .background(StageBackdrop(style: stage.options.backdrop))
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    let start = zoomAtGestureStart ?? stage.zoomScale
                    zoomAtGestureStart = start
                    stage.zoomScale = start * value.magnification
                }
                .onEnded { _ in zoomAtGestureStart = nil }
        )
    }

    @ViewBuilder
    private var widget: some View {
        let factories = archive.binary.externalLeafViewFactories(forState: stage.stateIndex)
        card(showsHitOverlay: stage.options.showsHitMap) {
            if let error = archive.session.diagnostics(forState: stage.stateIndex).decodeError {
                CanvasMessage(title: "This state couldn’t be decoded", detail: error)
            } else if !factories.isEmpty && !archive.binary.hasDrawablePrimitives(forState: stage.stateIndex) {
                CanvasMessage(
                    title: "Drawn by another framework",
                    detail: factories.joined(separator: "\n"),
                    action: ("Show Attachment", { inspectAttachment(archive.binary.metadata.stateAttachments[stage.stateIndex]) })
                )
            } else if stage.renderer == .live {
                LiveArchiveView(session: archive.session, configuration: stage.configuration)
            } else {
                RasterArchiveView(stage: stage)
            }
        }
    }

    private func card(showsHitOverlay: Bool, @ViewBuilder content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: stage.cornerRadius, style: .continuous)
        let usesIslandBezel = stage.isDynamicIslandSurface && stage.options.showsPlatter
        let bezelPadding: CGFloat = usesIslandBezel ? 8 : 0

        let inner = ZStack(alignment: .topLeading) {
            content()
                .frame(width: size.width, height: size.height)
                .background(stage.options.showsPlatter ? platter : .clear)
                .clipShape(shape)

            if showsHitOverlay {
                hitMapOverlay
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            if stage.options.showsBounds {
                Rectangle().strokeBorder(.red, lineWidth: 1 / stage.zoomScale)
            }
        }

        return Group {
            if usesIslandBezel {
                inner
                    .padding(bezelPadding)
                    .background(
                        Color.black,
                        in: RoundedRectangle(cornerRadius: stage.cornerRadius + bezelPadding, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: stage.cornerRadius + bezelPadding, style: .continuous)
                            .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                    )
            } else {
                inner
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .scaleEffect(stage.zoomScale)
        .frame(
            width: (size.width + bezelPadding * 2) * stage.zoomScale,
            height: (size.height + bezelPadding * 2) * stage.zoomScale
        )
    }

    private var hitMapOverlay: some View {
        let ordered = stage.hitRegions.sorted { lhs, rhs in
            if lhs.category == .interactive && rhs.category != .interactive { return false }
            if rhs.category == .interactive && lhs.category != .interactive { return true }
            return lhs.area > rhs.area
        }

        return ZStack(alignment: .topLeading) {
            ForEach(ordered) { region in
                let isHighlighted = (stage.hoveredHitRegionID == region.id)
                    || (stage.hoveredHitRegionID == nil && stage.selectedHitRegionID == region.id)
                let tint = hitColor(for: region.category)

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHighlighted ? tint.opacity(0.18) : .clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                tint,
                                style: StrokeStyle(
                                    lineWidth: (isHighlighted ? 2 : 1) / max(1, stage.zoomScale * 0.7),
                                    dash: isHighlighted ? [] : [4, 2.5]
                                )
                            )
                    )
                    .frame(width: region.frame.width, height: region.frame.height)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside {
                            stage.hoveredHitRegionID = region.id
                        } else if stage.hoveredHitRegionID == region.id {
                            stage.hoveredHitRegionID = nil
                        }
                    }
                    .onTapGesture {
                        inspectRegion(region)
                    }
                    .offset(x: region.frame.origin.x, y: region.frame.origin.y)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private var hitMapBanner: some View {
        if let region = stage.activeHitRegion {
            HStack(spacing: 8) {
                Circle()
                    .fill(hitColor(for: region.category))
                    .frame(width: 8, height: 8)
                Text(region.title)
                    .font(.caption.weight(.semibold))
                Text(region.formattedFrame)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let target = region.actionTarget {
                    Text(target)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 280)
                }
                if let attachmentIndex = region.attachmentIndex {
                    Button("#\(attachmentIndex)") {
                        inspectAttachment(attachmentIndex)
                    }
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
        } else {
            Text("\(stage.hitRegions.count) inspectable regions — hover or click any box on the canvas")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: Capsule())
        }
    }

    private func hitColor(for category: ChronoHitRegion.Category) -> Color {
        switch category {
        case .interactive: .orange
        case .animation: .purple
        case .externalView: .red
        case .text, .image, .drawing, .shape: .green
        }
    }

    private var platter: Color {
        if stage.isDynamicIslandSurface {
            return .black
        }
        if stage.isAccessoryOrVibrant {
            return Color(white: 0.14)
        }
        return stage.isDarkAppearance ? Color(red: 0.11, green: 0.11, blue: 0.12) : .white
    }

    private func captioned(
        @ViewBuilder caption: () -> some View,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(spacing: 10) {
            content()
            caption()
                .font(.callout)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private func snapshotCaption(_ snapshot: StageModel.Snapshot) -> some View {
        if archive.snapshots.count > 1 {
            Picker("Snapshot", selection: $stage.snapshotID) {
                ForEach(archive.snapshots) { Text($0.name.suffix(28)).tag(Optional($0.id)) }
            }
            .labelsHidden()
            .fixedSize()
        } else {
            Text("System snapshot")
        }
    }
}

// MARK: - Renderers

/// Hosts the archive in an OpenSwiftUI hosting view, so animations play.
private struct LiveArchiveView: NSViewRepresentable {
    let session: ChronoArchiveSession
    let configuration: ChronoRenderConfiguration

    func makeNSView(context: Context) -> NSView {
        session.makeHostedNSView(configuration: configuration)
    }

    func updateNSView(_ view: NSView, context: Context) {
        session.updateHostedNSView(view, configuration: configuration)
    }
}

/// Shows a single frame rasterized by OpenSwiftUI’s `ImageRenderer`.
private struct RasterArchiveView: View {
    let stage: StageModel

    var body: some View {
        switch Result(catching: { try stage.renderBitmap() }) {
        case .success(let bitmap?):
            Image(decorative: bitmap.cgImage, scale: bitmap.scale)
                .resizable()
        case .success(nil):
            Color.clear
        case .failure(let error):
            CanvasMessage(title: "This state couldn’t be rendered", detail: error.localizedDescription)
        }
    }
}

private struct CanvasMessage: View {
    let title: String
    let detail: String
    var action: (title: String, perform: () -> Void)?

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.callout.weight(.medium))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            if let action {
                Button(action.title, action: action.perform)
                    .controlSize(.small)
            }
        }
        .multilineTextAlignment(.center)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}

// MARK: - StageBackdrop

struct StageBackdrop: View {
    let style: StageModel.Backdrop

    var body: some View {
        switch style {
        case .automatic:
            Color(nsColor: .underPageBackgroundColor)
        case .light:
            Color(white: 0.92)
        case .dark:
            Color(white: 0.16)
        case .checkerboard:
            Canvas { context, size in
                let tile: CGFloat = 12
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.8)))
                var squares = Path()
                for row in 0...Int(size.height / tile) {
                    for column in 0...Int(size.width / tile) where (row + column).isMultiple(of: 2) {
                        squares.addRect(CGRect(x: CGFloat(column) * tile, y: CGFloat(row) * tile, width: tile, height: tile))
                    }
                }
                context.fill(squares, with: .color(Color(white: 0.9)))
            }
        }
    }
}
