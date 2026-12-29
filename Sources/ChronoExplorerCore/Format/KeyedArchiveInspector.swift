import Foundation

// MARK: - PlistValue

public enum PlistValue: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case date(Date)
    case data(Data)
    case uid(Int)
    case array([PlistValue])
    case dictionary([Entry])

    public struct Entry: Sendable, Equatable, Codable {
        public var key: String
        public var value: PlistValue

        public init(key: String, value: PlistValue) {
            self.key = key
            self.value = value
        }
    }

    public subscript(key: String) -> PlistValue? {
        guard case .dictionary(let entries) = self else { return nil }
        return entries.first(where: { $0.key == key })?.value
    }

    public subscript(index: Int) -> PlistValue? {
        guard case .array(let items) = self, items.indices.contains(index) else { return nil }
        return items[index]
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let v): return Int(v)
        case .uid(let v): return v
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        default: return nil
        }
    }

    public var dateValue: Date? {
        if case .date(let d) = self { return d }
        return nil
    }

    public var dataValue: Data? {
        if case .data(let d) = self { return d }
        return nil
    }

    public var arrayValue: [PlistValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var dictionaryEntries: [Entry]? {
        if case .dictionary(let entries) = self { return entries }
        return nil
    }

    public var shortSummary: String {
        switch self {
        case .null:
            return "null"
        case .bool(let b):
            return b ? "true" : "false"
        case .int(let i):
            return "\(i)"
        case .double(let d):
            if d.rounded() == d {
                return String(format: "%.1f", d)
            }
            return String(format: "%.3f", d)
        case .string(let s):
            return s
        case .date(let date):
            if date <= Date(timeIntervalSinceReferenceDate: -60_000_000_000) {
                return "distantPast (placeholder)"
            }
            return ISO8601DateFormatter().string(from: date)
        case .data(let data):
            return "<\(data.count) bytes>"
        case .uid(let id):
            return "UID(\(id))"
        case .array(let items):
            if items.count <= 3 {
                return "[" + items.map(\.shortSummary).joined(separator: ", ") + "]"
            }
            return "[\(items.count) items]"
        case .dictionary(let entries):
            if entries.isEmpty { return "{}" }
            if entries.count == 1, entries[0].key == "rawValue" || entries[0].key == "relative" {
                return entries[0].value.shortSummary
            }
            if entries.count <= 3 {
                return "{" + entries.map { "\($0.key): \($0.value.shortSummary)" }.joined(separator: ", ") + "}"
            }
            return "{\(entries.count) keys}"
        }
    }

    public func prettyPrinted(indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)
        switch self {
        case .null:
            return "null"
        case .bool(let b):
            return b ? "true" : "false"
        case .int(let i):
            return "\(i)"
        case .double(let d):
            return "\(d)"
        case .string(let s):
            return "\"\(s)\""
        case .date(let d):
            if d <= Date(timeIntervalSinceReferenceDate: -60_000_000_000) {
                return "0001-01-01T00:00:00Z (distantPast)"
            }
            return ISO8601DateFormatter().string(from: d)
        case .data(let data):
            let preview = data.prefix(16).map { String(format: "%02x", $0) }.joined()
            let suffix = data.count > 16 ? "…" : ""
            return "<Data \(data.count)B: 0x\(preview)\(suffix)>"
        case .uid(let id):
            return "CFKeyedArchiverUID(\(id))"
        case .array(let items):
            if items.isEmpty { return "[]" }
            let lines = items.enumerated().map { idx, item in
                "\(pad)  [\(idx)] \(item.prettyPrinted(indent: indent + 1))"
            }
            return "[\n" + lines.joined(separator: "\n") + "\n\(pad)]"
        case .dictionary(let entries):
            if entries.isEmpty { return "{}" }
            let lines = entries.map { entry in
                "\(pad)  \(entry.key): \(entry.value.prettyPrinted(indent: indent + 1))"
            }
            return "{\n" + lines.joined(separator: "\n") + "\n\(pad)}"
        }
    }
}

// MARK: - KeyedArchiveInspector

public enum KeyedArchiveInspector {
    public static func decodeJSON(from data: Data) throws -> PlistValue {
        let raw = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return convertFoundationObject(raw)
    }

    public static func decodePlist(from data: Data, resolveKeyedArchives: Bool = true) throws -> PlistValue {
        let raw = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let value = convertFoundationObject(raw)
        if resolveKeyedArchives {
            return resolveIfKeyedArchive(value, depth: 0)
        }
        return value
    }

    private static func convertFoundationObject(_ object: Any) -> PlistValue {
        if object is NSNull {
            return .null
        }
        if let string = object as? String {
            return .string(string)
        }
        if let date = object as? Date {
            return .date(date)
        }
        if let data = object as? Data {
            return .data(data)
        }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let objCType = String(cString: number.objCType)
            if objCType == "f" || objCType == "d" {
                return .double(number.doubleValue)
            }
            return .int(number.int64Value)
        }
        if let array = object as? [Any] {
            return .array(array.map(convertFoundationObject))
        }
        if let dict = object as? [String: Any] {
            let entries = dict.keys.sorted().map { key in
                PlistValue.Entry(key: key, value: convertFoundationObject(dict[key]!))
            }
            return .dictionary(entries)
        }
        if let nsDict = object as? NSDictionary {
            var pairs: [(String, PlistValue)] = []
            for (k, v) in nsDict {
                pairs.append((String(describing: k), convertFoundationObject(v)))
            }
            pairs.sort { $0.0 < $1.0 }
            return .dictionary(pairs.map { PlistValue.Entry(key: $0.0, value: $0.1) })
        }
        // Handle CFKeyedArchiverUID without private API symbols via its standard CFDescription:
        // "<CFKeyedArchiverUID ...>{value = 42}"
        let desc = String(describing: object)
        if desc.contains("CFKeyedArchiverUID"),
           let range = desc.range(of: "value = ") {
            let tail = desc[range.upperBound...]
            let digits = tail.prefix { $0.isNumber }
            if let uid = Int(digits) {
                return .uid(uid)
            }
        }
        return .string(desc)
    }

    public static func isKeyedArchive(_ value: PlistValue) -> Bool {
        value["$archiver"]?.stringValue == "NSKeyedArchiver" && value["$objects"]?.arrayValue != nil
    }

    public static func resolveIfKeyedArchive(_ value: PlistValue, depth: Int = 0) -> PlistValue {
        guard depth < 8 else { return value }
        if isKeyedArchive(value),
           let objects = value["$objects"]?.arrayValue {
            var visited: Set<Int> = []
            if let top = value["$top"] {
                if let rootUID = top["root"]?.intValue {
                    return resolveUID(rootUID, objects: objects, visited: &visited, depth: depth)
                }
                return resolveNode(top, objects: objects, visited: &visited, depth: depth)
            }
        }
        switch value {
        case .data(let subData):
            if subData.count >= 8,
               subData.starts(with: Data("bplist00".utf8)),
               let nested = try? decodePlist(from: subData, resolveKeyedArchives: true) {
                return nested
            }
            return value
        case .array(let items):
            return .array(items.map { resolveIfKeyedArchive($0, depth: depth + 1) })
        case .dictionary(let entries):
            return .dictionary(entries.map {
                PlistValue.Entry(key: $0.key, value: resolveIfKeyedArchive($0.value, depth: depth + 1))
            })
        default:
            return value
        }
    }

    private static func resolveUID(
        _ index: Int,
        objects: [PlistValue],
        visited: inout Set<Int>,
        depth: Int
    ) -> PlistValue {
        guard objects.indices.contains(index) else { return .uid(index) }
        if index == 0 { return .null }
        if visited.contains(index) {
            return .string("<cycle UID(\(index))>")
        }
        visited.insert(index)
        defer { visited.remove(index) }
        return resolveNode(objects[index], objects: objects, visited: &visited, depth: depth)
    }

    private static func resolveNode(
        _ node: PlistValue,
        objects: [PlistValue],
        visited: inout Set<Int>,
        depth: Int
    ) -> PlistValue {
        switch node {
        case .string(let s) where s == "$null":
            return .null
        case .uid(let idx):
            return resolveUID(idx, objects: objects, visited: &visited, depth: depth)
        case .data(let subData):
            if depth < 8,
               subData.starts(with: Data("bplist00".utf8)),
               let nested = try? decodePlist(from: subData, resolveKeyedArchives: true) {
                return nested
            }
            return node
        case .array(let items):
            return .array(items.map { resolveNode($0, objects: objects, visited: &visited, depth: depth) })
        case .dictionary(let entries):
            var className: String?
            if let classUID = node["$class"]?.intValue,
               objects.indices.contains(classUID) {
                className = objects[classUID]["$classname"]?.stringValue
            }
            if let className,
               (className == "NSArray" || className == "NSMutableArray" || className == "NSSet" || className == "NSMutableSet"),
               let nsObjects = node["NS.objects"]?.arrayValue {
                return .array(nsObjects.map { resolveNode($0, objects: objects, visited: &visited, depth: depth) })
            }
            if let className,
               (className == "NSDictionary" || className == "NSMutableDictionary"),
               let keys = node["NS.keys"]?.arrayValue,
               let vals = node["NS.objects"]?.arrayValue {
                var mapped: [PlistValue.Entry] = []
                for (k, v) in zip(keys, vals) {
                    let rk = resolveNode(k, objects: objects, visited: &visited, depth: depth)
                    let rv = resolveNode(v, objects: objects, visited: &visited, depth: depth)
                    mapped.append(PlistValue.Entry(key: rk.shortSummary, value: rv))
                }
                mapped.sort { $0.key < $1.key }
                return .dictionary(mapped)
            }
            if className == "NSURL" {
                let rel = node["NS.relative"].map { resolveNode($0, objects: objects, visited: &visited, depth: depth) }?.stringValue
                if let rel { return .string(rel) }
            }
            if className == "NSDate", let time = node["NS.time"]?.doubleValue {
                return .date(Date(timeIntervalSinceReferenceDate: time))
            }
            var resolvedEntries: [PlistValue.Entry] = []
            if let className {
                resolvedEntries.append(PlistValue.Entry(key: "$class", value: .string(className)))
            }
            for entry in entries where entry.key != "$class" {
                let rv = resolveNode(entry.value, objects: objects, visited: &visited, depth: depth)
                resolvedEntries.append(PlistValue.Entry(key: entry.key, value: rv))
            }
            return .dictionary(resolvedEntries)
        default:
            return node
        }
    }
}
