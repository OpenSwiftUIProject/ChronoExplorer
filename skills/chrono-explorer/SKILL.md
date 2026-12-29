---
name: chrono-explorer
description: >-
  Discover, inspect, audit, and render iOS/macOS Widget (.chrono-timeline) and Live Activity
  (.activity-archive) DisplayList archives natively on macOS without SpringBoard interaction using
  ChronoExplorer (chrono-explorer CLI, ChronoExplorerCore, and ChronoOpenSwiftUIRenderer). Use
  whenever the user or agent wants to preview, QA, or debug WidgetKit timelines or ActivityKit
  Live Activities (Lock Screen Banner + Dynamic Island expanded/compact/minimal) on Mac; batch-render
  Light/Dark/Privacy/StandBy matrix contact sheets; extract Select-to-Edit DisplayList hit-test
  boxes and deep-link/AppIntent targets; lint against the 30 MB Widget Extension Jetsam budget,
  .containerBackground, .privacySensitive(), and HIG 28x28 pt tap targets; or embed headless
  OpenSwiftUI archive rendering into a Mac IDE or CI workflow.
---

# ChronoExplorer CLI & SDK Guide

`ChronoExplorer` decodes, audits, and renders `0xD1561A71` `SwiftUI._ArchivedViewStates` archives—including both **WidgetKit Timelines** (`.chrono-timeline` with `bplist` auxiliary metadata) and **ActivityKit Live Activities** (`.activity-archive` with `CompositeViewStates<ActivityViewStates, JindoViewStates>.Metadata` JSON covering Lock Screen Banner, Smart Stack `.small`, and Dynamic Island `expanded` / `compactLeading` / `compactTrailing` / `compactMinimal`)—natively on macOS via `OpenSwiftUI`.

## 1. Fast Autonomous Widget & Live Activity QA (`chrono-explorer` CLI)

After building and launching a host app in an iOS Simulator (`xcrun simctl launch booted <bundle-id>`), `chronod` writes `.chrono-timeline` and `.activity-archive` files under the extension's `PluginKitPlugin/<UUID>/SystemData/com.apple.chrono/` container (`timelines/`, `activities/`, `placeholders/`, `controls/`). You do **not** need to automate SpringBoard UI gestures to add widgets to the Home Screen or trigger Dynamic Island screenshots.

### A. Choose a source

Use `--source simulator` for a Simulator, `mac` for native Mac extensions, `iphone` for Continuity caches and `device` for previous physical imports. The default `all` scans local files. A cached iPhone placeholder does not establish that a timeline is present on the Mac. For explicit imports use `devices`, then select one accessible development app or App Group. See the [source guide](../../README.md#choose-a-source) for permissions and export folders.

For a GUI privacy denial on **This Mac** or **iPhone Widgets via Mac**, use [Widget Access](../../README.md#widget-access-on-macos). Keep the two signed app bundles together. The optional standalone Reader handles protected files for the GUI. CLI access depends on the launching environment.

```bash
swift run chrono-explorer discover --source simulator --filter Calendar --json
swift run chrono-explorer discover --source mac
swift run chrono-explorer discover --source iphone
swift run chrono-explorer devices
swift run chrono-explorer devices --device "My iPhone"
swift run chrono-explorer import-device --device "My iPhone" --app com.example.MyApp
swift run chrono-explorer discover --source device --json
```

### B. One-Command Visual Matrix + HIG / Jetsam Audit (`audit`)

Run `audit` against a specific archive path or auto-discover the richest matching archive with `--source` and `--filter`.

```bash
# Auto-discover by widget kind or Live Activity attributes, export all matrix PNGs + HTML + JSON:
swift run chrono-explorer audit \
  --source simulator --filter Delivery \
  --matrix-dir /tmp/chrono-qa-matrix \
  --html /tmp/chrono-qa-report.html \
  --json

# Gate CI / autonomous QA (exits 1 if any warning or error finding triggers):
swift run chrono-explorer audit /path/to/archive.chrono-timeline --strict
```

What `audit` verifies automatically:
- **`JETSAM-30MB`**: Total archive byte footprint, unique vs. duplicate state payloads, and largest embedded RGBA bitmap attachment (`#idx`, pixel dimensions, KB) against the 30 MB extension Jetsam limit (and tighter Live Activity `ChronoCore` archive budget).
- **`IOS18-CONTAINER-BG` / `LIVE-ACTIVITY-SURFACES`**: Checks `WidgetKit.WidgetContentLayerTag` (`.containerBackground`) on Widgets, or verifies complete Lock Screen Banner + 4 Dynamic Island surfaces (`expanded`, `compactLeading`, `compactTrailing`, `compactMinimal`) and `isChatty` status on Live Activities.
- **`PRIVACY-REDACTION`**: Detects `.privacySensitive()` Lock Screen redaction regions.
- **`HIG-HIT-TARGETS`**: Extracts global coordinate frames and action targets (`ArchivableLinkModifier` URLs / `AppIntent` buttons) and flags interactive hotspots smaller than `28 × 28` pt.
- **`EXTERNAL-LEAF-FACTORIES`**: Flags private external `_ArchivableView` leaf factories that lack portable `DisplayList` primitives.

### C. Deep `DisplayList` & Hit-Map Inspection (`inspect` & `attachments`)

```bash
# Print per-state metadata, Select-to-Edit hit regions, and DisplayList Protobuf tree:
swift run chrono-explorer inspect /path/to/OrderDelivery.activity-archive --hit-map --display-list

# List or extract raw RBDL / bplist / JSON / PNG attachments:
swift run chrono-explorer attachments /path/to/OrderDelivery.activity-archive
swift run chrono-explorer attachments /path/to/OrderDelivery.activity-archive --index 0
```

### D. Synthesize Sample Widget or Live Activity Archives (`sample`)

```bash
swift run chrono-explorer sample --list
swift run chrono-explorer sample weather delivery -o /tmp/samples
```

---

## 2. SwiftPM SDK Integration (Mac IDEs & CI Tools)

`ChronoExplorer` exposes two reusable library products for macOS 15+:

| Product | Dependencies | Capabilities |
| :--- | :--- | :--- |
| **`ChronoExplorerCore`** | `ChronoArchiveCore`, `sqlite3` (no `OpenSwiftUI` binary needed) | `ChronoDiscoveryService`, `ChronoDatabaseReader` (`chrono.sql`), `ChronoBinaryArchive`, Widget `bplist` + Live Activity `CompositeViewStates` JSON `ChronoAuxiliaryData`, `DisplayListProtobufInspector`, `ChronoHitMapExtractor`, and `ChronoArchiveAuditor`. |
| **`ChronoOpenSwiftUIRenderer`** | `ChronoExplorerCore`, `OpenSwiftUI` | `ChronoArchiveSession` (live 60fps `NSHostingView` + ~3 ms/state `ImageRenderer` PNG rasterization), `ChronoMatrixRenderer` (batch Light/Dark/Privacy/StandBy & Dynamic Island contact sheets), and `ChronoHTMLReportGenerator`. |
| **`ChronoSampleArchives`** | `ChronoArchiveCore`, `ChronoArchiveSamples`, `OpenSwiftUI` | Ready-to-build sample Widget timelines (`weather`, `activity`, `agenda`, plus `ChronoArchiveSamples`) and multi-surface Live Activities (`delivery`, `now-playing-live`, `push-ups-live`). |

### Minimal Swift Integration Snippet

```swift
// Package.swift:
// .package(url: "https://github.com/OpenSwiftUIProject/ChronoExplorer.git", from: "0.0.2")

import ChronoExplorerCore
import ChronoOpenSwiftUIRenderer

@MainActor
func runHeadlessWidgetOrLiveActivityQA(archiveURL: URL) throws {
    let session = try ChronoArchiveSession(contentsOf: archiveURL)

    // 1. Static HIG / 30 MB Jetsam / Live Activity surface audit + Select-to-Edit hit boxes:
    let audit = ChronoArchiveAuditor.audit(archive: session.binaryArchive)
    let hitBoxes = ChronoHitMapExtractor.extractRegions(in: session.binaryArchive, stateIndex: 0)

    // 2. Render full Entry × Environment (or Lock Screen Banner + Dynamic Island) matrix in ~25-85 ms:
    let matrix = try ChronoMatrixRenderer.renderMatrix(session: session, scale: 2.0)

    // 3. Host live 1:1 interactive NSHostingView in a Mac IDE canvas:
    let liveNSView = session.makeHostedNSView(
        configuration: ChronoRenderConfiguration(stateIndex: 0, isDarkAppearance: true)
    )
    _ = (audit, hitBoxes, matrix, liveNSView)
}
```
