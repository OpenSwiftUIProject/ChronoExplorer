import SwiftUI

struct InspectorView: View {
    @Bindable var model: ExplorerModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $model.inspectorTab) {
                ForEach(ExplorerModel.InspectorTab.allCases) { tab in
                    Text(label(for: tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .padding(10)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func label(for tab: ExplorerModel.InspectorTab) -> String {
        if tab == .audit, let count = model.stage.archive?.audit.warningOrErrorCount, count > 0 {
            return "Audit (\(count))"
        }
        return tab.rawValue
    }

    @ViewBuilder
    private var content: some View {
        if model.inspectorTab == .database {
            DatabaseInspector(database: model.database)
        } else if let archive = model.stage.archive {
            switch model.inspectorTab {
            case .states, .database:
                StatesInspector(stage: model.stage, archive: archive)
            case .audit:
                AuditInspector(model: model, stage: model.stage, archive: archive)
            case .displayList:
                DisplayListInspector(stage: model.stage, archive: archive, stateIndex: model.stage.stateIndex) { index in
                    model.stage.attachmentIndex = index
                    model.inspectorTab = .attachments
                }
            case .attachments:
                AttachmentsInspector(stage: model.stage, archive: archive) { model.export($0) }
            }
        } else {
            ContentUnavailableView("No Archive Selected", systemImage: "info.circle")
        }
    }
}
