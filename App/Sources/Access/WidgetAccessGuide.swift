import AppKit
import ChronoWidgetAccess
import SwiftUI

/// A separate floating window keeps the drag source available while System
/// Settings is frontmost. No Accessibility or screen-recording access is used.
@MainActor
@Observable
final class WidgetAccessGuide: NSObject, NSWindowDelegate {
    private(set) var checking = false
    private(set) var message = ""
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var completion: (() -> Void)?
    @ObservationIgnored private var didOpenSettings = false

    func show(file: URL?, onSuccess: @escaping () -> Void) {
        panel?.close()
        self.file = file
        completion = onSuccess
        message = ""
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Widget Access"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        let view = NSHostingView(rootView: AccessInstructions(guide: self, reader: WidgetReaderApp.url))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        if let screen = (NSApp.mainWindow?.screen ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - panel.frame.width - 20, y: screen.midY - panel.frame.height / 2))
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        checkTask?.cancel()
        checkTask = nil
        checking = false
        didOpenSettings = false
        completion = nil
        panel?.contentView = nil
        panel = nil
    }

    func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
        didOpenSettings = NSWorkspace.shared.open(url)
        if !didOpenSettings {
            message = "Go to System Settings → Privacy & Security → Full Disk Access."
        }
    }

    func returnedToApp() {
        if didOpenSettings && !checking { check() }
    }

    func check(afterDrop: Bool = false) {
        guard panel != nil else { return }
        checkTask?.cancel()
        checking = true
        message = afterDrop ? "Waiting for macOS to allow access…" : "Checking widget access…"
        checkTask = Task {
            do {
                // Wait for authentication after a drop. Don't launch the Reader
                // before the first drag or keep polling after the panel closes.
                for attempt in 0..<(afterDrop ? 15 : 1) {
                    if afterDrop { try await Task.sleep(for: .seconds(attempt == 0 ? 1 : 2)) }
                    try Task.checkCancellation()
                    let result = try await WidgetReaderApp.send(.check(file))
                    try Task.checkCancellation()
                    switch result {
                    case .accessible:
                        completion?()
                        panel?.close()
                        return
                    case .denied:
                        message = "Still blocked. Look for “ChronoExplorer Reader” in the list and turn it on."
                        continue
                    case .unavailable(let reason):
                        message = "Couldn’t check this widget. \(reason)"
                        checking = false
                        return
                    default:
                        throw CocoaError(.fileReadCorruptFile)
                    }
                }
                message = "Access is still blocked. Turn on ChronoExplorer Reader, then check again."
            } catch {
                guard !Task.isCancelled else { return }
                message = "Reader couldn’t connect. \(error.localizedDescription)"
            }
            checking = false
        }
    }
}

private struct AccessInstructions: View {
    let guide: WidgetAccessGuide
    let reader: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Full Disk Access", systemImage: "lock.shield")
                .font(.title2.bold())
            if let reader {
                Text("macOS grants broad disk access. This optional Reader only reads widget archives and their index on this Mac, then quits.")
                    .foregroundStyle(.secondary)
                Button("Open Full Disk Access", systemImage: "arrow.up.forward.app") { guide.openSettings() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Text("Drag the app below into the list in System Settings and turn it on.")
                ReaderDragRow(url: reader) { guide.check(afterDrop: true) }
                Text("Look for “ChronoExplorer Reader” with the blue clock icon. Keep ChronoExplorer open.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Divider()
                HStack(spacing: 8) {
                    if guide.checking { ProgressView().controlSize(.small) }
                    Text(guide.message.isEmpty ? "After a drop, ChronoExplorer checks access and retries automatically." : guide.message)
                        .foregroundStyle(.secondary)
                        .font(.callout)
                        .lineLimit(3, reservesSpace: true)
                        .help(guide.message)
                }
                HStack {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([reader])
                    }
                    Spacer()
                    Button("Check Again") { guide.check() }
                }
            } else {
                Text("Keep ChronoExplorer Reader.app in the same folder as ChronoExplorer.app. Build both with Scripts/build-app.sh, or open an exported archive.")
                    .textSelection(.enabled)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 344, alignment: .leading)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guide.returnedToApp()
        }
    }
}

private struct ReaderDragRow: View {
    let url: URL
    let onDrop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text("ChronoExplorer Reader").fontWeight(.medium)
                Text("Drag to Full Disk Access").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "hand.draw").foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .overlay { DragSource(url: url, onDrop: onDrop) }
        .accessibilityElement(children: .combine)
        .accessibilityHint("You can also show the Reader in Finder and use the Add button in System Settings.")
    }
}

/// System Settings expects a file URL on the dragging pasteboard. Don't move
/// the embedded app, and don't accept a drop back into the Explorer window.
private struct DragSource: NSViewRepresentable {
    let url: URL
    let onDrop: () -> Void

    func makeNSView(context: Context) -> DragView {
        DragView(frame: .zero)
    }

    func updateNSView(_ view: DragView, context: Context) {
        view.url = url
        view.onDrop = onDrop
    }

    final class DragView: NSView, NSDraggingSource {
        var url: URL?
        var onDrop: (() -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard let url else { return }
            let point = convert(event.locationInWindow, from: nil)
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(
                NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48),
                contents: NSWorkspace.shared.icon(forFile: url.path)
            )
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .link, .generic] : []
        }

        func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
            if !operation.isEmpty { onDrop?() }
        }
    }
}
