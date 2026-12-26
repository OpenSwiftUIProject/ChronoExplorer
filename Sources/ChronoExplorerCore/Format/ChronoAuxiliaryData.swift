import Foundation

// MARK: - ChronoAuxiliaryData

public struct ChronoAuxiliaryData: Sendable, Equatable {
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
        public var rawPlist: PlistValue

        public var formattedDate: String {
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

    public var multiValuedAxes: [EnvironmentAxis] {
        environmentAxes.filter(\.isMultiValued)
    }

    public var environmentPermutationCount: Int {
        environmentAxes.reduce(1) { partial, axis in
            partial * max(1, axis.values.count)
        }
    }

    public func stateIndex(entryIndex: Int, selectedAxisIndices: [String: Int]) -> Int? {
        stateCoordinates.first { coord in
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

    /// Selects the most visually complete initial state (preferring Entry #0, Light, Unredacted, FullColor with Background Shown).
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
                score += 20
            } else if label.contains("Privacy") {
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
        guard stateCoordinates.indices.contains(stateIndex),
              let axis = environmentAxes.first(where: { $0.key == "colorScheme" }),
              let valueIndex = stateCoordinates[stateIndex].axisValueIndices["colorScheme"],
              axis.values.indices.contains(valueIndex)
        else {
            return nil
        }
        return axis.values[valueIndex].stringValue?.lowercased() == "dark"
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
