import AppKit
import SwiftUI

// MARK: - ChronoExplorerApp

@main
struct ChronoExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = ExplorerModel()

    init() {
        // AppKit would otherwise treat path arguments as open events and skip creating the window.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }

    var body: some Scene {
        Window("Chrono Explorer", id: "explorer") {
            ExplorerView(model: model)
                .task {
                    appDelegate.onOpenURLs = { model.open($0) }
                    await model.start(opening: Self.launchURLs)
                }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            ExplorerCommands(model: model)
        }
    }

    private static var launchURLs: [URL] {
        CommandLine.arguments.dropFirst()
            .filter { !$0.hasPrefix("-") }
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)? {
        didSet {
            guard let onOpenURLs, !pendingURLs.isEmpty else { return }
            onOpenURLs(pendingURLs)
            pendingURLs = []
        }
    }

    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let onOpenURLs {
            onOpenURLs(urls)
        } else {
            pendingURLs += urls
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
