import SwiftUI

struct ExplorerCommands: Commands {
    let model: ExplorerModel

    private var stage: StageModel { model.stage }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.presentOpenPanel() }
                .keyboardShortcut("o")
            Button("Import from iPhone…") { model.isImportPresented = true }
                .disabled(!model.library.canImport || model.isImportPresented)
            Button("Widget Access…") { model.showWidgetAccess() }
            Button("Rescan Sources") {
                Task { await model.library.scan(model.library.scope) }
            }
            .keyboardShortcut("r")
            .disabled(model.library.isScanning || model.isImportPresented)
        }

        CommandGroup(after: .saveItem) {
            Button("Export Image…") { model.exportImage() }
                .keyboardShortcut("e")
                .disabled(stage.archive == nil)
            Button("Export HTML QA Report…") { model.exportHTMLReport() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(stage.archive == nil)
            Button("Copy Image") { model.copyImage() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(stage.archive == nil)
            Button("Show in Finder") { model.revealFile() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(stage.item == nil)
        }

        CommandMenu("Archive") {
            Button("Previous State") { stage.stepState(by: -1) }
                .keyboardShortcut("[")
                .disabled(!stage.hasMultipleStates)
            Button("Next State") { stage.stepState(by: 1) }
                .keyboardShortcut("]")
                .disabled(!stage.hasMultipleStates)
            Divider()
            Button(stage.renderer == .matrix ? "Exit Matrix View" : "Matrix Contact Sheet") {
                stage.renderer = (stage.renderer == .matrix) ? .live : .matrix
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(stage.archive == nil)
            Button(stage.options.showsHitMap ? "Hide Hit Map Overlay" : "Show Hit Map Overlay") {
                stage.options.showsHitMap.toggle()
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            .disabled(stage.archive == nil)
            Divider()
            Button("Zoom In") { stage.zoom(by: 1) }
                .keyboardShortcut("+")
            Button("Zoom Out") { stage.zoom(by: -1) }
                .keyboardShortcut("-")
            Button("Actual Size") { stage.zoomScale = 1 }
                .keyboardShortcut("0")
        }
    }
}
