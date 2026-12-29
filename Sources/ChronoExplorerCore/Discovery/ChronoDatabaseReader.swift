import Foundation
import SQLite3

// MARK: - ChronoDatabaseSummary

public struct ChronoDatabaseSummary: Sendable, Equatable, Codable {
    public struct ExtensionRecord: Sendable, Equatable, Codable, Identifiable {
        public var id: String { rawIdentifier }
        public var rawIdentifier: String
        public var cleanBundleIdentifier: String
        public var deviceIdentifier: String?
        public var version: String
        public var ingestedByVersion: String?
    }

    public struct DescriptorRecord: Sendable, Equatable, Codable, Identifiable {
        public var id: String { "\(cleanBundleIdentifier)#\(descriptorType)#\(kind ?? "unknown")#\(index)" }
        public var index: Int
        public var cleanBundleIdentifier: String
        public var deviceIdentifier: String?
        public var descriptorType: Int
        public var kind: String?
        public var displayName: String?
        public var widgetDescription: String?
        public var containerBundleIdentifier: String?
        public var rawPlist: PlistValue

        public var descriptorTypeName: String {
            switch descriptorType {
            case 0: return "Widget"
            case 1: return "Activity"
            case 2: return "Control"
            default: return "Type(\(descriptorType))"
            }
        }
    }

    public struct ConfiguredWidgetRecord: Sendable, Equatable, Codable, Identifiable {
        public var id: String { widgetIdentifier }
        public var cleanBundleIdentifier: String
        public var deviceIdentifier: String?
        public var widgetIdentifier: String
        public var dateAdded: Date
    }

    public var databaseURL: URL
    public var extensions: [ExtensionRecord]
    public var descriptors: [DescriptorRecord]
    public var configuredWidgets: [ConfiguredWidgetRecord]
    public var hostConfigCount: Int
    public var pushSubscriptionCount: Int

    // A single Mac database contains both local extensions and multiple remote
    // devices. Host configs and subscriptions are database-wide counts.
    func scoped(to deviceIdentifier: String?) -> Self {
        var result = self
        result.extensions = extensions.filter { $0.deviceIdentifier == deviceIdentifier }
        result.descriptors = descriptors.filter { $0.deviceIdentifier == deviceIdentifier }
        result.configuredWidgets = configuredWidgets.filter { $0.deviceIdentifier == deviceIdentifier }
        return result
    }
}

// MARK: - ChronoDatabaseReader

public enum ChronoDatabaseReader {
    // The binary prefix can itself end with a colon. Split from the right.
    // Local: <prefix>::<extension>. Remote: <prefix>::<device>::<extension>.
    public static func cleanIdentifier(_ raw: String) -> String {
        let start = raw.range(of: "::", options: .backwards)?.upperBound ?? raw.startIndex
        return String(raw[start...]).trimmingCharacters(in: .controlCharacters)
    }

    private static func deviceIdentifier(_ raw: String) -> String? {
        guard let last = raw.range(of: "::", options: .backwards) else { return nil }
        let prefix = raw[..<last.lowerBound]
        guard let separator = prefix.range(of: "::", options: .backwards) else { return nil }
        let device = String(prefix[separator.upperBound...])
        return device.isEmpty ? nil : device
    }

    public static func readDatabase(at url: URL) throws -> ChronoDatabaseSummary {
        try readDatabase(at: url, followLinks: true)
    }

    static func readDatabase(at url: URL, followLinks: Bool) throws -> ChronoDatabaseSummary {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | (followLinks ? 0 : SQLITE_OPEN_NOFOLLOW)
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK, let db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite database"
            if let db { sqlite3_close(db) }
            throw NSError(domain: "ChronoDatabaseReader", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        defer { sqlite3_close(db) }

        var extensions: [ChronoDatabaseSummary.ExtensionRecord] = []
        if let stmt = prepare(db, "SELECT bundleIdentifier, version, ingestedByVersion FROM ExtensionMetadata ORDER BY bundleIdentifier") {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let rawID = columnText(stmt, 0) ?? ""
                let ver = columnText(stmt, 1) ?? ""
                let ingested = columnText(stmt, 2)
                extensions.append(.init(
                    rawIdentifier: rawID,
                    cleanBundleIdentifier: cleanIdentifier(rawID),
                    deviceIdentifier: deviceIdentifier(rawID),
                    version: ver,
                    ingestedByVersion: ingested
                ))
            }
        }

        var descriptors: [ChronoDatabaseSummary.DescriptorRecord] = []
        if let stmt = prepare(db, "SELECT bundleIdentifier, descriptorType, data FROM Descriptors") {
            defer { sqlite3_finalize(stmt) }
            var rowIndex = 0
            while sqlite3_step(stmt) == SQLITE_ROW {
                let rawID = columnText(stmt, 0) ?? ""
                let cleanID = cleanIdentifier(rawID)
                let dtype = Int(sqlite3_column_int(stmt, 1))
                if let blob = columnBlob(stmt, 2),
                   let decoded = try? KeyedArchiveInspector.decodePlist(from: blob, resolveKeyedArchives: true) {
                    let items = decoded.arrayValue ?? [decoded]
                    for item in items where item != .null {
                        let resolvedKind: String? = {
                            if let k = item["kind"]?.stringValue, !k.isEmpty {
                                return k
                            }
                            if let attrStr = item["activityAttributesType"]?.stringValue, !attrStr.isEmpty {
                                return attrStr
                            }
                            if let attrBlob = item["activityAttributesType"]?.dataValue,
                               let attrPlist = try? KeyedArchiveInspector.decodePlist(from: attrBlob, resolveKeyedArchives: true),
                               let attrName = attrPlist["attributesType"]?.stringValue,
                               !attrName.isEmpty {
                                return attrName
                            }
                            return nil
                        }()
                        let containerID = item["nativeCBI"]?.stringValue
                            ?? item["extensionIdentity"]?["containerBundleIdentifier"]?.stringValue
                        descriptors.append(.init(
                            index: rowIndex,
                            cleanBundleIdentifier: cleanID,
                            deviceIdentifier: deviceIdentifier(rawID),
                            descriptorType: dtype,
                            kind: resolvedKind,
                            displayName: item["displayName"]?.stringValue,
                            widgetDescription: item["widgetDescription"]?.stringValue,
                            containerBundleIdentifier: containerID,
                            rawPlist: item
                        ))
                        rowIndex += 1
                    }
                }
            }
        }

        var configured: [ChronoDatabaseSummary.ConfiguredWidgetRecord] = []
        if let stmt = prepare(db, "SELECT BundleIdentifier, WidgetIdentifier, DateAdded FROM WidgetMetadata ORDER BY DateAdded DESC") {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let rawID = columnText(stmt, 0) ?? ""
                let wid = columnText(stmt, 1) ?? ""
                let ts = sqlite3_column_double(stmt, 2)
                configured.append(.init(
                    cleanBundleIdentifier: cleanIdentifier(rawID),
                    deviceIdentifier: deviceIdentifier(rawID),
                    widgetIdentifier: wid,
                    dateAdded: Date(timeIntervalSince1970: ts)
                ))
            }
        }

        let hostCount = scalarCount(db, "SELECT COUNT(*) FROM HostConfigs")
        let pushCount = scalarCount(db, "SELECT COUNT(*) FROM PushSubscriptions")

        return ChronoDatabaseSummary(
            databaseURL: url,
            extensions: extensions,
            descriptors: descriptors,
            configuredWidgets: configured,
            hostConfigCount: hostCount,
            pushSubscriptionCount: pushCount
        )
    }

    private static func prepare(_ db: OpaquePointer, _ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        return stmt
    }

    private static func scalarCount(_ db: OpaquePointer, _ sql: String) -> Int {
        guard let stmt = prepare(db, sql) else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(stmt, 0))
    }

    private static func columnText(_ stmt: OpaquePointer, _ col: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: cStr)
    }

    private static func columnBlob(_ stmt: OpaquePointer, _ col: Int32) -> Data? {
        let len = Int(sqlite3_column_bytes(stmt, col))
        guard len > 0, let ptr = sqlite3_column_blob(stmt, col) else { return nil }
        return Data(bytes: ptr, count: len)
    }
}
