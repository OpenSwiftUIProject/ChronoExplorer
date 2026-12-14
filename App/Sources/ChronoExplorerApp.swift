import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ChronoExplorerApp

@main
struct ChronoExplorerApp: App {
    @NSApplicationDelegateAdaptor(ChronoAppDelegate.self) private var appDelegate
    @State private var viewModel = ExplorerViewModel()
    @State private var showInspector = true

    var body: some Scene {
        WindowGroup("Chrono Explorer") {
            NavigationSplitView {
                SidebarBrowserView(viewModel: viewModel)
                    .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 380)
            } detail: {
                HSplitView {
                    ArchiveStageView(viewModel: viewModel)
                        .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                    if showInspector {
                        InspectorDetailView(viewModel: viewModel)
                            .frame(minWidth: 290, idealWidth: 340, maxWidth: 460, maxHeight: .infinity)
                    }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button {
                        viewModel.presentOpenPanel()
                    } label: {
                        Label("Open…", systemImage: "folder.badge.plus")
                    }
                    .help("Open archive file or Chrono folder (⌘O)")

                    Button {
                        viewModel.generateAndOpenSampleArchive()
                    } label: {
                        Label("Sample", systemImage: "wand.and.stars")
                    }
                    .help("Synthesize sample widget archive with OpenSwiftUI._ArchivedViewHost (⌘N)")

                    Button {
                        viewModel.refreshDiscovery()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .help("Rescan Simulators and macOS Chrono caches (⌘R)")
                }

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showInspector.toggle()
                    } label: {
                        Label("Inspector", systemImage: "sidebar.right")
                    }
                    .help("Toggle Inspector")
                }
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleFileDrop(providers)
            }
            .task {
                appDelegate.onOpenURLs = { urls in
                    viewModel.openURLs(urls)
                }
                viewModel.refreshDiscovery()
                let cliArgs = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-") }
                if !cliArgs.isEmpty {
                    let urls = cliArgs.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
                    viewModel.openURLs(urls)
                }
            }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Sample OpenSwiftUI Archive") {
                    viewModel.generateAndOpenSampleArchive()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("Open Archive or Folder…") {
                    viewModel.presentOpenPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Divider()

                Button("Refresh Simulator Discovery") {
                    viewModel.refreshDiscovery()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }

            CommandGroup(after: .saveItem) {
                Button("Export Current State as PNG…") {
                    viewModel.exportCurrentPNG()
                }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(viewModel.activeSession == nil)

                Button("Copy Current State as PNG") {
                    viewModel.copyCurrentPNGToPasteboard()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(viewModel.activeSession == nil)

                Button("Reveal in Finder") {
                    viewModel.revealSelectedInFinder()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(viewModel.selectedItem == nil)
            }

            CommandMenu("Archive") {
                Button("Previous State") {
                    viewModel.stepState(by: -1)
                }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(viewModel.activeSession == nil)

                Button("Next State") {
                    viewModel.stepState(by: 1)
                }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(viewModel.activeSession == nil)

                Divider()

                Button("Zoom In") {
                    viewModel.zoomScale = min(3.0, viewModel.zoomScale + 0.25)
                }
                .keyboardShortcut("+", modifiers: [.command])

                Button("Zoom Out") {
                    viewModel.zoomScale = max(0.5, viewModel.zoomScale - 0.25)
                }
                .keyboardShortcut("-", modifiers: [.command])

                Button("Actual Size (100%)") {
                    viewModel.zoomScale = 1.0
                }
                .keyboardShortcut("0", modifiers: [.command])
            }
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let direct = item as? URL {
                    url = direct
                } else {
                    url = nil
                }
                if let url {
                    Task { @MainActor in
                        viewModel.openURLs([url])
                    }
                }
            }
        }
        return handled
    }
}

// MARK: - ChronoAppDelegate

final class ChronoAppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        onOpenURLs?(urls)
    }
}
