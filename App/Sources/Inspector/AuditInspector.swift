import ChronoExplorerCore
import SwiftUI

struct AuditInspector: View {
    let model: ExplorerModel
    @Bindable var stage: StageModel
    let archive: StageModel.LoadedArchive

    private var report: ChronoArchiveAuditReport { archive.audit }

    var body: some View {
        List {
            Section {
                ForEach(report.findings) { finding in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(finding.title)
                                .fontWeight(.medium)
                            Spacer()
                            Text(finding.severity.badgeText)
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundStyle(color(for: finding.severity))
                        }
                        Text(finding.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let recommendation = finding.recommendation {
                            Text("Fix: \(recommendation)")
                                .font(.caption)
                        }
                        if finding.relatedStateIndex != nil || finding.relatedAttachmentIndex != nil {
                            HStack(spacing: 10) {
                                if let stateIndex = finding.relatedStateIndex {
                                    Button("Show State \(stateIndex + 1)") {
                                        stage.selectState(stateIndex)
                                        stage.options.showsHitMap = true
                                    }
                                    .buttonStyle(.link)
                                }
                                if let attachmentIndex = finding.relatedAttachmentIndex {
                                    Button("Attachment #\(attachmentIndex)") {
                                        stage.attachmentIndex = attachmentIndex
                                        model.inspectorTab = .attachments
                                    }
                                    .buttonStyle(.link)
                                }
                            }
                            .font(.caption)
                            .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HStack {
                    Text("Automated QA Checks (\(report.findings.count))")
                    Spacer()
                    Button("HTML Report…") { model.exportHTMLReport() }
                        .buttonStyle(.link)
                }
            }

            if !stage.hitRegions.isEmpty {
                Section("Hit Map Regions (\(stage.hitRegions.count))") {
                    ForEach(stage.hitRegions) { region in
                        Button {
                            stage.options.showsHitMap = true
                            stage.selectedHitRegionID = region.id
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(region.title)
                                        .fontWeight(stage.selectedHitRegionID == region.id ? .semibold : .regular)
                                    Spacer()
                                    Text(region.category.rawValue)
                                        .font(.caption)
                                        .foregroundStyle(region.category == .interactive ? .orange : .secondary)
                                }
                                Text(region.formattedFrame)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                if let target = region.actionTarget {
                                    Text(target)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.orange)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    private func color(for severity: ChronoAuditFinding.Severity) -> Color {
        switch severity {
        case .pass: .green
        case .info: .blue
        case .warning: .orange
        case .error: .red
        }
    }
}
