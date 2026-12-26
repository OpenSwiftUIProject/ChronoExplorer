import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import SwiftUI

// MARK: - MatrixCanvas

/// Contact sheet rendering key timeline entry × environment permutations (or all Live Activity surfaces) side by side.
struct MatrixCanvas: View {
    let model: ExplorerModel
    @Bindable var stage: StageModel
    let archive: StageModel.LoadedArchive

    var body: some View {
        ZStack {
            StageBackdrop(style: stage.options.backdrop)

            if let matrix = stage.matrixReport {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerBar(matrix)

                        if let leading = matrix.variants.first(where: { $0.liveActivitySurface == .dynamicIslandCompactLeading }),
                           let trailing = matrix.variants.first(where: { $0.liveActivitySurface == .dynamicIslandCompactTrailing }) {
                            CompositeDynamicIslandBanner(
                                leading: leading,
                                trailing: trailing,
                                minimal: matrix.variants.first(where: { $0.liveActivitySurface == .dynamicIslandMinimal }),
                                select: { stage.selectMatrixVariant($0) }
                            )
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 270, maximum: 420), spacing: 16)],
                            spacing: 16
                        ) {
                            ForEach(matrix.variants) { variant in
                                MatrixVariantCard(variant: variant) {
                                    stage.selectMatrixVariant(variant)
                                }
                            }
                        }
                    }
                    .padding(24)
                }
            } else if let error = stage.matrixError {
                ContentUnavailableView(
                    "Matrix Couldn’t Be Rendered",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else {
                ProgressView("Rendering matrix variants…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            stage.refreshMatrixIfNeeded()
        }
    }

    private func headerBar(_ matrix: ChronoMatrixReport) -> some View {
        HStack(spacing: 12) {
            Label(
                "\(matrix.variants.count) variants rendered in \(String(format: "%.1f ms", matrix.totalDurationMs))",
                systemImage: "square.grid.2x2"
            )
            .font(.callout.monospacedDigit().weight(.medium))

            Text("Click any card to inspect live")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Export PNGs…", systemImage: "folder") {
                model.exportMatrixImages()
            }
            .controlSize(.small)

            Button("HTML QA Report…", systemImage: "doc.richtext") {
                model.exportHTMLReport()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct CompositeDynamicIslandBanner: View {
    let leading: ChronoMatrixVariant
    let trailing: ChronoMatrixVariant
    let minimal: ChronoMatrixVariant?
    let select: (ChronoMatrixVariant) -> Void

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Dynamic Island Compact Pill", systemImage: "iphone.gen3")
                    .font(.callout.weight(.medium))
                Text("Composite Compact Leading + TrueDepth Cutout + Compact Trailing")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                Image(nsImage: NSImage(cgImage: leading.bitmap.cgImage, size: leading.pointSize))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: leading.pointSize.width, height: leading.pointSize.height)
                    .clipShape(Capsule())
                    .onTapGesture { select(leading) }

                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(white: 0.10))
                        .frame(width: 11, height: 11)
                    Circle()
                        .fill(Color(red: 0.08, green: 0.11, blue: 0.22))
                        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                        .frame(width: 13, height: 13)
                }
                .padding(.horizontal, 16)

                Image(nsImage: NSImage(cgImage: trailing.bitmap.cgImage, size: trailing.pointSize))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: trailing.pointSize.width, height: trailing.pointSize.height)
                    .clipShape(Capsule())
                    .onTapGesture { select(trailing) }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.black, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.28), radius: 10, y: 4)

            if let minimal {
                Image(nsImage: NSImage(cgImage: minimal.bitmap.cgImage, size: minimal.pointSize))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: minimal.pointSize.width, height: minimal.pointSize.height)
                    .padding(4)
                    .background(Color.black, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                    .onTapGesture { select(minimal) }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct MatrixVariantCard: View {
    let variant: ChronoMatrixVariant
    let action: () -> Void

    var body: some View {
        let image = NSImage(cgImage: variant.bitmap.cgImage, size: variant.pointSize)
        let scale = min(1.0, 240.0 / max(1.0, variant.pointSize.width))
        let width = variant.pointSize.width * scale
        let height = variant.pointSize.height * scale
        let radius = variant.cornerRadius * scale

        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(variant.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text(String(format: "%.1f ms", variant.renderDurationMs))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Text(variant.subtitle)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))

                    if variant.isDynamicIsland {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: width, height: height)
                            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.black, in: RoundedRectangle(cornerRadius: radius + 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: radius + 8, style: .continuous)
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.24), radius: 8, y: 3)
                    } else {
                        let platterColor: Color = variant.configuration.hideRemovableBackground
                            ? .clear
                            : (variant.configuration.isDarkAppearance
                                ? Color(red: 0.11, green: 0.12, blue: 0.15)
                                : .white)
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: width, height: height)
                            .background(platterColor)
                            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                            )
                            .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                    }
                }
                .frame(height: 152)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
