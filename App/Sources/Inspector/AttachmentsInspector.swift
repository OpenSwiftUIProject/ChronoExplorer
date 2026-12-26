import AppKit
import ChronoExplorerCore
import SwiftUI

struct AttachmentsInspector: View {
    @Bindable var stage: StageModel
    let archive: StageModel.LoadedArchive
    let export: (ChronoAttachmentInfo) -> Void

    @State private var showsHex = false

    private var selected: ChronoAttachmentInfo? {
        archive.binary.attachments.first { $0.index == stage.attachmentIndex }
    }

    var body: some View {
        VSplitView {
            List(archive.binary.attachments, selection: $stage.attachmentIndex) { attachment in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("#\(attachment.index) \(attachment.kind.label)")
                            .lineLimit(1)
                        Text(Int64(attachment.size), format: .byteCount(style: .file))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: attachment.kind.symbolName)
                }
                .font(.callout)
            }
            .frame(minHeight: 160)

            Group {
                if let selected {
                    detail(selected)
                } else {
                    ContentUnavailableView("Select an Attachment", systemImage: "shippingbox")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
        }
    }

    private func detail(_ attachment: ChronoAttachmentInfo) -> some View {
        VStack(spacing: 0) {
            HStack {
                Toggle("Hex", isOn: $showsHex)
                Spacer()
                Text("Offset \(String(format: "0x%llX", attachment.offset))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button("Export…") { export(attachment) }
            }
            .controlSize(.small)
            .padding(8)
            Divider()
            ScrollView {
                if !showsHex, case .image = attachment.kind, let image = NSImage(data: attachment.data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .background(StageBackdrop(style: .checkerboard))
                        .padding(10)
                } else {
                    Text((showsHex ? nil : attachment.decodedTextPreview()) ?? attachment.hexDump(maxBytes: 2048))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
            }
        }
    }
}
