import ChronoExplorerCore
import CoreGraphics
import Foundation

// MARK: - ChronoMatrixVariant

public struct ChronoMatrixVariant: Sendable, Identifiable {
    public var id: String
    public var stateIndex: Int
    public var title: String
    public var subtitle: String
    public var configuration: ChronoRenderConfiguration
    public var pointSize: CGSize
    public var cornerRadius: CGFloat
    public var isDynamicIsland: Bool
    public var liveActivitySurface: ChronoAuxiliaryData.LiveActivitySurfaceKind?
    public var renderDurationMs: Double
    public var bitmap: ChronoRenderedBitmap

    public init(
        id: String,
        stateIndex: Int,
        title: String,
        subtitle: String,
        configuration: ChronoRenderConfiguration,
        pointSize: CGSize,
        cornerRadius: CGFloat,
        isDynamicIsland: Bool,
        liveActivitySurface: ChronoAuxiliaryData.LiveActivitySurfaceKind? = nil,
        renderDurationMs: Double,
        bitmap: ChronoRenderedBitmap
    ) {
        self.id = id
        self.stateIndex = stateIndex
        self.title = title
        self.subtitle = subtitle
        self.configuration = configuration
        self.pointSize = pointSize
        self.cornerRadius = cornerRadius
        self.isDynamicIsland = isDynamicIsland
        self.liveActivitySurface = liveActivitySurface
        self.renderDurationMs = renderDurationMs
        self.bitmap = bitmap
    }
}

// MARK: - ChronoMatrixReport

public struct ChronoMatrixReport: Sendable {
    public var variants: [ChronoMatrixVariant]
    public var totalDurationMs: Double

    public init(variants: [ChronoMatrixVariant], totalDurationMs: Double) {
        self.variants = variants
        self.totalDurationMs = totalDurationMs
    }
}

// MARK: - ChronoMatrixRenderer

@MainActor
public enum ChronoMatrixRenderer {
    /// Batch-renders representative timeline entry × environment permutations (or all Live Activity surfaces)
    /// directly from a `.chrono-timeline` or `.activity-archive` session on macOS.
    public static func renderMatrix(
        session: ChronoArchiveSession,
        scale: CGFloat = 2.0,
        maxTimelineEntries: Int = 4
    ) throws -> ChronoMatrixReport {
        let totalStart = DispatchTime.now().uptimeNanoseconds
        let specs = buildVariantSpecs(session: session, maxTimelineEntries: maxTimelineEntries)
        var renderedVariants: [ChronoMatrixVariant] = []
        renderedVariants.reserveCapacity(specs.count)

        for spec in specs {
            let t0 = DispatchTime.now().uptimeNanoseconds
            let bitmap = try session.renderBitmap(configuration: spec.configuration, scale: scale)
            let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            renderedVariants.append(ChronoMatrixVariant(
                id: spec.id,
                stateIndex: spec.configuration.stateIndex,
                title: spec.title,
                subtitle: spec.subtitle,
                configuration: spec.configuration,
                pointSize: bitmap.pointSize,
                cornerRadius: spec.cornerRadius,
                isDynamicIsland: spec.isDynamicIsland,
                liveActivitySurface: spec.liveActivitySurface,
                renderDurationMs: (dtMs * 10).rounded() / 10,
                bitmap: bitmap
            ))
        }

        let totalMs = Double(DispatchTime.now().uptimeNanoseconds - totalStart) / 1_000_000.0
        return ChronoMatrixReport(
            variants: renderedVariants,
            totalDurationMs: (totalMs * 10).rounded() / 10
        )
    }

    private struct VariantSpec {
        var id: String
        var title: String
        var subtitle: String
        var configuration: ChronoRenderConfiguration
        var cornerRadius: CGFloat
        var isDynamicIsland: Bool
        var liveActivitySurface: ChronoAuxiliaryData.LiveActivitySurfaceKind?
    }

    private static func buildVariantSpecs(
        session: ChronoArchiveSession,
        maxTimelineEntries: Int
    ) -> [VariantSpec] {
        let archive = session.binaryArchive
        guard session.stateCount > 0 else { return [] }

        // 1. Live Activity Archive: Lock Screen Banner (Light / Dark / Privacy / AOD / Placeholder) + Smart Stack + All Dynamic Island Views
        if archive.isLiveActivity, let live = archive.auxiliaryData?.liveActivity, !live.surfaces.isEmpty {
            let validSurfaces = live.surfaces.filter { $0.stateIndex < session.stateCount }
            if validSurfaces.count > 12 {
                return buildCuratedLiveActivitySpecs(session: session, surfaces: validSurfaces)
            }

            var specs: [VariantSpec] = []
            var addedBannerPrivacy = false

            for surf in validSurfaces {
                let size = session.defaultSize(forState: surf.stateIndex)
                let radius = session.defaultCornerRadius(forState: surf.stateIndex)
                let isIsland = surf.surface.isDynamicIsland
                let envText = surf.environmentSummary?.lowercased() ?? ""
                let isDark = isIsland || envText.contains("dark") || envText.contains("dim") || envText.contains("always-on")
                let title = surf.environmentSummary.map { "\(surf.surface.displayName) · \($0)" }
                    ?? surf.surface.displayName
                let sizeLabel = String(format: "%.0f×%.0f pt · State #%d", size.width, size.height, surf.stateIndex)

                specs.append(VariantSpec(
                    id: "la-state-\(surf.stateIndex)",
                    title: title,
                    subtitle: sizeLabel,
                    configuration: ChronoRenderConfiguration(
                        stateIndex: surf.stateIndex,
                        targetSize: size,
                        isDarkAppearance: isDark,
                        isPrivacyRedacted: false,
                        hideRemovableBackground: false
                    ),
                    cornerRadius: radius,
                    isDynamicIsland: isIsland,
                    liveActivitySurface: surf.surface
                ))

                if surf.surface == .lockScreenBanner && !addedBannerPrivacy {
                    addedBannerPrivacy = true
                    specs.append(VariantSpec(
                        id: "la-state-\(surf.stateIndex)-privacy",
                        title: "Lock Screen Banner · Passcode Privacy",
                        subtitle: String(format: "%.0f×%.0f pt · State #%d (Redacted)", size.width, size.height, surf.stateIndex),
                        configuration: ChronoRenderConfiguration(
                            stateIndex: surf.stateIndex,
                            targetSize: size,
                            isDarkAppearance: isDark,
                            isPrivacyRedacted: true,
                            hideRemovableBackground: false
                        ),
                        cornerRadius: radius,
                        isDynamicIsland: false,
                        liveActivitySurface: .lockScreenBanner
                    ))
                }
            }
            return specs
        }

        // 2. Widget Timeline Archive: Entry × Environment Contact Sheet
        let aux = archive.auxiliaryData
        let entryCount = max(1, min(maxTimelineEntries, aux?.entries.count ?? 1))
        var specs: [VariantSpec] = []

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        if let aux, !aux.stateCoordinates.isEmpty {
            let csAxis = aux.environmentAxes.first(where: { $0.key == "colorScheme" })
            let lightChoice = csAxis?.values.firstIndex(where: { $0.stringValue?.lowercased() == "light" }) ?? 0
            let darkChoice = csAxis?.values.firstIndex(where: { $0.stringValue?.lowercased() == "dark" })

            for eIdx in 0..<entryCount {
                let entryCoords = aux.stateCoordinates.filter { $0.entryIndex == eIdx }
                guard !entryCoords.isEmpty else { continue }

                let shortTime: String = {
                    if aux.entries.indices.contains(eIdx) {
                        let entry = aux.entries[eIdx]
                        if entry.isPlaceholderDate { return "Placeholder" }
                        if let custom = entry.customLabel { return custom }
                        if let d = entry.date { return "t\(eIdx) · \(timeFormatter.string(from: d))" }
                    }
                    return "t\(eIdx)"
                }()

                let lightCoord = pickBestCoordinate(in: entryCoords, colorSchemeChoice: lightChoice) ?? entryCoords[0]
                let darkCoord = darkChoice.flatMap { pickBestCoordinate(in: entryCoords, colorSchemeChoice: $0) }
                let size = session.defaultSize(forState: lightCoord.stateIndex)
                let radius = session.defaultCornerRadius(forState: lightCoord.stateIndex)

                // Light
                specs.append(VariantSpec(
                    id: "e\(eIdx)-light",
                    title: "\(shortTime) · Light",
                    subtitle: String(format: "%.0f×%.0f pt · State #%d", size.width, size.height, lightCoord.stateIndex),
                    configuration: ChronoRenderConfiguration(
                        stateIndex: lightCoord.stateIndex,
                        targetSize: size,
                        isDarkAppearance: false
                    ),
                    cornerRadius: radius,
                    isDynamicIsland: false,
                    liveActivitySurface: nil
                ))

                // Dark (use dedicated archived Dark state if available, otherwise apply Dark environment override)
                let darkStateIdx = darkCoord?.stateIndex ?? lightCoord.stateIndex
                let darkSize = session.defaultSize(forState: darkStateIdx)
                specs.append(VariantSpec(
                    id: "e\(eIdx)-dark",
                    title: "\(shortTime) · Dark",
                    subtitle: String(format: "%.0f×%.0f pt · State #%d", darkSize.width, darkSize.height, darkStateIdx),
                    configuration: ChronoRenderConfiguration(
                        stateIndex: darkStateIdx,
                        targetSize: darkSize,
                        isDarkAppearance: true
                    ),
                    cornerRadius: session.defaultCornerRadius(forState: darkStateIdx),
                    isDynamicIsland: false,
                    liveActivitySurface: nil
                ))

                // On first entry, also include Lock Screen Privacy & StandBy / Removable BG checks
                if eIdx == 0 {
                    specs.append(VariantSpec(
                        id: "e0-privacy",
                        title: "\(shortTime) · Lock Screen Privacy",
                        subtitle: String(format: "%.0f×%.0f pt · State #%d (Redacted)", size.width, size.height, lightCoord.stateIndex),
                        configuration: ChronoRenderConfiguration(
                            stateIndex: lightCoord.stateIndex,
                            targetSize: size,
                            isDarkAppearance: false,
                            isPrivacyRedacted: true
                        ),
                        cornerRadius: radius,
                        isDynamicIsland: false,
                        liveActivitySurface: nil
                    ))

                    specs.append(VariantSpec(
                        id: "e0-standby-bg",
                        title: "\(shortTime) · StandBy / Hide BG",
                        subtitle: String(format: "%.0f×%.0f pt · State #%d (BG Stripped)", size.width, size.height, lightCoord.stateIndex),
                        configuration: ChronoRenderConfiguration(
                            stateIndex: lightCoord.stateIndex,
                            targetSize: size,
                            isDarkAppearance: true,
                            hideRemovableBackground: true
                        ),
                        cornerRadius: radius,
                        isDynamicIsland: false,
                        liveActivitySurface: nil
                    ))
                }
            }
            return specs
        }

        // Fallback when archive has no auxiliary metadata
        let limit = min(session.stateCount, 8)
        for idx in 0..<limit {
            let size = session.defaultSize(forState: idx)
            let radius = session.defaultCornerRadius(forState: idx)
            specs.append(VariantSpec(
                id: "state-\(idx)",
                title: "State #\(idx)",
                subtitle: String(format: "%.0f×%.0f pt", size.width, size.height),
                configuration: ChronoRenderConfiguration(stateIndex: idx, targetSize: size),
                cornerRadius: radius,
                isDynamicIsland: false,
                liveActivitySurface: nil
            ))
        }
        return specs
    }

    private static func buildCuratedLiveActivitySpecs(
        session: ChronoArchiveSession,
        surfaces: [ChronoAuxiliaryData.LiveActivitySurfaceInfo]
    ) -> [VariantSpec] {
        var specs: [VariantSpec] = []
        var usedStates: Set<Int> = []

        func matches(_ surf: ChronoAuxiliaryData.LiveActivitySurfaceInfo, all tokens: [String], none forbidden: [String] = []) -> Bool {
            let env = (surf.environmentSummary ?? "").lowercased()
            return tokens.allSatisfy { env.contains($0) } && forbidden.allSatisfy { !env.contains($0) }
        }

        func appendSpec(
            _ surf: ChronoAuxiliaryData.LiveActivitySurfaceInfo,
            label: String,
            isDark: Bool,
            forceRedacted: Bool = false
        ) {
            guard !usedStates.contains(surf.stateIndex) || forceRedacted else { return }
            usedStates.insert(surf.stateIndex)
            let size = session.defaultSize(forState: surf.stateIndex)
            let radius = session.defaultCornerRadius(forState: surf.stateIndex)
            let isIsland = surf.surface.isDynamicIsland
            specs.append(VariantSpec(
                id: forceRedacted ? "la-state-\(surf.stateIndex)-redacted" : "la-state-\(surf.stateIndex)",
                title: label,
                subtitle: String(format: "%.0f×%.0f pt · State #%d", size.width, size.height, surf.stateIndex),
                configuration: ChronoRenderConfiguration(
                    stateIndex: surf.stateIndex,
                    targetSize: size,
                    isDarkAppearance: isIsland || isDark,
                    isPrivacyRedacted: forceRedacted,
                    hideRemovableBackground: false
                ),
                cornerRadius: radius,
                isDynamicIsland: isIsland,
                liveActivitySurface: surf.surface
            ))
        }

        let banners = surfaces.filter { $0.surface == .lockScreenBanner }
        if !banners.isEmpty {
            if let lightActive = banners.first(where: { matches($0, all: ["light", "unredacted", "bg:shown"], none: ["always-on", "true"]) })
                ?? banners.first(where: { matches($0, all: ["light", "unredacted"]) })
                ?? banners.first {
                appendSpec(lightActive, label: "Lock Screen Banner · Light", isDark: false)
            }
            if let darkActive = banners.first(where: { matches($0, all: ["dark", "unredacted", "bg:shown"], none: ["always-on", "true"]) })
                ?? banners.first(where: { matches($0, all: ["dark", "unredacted"]) }) {
                appendSpec(darkActive, label: "Lock Screen Banner · Dark", isDark: true)
            }
            if let privacyBanner = banners.first(where: { matches($0, all: ["light", "privacy", "bg:shown"], none: ["always-on", "true"]) })
                ?? banners.first(where: { matches($0, all: ["privacy"]) }) {
                appendSpec(privacyBanner, label: "Lock Screen Banner · Passcode Privacy", isDark: false)
            } else if let firstBanner = banners.first {
                appendSpec(firstBanner, label: "Lock Screen Banner · Passcode Privacy", isDark: false, forceRedacted: true)
            }
            if let aodBanner = banners.first(where: { matches($0, all: ["dark", "always-on", "unredacted", "bg:shown"]) })
                ?? banners.first(where: { matches($0, all: ["always-on", "unredacted"]) }) {
                appendSpec(aodBanner, label: "Lock Screen Banner · Always-On (AOD)", isDark: true)
            }
            if let placeholderBanner = banners.first(where: { matches($0, all: ["light", "placeholder", "bg:shown"], none: ["always-on", "true"]) })
                ?? banners.first(where: { matches($0, all: ["placeholder"]) }) {
                appendSpec(placeholderBanner, label: "Lock Screen Banner · Placeholder", isDark: false)
            }
        }

        let smartStacks = surfaces.filter { $0.surface == .supplementalSmall }
        if let activeStack = smartStacks.first(where: { matches($0, all: ["unredacted", "bg:shown"], none: ["always-on", "true"]) })
            ?? smartStacks.first {
            let isDark = (activeStack.environmentSummary ?? "").lowercased().contains("dark")
            appendSpec(activeStack, label: "StandBy / CarPlay · Smart Stack", isDark: isDark)
        }

        let islandOrder: [ChronoAuxiliaryData.LiveActivitySurfaceKind] = [
            .dynamicIslandExpanded,
            .dynamicIslandCompactLeading,
            .dynamicIslandCompactTrailing,
            .dynamicIslandMinimal,
        ]
        for kind in islandOrder {
            let matching = surfaces.filter { $0.surface == kind }
            guard !matching.isEmpty else { continue }
            if let activeIsland = matching.first(where: { matches($0, all: ["unredacted", "bg:shown"], none: ["always-on", "true"]) })
                ?? matching.first(where: { matches($0, all: ["unredacted"]) })
                ?? matching.first {
                appendSpec(activeIsland, label: kind.displayName, isDark: true)
            }
        }

        return specs
    }

    private static func pickBestCoordinate(
        in coords: [ChronoAuxiliaryData.StateCoordinate],
        colorSchemeChoice: Int
    ) -> ChronoAuxiliaryData.StateCoordinate? {
        let matching = coords.filter { ($0.axisValueIndices["colorScheme"] ?? 0) == colorSchemeChoice }
        let pool = matching.isEmpty ? coords : matching
        return pool.max { lhs, rhs in
            scoreCoordinate(lhs) < scoreCoordinate(rhs)
        }
    }

    private static func scoreCoordinate(_ coord: ChronoAuxiliaryData.StateCoordinate) -> Int {
        var score = 0
        let label = coord.summaryLabel
        if label.contains("FullColor (BG:Shown)") { score += 50 }
        else if label.contains("FullColor") { score += 30 }
        if label.contains("Unredacted") { score += 20 }
        if label.contains("Vibrant") { score -= 20 }
        return score
    }
}

// MARK: - ChronoHTMLReportGenerator

@MainActor
public enum ChronoHTMLReportGenerator {
    public static func makeSelfContainedHTML(
        session: ChronoArchiveSession,
        matrix: ChronoMatrixReport,
        audit: ChronoArchiveAuditReport,
        title: String? = nil
    ) -> String {
        let archive = session.binaryArchive
        let aux = archive.auxiliaryData
        let displayTitle = title
            ?? aux?.widget?.kind
            ?? archive.fileURL?.deletingPathExtension().lastPathComponent
            ?? "Chrono Archive QA Report"
        let roleBadge = archive.isLiveActivity ? "Live Activity (.activity-archive)" : "Widget Timeline (.chrono-timeline)"

        struct JSVariant: Codable {
            var id: String
            var stateIndex: Int
            var title: String
            var subtitle: String
            var widthPt: Double
            var heightPt: Double
            var cornerRadius: Double
            var isDynamicIsland: Bool
            var isDark: Bool
            var hideBG: Bool
            var renderMs: Double
            var pngDataURI: String
        }

        let jsVariants: [JSVariant] = matrix.variants.map { v in
            JSVariant(
                id: v.id,
                stateIndex: v.stateIndex,
                title: v.title,
                subtitle: v.subtitle,
                widthPt: Double(v.pointSize.width),
                heightPt: Double(v.pointSize.height),
                cornerRadius: Double(v.cornerRadius),
                isDynamicIsland: v.isDynamicIsland,
                isDark: v.configuration.isDarkAppearance,
                hideBG: v.configuration.hideRemovableBackground,
                renderMs: v.renderDurationMs,
                pngDataURI: "data:image/png;base64," + v.bitmap.pngData.base64EncodedString()
            )
        }

        var hitMapByState: [String: [ChronoHitRegion]] = [:]
        for sIdx in Set(matrix.variants.map(\.stateIndex)) {
            hitMapByState[String(sIdx)] = ChronoHitMapExtractor.extractRegions(in: archive, stateIndex: sIdx)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let variantsJSON = String(decoding: (try? encoder.encode(jsVariants)) ?? Data("[]".utf8), as: UTF8.self)
        let hitMapJSON = String(decoding: (try? encoder.encode(hitMapByState)) ?? Data("{}".utf8), as: UTF8.self)
        let auditJSON = String(decoding: (try? encoder.encode(audit)) ?? Data("{}".utf8), as: UTF8.self)

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1.0" />
          <title>\(escapeHTML(displayTitle)) — ChronoExplorer QA Report</title>
          <style>
            :root {
              color-scheme: light dark;
              --bg: #f6f7f9; --card: #ffffff; --border: #e2e5ec;
              --fg: #111827; --muted: #6b7280; --primary: #2563eb; --primary-fg: #ffffff;
              --pass: #16a34a; --warn: #d97706; --err: #dc2626; --link: #2563eb;
              --stage: #eef1f6;
            }
            @media (prefers-color-scheme: dark) {
              :root {
                --bg: #0d1017; --card: #161b26; --border: #262e3f;
                --fg: #f3f4f6; --muted: #9ca3af; --primary: #3b82f6; --primary-fg: #ffffff;
                --pass: #22c55e; --warn: #f59e0b; --err: #ef4444; --link: #60a5fa;
                --stage: #090b10;
              }
            }
            * { box-sizing: border-box; }
            body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; background: var(--bg); color: var(--fg); font-size: 13px; }
            .wrap { max-width: 1180px; margin: 0 auto; padding: 24px; }
            .mono { font-family: ui-monospace, "SF Mono", Menlo, monospace; }
            .header { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-end; gap: 12px; padding-bottom: 16px; border-bottom: 1px solid var(--border); }
            .title { font-size: 20px; font-weight: 600; margin: 4px 0 0; }
            .sub { font-size: 12px; color: var(--muted); }
            .tabs { display: flex; gap: 8px; }
            .btn { cursor: pointer; padding: 6px 12px; border-radius: 6px; border: 1px solid var(--border); background: var(--card); color: var(--fg); font-size: 12px; font-weight: 500; }
            .btn.active { background: var(--primary); color: var(--primary-fg); border-color: var(--primary); }
            .grid-main { display: grid; grid-template-columns: 7fr 5fr; gap: 18px; margin-top: 18px; align-items: start; }
            @media (max-width: 900px) { .grid-main { grid-template-columns: 1fr; } }
            .card { background: var(--card); border: 1px solid var(--border); border-radius: 10px; overflow: hidden; }
            .card-pad { padding: 14px; }
            .stage { background: var(--stage); min-height: 270px; padding: 36px 20px; display: flex; flex-direction: column; align-items: center; justify-content: center; border-bottom: 1px solid var(--border); }
            .island-backdrop { background: #000; padding: 10px 14px; border-radius: 46px; box-shadow: 0 12px 28px rgba(0,0,0,0.35); }
            .pills { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 8px; }
            .matrix { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 14px; margin-top: 18px; }
            .matrix-item { cursor: pointer; padding: 12px; transition: border-color .15s; }
            .matrix-item:hover { border-color: var(--primary); }
            .row-between { display: flex; align-items: center; justify-content: space-between; gap: 8px; min-width: 0; }
            .truncate { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
            .audit-item { padding: 10px; border: 1px solid var(--border); border-radius: 8px; background: var(--bg); margin-top: 8px; }
            .hidden { display: none !important; }
          </style>
        </head>
        <body>
          <div class="wrap">
            <div class="header">
              <div>
                <div class="sub mono">\(escapeHTML(roleBadge)) · \(archive.stateCount) states · \(String(format: "%.1f KB", Double(archive.fileSize) / 1024.0)) · rendered in \(String(format: "%.1f ms", matrix.totalDurationMs))</div>
                <h1 class="title">\(escapeHTML(displayTitle))</h1>
              </div>
              <div class="tabs">
                <button id="tab-workbench" class="btn active" onclick="setTab('workbench')">Interactive Workbench</button>
                <button id="tab-matrix" class="btn" onclick="setTab('matrix')">Matrix Contact Sheet (\(matrix.variants.count))</button>
              </div>
            </div>

            <div id="view-workbench" class="grid-main">
              <div class="card">
                <div class="card-pad row-between" style="border-bottom:1px solid var(--border);">
                  <span id="stage-label" class="mono"></span>
                  <label class="sub" style="cursor:pointer;"><input id="toggle-hit" type="checkbox" checked onchange="renderStage()" /> Hit Map Overlay</label>
                </div>
                <div class="stage">
                  <div id="island-shell">
                    <div id="canvas-wrap" style="position:relative; display:inline-block;">
                      <img id="stage-img" alt="Rendered state" style="display:block;" />
                      <div id="hit-layer" style="position:absolute; inset:0;"></div>
                    </div>
                  </div>
                  <div id="hover-hint" class="sub mono" style="margin-top:14px; text-align:center;">Hover or click any highlighted box to inspect its DisplayList node &amp; action target.</div>
                </div>
                <div class="card-pad">
                  <div class="sub">Surface / Timeline Variant</div>
                  <div id="variant-pills" class="pills"></div>
                </div>
              </div>

              <div style="display:flex; flex-direction:column; gap:14px;">
                <div class="card card-pad">
                  <div class="row-between"><strong class="sub">SELECTED DISPLAYLIST REGION</strong><span id="region-count" class="sub mono"></span></div>
                  <div id="region-detail" class="mono" style="margin-top:8px; line-height:1.6; font-size:12px;"></div>
                </div>
                <div class="card card-pad">
                  <div class="row-between"><strong class="sub">AUTOMATED HIG &amp; JETSAM AUDIT</strong><span class="sub mono">\(audit.findings.count) checks</span></div>
                  <div id="audit-list"></div>
                </div>
              </div>
            </div>

            <div id="view-matrix" class="matrix hidden"></div>
          </div>

          <script>
            const VARIANTS = \(variantsJSON);
            const HIT_MAP = \(hitMapJSON);
            const AUDIT = \(auditJSON);
            let activeIdx = 0;
            let activeRegionId = null;

            function setTab(tab) {
              document.getElementById('view-workbench').classList.toggle('hidden', tab !== 'workbench');
              document.getElementById('view-matrix').classList.toggle('hidden', tab !== 'matrix');
              document.getElementById('tab-workbench').classList.toggle('active', tab === 'workbench');
              document.getElementById('tab-matrix').classList.toggle('active', tab === 'matrix');
            }

            function selectVariant(idx) {
              activeIdx = idx;
              const boxes = currentBoxes();
              const first = boxes.find(b => b.category === 'interactive') || boxes[0];
              activeRegionId = first ? first.id : null;
              renderStage();
            }

            function currentBoxes() {
              const v = VARIANTS[activeIdx];
              return v ? (HIT_MAP[String(v.stateIndex)] || []) : [];
            }

            function renderStage() {
              const v = VARIANTS[activeIdx];
              if (!v) return;
              const boxes = currentBoxes();
              const scale = v.widthPt < 120 ? 1.8 : (v.widthPt < 200 ? 1.4 : 1.1);
              const dispW = Math.round(v.widthPt * scale);
              const dispH = Math.round(v.heightPt * scale);
              const dispR = Math.round(v.cornerRadius * scale);

              document.getElementById('stage-label').textContent = `${v.title} · ${v.subtitle} · ${v.renderMs.toFixed(1)}ms`;
              const shell = document.getElementById('island-shell');
              shell.className = v.isDynamicIsland ? 'island-backdrop' : '';
              shell.style.background = v.isDynamicIsland ? '#000' : (v.hideBG ? 'transparent' : (v.isDark ? '#1e2028' : '#f7f7f9'));
              shell.style.borderRadius = (v.isDynamicIsland ? 34 : dispR) + 'px';

              const img = document.getElementById('stage-img');
              img.src = v.pngDataURI;
              img.style.width = dispW + 'px';
              img.style.height = dispH + 'px';
              img.style.borderRadius = dispR + 'px';

              const wrap = document.getElementById('canvas-wrap');
              wrap.style.width = dispW + 'px';
              wrap.style.height = dispH + 'px';

              const layer = document.getElementById('hit-layer');
              if (!document.getElementById('toggle-hit').checked) {
                layer.innerHTML = '';
              } else {
                layer.innerHTML = boxes.map(b => {
                  const sel = b.id === activeRegionId;
                  const color = b.category === 'interactive' ? 'var(--warn)' : (b.category === 'animation' ? 'var(--primary)' : 'var(--pass)');
                  const z = b.category === 'interactive' ? 30 : 15;
                  return `<div onmouseenter="activeRegionId='${b.id}';renderStage();" onclick="activeRegionId='${b.id}';renderStage();"
                    style="position:absolute; left:${(b.frame[0][0]*scale).toFixed(1)}px; top:${(b.frame[0][1]*scale).toFixed(1)}px; width:${(b.frame[1][0]*scale).toFixed(1)}px; height:${(b.frame[1][1]*scale).toFixed(1)}px; border:${sel ? '2px solid '+color : '1px dashed '+color}; background:${sel ? 'rgba(59,130,246,0.14)' : 'transparent'}; border-radius:5px; cursor:pointer; z-index:${z};"></div>`;
                }).join('');
              }

              document.getElementById('variant-pills').innerHTML = VARIANTS.map((vr, i) =>
                `<button class="btn ${i === activeIdx ? 'active' : ''}" onclick="selectVariant(${i})">${vr.title}</button>`
              ).join('');

              document.getElementById('region-count').textContent = `${boxes.length} regions`;
              const selBox = boxes.find(b => b.id === activeRegionId) || boxes[0];
              const detail = document.getElementById('region-detail');
              if (!selBox) {
                detail.innerHTML = `<span class="sub">Composite vector/bitmap state (${v.widthPt}×${v.heightPt} pt).</span>`;
              } else {
                const fx = selBox.frame[0][0], fy = selBox.frame[0][1], fw = selBox.frame[1][0], fh = selBox.frame[1][1];
                detail.innerHTML = `<div><strong>${selBox.title}</strong> <span class="sub">[${selBox.category}]</span></div>
                  <div class="sub">Frame: (${fx}, ${fy}) · ${fw} × ${fh} pt</div>
                  ${selBox.factoryID ? `<div>Factory: ${selBox.factoryID}</div>` : `<div>Node: ${selBox.subtitle}</div>`}
                  ${selBox.attachmentIndex != null ? `<div>Attachment: #${selBox.attachmentIndex} (${((selBox.attachmentBytes||0)/1024).toFixed(1)} KB)</div>` : ''}
                  ${selBox.actionTarget ? `<div style="color:var(--link); word-break:break-all;">Target: ${selBox.actionTarget}</div>` : ''}`;
              }
            }

            function renderAudits() {
              document.getElementById('audit-list').innerHTML = (AUDIT.findings || []).map(f => {
                const col = f.severity === 'pass' ? 'var(--pass)' : (f.severity === 'warn' ? 'var(--warn)' : (f.severity === 'error' ? 'var(--err)' : 'var(--muted)'));
                return `<div class="audit-item">
                  <div class="row-between"><strong>${f.title}</strong><span class="mono" style="color:${col}; font-weight:600;">${f.severity.toUpperCase()}</span></div>
                  <div class="sub" style="margin-top:4px; line-height:1.45;">${f.detail}</div>
                  ${f.recommendation ? `<div style="margin-top:4px; font-size:12px;">Fix: ${f.recommendation}</div>` : ''}
                </div>`;
              }).join('');

              document.getElementById('view-matrix').innerHTML = VARIANTS.map((vr, i) => `
                <div class="card matrix-item" onclick="selectVariant(${i});setTab('workbench');">
                  <div class="row-between mono" style="font-size:12px;">
                    <strong class="truncate">${vr.title}</strong>
                    <span class="sub" style="flex-shrink:0;">${vr.renderMs.toFixed(1)}ms</span>
                  </div>
                  <div class="sub mono" style="font-size:11px; margin-top:2px;">${vr.subtitle}</div>
                  <div style="margin-top:10px; min-height:130px; padding:14px; border-radius:8px; background:var(--stage); display:flex; align-items:center; justify-content:center;">
                    <div class="${vr.isDynamicIsland ? 'island-backdrop' : ''}" style="${vr.isDynamicIsland ? '' : ('background:' + (vr.hideBG ? 'transparent' : (vr.isDark ? '#1e2028' : '#f7f7f9')) + '; border-radius:' + Math.min(28, vr.cornerRadius) + 'px;')}">
                      <img src="${vr.pngDataURI}" alt="${vr.title}" style="max-width:100%; max-height:132px; border-radius:${Math.min(28, vr.cornerRadius)}px; display:block;" />
                    </div>
                  </div>
                </div>
              `).join('');
            }

            renderAudits();
            selectVariant(0);
          </script>
        </body>
        </html>
        """
    }

    private static func escapeHTML(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
