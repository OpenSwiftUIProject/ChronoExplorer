@_exported import ChronoArchiveCore
import CoreGraphics
import Foundation
import ImageIO

// MARK: - ChronoAttachmentInfo

public struct ChronoAttachmentInfo: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case metadataJSON
        case auxiliaryDataPlist
        case auxiliaryDataJSON
        case stableIdentityMap
        case viewState(stateIndices: [Int], size: CGSize?)
        case renderBoxDisplayList
        case binaryPlist
        case image(utType: String, width: Int, height: Int)
        case protobufOrBinary

        public var label: String {
            switch self {
            case .metadataJSON:
                return "Metadata JSON"
            case .auxiliaryDataPlist:
                return "Widget Auxiliary Data (bplist)"
            case .auxiliaryDataJSON:
                return "Live Activity Auxiliary Data (JSON)"
            case .stableIdentityMap:
                return "Stable Identity Map (Protobuf)"
            case .viewState(let indices, let size):
                let idxDesc = indices.count <= 4
                    ? indices.map(String.init).joined(separator: ",")
                    : "\(indices.first ?? 0)…\(indices.last ?? 0) (\(indices.count)×)"
                if let size {
                    return String(format: "View State [%@] (%.0f×%.0f)", idxDesc, size.width, size.height)
                }
                return "View State [\(idxDesc)]"
            case .renderBoxDisplayList:
                return "RenderBox DisplayList (RBDL)"
            case .binaryPlist:
                return "Archivable Payload (bplist)"
            case .image(let utType, let width, let height):
                return "Image (\(utType), \(width)×\(height))"
            case .protobufOrBinary:
                return "Binary / Font / Protobuf"
            }
        }

        public var symbolName: String {
            switch self {
            case .metadataJSON: return "curlybraces"
            case .auxiliaryDataPlist: return "list.bullet.rectangle.portrait"
            case .auxiliaryDataJSON: return "bolt.horizontal.circle"
            case .stableIdentityMap: return "number.square"
            case .viewState: return "rectangle.stack"
            case .renderBoxDisplayList: return "paintbrush.pointed"
            case .binaryPlist: return "doc.badge.gearshape"
            case .image: return "photo"
            case .protobufOrBinary: return "shippingbox"
            }
        }
    }

    public var id: Int { index }
    public var index: Int
    public var offset: UInt64
    public var size: UInt64
    public var kind: Kind
    public var data: Data

    public func decodedTextPreview() -> String? {
        switch kind {
        case .metadataJSON, .auxiliaryDataJSON:
            if let obj = try? JSONSerialization.jsonObject(with: data),
               let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
                return String(data: pretty, encoding: .utf8)
            }
            return String(data: data, encoding: .utf8)
        case .auxiliaryDataPlist, .binaryPlist:
            if let plist = try? KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true) {
                return plist.prettyPrinted()
            }
            return nil
        case .viewState:
            if let inspected = try? DisplayListProtobufInspector.inspectState(data: data) {
                let header = String(
                    format: "State Size: %.1f × %.1f pt\nNodes: %d\nReferenced Attachments: %@\nFactories: %@\n\n",
                    inspected.size.width,
                    inspected.size.height,
                    inspected.totalNodeCount,
                    inspected.referencedAttachments.map { "#\($0)" }.joined(separator: ", "),
                    inspected.factoryIDs.isEmpty ? "(none)" : inspected.factoryIDs.joined(separator: ", ")
                )
                let tree = inspected.rootNodes.map { $0.prettyOutline() }.joined(separator: "\n")
                return header + tree
            }
            return nil
        default:
            return nil
        }
    }

    public func hexDump(maxBytes: Int = 512) -> String {
        let count = min(data.count, maxBytes)
        let bytes = [UInt8](data.prefix(count))
        var lines: [String] = []
        lines.reserveCapacity((count + 15) / 16 + 1)

        var rowOffset = 0
        while rowOffset < count {
            let rowEnd = min(rowOffset + 16, count)
            let chunk = bytes[rowOffset..<rowEnd]
            let hexPart = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let paddedHex = hexPart.padding(toLength: 16 * 3 - 1, withPad: " ", startingAt: 0)
            let asciiPart = String(chunk.map { (32...126).contains($0) ? Character(UnicodeScalar($0)) : "." })
            lines.append(String(format: "%06x  %@  |%@|", rowOffset, paddedHex, asciiPart))
            rowOffset += 16
        }
        if data.count > maxBytes {
            lines.append("… (\(data.count - maxBytes) more bytes, total \(data.count) bytes)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - ChronoBinaryArchive

public struct ChronoBinaryArchive: Sendable, Equatable {
    public static let expectedMagic: UInt32 = ChronoArchiveWriter.archiveMagic

    public enum ArchiveError: LocalizedError, Sendable, Equatable {
        case invalidSize(Int)
        case invalidMagic(UInt32)
        case invalidAttachmentCount(Int)
        case attachmentOutOfBounds(index: Int, offset: UInt64, size: UInt64)
        case missingMetadataAttachment
        case invalidMetadataJSON(String)

        public var errorDescription: String? {
            switch self {
            case .invalidSize(let size):
                return "Archive size (\(size) bytes) is invalid or not 8-byte aligned."
            case .invalidMagic(let magic):
                return String(format: "Invalid archive magic 0x%08X (expected 0x%08X).", magic, ChronoBinaryArchive.expectedMagic)
            case .invalidAttachmentCount(let count):
                return "Attachment table count (\(count)) exceeds archive bounds."
            case .attachmentOutOfBounds(let index, let offset, let size):
                return "Attachment #\(index) (offset \(offset), size \(size)) exceeds attachment table offset."
            case .missingMetadataAttachment:
                return "Archive contains no metadata attachment."
            case .invalidMetadataJSON(let reason):
                return "Failed to decode archive metadata JSON: \(reason)"
            }
        }
    }

    public var fileURL: URL?
    public var fileSize: Int
    public var magic: UInt32
    public var metadata: ChronoArchiveMetadata
    public var auxiliaryData: ChronoAuxiliaryData?
    public var filenameMetrics: ChronoFilenameMetrics?
    public var attachments: [ChronoAttachmentInfo]
    public var inspectedStates: [Int: InspectedDisplayListState]

    public var stateCount: Int {
        metadata.stateAttachments.count
    }

    public var uniqueStateAttachmentCount: Int {
        Set(metadata.stateAttachments).count
    }

    public var isLiveActivity: Bool {
        if auxiliaryData?.isLiveActivity == true {
            return true
        }
        return fileURL?.pathExtension.lowercased() == "activity-archive"
    }

    public func resolvedSize(forState index: Int) -> CGSize? {
        if let inspected = inspectedStates[index]?.size,
           inspected.width > 0, inspected.height > 0 {
            return inspected
        }
        if let activitySize = auxiliaryData?.metricsSize(forState: index),
           activitySize.width > 0, activitySize.height > 0 {
            return activitySize
        }
        if let fileSize = filenameMetrics?.size,
           fileSize.width > 0, fileSize.height > 0 {
            return fileSize
        }
        return nil
    }

    public func resolvedCornerRadius(forState index: Int) -> CGFloat? {
        if let activityRadius = auxiliaryData?.cornerRadius(forState: index) {
            return activityRadius
        }
        return filenameMetrics?.cornerRadius
    }

    public var allFactoryIDs: [String] {
        var set = Set<String>()
        for state in inspectedStates.values {
            set.formUnion(state.factoryIDs)
        }
        return set.sorted()
    }

    /// Returns custom leaf `_ArchivableView` factory IDs that come from external private iOS frameworks
    /// (for example `BatteryCenterUI.BatteryAvocadoArchivableView`) rather than SwiftUI DisplayList primitives.
    public func externalLeafViewFactories(forState index: Int) -> [String] {
        guard let state = inspectedStates[index] else { return [] }
        let supportedLeafViews: Set<String> = [
            "WidgetKit._AccessoryWidgetBackground",
        ]
        var found: [String] = []
        func walk(_ nodes: [DisplayListNode]) {
            for node in nodes {
                if node.title == "ArchivableView",
                   let fid = node.factoryID,
                   !supportedLeafViews.contains(fid),
                   !fid.hasPrefix("SwiftUI."),
                   !fid.hasPrefix("OpenSwiftUI.") {
                    if !found.contains(fid) {
                        found.append(fid)
                    }
                }
                walk(node.children)
            }
        }
        walk(state.rootNodes)
        return found
    }

    /// True if the given state contains drawable SwiftUI DisplayList primitives (RenderBox drawings, images, text, shapes, or colors).
    public func hasDrawablePrimitives(forState index: Int) -> Bool {
        guard let state = inspectedStates[index] else { return false }
        let drawableTitles: Set<String> = [
            "Drawing (RenderBox)", "Image", "StyledText", "Shape", "Color", "ChameleonColor",
        ]
        func walk(_ nodes: [DisplayListNode]) -> Bool {
            for node in nodes {
                if drawableTitles.contains(node.title) {
                    return true
                }
                if walk(node.children) {
                    return true
                }
            }
            return false
        }
        return walk(state.rootNodes)
    }

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        try self.init(data: data, fileURL: url)
    }

    public init(data: Data, fileURL: URL? = nil) throws {
        let reader: ChronoArchiveReader
        let metadata: ChronoArchiveMetadata
        do {
            reader = try ChronoArchiveReader(data: data)
            metadata = try reader.decodeMetadata()
        } catch let err as ChronoArchiveError {
            throw Self.mapReaderError(err)
        }

        let count = reader.entries.count

        // Map attachment index -> [stateIndex]
        var stateIndicesByAttachment: [Int: [Int]] = [:]
        for (stateIdx, attIdx) in metadata.stateAttachments.enumerated() {
            stateIndicesByAttachment[attIdx, default: []].append(stateIdx)
        }

        var parsedStatesByAttachment: [Int: InspectedDisplayListState] = [:]
        var inspectedStates: [Int: InspectedDisplayListState] = [:]
        var attachments: [ChronoAttachmentInfo] = []
        attachments.reserveCapacity(count)

        for entry in reader.entries {
            let idx = entry.index
            let slice = try reader.attachmentData(at: idx)
            let kind: ChronoAttachmentInfo.Kind
            if idx == count - 1 {
                kind = .metadataJSON
            } else if idx == metadata.dataAttachment {
                if slice.first(where: { $0 != 0x20 && $0 != 0x0A && $0 != 0x0D && $0 != 0x09 }) == UInt8(ascii: "{") {
                    kind = .auxiliaryDataJSON
                } else {
                    kind = .auxiliaryDataPlist
                }
            } else if idx == metadata.stableIDsAttachment {
                kind = .stableIdentityMap
            } else if let stateIndices = stateIndicesByAttachment[idx] {
                let inspected = try? DisplayListProtobufInspector.inspectState(data: slice)
                if let inspected {
                    parsedStatesByAttachment[idx] = inspected
                    for sIdx in stateIndices {
                        inspectedStates[sIdx] = inspected
                    }
                }
                kind = .viewState(stateIndices: stateIndices, size: inspected?.size)
            } else {
                kind = Self.classifyPayload(slice)
            }

            attachments.append(ChronoAttachmentInfo(
                index: idx,
                offset: UInt64(entry.offset),
                size: UInt64(entry.size),
                kind: kind,
                data: slice
            ))
        }

        var aux: ChronoAuxiliaryData?
        if let dataIdx = metadata.dataAttachment, attachments.indices.contains(dataIdx) {
            aux = try? ChronoAuxiliaryData.parse(
                from: attachments[dataIdx].data,
                totalStates: metadata.stateAttachments.count
            )
        }

        self.fileURL = fileURL
        self.fileSize = data.count
        self.magic = Self.expectedMagic
        self.metadata = metadata
        self.auxiliaryData = aux
        self.filenameMetrics = fileURL.map { ChronoFilenameMetrics.parse(filename: $0.lastPathComponent) }
        self.attachments = attachments
        self.inspectedStates = inspectedStates
    }

    private static func mapReaderError(_ error: ChronoArchiveError) -> ArchiveError {
        switch error {
        case .invalidDataLength(let count), .unalignedArchiveSize(let count):
            return .invalidSize(count)
        case .invalidMagic(let magic):
            return .invalidMagic(magic)
        case .invalidAttachmentTable(let count, _):
            return count <= 0 ? .missingMetadataAttachment : .invalidAttachmentCount(count)
        case .attachmentOutOfBounds(let index, let offset, let size):
            return .attachmentOutOfBounds(index: index, offset: UInt64(max(0, offset)), size: UInt64(max(0, size)))
        case .invalidMetadataJSON(let reason), .invalidPropertyList(let reason), .rasterizationFailed(let reason):
            return .invalidMetadataJSON(reason)
        }
    }

    private static func classifyPayload(_ slice: Data) -> ChronoAttachmentInfo.Kind {
        if slice.starts(with: Data("RBDL".utf8)) {
            return .renderBoxDisplayList
        }
        if slice.starts(with: Data("bplist00".utf8)) {
            return .binaryPlist
        }
        if slice.count >= 8,
           let src = CGImageSourceCreateWithData(slice as CFData, nil),
           let type = CGImageSourceGetType(src) as String?,
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int {
            return .image(utType: type, width: width, height: height)
        }
        return .protobufOrBinary
    }
}
