# ChronoExplorer

A native macOS application and command-line tool for discovering, inspecting, auditing, unpacking, and rendering Widget and Live Activity archives (`.chrono-timeline`, `.activity-archive`, `.chrono-controls`, `.chrono-relevance`, `.snapshot`, and `chrono.sql`) powered by `OpenSwiftUI`.

![ChronoExplorer showing the Weather sample, its timeline controls, and the state inspector](Screenshots/ChronoExplorer.png)

## Capabilities

- **Auto-Discovery**: Scans iOS Simulator `chronod` containers (`SystemData/com.apple.chrono/{timelines,activities,placeholders,snapshots,controls,relevance}` and `Library/chronod/replicator`), `snapshot-cache` ATX bitmaps (`.snapshot`), `chrono.sql` descriptor databases, and local macOS Chrono caches.
- **Live OpenSwiftUI Rendering**: Hosts archived views directly through `OpenSwiftUI._ArchivedViewStates`, `_ArchivedView`, `NSHostingView`, and `ImageRenderer`, with compatibility decoders for `WidgetKit` and `SwiftUI` archivable modifiers and views—including multi-surface `ActivityKit` Live Activities (Lock Screen Banner, Smart Stack, and Dynamic Island Expanded / Compact Leading / Compact Trailing / Minimal).
- **Matrix Contact Sheet & Hit Map Overlay**: Batch-renders timeline entry × environment permutations (Light, Dark, Lock Screen Privacy, StandBy) and composite Dynamic Island pills side by side, and overlays interactive `DisplayList` hit regions with resolved deep-link / `AppIntent` targets.
- **Automated HIG & 30 MB Jetsam QA Audit**: Audits archives against the 30 MB Widget Extension Jetsam budget, `.containerBackground` adoption, Live Activity Dynamic Island coverage, `.privacySensitive()` redaction, and HIG `28×28` pt interactive tap targets, with self-contained HTML QA report export.
- **Deep Binary & AST Inspection**: Unpacks the `0xD1561A71` attachment table, inspects recursive `DisplayList` Protobuf node trees, resolves `NSKeyedArchiver` UID object graphs (`CHSWidget`, `CHSWidgetDescriptor`, `CHSSessionPlatterDescriptor`, relevance payloads), and exports raw attachments or rendered PNG snapshots.
- **Sample Archives & Bundled Agent Skill**: Builds multi-entry Light/Dark timelines, multi-surface `OpenSwiftUI` and animated `ChronoArchiveSamples` Live Activities, and animated widget timelines on demand, and ships a bundled agent skill (`skills/chrono-explorer/SKILL.md`).

## Project Structure

| Component | Path | Description |
| --- | --- | --- |
| `ChronoExplorerCore` | `Sources/ChronoExplorerCore` | Binary `0xD1561A71` archive parser, `DisplayList` Protobuf tree inspector, hit-map extractor, HIG/Jetsam auditor, `NSKeyedArchiver` plist & JSON `auxiliaryData` mapper, `.snapshot` ATX loader, and SQLite / Simulator discovery. |
| `ChronoOpenSwiftUIRenderer` | `Sources/ChronoOpenSwiftUIRenderer` | `OpenSwiftUI` archive session, compatibility decoders, `NSHostingView` stage bridge, matrix contact sheet renderer, HTML QA report generator, and `ImageRenderer` PNG exporter. |
| `ChronoSampleArchives` | `Sources/ChronoSampleArchives` | Sample Widget timelines and Live Activity archives shared by the app, CLI, and tests. |
| `ChronoExplorerApp` | `App/Sources`, `App/Resources` | Native macOS GUI (`org.openswiftuiproject.openswiftui.chronoexplorer`). |
| `ChronoExplorerCLI` | `CLI/Sources` | `chrono-explorer` command-line tool (`discover`, `inspect`, `audit`, `attachments`, `render`, `sample`). |

## Build & Usage

When checked out alongside sibling `OpenSwiftUI`, `DarwinPrivateFrameworks`, and `ChronoArchiveKit` checkouts (or within `OpenSwiftUI-Mono`), `Package.swift` resolves local checkouts automatically; standalone clones fall back to remote `OpenSwiftUI-spm` (`0.28.0`+) and `ChronoArchiveKit` (`0.0.4`+).

```sh
# Run the CLI
mise exec -- swift run chrono-explorer discover
mise exec -- swift run chrono-explorer inspect path/to/widget.chrono-timeline --hit-map --display-list
mise exec -- swift run chrono-explorer audit --filter delivery --matrix-dir /tmp/qa-matrix --html /tmp/qa-report.html
mise exec -- swift run chrono-explorer attachments path/to/widget.chrono-timeline
mise exec -- swift run chrono-explorer render path/to/widget.chrono-timeline --state 0 -o preview.png
mise exec -- swift run chrono-explorer sample --list
mise exec -- swift run chrono-explorer sample weather delivery -o /tmp/samples

# Package and launch the macOS app bundle
bash Scripts/build-app.sh
open build/ChronoExplorer.app

# Run unit tests
mise exec -- swift test
```

## License

`ChronoExplorer` is released under the [MIT License](LICENSE).
