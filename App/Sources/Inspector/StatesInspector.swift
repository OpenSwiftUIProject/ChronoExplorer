import ChronoExplorerCore
import SwiftUI

struct StatesInspector: View {
    let stage: StageModel
    let archive: StageModel.LoadedArchive

    var body: some View {
        List(selection: Binding(
            get: { stage.stateIndex },
            set: { if let index = $0 { stage.selectState(index) } }
        )) {
            Section("States") {
                ForEach(0..<archive.binary.stateCount, id: \.self) { index in
                    LabeledContent {
                        Text("#\(archive.binary.metadata.stateAttachments[index])")
                            .help("State attachment")
                    } label: {
                        Text(archive.name(ofState: index))
                    }
                    .tag(index)
                }
            }
            Section("Selected State") {
                let diagnostics = archive.session.diagnostics(forState: stage.stateIndex)
                let metadata = metadata(for: stage.stateIndex)
                let size = archive.session.defaultSize(forState: stage.stateIndex)
                LabeledContent("Size", value: String(format: "%.0f × %.0f pt", size.width, size.height))
                LabeledContent("Corner radius", value: String(format: "%.1f pt", archive.session.defaultCornerRadius(forState: stage.stateIndex)))
                LabeledContent("Interactive", value: yesNo(
                    diagnostics.containsInteractiveControls
                        || metadata?.containsInteractiveControls == true
                        || stage.hitRegions.contains { $0.category == .interactive }
                ))
                LabeledContent("Private content", value: yesNo(
                    diagnostics.containsPrivacySensitive || metadata?.containsPrivacyRedactions == true
                ))
                LabeledContent("Foreground layers", value: yesNo(
                    diagnostics.containsForegroundLayers || metadata?.supportsForeground == true
                ))
                if let url = metadata?.url {
                    LabeledContent("URL", value: url)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if let live = archive.auxiliary?.liveActivity {
                Section("Live Activity") {
                    LabeledContent("Payload ID", value: live.payloadID)
                    if let surface = stage.liveActivitySurface {
                        LabeledContent("Surface", value: surface.surface.displayName)
                    }
                    LabeledContent(
                        "Dynamic Island",
                        value: live.hasDynamicIsland ? "Configured (state \(live.startViewIndexForJindo + 1))" : "None"
                    )
                    LabeledContent("Alerting", value: yesNo(live.isAlerting))
                    if let activityID = live.activityID {
                        LabeledContent("Activity ID", value: activityID)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if let url = live.jindoWidgetURL {
                        LabeledContent("Jindo URL", value: url)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            Section("Archive") {
                LabeledContent("File size", value: Int64(archive.binary.fileSize), format: .byteCount(style: .file))
                LabeledContent("Version", value: "\(archive.binary.metadata.majorVersion)")
                LabeledContent("Unique states", value: "\(archive.binary.uniqueStateAttachmentCount)")
                LabeledContent("Attachments", value: "\(archive.binary.attachments.count)")
                if let system = archive.auxiliary?.systemVersion, let sdk = system.formattedSDK {
                    LabeledContent("SDK", value: "\(system.platformName) \(sdk)")
                }
                if let bundleID = archive.auxiliary?.extensionBundle?.extensionBundleIdentifier {
                    LabeledContent("Extension", value: bundleID)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                LabeledContent("ID", value: archive.binary.metadata.archiveID.uuidString)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !archive.binary.allFactoryIDs.isEmpty {
                Section("View Factories") {
                    ForEach(archive.binary.allFactoryIDs, id: \.self) { Text($0) }
                }
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    private func metadata(for index: Int) -> ChronoAuxiliaryData.StateViewMetadata? {
        guard let metadata = archive.auxiliary?.viewMetadata, metadata.indices.contains(index) else { return nil }
        return metadata[index]
    }

    private func yesNo(_ value: Bool) -> String { value ? "Yes" : "No" }
}
