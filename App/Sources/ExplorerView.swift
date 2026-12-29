import SwiftUI

/// The window: sources on the left, the rendered archive in the middle, its structure on the right.
struct ExplorerView: View {
    @Bindable var model: ExplorerModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 380)
        } detail: {
            StageView(model: model)
                .navigationTitle(model.title)
                .navigationSubtitle(model.subtitle)
                .toolbar { toolbar }
        }
        .inspector(isPresented: $model.isInspectorPresented) {
            InspectorView(model: model)
                .inspectorColumnWidth(min: 290, ideal: 330, max: 480)
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls)
            return !urls.isEmpty
        }
        .sheet(isPresented: $model.isImportPresented) {
            DeviceImportView(onImport: model.showImport)
        }
        .alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let archive = model.stage.archive {
            ToolbarItem(placement: .principal) {
                Picker("Renderer", selection: $model.stage.renderer) {
                    ForEach(StageModel.Renderer.allCases) { renderer in
                        if renderer != .comparison || !archive.snapshots.isEmpty {
                            Text(renderer.rawValue).tag(renderer)
                        }
                    }
                }
                .pickerStyle(.segmented)
                .help("Live plays animations. Image rasterizes one frame. Matrix renders every key permutation. Compare shows the system’s cached snapshot.")
            }
            ToolbarItem {
                DisplayOptionsMenu(options: $model.stage.options)
            }
            ToolbarItem {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    Button("Copy Image") { model.copyImage() }
                    Button("Export Image…") { model.exportImage() }
                    Divider()
                    Button("Export Matrix Images…") { model.exportMatrixImages() }
                    Button("Export HTML QA Report…") { model.exportHTMLReport() }
                    Divider()
                    Button("Show in Finder") { model.revealFile() }
                }
            }
        }
        ToolbarItem {
            Button("Inspector", systemImage: "sidebar.trailing") {
                model.isInspectorPresented.toggle()
            }
            .help("Show or hide the inspector")
        }
    }
}

private struct DisplayOptionsMenu: View {
    @Binding var options: StageModel.DisplayOptions

    var body: some View {
        Menu("Display Options", systemImage: "slider.horizontal.3") {
            Picker("Backdrop", selection: $options.backdrop) {
                ForEach(StageModel.Backdrop.allCases) { Text($0.rawValue).tag($0) }
            }
            Divider()
            Toggle("Widget Background", isOn: $options.showsPlatter)
            Toggle("Rounded Corners", isOn: $options.clipsCorners)
            Toggle("Bounds", isOn: $options.showsBounds)
            Toggle("Hit Map Overlay", isOn: $options.showsHitMap)
            Divider()
            Toggle("Hide Removable Background", isOn: $options.hidesRemovableBackground)
            Toggle("Redact Private Content", isOn: $options.redactsPrivateContent)
        }
        .help("Change how the archive is displayed")
    }
}
