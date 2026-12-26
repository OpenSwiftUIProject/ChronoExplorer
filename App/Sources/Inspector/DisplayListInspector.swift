import ChronoExplorerCore
import SwiftUI

struct DisplayListInspector: View {
    @Bindable var stage: StageModel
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
        let isSelected = (stage.selectedHitRegionID == node.id)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(node.title)
                        .fontWeight(isSelected ? .semibold : (node.kind == .content ? .regular : .medium))
                        .foregroundStyle(isSelected ? .orange : .primary)
                    if isSelected {
                        Text("Selected")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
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
        .contentShape(Rectangle())
        .onTapGesture {
            if stage.hitRegions.contains(where: { $0.id == node.id }) {
                stage.selectedHitRegionID = node.id
                stage.options.showsHitMap = true
            }
        }
    }
}

extension DisplayListNode {
    fileprivate var optionalChildren: [DisplayListNode]? {
        children.isEmpty ? nil : children
    }
}
