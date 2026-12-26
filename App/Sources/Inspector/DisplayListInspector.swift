import ChronoExplorerCore
import SwiftUI

struct DisplayListInspector: View {
    let archive: StageModel.LoadedArchive
    let stateIndex: Int
    let showAttachment: (Int) -> Void

    var body: some View {
        if let state = archive.binary.inspectedStates[stateIndex] {
            List(state.rootNodes, children: \.optionalChildren) { node in
                row(node)
            }
        } else {
            ContentUnavailableView("No Display List", systemImage: "list.bullet.indent")
        }
    }

    private func row(_ node: DisplayListNode) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title)
                    .fontWeight(node.kind == .content ? .regular : .medium)
                if let subtitle = node.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let frame = node.formattedFrame {
                    Text(frame)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let index = node.attachmentIndex {
                Button("#\(index)") { showAttachment(index) }
                    .buttonStyle(.link)
                    .help("Show attachment \(index)")
            }
        }
        .font(.callout)
    }
}

extension DisplayListNode {
    fileprivate var optionalChildren: [DisplayListNode]? {
        children.isEmpty ? nil : children
    }
}
