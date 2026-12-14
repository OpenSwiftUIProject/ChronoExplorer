import CoreGraphics
import Foundation

// MARK: - InspectedDisplayListState

public struct InspectedDisplayListState: Sendable, Equatable {
    public var size: CGSize
    public var rootNodes: [DisplayListNode]
    public var referencedAttachments: [Int]
    public var factoryIDs: [String]

    public var totalNodeCount: Int {
        rootNodes.reduce(0) { $0 + $1.subtreeCount }
    }
}

// MARK: - DisplayListNode

public struct DisplayListNode: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable {
        case content
        case effect
        case states
        case stateBranch
    }

    public var id: String
    public var kind: Kind
    public var title: String
    public var subtitle: String?
    public var frame: CGRect?
    public var viewIdentity: UInt32?
    public var seed: UInt16?
    public var factoryID: String?
    public var attachmentIndex: Int?
    public var children: [DisplayListNode]

    public var subtreeCount: Int {
        1 + children.reduce(0) { $0 + $1.subtreeCount }
    }

    public var formattedFrame: String? {
        guard let frame else { return nil }
        return String(
            format: "(%.1f, %.1f, %.1f × %.1f)",
            frame.origin.x,
            frame.origin.y,
            frame.size.width,
            frame.size.height
        )
    }

    public func prettyOutline(indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)
        var header = "\(pad)• \(title)"
        if let subtitle, !subtitle.isEmpty {
            header += " [\(subtitle)]"
        }
        if let formattedFrame {
            header += " frame=\(formattedFrame)"
        }
        if let viewIdentity, viewIdentity != 0 {
            header += " id=\(viewIdentity)"
        }
        if let attachmentIndex {
            header += " -> att#\(attachmentIndex)"
        }
        if children.isEmpty {
            return header
        }
        let childLines = children.map { $0.prettyOutline(indent: indent + 1) }.joined(separator: "\n")
        return header + "\n" + childLines
    }
}

// MARK: - DisplayListProtobufInspector

public enum DisplayListProtobufInspector {
    public static func inspectState(data: Data) throws -> InspectedDisplayListState {
        var reader = WireReader(data: data)
        var size: CGSize = .zero
        var rootNodes: [DisplayListNode] = []
        var referencedAttachments = Set<Int>()
        var factoryIDs = Set<String>()
        var pathCounter = 0

        while let field = try reader.nextField() {
            switch field.tag {
            case 1:
                if let sub = field.lengthDelimited {
                    size = (try? decodeSize(sub)) ?? .zero
                }
            case 2:
                if let sub = field.lengthDelimited {
                    rootNodes = try decodeDisplayList(
                        sub,
                        prefix: "root",
                        counter: &pathCounter,
                        attachments: &referencedAttachments,
                        factories: &factoryIDs
                    )
                }
            default:
                break
            }
        }

        return InspectedDisplayListState(
            size: size,
            rootNodes: rootNodes,
            referencedAttachments: referencedAttachments.sorted(),
            factoryIDs: factoryIDs.sorted()
        )
    }

    private static func decodeDisplayList(
        _ data: Data,
        prefix: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> [DisplayListNode] {
        var reader = WireReader(data: data)
        var nodes: [DisplayListNode] = []
        while let field = try reader.nextField() {
            if field.tag == 1, let sub = field.lengthDelimited {
                counter += 1
                let nodeID = "\(prefix).\(counter)"
                if let item = try? decodeItem(
                    sub,
                    nodeID: nodeID,
                    counter: &counter,
                    attachments: &attachments,
                    factories: &factories
                ) {
                    nodes.append(item)
                }
            }
        }
        return nodes
    }

    private static func decodeItem(
        _ data: Data,
        nodeID: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> DisplayListNode {
        var reader = WireReader(data: data)
        var frame: CGRect = .zero
        var hasFrame = false
        var identity: UInt32?
        var kind: DisplayListNode.Kind = .content
        var title = "Empty"
        var subtitle: String?
        var seed: UInt16?
        var factoryID: String?
        var attachmentIndex: Int?
        var children: [DisplayListNode] = []

        while let field = try reader.nextField() {
            switch field.tag {
            case 1: // .content
                kind = .content
                if let sub = field.lengthDelimited {
                    let parsed = try decodeContentWrapper(
                        sub,
                        nodeID: nodeID,
                        counter: &counter,
                        attachments: &attachments,
                        factories: &factories
                    )
                    title = parsed.title
                    subtitle = parsed.subtitle
                    seed = parsed.seed
                    factoryID = parsed.factoryID
                    attachmentIndex = parsed.attachmentIndex
                    children = parsed.children
                }
            case 2: // .effect
                kind = .effect
                if let sub = field.lengthDelimited {
                    let parsed = try decodeEffectWrapper(
                        sub,
                        nodeID: nodeID,
                        counter: &counter,
                        attachments: &attachments,
                        factories: &factories
                    )
                    title = parsed.title
                    subtitle = parsed.subtitle
                    factoryID = parsed.factoryID
                    attachmentIndex = parsed.attachmentIndex
                    children = parsed.children
                }
            case 3: // frame
                if let sub = field.lengthDelimited, let rect = try? decodeRect(sub) {
                    frame = rect
                    hasFrame = true
                }
            case 4: // identity
                if let v = field.varint {
                    identity = UInt32(truncatingIfNeeded: v)
                }
            case 5: // .states
                kind = .states
                title = "States Group"
                if let sub = field.lengthDelimited {
                    children = try decodeStatesGroup(
                        sub,
                        nodeID: nodeID,
                        counter: &counter,
                        attachments: &attachments,
                        factories: &factories
                    )
                    subtitle = "\(children.count) branches"
                }
            default:
                break
            }
        }

        return DisplayListNode(
            id: nodeID,
            kind: kind,
            title: title,
            subtitle: subtitle,
            frame: hasFrame ? frame : nil,
            viewIdentity: identity,
            seed: seed,
            factoryID: factoryID,
            attachmentIndex: attachmentIndex,
            children: children
        )
    }

    private struct ParsedPayload {
        var title: String
        var subtitle: String?
        var seed: UInt16?
        var factoryID: String?
        var attachmentIndex: Int?
        var children: [DisplayListNode] = []
    }

    private static func decodeContentWrapper(
        _ data: Data,
        nodeID: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> ParsedPayload {
        var reader = WireReader(data: data)
        var result = ParsedPayload(title: "Content")
        while let field = try reader.nextField() {
            switch field.tag {
            case 1:
                if let sub = field.lengthDelimited {
                    let inner = try decodeContentValue(
                        sub,
                        nodeID: nodeID,
                        counter: &counter,
                        attachments: &attachments,
                        factories: &factories
                    )
                    result.title = inner.title
                    result.subtitle = inner.subtitle
                    result.factoryID = inner.factoryID
                    result.attachmentIndex = inner.attachmentIndex
                    result.children = inner.children
                }
            case 2:
                if let v = field.varint {
                    result.seed = UInt16(truncatingIfNeeded: v)
                }
            default:
                break
            }
        }
        return result
    }

    private static func decodeContentValue(
        _ data: Data,
        nodeID: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> ParsedPayload {
        var reader = WireReader(data: data)
        while let field = try reader.nextField() {
            switch field.tag {
            case 1:
                let rgba = field.lengthDelimited.flatMap { try? decodeResolvedColor($0) }
                return ParsedPayload(title: "Color", subtitle: rgba)
            case 2:
                let att = field.lengthDelimited.flatMap { findFirstAttachmentIndex(in: $0) }
                if let att { attachments.insert(att) }
                return ParsedPayload(title: "Image", subtitle: att.map { "Attachment #\($0)" }, attachmentIndex: att)
            case 3:
                return ParsedPayload(title: "Shape")
            case 4:
                return ParsedPayload(title: "StyledText")
            case 5:
                return ParsedPayload(title: "Shadow")
            case 6:
                var children: [DisplayListNode] = []
                if let sub = field.lengthDelimited {
                    var subReader = WireReader(data: sub)
                    while let sf = try subReader.nextField() {
                        if sf.tag == 1, let listData = sf.lengthDelimited {
                            children = try decodeDisplayList(
                                listData,
                                prefix: nodeID,
                                counter: &counter,
                                attachments: &attachments,
                                factories: &factories
                            )
                        }
                    }
                }
                return ParsedPayload(title: "Flattened", children: children)
            case 7:
                if let sub = field.lengthDelimited {
                    let vf = decodeViewFactory(sub, attachments: &attachments, factories: &factories)
                    return ParsedPayload(
                        title: "ArchivableView",
                        subtitle: vf.id,
                        factoryID: vf.id,
                        attachmentIndex: vf.attachmentIndex
                    )
                }
            case 8:
                var placeholderID: UInt64?
                if let sub = field.lengthDelimited {
                    var sr = WireReader(data: sub)
                    while let sf = try sr.nextField() {
                        if sf.tag == 1 { placeholderID = sf.varint }
                    }
                }
                return ParsedPayload(title: "Placeholder", subtitle: placeholderID.map { "id=\($0)" })
            case 9:
                if let sub = field.lengthDelimited {
                    let vf = decodeViewFactory(sub, attachments: &attachments, factories: &factories)
                    return ParsedPayload(
                        title: "PlatformView",
                        subtitle: vf.id,
                        factoryID: vf.id,
                        attachmentIndex: vf.attachmentIndex
                    )
                }
            case 10:
                if let sub = field.lengthDelimited {
                    let vf = decodeViewFactory(sub, attachments: &attachments, factories: &factories)
                    return ParsedPayload(
                        title: "PlatformLayer",
                        subtitle: vf.id,
                        factoryID: vf.id,
                        attachmentIndex: vf.attachmentIndex
                    )
                }
            case 11:
                return ParsedPayload(title: "Backdrop")
            case 12:
                return ParsedPayload(title: "ChameleonColor")
            case 13:
                var rbAtt: Int?
                if let sub = field.lengthDelimited {
                    var sr = WireReader(data: sub)
                    while let sf = try sr.nextField() {
                        if sf.tag == 1, let rbMsg = sf.lengthDelimited {
                            var rbr = WireReader(data: rbMsg)
                            while let rf = try rbr.nextField() {
                                if rf.tag == 1, let idx = rf.varint {
                                    rbAtt = Int(idx)
                                    attachments.insert(Int(idx))
                                }
                            }
                        }
                    }
                }
                return ParsedPayload(
                    title: "Drawing (RenderBox)",
                    subtitle: rbAtt.map { "RBDisplayList #\($0)" },
                    attachmentIndex: rbAtt
                )
            default:
                break
            }
        }
        return ParsedPayload(title: "Content (Clear)")
    }

    private static func decodeEffectWrapper(
        _ data: Data,
        nodeID: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> ParsedPayload {
        var reader = WireReader(data: data)
        var effectInfo = ParsedPayload(title: "Effect (Identity)")
        var children: [DisplayListNode] = []

        while let field = try reader.nextField() {
            switch field.tag {
            case 1:
                if let sub = field.lengthDelimited {
                    effectInfo = try decodeEffectValue(
                        sub,
                        nodeID: nodeID,
                        counter: &counter,
                        attachments: &attachments,
                        factories: &factories
                    )
                }
            case 2:
                if let listData = field.lengthDelimited {
                    children = try decodeDisplayList(
                        listData,
                        prefix: nodeID,
                        counter: &counter,
                        attachments: &attachments,
                        factories: &factories
                    )
                }
            default:
                break
            }
        }
        effectInfo.children.append(contentsOf: children)
        return effectInfo
    }

    private static func decodeEffectValue(
        _ data: Data,
        nodeID: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> ParsedPayload {
        var reader = WireReader(data: data)
        while let field = try reader.nextField() {
            switch field.tag {
            case 1:
                return ParsedPayload(title: "GeometryGroup")
            case 2:
                return ParsedPayload(title: "CompositingGroup")
            case 3:
                let alpha = field.float32.map { String(format: "%.2f", $0) }
                return ParsedPayload(title: "Opacity", subtitle: alpha)
            case 4:
                return ParsedPayload(title: "BlendMode")
            case 5:
                return ParsedPayload(title: "ClipPath")
            case 6:
                var maskChildren: [DisplayListNode] = []
                if let sub = field.lengthDelimited {
                    var sr = WireReader(data: sub)
                    while let sf = try sr.nextField() {
                        if sf.tag == 1, let maskList = sf.lengthDelimited {
                            maskChildren = try decodeDisplayList(
                                maskList,
                                prefix: "\(nodeID).mask",
                                counter: &counter,
                                attachments: &attachments,
                                factories: &factories
                            )
                        }
                    }
                }
                return ParsedPayload(title: "Mask", children: maskChildren)
            case 7:
                return ParsedPayload(title: "AffineTransform")
            case 8:
                return ParsedPayload(title: "ProjectionTransform")
            case 9:
                return ParsedPayload(title: "GraphicsFilter")
            case 10:
                let props = field.varint.map { formatPropertiesMask(UInt8(truncatingIfNeeded: $0)) }
                return ParsedPayload(title: "Properties", subtitle: props)
            case 11:
                return ParsedPayload(title: "EffectAnimation")
            case 12:
                if let sub = field.lengthDelimited {
                    let vf = decodeViewFactory(sub, attachments: &attachments, factories: &factories)
                    return ParsedPayload(
                        title: "ArchivableModifier",
                        subtitle: vf.id,
                        factoryID: vf.id,
                        attachmentIndex: vf.attachmentIndex
                    )
                }
            case 13:
                if let sub = field.lengthDelimited {
                    let vf = decodeViewFactory(sub, attachments: &attachments, factories: &factories)
                    return ParsedPayload(
                        title: "PlatformGroup",
                        subtitle: vf.id,
                        factoryID: vf.id,
                        attachmentIndex: vf.attachmentIndex
                    )
                }
            case 14:
                return ParsedPayload(title: "Accessibility")
            case 15:
                return ParsedPayload(title: "BackdropGroup")
            case 16:
                return ParsedPayload(title: "ContentTransition")
            case 17:
                return ParsedPayload(title: "PlatformEffect")
            case 19:
                return ParsedPayload(title: "StateEffect")
            case 20:
                return ParsedPayload(title: "InterpolatorAnimation")
            case 21:
                return ParsedPayload(title: "RotationEffect")
            case 22:
                return ParsedPayload(title: "Rotation3DEffect")
            default:
                return ParsedPayload(title: "Effect (tag \(field.tag))")
            }
        }
        return ParsedPayload(title: "Effect (Identity)")
    }

    private static func decodeStatesGroup(
        _ data: Data,
        nodeID: String,
        counter: inout Int,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) throws -> [DisplayListNode] {
        var reader = WireReader(data: data)
        var branches: [DisplayListNode] = []
        var idx = 0
        while let field = try reader.nextField() {
            if field.tag == 1, let sub = field.lengthDelimited {
                var sr = WireReader(data: sub)
                var branchChildren: [DisplayListNode] = []
                while let sf = try sr.nextField() {
                    if sf.tag == 2, let listData = sf.lengthDelimited {
                        branchChildren = try decodeDisplayList(
                            listData,
                            prefix: "\(nodeID).s\(idx)",
                            counter: &counter,
                            attachments: &attachments,
                            factories: &factories
                        )
                    }
                }
                branches.append(DisplayListNode(
                    id: "\(nodeID).branch.\(idx)",
                    kind: .stateBranch,
                    title: "State Branch #\(idx)",
                    subtitle: "\(branchChildren.count) items",
                    children: branchChildren
                ))
                idx += 1
            }
        }
        return branches
    }

    private static func decodeViewFactory(
        _ data: Data,
        attachments: inout Set<Int>,
        factories: inout Set<String>
    ) -> (id: String?, attachmentIndex: Int?) {
        var reader = WireReader(data: data)
        var id: String?
        var attIdx: Int?
        while let field = try? reader.nextField() {
            switch field.tag {
            case 1:
                if let sub = field.lengthDelimited {
                    let s = String(decoding: sub, as: UTF8.self)
                    id = s
                    factories.insert(s)
                }
            case 2:
                if let sub = field.lengthDelimited {
                    var sr = WireReader(data: sub)
                    while let sf = try? sr.nextField() {
                        if sf.tag == 1, let v = sf.varint {
                            attIdx = Int(v)
                            attachments.insert(Int(v))
                        }
                    }
                }
            default:
                break
            }
        }
        return (id, attIdx)
    }

    private static func findFirstAttachmentIndex(in data: Data) -> Int? {
        var reader = WireReader(data: data)
        while let field = try? reader.nextField() {
            if field.tag == 1, let v = field.varint, v < 100_000 {
                return Int(v)
            }
            if let sub = field.lengthDelimited, let nested = findFirstAttachmentIndex(in: sub) {
                return nested
            }
        }
        return nil
    }

    private static func decodeSize(_ data: Data) throws -> CGSize {
        var reader = WireReader(data: data)
        var w: CGFloat = 0
        var h: CGFloat = 0
        while let field = try reader.nextField() {
            switch field.tag {
            case 1: if let f = field.floatValue { w = f }
            case 2: if let f = field.floatValue { h = f }
            default: break
            }
        }
        return CGSize(width: w, height: h)
    }

    private static func decodeRect(_ data: Data) throws -> CGRect {
        var reader = WireReader(data: data)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var w: CGFloat = 0
        var h: CGFloat = 0
        while let field = try reader.nextField() {
            switch field.tag {
            case 1: if let f = field.floatValue { x = f }
            case 2: if let f = field.floatValue { y = f }
            case 3: if let f = field.floatValue { w = f }
            case 4: if let f = field.floatValue { h = f }
            default: break
            }
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private static func decodeResolvedColor(_ data: Data) throws -> String {
        var reader = WireReader(data: data)
        var r: Float = 0
        var g: Float = 0
        var b: Float = 0
        var a: Float = 1
        while let field = try reader.nextField() {
            switch field.tag {
            case 1: if let v = field.float32 { r = v }
            case 2: if let v = field.float32 { g = v }
            case 3: if let v = field.float32 { b = v }
            case 4: if let v = field.float32 { a = v }
            default: break
            }
        }
        return String(format: "rgba(%.2f, %.2f, %.2f, %.2f)", r, g, b, a)
    }

    private static func formatPropertiesMask(_ mask: UInt8) -> String {
        var names: [String] = []
        if (mask & (1 << 0)) != 0 { names.append("foregroundLayer") }
        if (mask & (1 << 1)) != 0 { names.append("ignoresEvents") }
        if (mask & (1 << 2)) != 0 { names.append("privacySensitive") }
        if (mask & (1 << 3)) != 0 { names.append("archivesInteractiveControls") }
        if (mask & (1 << 4)) != 0 { names.append("secondaryForegroundLayer") }
        if (mask & (1 << 5)) != 0 { names.append("tertiaryForegroundLayer") }
        if (mask & (1 << 6)) != 0 { names.append("quaternaryForegroundLayer") }
        if (mask & (1 << 7)) != 0 { names.append("screencaptureProhibited") }
        return names.isEmpty ? String(format: "0x%02x", mask) : names.joined(separator: "|")
    }
}

// MARK: - WireReader

private struct WireReader {
    let bytes: [UInt8]
    var offset: Int = 0

    init(data: Data) {
        self.bytes = [UInt8](data)
    }

    struct Field {
        var tag: UInt64
        var wireType: UInt8
        var varint: UInt64?
        var fixed32: UInt32?
        var fixed64: UInt64?
        var lengthDelimited: Data?

        var float32: Float? {
            fixed32.map { Float(bitPattern: $0) }
        }

        var float64: Double? {
            fixed64.map { Double(bitPattern: $0) }
        }

        var floatValue: CGFloat? {
            if let f = float32 { return CGFloat(f) }
            if let d = float64 { return CGFloat(d) }
            return nil
        }
    }

    enum WireError: Error {
        case truncated
        case unsupportedWireType(UInt8)
    }

    mutating func nextField() throws -> Field? {
        guard offset < bytes.count else { return nil }
        let key = try readVarint()
        let tag = key >> 3
        let wireType = UInt8(key & 0x07)
        switch wireType {
        case 0:
            let v = try readVarint()
            return Field(tag: tag, wireType: wireType, varint: v)
        case 1:
            guard offset + 8 <= bytes.count else { throw WireError.truncated }
            var val: UInt64 = 0
            for i in 0..<8 {
                val |= UInt64(bytes[offset + i]) << (i * 8)
            }
            offset += 8
            return Field(tag: tag, wireType: wireType, fixed64: val)
        case 2:
            let len = Int(try readVarint())
            guard len >= 0, offset + len <= bytes.count else { throw WireError.truncated }
            let sub = Data(bytes[offset..<(offset + len)])
            offset += len
            return Field(tag: tag, wireType: wireType, lengthDelimited: sub)
        case 5:
            guard offset + 4 <= bytes.count else { throw WireError.truncated }
            var val: UInt32 = 0
            for i in 0..<4 {
                val |= UInt32(bytes[offset + i]) << (i * 8)
            }
            offset += 4
            return Field(tag: tag, wireType: wireType, fixed32: val)
        default:
            throw WireError.unsupportedWireType(wireType)
        }
    }

    private mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < bytes.count {
            let b = bytes[offset]
            offset += 1
            result |= UInt64(b & 0x7F) << shift
            if (b & 0x80) == 0 {
                return result
            }
            shift += 7
            if shift >= 64 {
                throw WireError.truncated
            }
        }
        throw WireError.truncated
    }
}
