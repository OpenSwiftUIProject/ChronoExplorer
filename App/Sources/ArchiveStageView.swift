import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import SwiftUI

// MARK: - OpenSwiftUIHostedPreviewRepresentable

struct OpenSwiftUIHostedPreviewRepresentable: NSViewRepresentable {
    let session: ChronoArchiveSession
    let configuration: ChronoRenderConfiguration

    func makeNSView(context: Context) -> NSView {
        session.makeHostedNSView(configuration: configuration)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        session.updateHostedNSView(nsView, configuration: configuration)
    }
}

// MARK: - ArchiveStageView

struct ArchiveStageView: View {
    @Bindable var viewModel: ExplorerViewModel

    var body: some View {
        VStack(spacing: 0) {
            if let error = viewModel.loadError {
                ContentUnavailableView(
                    "Unable to Open Archive",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else if let session = viewModel.activeSession {
                archiveHeaderBar(session: session)
                Divider()
                stageCanvas(session: session)
                Divider()
                controlDeck(session: session)
            } else if let plist = viewModel.activePlistDocument {
                plistStageView(plist)
            } else if let snapImage = viewModel.activeStandaloneSnapshot {
                standaloneSnapshotStage(snapImage)
            } else {
                welcomeStage
            }

            if let banner = viewModel.statusBannerMessage {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(banner)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        viewModel.statusBannerMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.bar)
            }
        }
    }

    // MARK: - Header

    private func archiveHeaderBar(session: ChronoArchiveSession) -> some View {
        let archive = session.binaryArchive
        let aux = archive.auxiliaryData
        let size = session.defaultSize(forState: viewModel.selectedStateIndex)

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(selectedTitle(aux: aux))
                        .font(.headline)
                    if let family = archive.filenameMetrics?.family ?? aux?.widget?.familyName {
                        Text(family)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.blue.opacity(0.14), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                    Text(String(format: "%.0f×%.0f pt", size.width, size.height))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("v\(archive.metadata.majorVersion) · \(session.stateCount) states")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    if let extID = aux?.extensionBundle?.extensionBundleIdentifier ?? viewModel.selectedItem?.extensionBundleIdentifier {
                        Text(extID)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let sys = aux?.systemVersion, let sdk = sys.formattedSDK {
                        Text("SDK: \(sys.platformName) \(sdk)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()

            Picker("Mode", selection: $viewModel.renderMode) {
                Text("OpenSwiftUI 2x").tag(ExplorerViewModel.RenderMode.rasterImage)
                Text("NSHostingView").tag(ExplorerViewModel.RenderMode.liveHosting)
                if !viewModel.pairedSnapshotImages.isEmpty {
                    Text("Compare .snapshot").tag(ExplorerViewModel.RenderMode.compareSnapshot)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 280)

            Menu {
                Button("Copy State as PNG", systemImage: "doc.on.doc") {
                    viewModel.copyCurrentPNGToPasteboard()
                }
                Button("Export State as PNG…", systemImage: "square.and.arrow.up") {
                    viewModel.exportCurrentPNG()
                }
                Divider()
                Button("Reveal Archive in Finder", systemImage: "folder") {
                    viewModel.revealSelectedInFinder()
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Canvas

    private func stageCanvas(session: ChronoArchiveSession) -> some View {
        let size = session.defaultSize(forState: viewModel.selectedStateIndex)
        let radius = viewModel.activeCornerRadius
        let diag = session.diagnostics(forState: viewModel.selectedStateIndex)

        return ZStack {
            stageBackdrop

            ScrollView([.horizontal, .vertical]) {
                VStack(spacing: 18) {
                    if let decodeError = diag.decodeError {
                        Label("Decode Error: \(decodeError)", systemImage: "exclamationmark.octagon.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .padding(10)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }

                    HStack(spacing: 32) {
                        VStack(spacing: 10) {
                            if viewModel.renderMode == .compareSnapshot {
                                Text("OpenSwiftUI (_ArchivedView)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 3)
                                    .background(.black.opacity(0.35), in: Capsule())
                            }

                            renderedWidgetCard(session: session, size: size, cornerRadius: radius)
                        }

                        if viewModel.renderMode == .compareSnapshot,
                           !viewModel.pairedSnapshotImages.isEmpty {
                            let snaps = viewModel.pairedSnapshotImages
                            let idx = min(viewModel.selectedPairedSnapshotIndex, snaps.count - 1)
                            let paired = snaps[max(0, idx)]

                            VStack(spacing: 10) {
                                HStack(spacing: 6) {
                                    Text("Cached SpringBoard .snapshot (ATX)")
                                        .font(.caption.weight(.semibold))
                                    if snaps.count > 1 {
                                        Picker("", selection: $viewModel.selectedPairedSnapshotIndex) {
                                            ForEach(snaps.indices, id: \.self) { i in
                                                Text(snaps[i].url.deletingPathExtension().lastPathComponent.suffix(24))
                                                    .tag(i)
                                            }
                                        }
                                        .labelsHidden()
                                        .controlSize(.mini)
                                        .frame(width: 120)
                                    }
                                }
                                .foregroundStyle(.white.opacity(0.88))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.35), in: Capsule())

                                Image(nsImage: paired.image)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: size.width, height: size.height)
                                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                                    .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
                                    .scaleEffect(viewModel.zoomScale)
                                    .frame(
                                        width: size.width * viewModel.zoomScale,
                                        height: size.height * viewModel.zoomScale
                                    )
                            }
                        }
                    }
                    .padding(44)
                }
                .frame(minWidth: 420, minHeight: 320)
            }

            // Floating canvas toolbar (bottom-right)
            VStack {
                Spacer()
                HStack(spacing: 10) {
                    Picker("Backdrop", selection: $viewModel.backdropStyle) {
                        ForEach(ExplorerViewModel.BackdropStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 96)

                    Divider().frame(height: 14)

                    Toggle("Platter", isOn: $viewModel.showSystemPlatter)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.caption)
                        .help("Show iOS system widget card platter behind transparent/removable backgrounds")

                    Toggle("Squircle", isOn: $viewModel.clipToCornerRadius)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.caption)

                    Toggle("Bounds", isOn: $viewModel.showWireframeBounds)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.caption)

                    Divider().frame(height: 14)

                    Button {
                        viewModel.zoomScale = max(0.5, viewModel.zoomScale - 0.25)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.borderless)

                    Text("\(Int(viewModel.zoomScale * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 40)
                        .onTapGesture {
                            viewModel.zoomScale = 1.0
                        }

                    Button {
                        viewModel.zoomScale = min(3.0, viewModel.zoomScale + 0.25)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func renderedWidgetCard(
        session: ChronoArchiveSession,
        size: CGSize,
        cornerRadius: CGFloat
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let externalLeaves = viewModel.activeExternalLeafFactories
        let hasDrawables = viewModel.activeStateHasDrawablePrimitives

        ZStack {
            if viewModel.showSystemPlatter {
                systemPlatterColor
            }

            if !externalLeaves.isEmpty && !hasDrawables {
                externalLeafDiagnosticCard(factories: externalLeaves)
            } else if viewModel.renderMode == .liveHosting {
                OpenSwiftUIHostedPreviewRepresentable(
                    session: session,
                    configuration: viewModel.currentRenderConfiguration
                )
            } else {
                if let img = viewModel.currentRasterImage {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                } else {
                    ZStack {
                        Color.black.opacity(0.2)
                        Text(viewModel.currentRasterError ?? "Rendering…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay {
            if viewModel.showWireframeBounds {
                shape.strokeBorder(.cyan, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            } else {
                shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .scaleEffect(viewModel.zoomScale)
        .frame(
            width: size.width * viewModel.zoomScale,
            height: size.height * viewModel.zoomScale
        )
    }

    private var systemPlatterColor: Color {
        if viewModel.isCurrentStateVibrantOrAccessory {
            return Color(white: 0.14)
        }
        return viewModel.effectiveIsDarkAppearance
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : Color.white
    }

    private func externalLeafDiagnosticCard(factories: [String]) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "puzzlepiece.extension.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            Text("External Framework View")
                .font(.caption.weight(.semibold))
                .foregroundStyle(viewModel.effectiveIsDarkAppearance ? .white : .primary)
            Text(factories.joined(separator: "\n"))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Button("Inspect Payload") {
                viewModel.jumpToAttachment(0)
            }
            .controlSize(.mini)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var stageBackdrop: some View {
        switch viewModel.backdropStyle {
        case .slate:
            LinearGradient(
                colors: [Color(white: 0.17), Color(white: 0.11)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .wallpaperLight:
            LinearGradient(
                colors: [
                    Color(red: 0.72, green: 0.85, blue: 0.98),
                    Color(red: 0.88, green: 0.82, blue: 0.95),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .wallpaperDark:
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.09, blue: 0.20),
                    Color(red: 0.16, green: 0.08, blue: 0.24),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .checkerboard:
            Canvas { context, size in
                let tile: CGFloat = 16
                let light = Color(white: 0.24)
                let dark = Color(white: 0.18)
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(dark))
                let cols = Int(ceil(size.width / tile))
                let rows = Int(ceil(size.height / tile))
                for r in 0..<rows {
                    for c in 0..<cols where (r + c).isMultiple(of: 2) {
                        let rect = CGRect(x: CGFloat(c) * tile, y: CGFloat(r) * tile, width: tile, height: tile)
                        context.fill(Path(rect), with: .color(light))
                    }
                }
            }
        }
    }

    // MARK: - Control Deck

    private func controlDeck(session: ChronoArchiveSession) -> some View {
        let aux = session.binaryArchive.auxiliaryData
        let entries = aux?.entries ?? []
        let multiAxes = aux?.multiValuedAxes ?? []
        let coord = aux?.stateCoordinates[safe: viewModel.selectedStateIndex]

        return VStack(alignment: .leading, spacing: 10) {
            // Row 1: State & Timeline Scrubber
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Button {
                        viewModel.stepState(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(session.stateCount <= 1)

                    Text("State #\(viewModel.selectedStateIndex) / \(max(0, session.stateCount - 1))")
                        .font(.callout.monospacedDigit().weight(.semibold))
                        .frame(minWidth: 105)

                    Button {
                        viewModel.stepState(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(session.stateCount <= 1)
                }

                if entries.count > 1 {
                    Divider().frame(height: 18)
                    Label("Timeline Entry:", systemImage: "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Slider(
                        value: Binding(
                            get: { Double(viewModel.selectedEntryIndex) },
                            set: { viewModel.selectEntry(Int($0.rounded())) }
                        ),
                        in: 0...Double(entries.count - 1),
                        step: 1
                    )
                    .frame(maxWidth: 220)

                    if entries.indices.contains(viewModel.selectedEntryIndex) {
                        Text(entries[viewModel.selectedEntryIndex].formattedDate)
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                } else if let firstEntry = entries.first {
                    Text(firstEntry.formattedDate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let summary = coord?.summaryLabel {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Row 2: Archived Environment Matrix Axes + Live Host Overrides
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(multiAxes) { axis in
                        HStack(spacing: 6) {
                            Text(axis.friendlyName + ":")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            if axis.values.count <= 3 {
                                Picker(axis.friendlyName, selection: Binding(
                                    get: { viewModel.selectedAxisIndices[axis.key] ?? 0 },
                                    set: { viewModel.selectAxisValue(key: axis.key, valueIndex: $0) }
                                )) {
                                    ForEach(axis.displayValues.indices, id: \.self) { idx in
                                        Text(axis.displayValues[idx]).tag(idx)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .controlSize(.small)
                            } else {
                                Picker(axis.friendlyName, selection: Binding(
                                    get: { viewModel.selectedAxisIndices[axis.key] ?? 0 },
                                    set: { viewModel.selectAxisValue(key: axis.key, valueIndex: $0) }
                                )) {
                                    ForEach(axis.displayValues.indices, id: \.self) { idx in
                                        Text(axis.displayValues[idx]).tag(idx)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                            }
                        }
                    }

                    if !multiAxes.isEmpty {
                        Divider().frame(height: 16)
                    }

                    Toggle("Hide Tagged BG", isOn: Binding(
                        get: { viewModel.hideRemovableBackground },
                        set: {
                            viewModel.hideRemovableBackground = $0
                            viewModel.refreshRasterPreview()
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.caption)

                    Toggle("Privacy Redact", isOn: Binding(
                        get: { viewModel.forcePrivacyRedacted },
                        set: {
                            viewModel.forcePrivacyRedacted = $0
                            viewModel.refreshRasterPreview()
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.caption)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Other Payload Views

    private func plistStageView(_ plist: PlistValue) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(viewModel.selectedItem?.fileURL.lastPathComponent ?? "Decoded Property List", systemImage: "doc.text.magnifyingglass")
                    .font(.headline)
                Spacer()
                Button("Reveal in Finder") {
                    viewModel.revealSelectedInFinder()
                }
                .controlSize(.small)
            }
            .padding(12)
            .background(.bar)
            Divider()
            ScrollView {
                Text(plist.prettyPrinted())
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        }
    }

    private func standaloneSnapshotStage(_ image: NSImage) -> some View {
        let info = viewModel.activeStandaloneSnapshotInfo
        let radius = viewModel.activeCornerRadius
        return VStack(spacing: 0) {
            HStack {
                Label(viewModel.selectedItem?.fileURL.lastPathComponent ?? "Snapshot Bitmap", systemImage: "photo")
                    .font(.headline)
                if let info {
                    Text("\(info.pixelWidth)×\(info.pixelHeight) px · \(info.utType ?? "ATX")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Reveal in Finder") {
                    viewModel.revealSelectedInFinder()
                }
                .controlSize(.small)
            }
            .padding(12)
            .background(.bar)
            Divider()
            ZStack {
                stageBackdrop
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 420, maxHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .shadow(radius: 18)
                    .padding(36)
            }
        }
    }

    private var welcomeStage: some View {
        ContentUnavailableView {
            Label("Chrono Explorer", systemImage: "clock.badge.magnifyingglass")
        } description: {
            Text("Select a Simulator widget archive from the sidebar, drop a .chrono-timeline file anywhere in the window, or synthesize a live OpenSwiftUI Widget Archive.")
        } actions: {
            HStack(spacing: 12) {
                Button("Open Archive or Folder…") {
                    viewModel.presentOpenPanel()
                }
                .buttonStyle(.borderedProminent)

                Button("Generate OpenSwiftUI Sample") {
                    viewModel.generateAndOpenSampleArchive()
                }
            }
        }
    }

    private func selectedTitle(aux: ChronoAuxiliaryData?) -> String {
        if let disp = viewModel.selectedItem?.displayName, !disp.isEmpty {
            return disp
        }
        if let kind = aux?.widget?.kind, !kind.isEmpty {
            return kind
        }
        return viewModel.selectedItem?.widgetKind ?? "Archived View"
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
