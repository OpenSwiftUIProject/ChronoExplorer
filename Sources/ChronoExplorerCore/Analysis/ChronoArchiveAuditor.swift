import CoreGraphics
import Foundation

// MARK: - ChronoAuditFinding

public struct ChronoAuditFinding: Sendable, Equatable, Codable, Identifiable {
    public enum Severity: String, Sendable, Equatable, Codable {
        case pass = "pass"
        case info = "info"
        case warning = "warn"
        case error = "error"

        public var badgeText: String {
            switch self {
            case .pass: return "PASS"
            case .info: return "INFO"
            case .warning: return "WARN"
            case .error: return "FAIL"
            }
        }
    }

    public var id: String { "\(ruleID)-\(relatedStateIndex ?? -1)-\(relatedAttachmentIndex ?? -1)" }
    public var ruleID: String
    public var severity: Severity
    public var title: String
    public var detail: String
    public var recommendation: String?
    public var relatedStateIndex: Int?
    public var relatedAttachmentIndex: Int?

    public init(
        ruleID: String,
        severity: Severity,
        title: String,
        detail: String,
        recommendation: String? = nil,
        relatedStateIndex: Int? = nil,
        relatedAttachmentIndex: Int? = nil
    ) {
        self.ruleID = ruleID
        self.severity = severity
        self.title = title
        self.detail = detail
        self.recommendation = recommendation
        self.relatedStateIndex = relatedStateIndex
        self.relatedAttachmentIndex = relatedAttachmentIndex
    }
}

// MARK: - ChronoArchiveAuditReport

public struct ChronoArchiveAuditReport: Sendable, Equatable, Codable {
    public var archiveRole: ChronoAuxiliaryData.ArchiveRole
    public var archiveBytes: Int
    public var stateCount: Int
    public var uniqueStateCount: Int
    public var attachmentCount: Int
    public var largestImageAttachmentIndex: Int?
    public var largestImageBytes: Int?
    public var largestImageDimensions: String?
    public var interactiveRegionCount: Int
    public var undersizedHotspotCount: Int
    public var findings: [ChronoAuditFinding]

    public var warningOrErrorCount: Int {
        findings.filter { $0.severity == .warning || $0.severity == .error }.count
    }

    public var hasFailures: Bool {
        warningOrErrorCount > 0
    }
}

// MARK: - ChronoArchiveAuditor

public enum ChronoArchiveAuditor {
    /// Minimum recommended HIG tap dimension on Home Screen / Lock Screen / Dynamic Island Expanded.
    public static let minimumHIGTapDimension: CGFloat = 28.0

    public static func audit(archive: ChronoBinaryArchive) -> ChronoArchiveAuditReport {
        let isLiveActivity = archive.isLiveActivity
        let role: ChronoAuxiliaryData.ArchiveRole = isLiveActivity ? .liveActivity : .widgetTimeline
        var findings: [ChronoAuditFinding] = []

        // 1. Archive & Bitmap Footprint (30 MB Extension Jetsam & ChronoCore Activity Archive Budget)
        var largestImgIdx: Int?
        var largestImgBytes = 0
        var largestImgDims: String?
        var largestUncompressedRGBA = 0

        for att in archive.attachments {
            if case .image(_, let w, let h) = att.kind {
                let bytes = Int(att.size)
                let rawRGBA = w * h * 4
                if bytes > largestImgBytes {
                    largestImgBytes = bytes
                    largestImgIdx = att.index
                    largestImgDims = "\(w)×\(h) px"
                    largestUncompressedRGBA = max(largestUncompressedRGBA, rawRGBA)
                }
            }
        }

        let kbString = String(format: "%.1f KB", Double(archive.fileSize) / 1024.0)
        let imgDesc = largestImgIdx.map {
            "largest bitmap: #\($0) (\(largestImgDims ?? "?") · \(Int(round(Double(largestImgBytes) / 1024.0))) KB)"
        } ?? "largest bitmap: none"

        let warnArchiveThreshold = isLiveActivity ? 1_500_000 : 4_000_000
        let errorArchiveThreshold = isLiveActivity ? 4_000_000 : 12_000_000

        if archive.fileSize >= errorArchiveThreshold {
            findings.append(ChronoAuditFinding(
                ruleID: "JETSAM-30MB",
                severity: .error,
                title: isLiveActivity
                    ? "Live Activity archive exceeds ChronoCore budget (\(kbString))"
                    : "Archive size risks 30 MB Widget Extension Jetsam (\(kbString))",
                detail: "Total archive \(kbString) across \(archive.attachments.count) attachments (\(archive.uniqueStateAttachmentCount)/\(archive.stateCount) unique state payloads; \(imgDesc)).",
                recommendation: "Downsample embedded images to 2x widget point bounds before archiving or stream vector RenderBox shapes.",
                relatedAttachmentIndex: largestImgIdx
            ))
        } else if archive.fileSize >= warnArchiveThreshold || largestUncompressedRGBA > 8_000_000 {
            findings.append(ChronoAuditFinding(
                ruleID: "JETSAM-30MB",
                severity: .warning,
                title: "Elevated archive / bitmap memory footprint (\(kbString))",
                detail: "Total archive \(kbString) across \(archive.attachments.count) attachments (\(archive.uniqueStateAttachmentCount)/\(archive.stateCount) unique state payloads; \(imgDesc)).",
                recommendation: "Keep decoded RGBA bitmaps under widget point dimensions × displayScale to stay well below the 30 MB extension ceiling.",
                relatedAttachmentIndex: largestImgIdx
            ))
        } else {
            findings.append(ChronoAuditFinding(
                ruleID: "JETSAM-30MB",
                severity: .pass,
                title: isLiveActivity
                    ? "Live Activity archive within ChronoCore & Jetsam budget"
                    : "Archive footprint well within 30 MB Jetsam budget",
                detail: "Total archive \(kbString) across \(archive.attachments.count) attachments (\(archive.uniqueStateAttachmentCount)/\(archive.stateCount) unique state payloads; \(imgDesc)). Note: ActivityKit remote push ContentState updates must remain <= 4 KB."
                    .replacingOccurrences(
                        of: isLiveActivity ? "" : " Note: ActivityKit remote push ContentState updates must remain <= 4 KB.",
                        with: ""
                    )
            ))
        }

        // 2. Live Activity Multi-Surface Check OR iOS 18 Widget .containerBackground Check
        if isLiveActivity {
            if let info = archive.auxiliaryData?.liveActivity {
                let surfaceSet = Set(info.surfaces.map(\.surface))
                let hasBanner = surfaceSet.contains(.lockScreenBanner)
                let requiredIsland: Set<ChronoAuxiliaryData.LiveActivitySurfaceKind> = [
                    .dynamicIslandExpanded,
                    .dynamicIslandCompactLeading,
                    .dynamicIslandCompactTrailing,
                    .dynamicIslandMinimal,
                ]
                let missingIsland = requiredIsland.subtracting(surfaceSet)

                if hasBanner && missingIsland.isEmpty {
                    let supp = surfaceSet.contains(.supplementalSmall) ? " + Smart Stack (.small)" : ""
                    findings.append(ChronoAuditFinding(
                        ruleID: "LIVE-ACTIVITY-SURFACES",
                        severity: .pass,
                        title: "Complete Lock Screen Banner & Dynamic Island coverage\(supp)",
                        detail: "Archive encodes \(info.surfaces.count) states across Lock Screen Banner and all 4 Dynamic Island regions (payloadID=\(info.payloadID), alerting=\(info.isAlerting))."
                    ))
                } else {
                    let missingNames = ([hasBanner ? nil : "Lock Screen Banner"] + missingIsland.map(\.displayName))
                        .compactMap { $0 }
                        .sorted()
                        .joined(separator: ", ")
                    findings.append(ChronoAuditFinding(
                        ruleID: "LIVE-ACTIVITY-SURFACES",
                        severity: .warning,
                        title: "Incomplete Live Activity presentation surfaces",
                        detail: "Missing expected Live Activity regions: \(missingNames).",
                        recommendation: "Provide Lock Screen banner content plus Dynamic Island expanded, compactLeading, compactTrailing, and minimal views in ActivityConfiguration."
                    ))
                }

                if info.isChatty {
                    findings.append(ChronoAuditFinding(
                        ruleID: "LIVE-ACTIVITY-BUDGET",
                        severity: .warning,
                        title: "Live Activity flagged as chatty (high update frequency)",
                        detail: "ChronoCore marked isChatty=true on payload \(info.payloadID), which may throttle remote push or background updates.",
                        recommendation: "Coalesce frequent state updates or use archival Text(timerInterval:) / ProgressView(timerInterval:) for 1-second countdowns."
                    ))
                }
            } else {
                findings.append(ChronoAuditFinding(
                    ruleID: "LIVE-ACTIVITY-SURFACES",
                    severity: .info,
                    title: "Live Activity archive without decoded CompositeViewStates JSON",
                    detail: "Archive contains \(archive.stateCount) view states; open individual states to inspect Lock Screen and Dynamic Island layouts."
                ))
            }
        } else {
            let hasContainerTag = archive.allFactoryIDs.contains {
                $0.contains("WidgetContentLayerTag")
            }
            if hasContainerTag {
                findings.append(ChronoAuditFinding(
                    ruleID: "IOS18-CONTAINER-BG",
                    severity: .pass,
                    title: "Adopts iOS 17/18 .containerBackground removable layer",
                    detail: "WidgetContentLayerTag present; StandBy, Lock Screen, and iOS 18 Tinted/Accented Home Screen can cleanly strip or replace the container background."
                ))
            } else {
                findings.append(ChronoAuditFinding(
                    ruleID: "IOS18-CONTAINER-BG",
                    severity: .warning,
                    title: "Missing WidgetContentLayerTag (.containerBackground)",
                    detail: "No WidgetContentLayerTag found in DisplayList; StandBy and iOS 18 Tinted/Accented modes cannot strip a full-bleed background.",
                    recommendation: "Move your root background fill into .containerBackground(for: .widget) { ... }."
                ))
            }
        }

        // 3. Lock Screen Privacy Redaction Check
        let hasMetaPrivacy = archive.auxiliaryData?.viewMetadata.contains(where: \.containsPrivacyRedactions) == true
            || archive.auxiliaryData?.liveActivity?.surfaces.contains(where: \.containsPrivacyRedactions) == true
        let hasNodePrivacy = archive.inspectedStates.values.contains { state in
            containsPrivacyProperty(in: state.rootNodes)
        }
        if hasMetaPrivacy || hasNodePrivacy {
            findings.append(ChronoAuditFinding(
                ruleID: "PRIVACY-REDACTION",
                severity: .pass,
                title: "Lock Screen privacy redaction regions active",
                detail: "Archive encodes privacy-sensitive placeholder masks when the device is passcode-locked."
            ))
        } else {
            findings.append(ChronoAuditFinding(
                ruleID: "PRIVACY-REDACTION",
                severity: .info,
                title: "No .privacySensitive() regions marked",
                detail: "All content remains unredacted on a locked Lock Screen / Always-On Display.",
                recommendation: "Apply .privacySensitive() to personal text or account numbers if shown while locked."
            ))
        }

        // 4. HIG Interactive Hotspot Size & Overlap Audit (Sample representative states)
        var checkedRepresentativeStates: [Int] = []
        if isLiveActivity, let surfaces = archive.auxiliaryData?.liveActivity?.surfaces {
            // Check first state of each non-compact surface (compact island taps open the whole app via widgetURL)
            var seen = Set<ChronoAuxiliaryData.LiveActivitySurfaceKind>()
            for s in surfaces where s.surface == .lockScreenBanner || s.surface == .dynamicIslandExpanded || s.surface == .supplementalSmall {
                if seen.insert(s.surface).inserted {
                    checkedRepresentativeStates.append(s.stateIndex)
                }
            }
        }
        if checkedRepresentativeStates.isEmpty && archive.stateCount > 0 {
            checkedRepresentativeStates = [archive.auxiliaryData?.preferredInitialStateIndex ?? 0]
        }

        var interactiveRegions: [(stateIndex: Int, region: ChronoHitRegion)] = []
        var undersized: [(stateIndex: Int, region: ChronoHitRegion)] = []

        for sIdx in checkedRepresentativeStates {
            let regions = ChronoHitMapExtractor.extractRegions(in: archive, stateIndex: sIdx)
            for r in regions where r.category == .interactive {
                interactiveRegions.append((sIdx, r))
                if r.frame.width < minimumHIGTapDimension || r.frame.height < minimumHIGTapDimension {
                    undersized.append((sIdx, r))
                }
            }
        }

        if !undersized.isEmpty {
            let first = undersized[0]
            let targetSuffix = first.region.actionTarget.map { " → \($0)" } ?? ""
            findings.append(ChronoAuditFinding(
                ruleID: "HIG-HIT-TARGETS",
                severity: .warning,
                title: "\(undersized.count) interactive hotspot(s) smaller than \(Int(minimumHIGTapDimension))×\(Int(minimumHIGTapDimension)) pt HIG target",
                detail: "State #\(first.stateIndex) \(first.region.factoryID ?? first.region.title) @ \(first.region.formattedFrame)\(targetSuffix).",
                recommendation: "Expand Link / Button(intent:) hit frames to at least 28×28 pt (44×44 pt ideal) so finger taps do not miss and launch the container app.",
                relatedStateIndex: first.stateIndex,
                relatedAttachmentIndex: first.region.attachmentIndex
            ))
        } else if !interactiveRegions.isEmpty {
            let first = interactiveRegions[0]
            let targetSuffix = first.region.actionTarget.map { " → \($0)" } ?? ""
            findings.append(ChronoAuditFinding(
                ruleID: "HIG-HIT-TARGETS",
                severity: .pass,
                title: "\(interactiveRegions.count) interactive hotspot(s) pass HIG tap-size check",
                detail: "State #\(first.stateIndex) \(first.region.factoryID ?? first.region.title) @ \(first.region.formattedFrame)\(targetSuffix).",
                relatedStateIndex: first.stateIndex,
                relatedAttachmentIndex: first.region.attachmentIndex
            ))
        } else {
            let rootURL = archive.auxiliaryData?.viewMetadata.compactMap(\.url).first
                ?? archive.auxiliaryData?.liveActivity?.jindoWidgetURL
            let urlDesc = rootURL.map { " (\($0))" } ?? ""
            findings.append(ChronoAuditFinding(
                ruleID: "HIG-HIT-TARGETS",
                severity: .info,
                title: "Whole-surface tap target only (widgetURL)\(urlDesc.isEmpty ? "" : " configured")",
                detail: "No fine-grained Link / Button(intent:) sub-regions encoded\(urlDesc)."
            ))
        }

        // 5. External Private Leaf View Factories Check
        var allExternalLeaves = Set<String>()
        var emptyDrawableState: Int?
        for idx in 0..<archive.stateCount {
            let leaves = archive.externalLeafViewFactories(forState: idx)
            allExternalLeaves.formUnion(leaves)
            if !leaves.isEmpty && !archive.hasDrawablePrimitives(forState: idx) && emptyDrawableState == nil {
                emptyDrawableState = idx
            }
        }
        if !allExternalLeaves.isEmpty {
            findings.append(ChronoAuditFinding(
                ruleID: "EXTERNAL-LEAF-FACTORIES",
                severity: emptyDrawableState != nil ? .warning : .info,
                title: "References external private _ArchivableView factory (\(allExternalLeaves.count))",
                detail: "Factories: \(allExternalLeaves.sorted().joined(separator: ", ")). Host process must register matching decoders to render these subviews.",
                relatedStateIndex: emptyDrawableState
            ))
        }

        return ChronoArchiveAuditReport(
            archiveRole: role,
            archiveBytes: archive.fileSize,
            stateCount: archive.stateCount,
            uniqueStateCount: archive.uniqueStateAttachmentCount,
            attachmentCount: archive.attachments.count,
            largestImageAttachmentIndex: largestImgIdx,
            largestImageBytes: largestImgIdx != nil ? largestImgBytes : nil,
            largestImageDimensions: largestImgDims,
            interactiveRegionCount: interactiveRegions.count,
            undersizedHotspotCount: undersized.count,
            findings: findings
        )
    }

    private static func containsPrivacyProperty(in nodes: [DisplayListNode]) -> Bool {
        for node in nodes {
            if node.title == "Properties", node.subtitle?.contains("privacySensitive") == true {
                return true
            }
            if containsPrivacyProperty(in: node.children) {
                return true
            }
        }
        return false
    }
}
