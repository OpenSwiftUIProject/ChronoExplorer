import AppKit
import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer
import ImageIO
import SwiftUI

// MARK: - InspectorDetailView

struct InspectorDetailView: View {
    @Bindable var viewModel: ExplorerViewModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $viewModel.inspectorTab) {
                ForEach(ExplorerViewModel.InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .padding(10)

            Divider()

            switch viewModel.inspectorTab {
            case .overview:
                overviewTab
            case .displayList:
                displayListTab
            case .attachments:
                attachmentsTab
            case .database:
                databaseTab
            }
        }
    }

    // MARK: - Tab 1: Overview & State Matrix

    @ViewBuilder
    private var overviewTab: some View {
        if let session = viewModel.activeSession {
            let archive = session.binaryArchive
            let aux = archive.auxiliaryData
            let diag = session.diagnostics(forState: viewModel.selectedStateIndex)
            let stateMeta = aux?.viewMetadata.indices.contains(viewModel.selectedStateIndex) == true
                ? aux?.viewMetadata[viewModel.selectedStateIndex]
                : nil

            List {
                Section("Active State #\(viewModel.selectedStateIndex)") {
                    labeledRow("Attachment", "#\(archive.metadata.stateAttachments[viewModel.selectedStateIndex])")
                    labeledRow("Point Size", String(format: "%.1f × %.1f pt", diag.resolvedSize.width, diag.resolvedSize.height))
                    labeledRow("Interactive Controls", (diag.containsInteractiveControls || stateMeta?.containsInteractiveControls == true) ? "Yes" : "No")
                    labeledRow("Privacy Sensitive", (diag.containsPrivacySensitive || stateMeta?.containsPrivacyRedactions == true) ? "Yes" : "No")
                    labeledRow("Foreground Layers", (diag.containsForegroundLayers || stateMeta?.supportsForeground == true) ? "Yes" : "No")
                    if let url = stateMeta?.url {
                        labeledRow("Widget URL", url)
                    }
                }

                Section("Container Summary") {
                    labeledRow("Archive UUID", archive.metadata.archiveID.uuidString)
                    labeledRow("File Size", ByteCountFormatter.string(fromByteCount: Int64(archive.fileSize), countStyle: .file))
                    labeledRow("Major Version", "\(archive.metadata.majorVersion)")
                    labeledRow("States / Unique", "\(archive.stateCount) / \(archive.uniqueStateAttachmentCount)")
                    labeledRow("Attachments", "\(archive.attachments.count)")
                    if let lang = archive.metadata.preferredBundleLanguage {
                        labeledRow("Bundle Locale", lang)
                    }
                    if !archive.allFactoryIDs.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Archivable Factories")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(archive.allFactoryIDs, id: \.self) { fid in
                                Text(fid)
                                    .font(.system(.caption2, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                Section("All States (\(archive.stateCount))") {
                    ForEach(0..<archive.stateCount, id: \.self) { idx in
                        let coord = aux?.stateCoordinates.indices.contains(idx) == true ? aux?.stateCoordinates[idx] : nil
                        let attIdx = archive.metadata.stateAttachments[idx]
                        let isSelected = (idx == viewModel.selectedStateIndex)

                        Button {
                            viewModel.selectState(idx)
                        } label: {
                            HStack(spacing: 8) {
                                Text(String(format: "#%02d", idx))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(isSelected ? .blue : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(coord?.summaryLabel ?? "State #\(idx)")
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("Attachment #\(attIdx)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.blue)
                                        .font(.caption)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.inset)
        } else {
            ContentUnavailableView("No Archive Loaded", systemImage: "info.circle")
        }
    }

    // MARK: - Tab 2: DisplayList AST

    @ViewBuilder
    private var displayListTab: some View {
        if let archive = viewModel.activeSession?.binaryArchive,
           let inspected = archive.inspectedStates[viewModel.selectedStateIndex] {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("State #\(viewModel.selectedStateIndex) · \(inspected.totalNodeCount) nodes")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.0f×%.0f pt", inspected.size.width, inspected.size.height))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)

                Divider()

                List {
                    OutlineGroup(inspected.rootNodes, children: \.optionalChildren) { node in
                        displayListNodeRow(node)
                    }
                }
                .listStyle(.inset)
            }
        } else {
            ContentUnavailableView("No DisplayList Selected", systemImage: "list.bullet.indent")
        }
    }

    private func displayListNodeRow(_ node: DisplayListNode) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: node.kind == .content ? "cube.fill" : "sparkles.rectangle.stack")
                    .font(.caption2)
                    .foregroundStyle(node.kind == .content ? .teal : .purple)
                Text(node.title)
                    .font(.caption.weight(.semibold))
                if let attIdx = node.attachmentIndex {
                    Button("att#\(attIdx)") {
                        viewModel.jumpToAttachment(attIdx)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            if let sub = node.subtitle {
                Text(sub)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let frame = node.formattedFrame {
                Text("frame \(frame)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 1)
    }

    // MARK: - Tab 3: Attachments

    @ViewBuilder
    private var attachmentsTab: some View {
        if let archive = viewModel.activeSession?.binaryArchive {
            VSplitView {
                List(archive.attachments, selection: $viewModel.selectedAttachmentIndex) { att in
                    HStack(spacing: 8) {
                        Image(systemName: att.kind.symbolName)
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("#\(att.index) · \(att.kind.label)")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Text(String(format: "0x%06llX · %llu B", att.offset, att.size))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(Optional(att.index))
                }
                .listStyle(.inset)
                .frame(minHeight: 160)

                if let idx = viewModel.selectedAttachmentIndex,
                   archive.attachments.indices.contains(idx) {
                    attachmentDetailPane(archive.attachments[idx])
                        .frame(minHeight: 180)
                } else {
                    Text("Select an attachment above to inspect its decoded contents or hex dump.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            ContentUnavailableView("No Attachments", systemImage: "shippingbox")
        }
    }

    private func attachmentDetailPane(_ att: ChronoAttachmentInfo) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Attachment #\(att.index) (\(att.size) B)")
                    .font(.caption.weight(.semibold))
                Spacer()
                Toggle("Hex", isOn: $viewModel.showAttachmentHex)
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.caption)
                Button("Export…") {
                    viewModel.exportAttachment(att)
                }
                .controlSize(.mini)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.bar)

            Divider()

            ScrollView {
                if !viewModel.showAttachmentHex,
                   case .image = att.kind,
                   let nsImg = NSImage(data: att.data) {
                    VStack(spacing: 10) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: 220)
                            .padding(12)
                        Text(att.kind.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    let content = (!viewModel.showAttachmentHex ? att.decodedTextPreview() : nil)
                        ?? att.hexDump(maxBytes: 2048)
                    Text(content)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
            }
        }
    }

    // MARK: - Tab 4: SQLite Chrono DB

    @ViewBuilder
    private var databaseTab: some View {
        if let db = viewModel.activeDatabaseSummary {
            List {
                Section("Database Summary") {
                    labeledRow("File", db.databaseURL.lastPathComponent)
                    labeledRow("Extensions", "\(db.extensions.count)")
                    labeledRow("Descriptors", "\(db.descriptors.count)")
                    labeledRow("Configured Widgets", "\(db.configuredWidgets.count)")
                    labeledRow("Host Configs", "\(db.hostConfigCount)")
                    labeledRow("Push Subscriptions", "\(db.pushSubscriptionCount)")
                }

                Section("Descriptors (\(db.descriptors.count))") {
                    ForEach(db.descriptors) { desc in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(desc.displayName ?? desc.kind ?? "(untitled)")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text(desc.descriptorTypeName)
                                    .font(.caption2)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                            if let kind = desc.kind {
                                Text("kind: \(kind)")
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Text(desc.cleanBundleIdentifier)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            if let details = desc.widgetDescription, !details.isEmpty {
                                Text(details)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .listStyle(.inset)
        } else {
            ContentUnavailableView(
                "No chrono.sql Loaded",
                systemImage: "cylinder.split.1x2",
                description: Text("Select a Simulator widget or open a chrono.sql database file.")
            )
        }
    }

    private func labeledRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

extension DisplayListNode {
    fileprivate var optionalChildren: [DisplayListNode]? {
        children.isEmpty ? nil : children
    }
}
