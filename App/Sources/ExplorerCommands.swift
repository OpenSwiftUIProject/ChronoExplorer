import SwiftUI

struct ExplorerCommands: Commands {
    let model: ExplorerModel

    private var stage: StageModel { model.stage }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.presentOpenPanel() }
                .keyboardShortcut("o")
            Button("Rescan Simulators") {
                Task { await model.library.scan() }
            }
            .keyboardShortcut("r")
            .disabled(model.library.isScanning)
        }

        CommandGroup(after: .saveItem) {
            Button("Export Image…") { model.exportImage() }
                .keyboardShortcut("e")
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
            Button("Zoom In") { stage.zoom(by: 1) }
                .keyboardShortcut("+")
            Button("Zoom Out") { stage.zoom(by: -1) }
                .keyboardShortcut("-")
            Button("Actual Size") { stage.zoomScale = 1 }
                .keyboardShortcut("0")
        }
    }
}
