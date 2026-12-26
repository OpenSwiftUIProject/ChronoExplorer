import CoreGraphics
import Foundation

// MARK: - ChronoAuxiliaryData

public struct ChronoAuxiliaryData: Sendable, Equatable {
    public enum ArchiveRole: String, Sendable, Equatable, Codable {
        case widgetTimeline = "widget"
        case liveActivity = "liveActivity"
    }

    public enum LiveActivitySurfaceKind: String, Sendable, Equatable, Codable, CaseIterable {
        case lockScreenBanner = "lockScreenBanner"
        case supplementalSmall = "supplementalSmall"
        case dynamicIslandExpanded = "dynamicIslandExpanded"
        case dynamicIslandCompactLeading = "dynamicIslandCompactLeading"
        case dynamicIslandCompactTrailing = "dynamicIslandCompactTrailing"
        case dynamicIslandMinimal = "dynamicIslandMinimal"

        public var displayName: String {
            switch self {
            case .lockScreenBanner: return "Lock Screen Banner"
            case .supplementalSmall: return "Smart Stack (Small)"
            case .dynamicIslandExpanded: return "Dynamic Island · Expanded"
            case .dynamicIslandCompactLeading: return "Dynamic Island · Compact Leading"
            case .dynamicIslandCompactTrailing: return "Dynamic Island · Compact Trailing"
            case .dynamicIslandMinimal: return "Dynamic Island · Minimal"
            }
        }

        public var isDynamicIsland: Bool {
            switch self {
            case .dynamicIslandExpanded,
                 .dynamicIslandCompactLeading,
                 .dynamicIslandCompactTrailing,
                 .dynamicIslandMinimal:
                return true
            case .lockScreenBanner, .supplementalSmall:
                return false
            }
        }
    }

    public struct LiveActivitySurfaceInfo: Sendable, Equatable, Codable, Identifiable {
        public var id: Int { stateIndex }
        public var stateIndex: Int
        public var surface: LiveActivitySurfaceKind
        public var bounds: CGRect?
        public var cornerRadius: CGFloat?
        public var containsPrivacyRedactions: Bool
        public var archivedFamily: String?
        public var environmentSummary: String?

        public init(
            stateIndex: Int,
            surface: LiveActivitySurfaceKind,
            bounds: CGRect? = nil,
            cornerRadius: CGFloat? = nil,
            containsPrivacyRedactions: Bool = false,
            archivedFamily: String? = nil,
            environmentSummary: String? = nil
        ) {
            self.stateIndex = stateIndex
            self.surface = surface
            self.bounds = bounds
            self.cornerRadius = cornerRadius
            self.containsPrivacyRedactions = containsPrivacyRedactions
            self.archivedFamily = archivedFamily
            self.environmentSummary = environmentSummary
        }
    }

    public struct LiveActivityInfo: Sendable, Equatable, Codable {
        public var activityID: String?
        public var payloadID: String
        public var isAlerting: Bool
        public var isChatty: Bool
        public var startViewIndexForJindo: Int
        public var hasDynamicIsland: Bool
        public var jindoWidgetURL: String?
        public var jindoKeyColorSummary: String?
        public var surfaces: [LiveActivitySurfaceInfo]

        public init(
            activityID: String? = nil,
            payloadID: String,
            isAlerting: Bool = false,
            isChatty: Bool = false,
            startViewIndexForJindo: Int,
            hasDynamicIsland: Bool,
            jindoWidgetURL: String? = nil,
            jindoKeyColorSummary: String? = nil,
            surfaces: [LiveActivitySurfaceInfo]
        ) {
            self.activityID = activityID
            self.payloadID = payloadID
            self.isAlerting = isAlerting
            self.isChatty = isChatty
            self.startViewIndexForJindo = startViewIndexForJindo
            self.hasDynamicIsland = hasDynamicIsland
            self.jindoWidgetURL = jindoWidgetURL
            self.jindoKeyColorSummary = jindoKeyColorSummary
            self.surfaces = surfaces
        }
    }

    public struct SystemVersionInfo: Sendable, Equatable {
        public var platform: Int?
        public var sdk: Int?

        public var formattedSDK: String? {
            guard let sdk else { return nil }
            let major = (sdk >> 16) & 0xFF
            let minor = (sdk >> 8) & 0xFF
            let patch = sdk & 0xFF
            if patch == 0 {
                return "\(major).\(minor)"
            }
            return "\(major).\(minor).\(patch)"
        }

        public var platformName: String {
            switch platform {
            case 1: return "macOS"
            case 2: return "iOS"
            case 3: return "tvOS"
            case 4: return "watchOS"
            case 6: return "Mac Catalyst"
            case 11: return "visionOS"
            default: return platform.map { "Platform(\($0))" } ?? "Unknown"
            }
        }
    }

    public struct ExtensionBundleInfo: Sendable, Equatable {
        public var containerBundleIdentifier: String?
        public var extensionBundleIdentifier: String?
        public var version: String?
        public var url: String?
    }

    public struct WidgetIdentityInfo: Sendable, Equatable {
        public var kind: String?
        public var familyRawValue: Int?
        public var extensionBundleIdentifier: String?
        public var containerBundleIdentifier: String?
        public var activityIdentifier: String?
        public var hasIntent: Bool

        public var familyName: String? {
            guard let familyRawValue else { return nil }
            return Self.name(forFamilyRawValue: familyRawValue)
        }

        public static func name(forFamilyRawValue raw: Int) -> String {
            switch raw {
            case 0: return "systemSmall"
            case 1: return "systemSmall"
            case 2: return "systemMedium"
            case 3: return "systemLarge"
            case 4: return "systemExtraLarge"
            case 5: return "accessoryCircular"
            case 6: return "accessoryRectangular"
            case 7: return "accessoryInline"
            case 8: return "accessoryCorner"
            default: return "family(\(raw))"
            }
        }
    }

    public struct TimelineEntryInfo: Sendable, Equatable, Identifiable {
        public var id: Int { index }
        public var index: Int
        public var date: Date?
        public var isPlaceholderDate: Bool
        public var customLabel: String?
        public var rawPlist: PlistValue

        public init(
            index: Int,
            date: Date?,
            isPlaceholderDate: Bool,
            customLabel: String? = nil,
            rawPlist: PlistValue
        ) {
            self.index = index
            self.date = date
            self.isPlaceholderDate = isPlaceholderDate
            self.customLabel = customLabel
            self.rawPlist = rawPlist
        }

        public var formattedDate: String {
            if let customLabel, !customLabel.isEmpty {
                return customLabel
            }
            guard let date else { return "Entry #\(index)" }
            if isPlaceholderDate {
                return "Placeholder (distantPast)"
            }
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .medium
            return formatter.string(from: date)
        }
    }

    public struct EnvironmentAxis: Sendable, Equatable, Identifiable {
        public var id: String { key }
        public var key: String
        public var values: [PlistValue]
        public var displayValues: [String]

        public var isMultiValued: Bool {
            values.count > 1
        }

        public var friendlyName: String {
            switch key {
            case "colorScheme": return "Color Scheme"
            case "widgetRenderScheme": return "Render Scheme"
            case "redactionReasons": return "Redaction"
            case "contentSizeCategory": return "Dynamic Type"
            case "colorSchemeContrast": return "Contrast"
            case "legibilityWeight": return "Legibility"
            case "isLuminanceReduced": return "Luminance"
            case "showsWidgetLabel": return "Widget Label"
            default: return key
            }
        }
    }

    public struct StateViewMetadata: Sendable, Equatable {
        public var index: Int
        public var containsInteractiveControls: Bool
        public var containsPrivacyRedactions: Bool
        public var supportsForeground: Bool
        public var url: String?
        public var hasAuxiliaryMetadata: Bool
        public var rawPlist: PlistValue
    }

    public struct StateCoordinate: Sendable, Equatable, Identifiable {
        public var id: Int { stateIndex }
        public var stateIndex: Int
        public var entryIndex: Int
        public var environmentPermutationIndex: Int
        public var axisValueIndices: [String: Int]
        public var summaryLabel: String
    }

    public var role: ArchiveRole
    public var liveActivity: LiveActivityInfo?
    public var archiveVersion: Int?
    public var creationDate: Date?
    public var systemVersion: SystemVersionInfo?
    public var extensionBundle: ExtensionBundleInfo?
    public var widget: WidgetIdentityInfo?
    public var entries: [TimelineEntryInfo]
    public var environmentAxes: [EnvironmentAxis]
    public var viewMetadata: [StateViewMetadata]
    public var stateCoordinates: [StateCoordinate]
    public var rawPlist: PlistValue

    public var isLiveActivity: Bool {
        role == .liveActivity
    }

    public func liveActivitySurface(forState index: Int) -> LiveActivitySurfaceInfo? {
        liveActivity?.surfaces.first(where: { $0.stateIndex == index })
    }

    public func metricsSize(forState index: Int) -> CGSize? {
        guard let bounds = liveActivitySurface(forState: index)?.bounds,
              bounds.width > 0, bounds.height > 0 else {
            return nil
        }
        return bounds.size
    }

    public func cornerRadius(forState index: Int) -> CGFloat? {
        guard let r = liveActivitySurface(forState: index)?.cornerRadius, r >= 0 else {
            return nil
        }
        return r
    }

    public var multiValuedAxes: [EnvironmentAxis] {
        environmentAxes.filter(\.isMultiValued)
    }

    public var environmentPermutationCount: Int {
        environmentAxes.reduce(1) { partial, axis in
            partial * max(1, axis.values.count)
        }
    }

    public func stateIndex(entryIndex: Int, selectedAxisIndices: [String: Int]) -> Int? {
        if isLiveActivity {
            if let exact = stateCoordinates.first(where: { coord in
                guard coord.entryIndex == entryIndex else { return false }
                for axis in multiValuedAxes {
                    if let wanted = selectedAxisIndices[axis.key],
                       let actual = coord.axisValueIndices[axis.key],
                       actual != wanted {
                        return false
                    }
                }
                return true
            }) {
                return exact.stateIndex
            }
            return stateCoordinates.first(where: { $0.entryIndex == entryIndex })?.stateIndex
        }

        return stateCoordinates.first { coord in
            guard coord.entryIndex == entryIndex else { return false }
            for axis in multiValuedAxes {
                if let wanted = selectedAxisIndices[axis.key],
                   coord.axisValueIndices[axis.key] != wanted {
                    return false
                }
            }
            return true
        }?.stateIndex
    }

    /// Selects the most visually complete initial state (preferring Entry #0 / Lock Screen Banner, Light, Unredacted, FullColor with Background Shown).
    public var preferredInitialStateIndex: Int {
        guard !stateCoordinates.isEmpty else { return 0 }
        var bestIndex = 0
        var bestScore = Int.min

        for coord in stateCoordinates {
            var score = 0
            if coord.entryIndex == 0 {
                score += 100
            } else {
                score -= coord.entryIndex * 5
            }
            let label = coord.summaryLabel
            if label.contains("Lock Screen Banner") {
                score += 40
            }
            if label.contains("FullColor (BG:Shown)") {
                score += 50
            } else if label.contains("FullColor") {
                score += 30
            } else if label.contains("(BG:Shown)") {
                score += 15
            }
            if label.contains("Vibrant") {
                score -= 20
            }
            if label.contains("Unredacted") {
                score += 25
            } else if label.contains("Privacy") {
                score -= 15
            } else if label.contains("Placeholder") {
                score -= 30
            }
            if label.contains("Active Luminance") {
                score += 25
            } else if label.contains("Always-On") {
                score -= 15
            }
            if label.contains("Light") {
                score += 10
            }
            if score > bestScore {
                bestScore = score
                bestIndex = coord.stateIndex
            }
        }
        return bestIndex
    }

    /// The archived `colorScheme` of a state, or `nil` when the archive does not record one.
    public func isDarkAppearance(stateIndex: Int) -> Bool? {
        if liveActivitySurface(forState: stateIndex)?.surface.isDynamicIsland == true {
            return true
        }
        guard stateCoordinates.indices.contains(stateIndex) else {
            return nil
        }
        if let axis = environmentAxes.first(where: { $0.key == "colorScheme" }),
           let valueIndex = stateCoordinates[stateIndex].axisValueIndices["colorScheme"],
           axis.values.indices.contains(valueIndex) {
            return axis.values[valueIndex].stringValue?.lowercased() == "dark"
        }
        return nil
    }

    public func isVibrantMode(stateIndex: Int) -> Bool {
        guard stateCoordinates.indices.contains(stateIndex) else { return false }
        return stateCoordinates[stateIndex].summaryLabel.contains("Vibrant")
    }

    public func hasExplicitBackgroundShown(stateIndex: Int) -> Bool {
        guard stateCoordinates.indices.contains(stateIndex) else { return false }
        return stateCoordinates[stateIndex].summaryLabel.contains("BG:Shown")
    }

    public static func parse(from data: Data, totalStates: Int) throws -> ChronoAuxiliaryData {
        if let firstNonWS = data.first(where: { $0 != 0x20 && $0 != 0x0A && $0 != 0x0D && $0 != 0x09 }),
           firstNonWS == UInt8(ascii: "{"),
           let jsonRoot = try? KeyedArchiveInspector.decodeJSON(from: data),
           (jsonRoot["left"] != nil || jsonRoot["payloadID"] != nil || jsonRoot["startViewIndexForRight"] != nil) {
            return parseLiveActivityCompositeJSON(root: jsonRoot, totalStates: totalStates)
        }

        let root = try KeyedArchiveInspector.decodePlist(from: data, resolveKeyedArchives: true)

        let archiveVersion = root["archiveVersion"]?.intValue
        let creationDate = root["creationDate"]?.dateValue

        let sysInfo: SystemVersionInfo? = root["systemVersion"].map { sys in
            SystemVersionInfo(platform: sys["platform"]?.intValue, sdk: sys["sdk"]?.intValue)
        }

        let extInfo: ExtensionBundleInfo? = root["extensionBundle"].map { ext in
            let idNode = ext["identifier"]
            return ExtensionBundleInfo(
                containerBundleIdentifier: idNode?["containerBundleIdentifier"]?.stringValue,
                extensionBundleIdentifier: idNode?["extensionBundleIdentifier"]?.stringValue ?? idNode?.stringValue,
                version: ext["version"]?.stringValue,
                url: ext["url"]?["relative"]?.stringValue ?? ext["url"]?.stringValue
            )
        }

        let widgetInfo: WidgetIdentityInfo? = root["widget"].map { w in
            let extID = w["extensionIdentity"]
            return WidgetIdentityInfo(
                kind: w["kind"]?.stringValue,
                familyRawValue: w["family"]?.intValue,
                extensionBundleIdentifier: extID?["extensionBundleIdentifier"]?.stringValue ?? w["extensionBundleIdentifier"]?.stringValue,
                containerBundleIdentifier: extID?["containerBundleIdentifier"]?.stringValue ?? w["containerBundleIdentifier"]?.stringValue,
                activityIdentifier: w["activityIdentifier"]?.stringValue,
                hasIntent: (w["intentReference"] != nil && w["intentReference"] != .null) || (w["intent"] != nil && w["intent"] != .null)
            )
        }

        let entries: [TimelineEntryInfo] = (root["entryMetadata"]?.arrayValue ?? []).enumerated().map { idx, item in
            let date = item["date"]?.dateValue
            let isPlaceholder = date.map { $0 <= Date(timeIntervalSinceReferenceDate: -60_000_000_000) } ?? false
            return TimelineEntryInfo(
                index: idx,
                date: date,
                isPlaceholderDate: isPlaceholder,
                rawPlist: item
            )
        }

        var axes: [EnvironmentAxis] = []
        if let envEntries = root["environment"]?.dictionaryEntries {
            for entry in envEntries.sorted(by: { $0.key < $1.key }) {
                let vals = entry.value.arrayValue ?? [entry.value]
                let displayVals = vals.map { Self.formatAxisValue(key: entry.key, value: $0) }
                axes.append(EnvironmentAxis(key: entry.key, values: vals, displayValues: displayVals))
            }
        }

        let viewMeta: [StateViewMetadata] = (root["viewMetadata"]?.arrayValue ?? []).enumerated().map { idx, item in
            StateViewMetadata(
                index: idx,
                containsInteractiveControls: item["containsInteractiveControls"]?.boolValue ?? false,
                containsPrivacyRedactions: item["containsPrivacyRedactions"]?.boolValue ?? false,
                supportsForeground: item["supportsForeground"]?.boolValue ?? false,
                url: item["url"]?["relative"]?.stringValue ?? item["url"]?.stringValue,
                hasAuxiliaryMetadata: item["auxiliaryMetadata"] != nil && item["auxiliaryMetadata"] != .null,
                rawPlist: item
            )
        }

        let coordinates = Self.buildStateCoordinates(
            totalStates: totalStates,
            entryCount: max(1, entries.count),
            axes: axes
        )

        return ChronoAuxiliaryData(
            role: .widgetTimeline,
            liveActivity: nil,
            archiveVersion: archiveVersion,
            creationDate: creationDate,
            systemVersion: sysInfo,
            extensionBundle: extInfo,
            widget: widgetInfo,
            entries: entries,
            environmentAxes: axes,
            viewMetadata: viewMeta,
            stateCoordinates: coordinates,
            rawPlist: root
        )
    }

    // MARK: - iOS 18.5 WidgetKit.ActivityArchivedViewCollection JSON Parser

    private static func parseLiveActivityCompositeJSON(
        root: PlistValue,
        totalStates: Int
    ) -> ChronoAuxiliaryData {
        let leftNode = root["left"] ?? root
        let rightNode = root["right"]
        let payloadID = root["payloadID"]?.stringValue ?? leftNode["id"]?.stringValue ?? "live-activity"
        let isAlerting = root["isAlerting"]?.boolValue ?? false
        let isChatty = root["isChatty"]?.boolValue ?? false
        let activityUUID = leftNode["id"]?.stringValue

        let leftEntryMeta = decodeIndexedMetadataMap(leftNode["viewEntryMetadataByViewIndex"])
        let rightEntryMeta = decodeIndexedMetadataMap(rightNode?["viewEntryMetadataByViewIndex"])

        let rawSplit = root["startViewIndexForRight"]?.intValue
            ?? (leftEntryMeta.keys.max().map { $0 + 1 })
            ?? (rightNode != nil ? max(0, totalStates - max(4, rightEntryMeta.count)) : totalStates)
        let jindoStart = min(max(0, rawSplit), totalStates)
        let hasJindo = (rightNode != nil && rightNode != .null && jindoStart < totalStates)

        let leftAxes = parseEnvironmentAxes(from: leftNode["environment"])
        let rightAxes = parseEnvironmentAxes(from: rightNode?["environment"])

        let leftMultiAxes = leftAxes.filter(\.isMultiValued)
        let leftEnvCount = max(1, leftMultiAxes.reduce(1) { $0 * $1.values.count })
        let rightMultiAxes = rightAxes.filter(\.isMultiValued)
        let rightEnvCount = max(1, rightMultiAxes.reduce(1) { $0 * $1.values.count })

        let jindoURL = rightNode?["widgetURL"]?["relative"]?.stringValue
            ?? rightNode?["widgetURL"]?.stringValue
        let jindoKeyColor = rightNode?["keyColor"].map(\.shortSummary)

        let defaultActivityFamily = decodeActivityFamily(leftNode["archivedFamily"])

        var surfaces: [LiveActivitySurfaceInfo] = []
        var viewMeta: [StateViewMetadata] = []
        var coords: [StateCoordinate] = []
        var surfaceOrder: [LiveActivitySurfaceKind] = []

        func entryIndex(for kind: LiveActivitySurfaceKind) -> Int {
            if let idx = surfaceOrder.firstIndex(of: kind) {
                return idx
            }
            surfaceOrder.append(kind)
            return surfaceOrder.count - 1
        }

        for stateIdx in 0..<totalStates {
            if stateIdx < jindoStart {
                let metaNode = leftEntryMeta[stateIdx]
                let fam = decodeActivityFamily(metaNode?["archivedFamily"]) ?? defaultActivityFamily
                let bounds = decodeBounds(metaNode?["metrics"]?["bounds"])
                let corner = metaNode?["metrics"]?["cornerRadius"]?.doubleValue.map { CGFloat($0) }
                let hasPrivacy = metaNode?["containsPrivacyRedactions"]?.boolValue ?? false

                let isSmallFamily = (fam == "small") || (bounds.map { $0.width > 0 && $0.width <= 200 } == true)
                let surfaceKind: LiveActivitySurfaceKind = isSmallFamily ? .supplementalSmall : .lockScreenBanner
                let eIdx = entryIndex(for: surfaceKind)

                let (axisMap, envBadges) = resolveAxisChoice(
                    permutationIndex: stateIdx % leftEnvCount,
                    multiAxes: leftMultiAxes
                )
                let envLabel = envBadges.isEmpty ? nil : envBadges.joined(separator: " · ")
                let summary = envLabel.map { "\(surfaceKind.displayName) · \($0)" } ?? surfaceKind.displayName

                surfaces.append(LiveActivitySurfaceInfo(
                    stateIndex: stateIdx,
                    surface: surfaceKind,
                    bounds: bounds,
                    cornerRadius: corner,
                    containsPrivacyRedactions: hasPrivacy,
                    archivedFamily: fam,
                    environmentSummary: envLabel
                ))
                viewMeta.append(StateViewMetadata(
                    index: stateIdx,
                    containsInteractiveControls: false,
                    containsPrivacyRedactions: hasPrivacy,
                    supportsForeground: false,
                    url: jindoURL,
                    hasAuxiliaryMetadata: metaNode != nil,
                    rawPlist: metaNode ?? .null
                ))
                coords.append(StateCoordinate(
                    stateIndex: stateIdx,
                    entryIndex: eIdx,
                    environmentPermutationIndex: stateIdx % leftEnvCount,
                    axisValueIndices: axisMap,
                    summaryLabel: summary
                ))
            } else {
                let localIdx = stateIdx - jindoStart
                let metaNode = rightEntryMeta[localIdx] ?? rightEntryMeta[stateIdx]
                let bounds = decodeBounds(metaNode?["metrics"]?["bounds"])
                let corner = metaNode?["metrics"]?["cornerRadius"]?.doubleValue.map { CGFloat($0) }
                let hasPrivacy = metaNode?["containsPrivacyRedactions"]?.boolValue ?? false

                let tagSlot = (rightEnvCount > 1 && (totalStates - jindoStart) >= 4 * rightEnvCount)
                    ? (localIdx / rightEnvCount)
                    : localIdx
                let surfaceKind = classifyJindoSurface(slot: tagSlot, bounds: bounds)
                let eIdx = entryIndex(for: surfaceKind)

                let (axisMap, envBadges) = resolveAxisChoice(
                    permutationIndex: localIdx % rightEnvCount,
                    multiAxes: rightMultiAxes
                )
                let envLabel = envBadges.isEmpty ? nil : envBadges.joined(separator: " · ")
                let summary = envLabel.map { "\(surfaceKind.displayName) · \($0)" } ?? surfaceKind.displayName

                surfaces.append(LiveActivitySurfaceInfo(
                    stateIndex: stateIdx,
                    surface: surfaceKind,
                    bounds: bounds,
                    cornerRadius: corner,
                    containsPrivacyRedactions: hasPrivacy,
                    archivedFamily: "jindo",
                    environmentSummary: envLabel
                ))
                viewMeta.append(StateViewMetadata(
                    index: stateIdx,
                    containsInteractiveControls: false,
                    containsPrivacyRedactions: hasPrivacy,
                    supportsForeground: false,
                    url: jindoURL,
                    hasAuxiliaryMetadata: metaNode != nil,
                    rawPlist: metaNode ?? .null
                ))
                coords.append(StateCoordinate(
                    stateIndex: stateIdx,
                    entryIndex: eIdx,
                    environmentPermutationIndex: localIdx % rightEnvCount,
                    axisValueIndices: axisMap,
                    summaryLabel: summary
                ))
            }
        }

        let entries: [TimelineEntryInfo] = surfaceOrder.enumerated().map { idx, surfaceKind in
            TimelineEntryInfo(
                index: idx,
                date: nil,
                isPlaceholderDate: false,
                customLabel: surfaceKind.displayName,
                rawPlist: .string(surfaceKind.rawValue)
            )
        }

        let liveInfo = LiveActivityInfo(
            activityID: activityUUID,
            payloadID: payloadID,
            isAlerting: isAlerting,
            isChatty: isChatty,
            startViewIndexForJindo: jindoStart,
            hasDynamicIsland: hasJindo,
            jindoWidgetURL: jindoURL,
            jindoKeyColorSummary: jindoKeyColor,
            surfaces: surfaces
        )

        let widgetIdentity = WidgetIdentityInfo(
            kind: root["attributesType"]?.stringValue ?? payloadID,
            familyRawValue: nil,
            extensionBundleIdentifier: root["extensionBundleIdentifier"]?.stringValue,
            containerBundleIdentifier: root["containerBundleIdentifier"]?.stringValue,
            activityIdentifier: activityUUID ?? payloadID,
            hasIntent: false
        )

        return ChronoAuxiliaryData(
            role: .liveActivity,
            liveActivity: liveInfo,
            archiveVersion: 1,
            creationDate: nil,
            systemVersion: SystemVersionInfo(platform: 2, sdk: 0x120500),
            extensionBundle: nil,
            widget: widgetIdentity,
            entries: entries,
            environmentAxes: leftAxes,
            viewMetadata: viewMeta,
            stateCoordinates: coords,
            rawPlist: root
        )
    }

    private static func parseEnvironmentAxes(from envNode: PlistValue?) -> [EnvironmentAxis] {
        guard let entries = envNode?.dictionaryEntries else { return [] }
        return entries.sorted(by: { $0.key < $1.key }).map { entry in
            let vals = entry.value.arrayValue ?? [entry.value]
            let displayVals = vals.map { Self.formatAxisValue(key: entry.key, value: $0) }
            return EnvironmentAxis(key: entry.key, values: vals, displayValues: displayVals)
        }
    }

    private static func resolveAxisChoice(
        permutationIndex: Int,
        multiAxes: [EnvironmentAxis]
    ) -> ([String: Int], [String]) {
        guard !multiAxes.isEmpty else { return ([:], []) }
        let envCount = multiAxes.reduce(1) { $0 * $1.values.count }
        var remaining = permutationIndex
        var stride = envCount
        var axisMap: [String: Int] = [:]
        var badges: [String] = []
        for axis in multiAxes {
            let count = axis.values.count
            stride = max(1, stride / count)
            let choice = (remaining / stride) % count
            remaining %= stride
            axisMap[axis.key] = choice
            badges.append(axis.displayValues[choice])
        }
        return (axisMap, badges)
    }

    private static func decodeIndexedMetadataMap(_ node: PlistValue?) -> [Int: PlistValue] {
        guard let node else { return [:] }
        var map: [Int: PlistValue] = [:]
        if let dictEntries = node.dictionaryEntries {
            for entry in dictEntries {
                if let idx = Int(entry.key) {
                    map[idx] = entry.value
                }
            }
        } else if let arr = node.arrayValue {
            // Swift Codable encodes non-String-keyed dictionaries as alternating [key0, val0, key1, val1, ...]
            if arr.count >= 2, arr[0].intValue != nil, arr[1].dictionaryEntries != nil {
                var i = 0
                while i + 1 < arr.count {
                    if let idx = arr[i].intValue {
                        map[idx] = arr[i + 1]
                    }
                    i += 2
                }
            } else {
                for (idx, item) in arr.enumerated() where item.dictionaryEntries != nil {
                    map[idx] = item
                }
            }
        }
        return map
    }

    private static func decodeBounds(_ node: PlistValue?) -> CGRect? {
        guard let node else { return nil }
        // Standard CoreGraphics CGRect Codable JSON: [[x, y], [width, height]]
        if let arr = node.arrayValue, arr.count == 2,
           let origin = arr[0].arrayValue, origin.count == 2,
           let size = arr[1].arrayValue, size.count == 2,
           let x = origin[0].doubleValue, let y = origin[1].doubleValue,
           let w = size[0].doubleValue, let h = size[1].doubleValue {
            return CGRect(x: x, y: y, width: w, height: h)
        }
        if let w = node["width"]?.doubleValue, let h = node["height"]?.doubleValue {
            let x = node["x"]?.doubleValue ?? 0
            let y = node["y"]?.doubleValue ?? 0
            return CGRect(x: x, y: y, width: w, height: h)
        }
        return nil
    }

    private static func decodeActivityFamily(_ node: PlistValue?) -> String? {
        guard let node else { return nil }
        if let str = node.stringValue { return str }
        if let raw = node.intValue {
            switch raw {
            case 0: return "small"
            case 1: return "medium"
            default: return "family(\(raw))"
            }
        }
        return nil
    }

    private static func classifyJindoSurface(slot: Int, bounds: CGRect?) -> LiveActivitySurfaceKind {
        if let tag = nodeJindoSlot(slot) {
            return tag
        }
        if let bounds {
            if bounds.height >= 70 || bounds.width >= 240 {
                return .dynamicIslandExpanded
            }
            if abs(bounds.width - bounds.height) <= 8 && bounds.width <= 48 {
                return .dynamicIslandMinimal
            }
        }
        return .dynamicIslandExpanded
    }

    private static func nodeJindoSlot(_ slot: Int) -> LiveActivitySurfaceKind? {
        // Matches WidgetKit.JindoViewTag raw order in iOS 18.5:
        // 0 = expanded, 1 = compactLeading, 2 = compactTrailing, 3 = compactMinimal
        switch slot {
        case 0: return .dynamicIslandExpanded
        case 1: return .dynamicIslandCompactLeading
        case 2: return .dynamicIslandCompactTrailing
        case 3: return .dynamicIslandMinimal
        default: return nil
        }
    }

    private static func buildStateCoordinates(
        totalStates: Int,
        entryCount: Int,
        axes: [EnvironmentAxis]
    ) -> [StateCoordinate] {
        let multiAxes = axes.filter(\.isMultiValued)
        let envCount = multiAxes.reduce(1) { $0 * $1.values.count }
        guard totalStates > 0 else { return [] }

        var result: [StateCoordinate] = []
        result.reserveCapacity(totalStates)

        for stateIdx in 0..<totalStates {
            let entryIdx: Int
            let envPermIdx: Int
            if envCount > 0, entryCount * envCount == totalStates {
                entryIdx = stateIdx / envCount
                envPermIdx = stateIdx % envCount
            } else {
                entryIdx = min(stateIdx, max(0, entryCount - 1))
                envPermIdx = envCount > 0 ? (stateIdx % envCount) : 0
            }

            var remaining = envPermIdx
            var stride = envCount
            var axisMap: [String: Int] = [:]
            var badges: [String] = []

            for axis in multiAxes {
                let count = axis.values.count
                stride = max(1, stride / count)
                let choice = (remaining / stride) % count
                remaining %= stride
                axisMap[axis.key] = choice
                badges.append(axis.displayValues[choice])
            }

            let summary: String
            if entryCount > 1 {
                if badges.isEmpty {
                    summary = "Entry #\(entryIdx)"
                } else {
                    summary = "Entry #\(entryIdx) · " + badges.joined(separator: " · ")
                }
            } else if !badges.isEmpty {
                summary = badges.joined(separator: " · ")
            } else {
                summary = "State #\(stateIdx)"
            }

            result.append(StateCoordinate(
                stateIndex: stateIdx,
                entryIndex: entryIdx,
                environmentPermutationIndex: envPermIdx,
                axisValueIndices: axisMap,
                summaryLabel: summary
            ))
        }
        return result
    }

    public static func formatAxisValue(key: String, value: PlistValue) -> String {
        switch key {
        case "colorScheme":
            return (value.stringValue ?? value.shortSummary).capitalized
        case "isLuminanceReduced":
            if let b = value.boolValue ?? value["rawValue"]?.boolValue {
                return b ? "Always-On (Dim)" : "Active Luminance"
            }
            return value.shortSummary
        case "redactionReasons":
            if let raw = value.intValue {
                if raw == 0 { return "Unredacted" }
                var parts: [String] = []
                if (raw & 1) != 0 { parts.append("Placeholder") }
                if (raw & 2) != 0 { parts.append("Privacy") }
                if (raw & 4) != 0 { parts.append("Invalidated") }
                return parts.isEmpty ? "Reasons(\(raw))" : parts.joined(separator: "+")
            }
            return value.shortSummary
        case "widgetRenderScheme":
            let mode = value["renderingMode"]?["mode"]?.intValue
            let bgPolicy = value["backgroundViewPolicy"]?.intValue
            let modeStr: String = switch mode {
            case 0: "FullColor"
            case 1: "Accented"
            case 2: "Vibrant"
            default: mode.map { "Mode(\($0))" } ?? "Default"
            }
            let bgStr: String = switch bgPolicy {
            case 0: "BG:Shown"
            case 1: "BG:Hidden"
            case 2: "BG:Removable"
            default: bgPolicy.map { "BG:\($0)" } ?? ""
            }
            return bgStr.isEmpty ? modeStr : "\(modeStr) (\(bgStr))"
        default:
            return value.shortSummary
        }
    }
}
