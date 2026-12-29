import ChronoExplorerCore
import SwiftUI

struct StageView: View {
    let model: ExplorerModel

    private var stage: StageModel { model.stage }

    var body: some View {
        switch stage.content {
        case .empty:
            ContentUnavailableView {
                Label("No Archive Selected", systemImage: "clock")
            } description: {
                Text("Choose a widget or Live Activity in the sidebar, or drop a .chrono-timeline or .activity-archive file here.")
            } actions: {
                Button("Open…") { model.presentOpenPanel() }
            }
        case .archive(let archive):
            if stage.renderer == .matrix {
                MatrixCanvas(model: model, stage: stage, archive: archive)
            } else {
                VStack(spacing: 0) {
                    ArchiveCanvas(
                        stage: stage,
                        archive: archive,
                        inspectRegion: { model.inspectHitRegion($0) },
                        inspectAttachment: { index in
                            stage.attachmentIndex = index
                            model.inspectorTab = .attachments
                            model.isInspectorPresented = true
                        }
                    )
                    Divider()
                    StageControls(stage: stage, archive: archive)
                }
            }
        case .propertyList(let plist):
            ScrollView {
                Text(plist.prettyPrinted())
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        case .snapshot(let image):
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: image.size.width * stage.zoomScale, maxHeight: image.size.height * stage.zoomScale)
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(StageBackdrop(style: stage.options.backdrop))
        case .loading:
            ProgressView("Opening widget…")
        case .accessRequired:
            ContentUnavailableView {
                Label("Widget Access Required", systemImage: "lock")
            } description: {
                Text("macOS lists this widget but won’t let ChronoExplorer read its archive. Give the Reader access to open it here, or open an exported copy.")
            } actions: {
                Button("Set Up Widget Access…") { model.showWidgetAccess() }
                    .buttonStyle(.borderedProminent)
                Button("Try Again") { model.retryCurrentFile() }
                Button("Open Copy…") { model.presentOpenPanel() }
            }
        case .failed(let message):
            ContentUnavailableView(
                "This File Couldn’t Be Opened",
                systemImage: "exclamationmark.triangle",
                description: Text(message)
            )
        }
    }
}
