import CoreGraphics
import Foundation

// MARK: - ChronoHitRegion

public struct ChronoHitRegion: Sendable, Equatable, Codable, Identifiable {
    public enum Category: String, Sendable, Equatable, Codable {
        case interactive = "interactive"
        case animation = "animation"
        case drawing = "drawing"
        case text = "text"
        case image = "image"
        case shape = "shape"
        case externalView = "externalView"

        public var sortPriority: Int {
            switch self {
            case .interactive: return 0
            case .animation: return 1
            case .text: return 2
            case .image: return 3
            case .drawing: return 4
            case .externalView: return 5
            case .shape: return 6
            }
        }
    }

    public var id: String
    public var category: Category
    public var title: String
    public var subtitle: String
    public var frame: CGRect
    public var viewIdentity: UInt32?
    public var factoryID: String?
    public var attachmentIndex: Int?
    public var attachmentBytes: Int?
    public var actionTarget: String?

    public init(
        id: String,
        category: Category,
        title: String,
        subtitle: String,
        frame: CGRect,
        viewIdentity: UInt32? = nil,
        factoryID: String? = nil,
        attachmentIndex: Int? = nil,
        attachmentBytes: Int? = nil,
        actionTarget: String? = nil
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.frame = frame
        self.viewIdentity = viewIdentity
        self.factoryID = factoryID
        self.attachmentIndex = attachmentIndex
        self.attachmentBytes = attachmentBytes
        self.actionTarget = actionTarget
    }

    public var area: CGFloat {
        max(0, frame.width) * max(0, frame.height)
    }

    public var formattedFrame: String {
        String(
            format: "(%.1f, %.1f) · %.1f × %.1f pt",
            frame.origin.x,
            frame.origin.y,
            frame.size.width,
            frame.size.height
        )
    }
}

// MARK: - ChronoHitMapExtractor

public enum ChronoHitMapExtractor {
    public static func extractRegions(
        in archive: ChronoBinaryArchive,
        stateIndex: Int
    ) -> [ChronoHitRegion] {
        guard let inspected = archive.inspectedStates[stateIndex] else {
            return []
        }
        let canvasSize = archive.resolvedSize(forState: stateIndex) ?? inspected.size
        var regions: [ChronoHitRegion] = []
        collect(
            nodes: inspected.rootNodes,
            parentOrigin: .zero,
            canvasSize: canvasSize,
            attachments: archive.attachments,
            into: &regions
        )
        return regions
    }

    /// Selects the most specific region under `point` (in unscaled state coordinates),
    /// preferring interactive hotspots first and smaller inner sub-regions over outer containers.
    public static func hitTest(
        at point: CGPoint,
        in regions: [ChronoHitRegion]
    ) -> ChronoHitRegion? {
        let hits = regions.filter { $0.frame.contains(point) }
        return hits.min { lhs, rhs in
            if lhs.category == .interactive && rhs.category != .interactive {
                return true
            }
            if rhs.category == .interactive && lhs.category != .interactive {
                return false
            }
            if abs(lhs.area - rhs.area) > 4.0 {
                return lhs.area < rhs.area
            }
            return lhs.category.sortPriority < rhs.category.sortPriority
        }
    }

    private static func collect(
        nodes: [DisplayListNode],
        parentOrigin: CGPoint,
        canvasSize: CGSize,
        attachments: [ChronoAttachmentInfo],
        into out: inout [ChronoHitRegion]
    ) {
        for node in nodes {
            let absOrigin: CGPoint
            let absSize: CGSize
            if let f = node.frame {
                let candidateX = parentOrigin.x + f.origin.x
                let candidateY = parentOrigin.y + f.origin.y
                if canvasSize.width > 0, canvasSize.height > 0,
                   (candidateX > canvasSize.width + 6 || candidateY > canvasSize.height + 6) {
                    absOrigin = f.origin
                } else {
                    absOrigin = CGPoint(x: candidateX, y: candidateY)
                }
                absSize = f.size
            } else {
                absOrigin = parentOrigin
                absSize = canvasSize
            }

            if let category = classifyCategory(for: node),
               absSize.width >= 3.0, absSize.height >= 3.0 {
                let isFullBleedContainer = canvasSize.width > 0 && canvasSize.height > 0
                    && abs(absOrigin.x) < 1.0
                    && abs(absOrigin.y) < 1.0
                    && abs(absSize.width - canvasSize.width) < 2.0
                    && abs(absSize.height - canvasSize.height) < 2.0
                    && (category == .shape || (category == .drawing && !nodes.isEmpty && nodes.count > 1))

                if !isFullBleedContainer {
                    let clampedRect = clampRect(
                        CGRect(origin: absOrigin, size: absSize),
                        to: canvasSize
                    )
                    if clampedRect.width >= 3.0 && clampedRect.height >= 3.0 {
                        let attIdx = node.attachmentIndex
                        let attBytes = attIdx.flatMap { attachments.indices.contains($0) ? Int(attachments[$0].size) : nil }
                        let target = extractActionTarget(
                            node: node,
                            attachmentIndex: attIdx,
                            attachments: attachments
                        )
                        out.append(ChronoHitRegion(
                            id: node.id,
                            category: category,
                            title: node.title,
                            subtitle: node.subtitle ?? node.kind.rawValue,
                            frame: clampedRect,
                            viewIdentity: node.viewIdentity,
                            factoryID: node.factoryID,
                            attachmentIndex: attIdx,
                            attachmentBytes: attBytes,
                            actionTarget: target
                        ))
                    }
                }
            }

            let nextOrigin = (node.frame != nil) ? absOrigin : parentOrigin
            collect(
                nodes: node.children,
                parentOrigin: nextOrigin,
                canvasSize: canvasSize,
                attachments: attachments,
                into: &out
            )
        }
    }

    private static func classifyCategory(for node: DisplayListNode) -> ChronoHitRegion.Category? {
        if let fid = node.factoryID {
            if fid.contains("LinkModifier")
                || fid.contains("ButtonAppIntent")
                || fid.contains("ToggleAppIntent")
                || fid.contains("InteractiveControl") {
                return .interactive
            }
            if node.title == "ArchivableView",
               !fid.hasPrefix("SwiftUI."),
               !fid.hasPrefix("OpenSwiftUI."),
               fid != "WidgetKit._AccessoryWidgetBackground" {
                return .externalView
            }
            return nil
        }

        switch node.title {
        case "EffectAnimation", "InterpolatorAnimation", "RotationEffect", "Rotation3DEffect", "GraphicsFilter", "Backdrop":
            return .animation
        case "StyledText":
            return .text
        case "Image":
            return .image
        case "Drawing (RenderBox)":
            return .drawing
        case "Shape":
            return .shape
        default:
            return nil
        }
    }

    private static func clampRect(_ rect: CGRect, to canvas: CGSize) -> CGRect {
        guard canvas.width > 0, canvas.height > 0 else {
            return roundRect(rect)
        }
        let x = max(0, min(canvas.width, rect.origin.x))
        let y = max(0, min(canvas.height, rect.origin.y))
        let w = max(0, min(canvas.width - x, rect.size.width))
        let h = max(0, min(canvas.height - y, rect.size.height))
        return roundRect(CGRect(x: x, y: y, width: w, height: h))
    }

    private static func roundRect(_ r: CGRect) -> CGRect {
        CGRect(
            x: (r.origin.x * 10).rounded() / 10,
            y: (r.origin.y * 10).rounded() / 10,
            width: (r.size.width * 10).rounded() / 10,
            height: (r.size.height * 10).rounded() / 10
        )
    }

    private static func extractActionTarget(
        node: DisplayListNode,
        attachmentIndex: Int?,
        attachments: [ChronoAttachmentInfo]
    ) -> String? {
        guard let idx = attachmentIndex, attachments.indices.contains(idx) else {
            return nil
        }
        let data = attachments[idx].data
        let uriPattern = #"[a-zA-Z][a-zA-Z0-9+.-]*://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%<>]+"#
        if let plist = try? KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true) {
            let pretty = plist.prettyPrinted()
            if let range = pretty.range(of: uriPattern, options: .regularExpression) {
                return String(pretty[range])
            }
            if let intentID = plist["appIntentIdentifier"]?.stringValue
                ?? plist["intentIdentifier"]?.stringValue
                ?? plist["identifier"]?.stringValue
                ?? plist["$class"]?.stringValue {
                return "intent:\(intentID)"
            }
        }
        if let latin = String(data: data, encoding: .isoLatin1),
           let range = latin.range(of: uriPattern, options: .regularExpression) {
            return String(latin[range])
        }
        return nil
    }
}
