# ChronoExplorer

A native macOS application and command-line tool for discovering, inspecting, unpacking, and rendering Widget and View archives (`.chrono-timeline`, `.chrono-controls`, `.chrono-relevance`, `.snapshot`, and `chrono.sql`) powered by `OpenSwiftUI`.

![ChronoExplorer showing the Cupertino Weather widget, timeline controls, and state inspector](Screenshots/ChronoExplorer.png)

## Capabilities

- **Auto-Discovery**: Scans iOS Simulator `chronod` containers (`SystemData/com.apple.chrono/{timelines,placeholders,snapshots,controls,relevance}`), `snapshot-cache` ATX bitmaps (`.snapshot`), `chrono.sql` descriptor databases, and local macOS Chrono caches.
- **Live OpenSwiftUI Rendering**: Hosts archived views directly through `OpenSwiftUI._ArchivedViewStates`, `_ArchivedView`, `NSHostingView`, and `ImageRenderer`, with compatibility decoders for `WidgetKit` and `SwiftUI` archivable modifiers and views.
- **Timeline & Environment Matrix Controls**: Scrubs across timeline entries and archived environment permutations (`colorScheme`, `widgetRenderScheme`, `redactionReasons`, Dynamic Type) and supports side-by-side comparison against cached `.snapshot` ATX bitmaps.
- **Deep Binary & AST Inspection**: Unpacks the `0xD1561A71` attachment table, inspects recursive `DisplayList` Protobuf node trees, resolves `NSKeyedArchiver` UID object graphs (`CHSWidget`, `CHSWidgetDescriptor`, relevance payloads), and exports raw attachments or rendered PNG snapshots.
- **Sample Archives**: Builds multi-entry Light/Dark timelines from OpenSwiftUI views, plus the animated `ChronoArchiveSamples` widgets, so every feature can be tried without a Simulator.

## Project Structure

| Component | Path | Description |
| --- | --- | --- |
| `ChronoExplorerCore` | `Sources/ChronoExplorerCore` | Binary `0xD1561A71` archive parser, `DisplayList` Protobuf tree inspector, `NSKeyedArchiver` plist resolver, `auxiliaryData` matrix mapper, `.snapshot` ATX loader, and SQLite / Simulator discovery. |
| `ChronoOpenSwiftUIRenderer` | `Sources/ChronoOpenSwiftUIRenderer` | `OpenSwiftUI` archive session, compatibility decoders, `NSHostingView` stage bridge, and `ImageRenderer` PNG exporter. |
| `ChronoSampleArchives` | `Sources/ChronoSampleArchives` | Sample archives shared by the app, CLI, and tests. |
| `ChronoExplorerApp` | `App/Sources`, `App/Resources` | Native macOS GUI (`org.openswiftuiproject.openswiftui.chronoexplorer`). |
| `ChronoExplorerCLI` | `CLI/Sources` | `chrono-explorer` command-line tool (`discover`, `inspect`, `attachments`, `render`, `sample`). |

## Build & Usage

When checked out alongside sibling `OpenSwiftUI`, `DarwinPrivateFrameworks`, and `ChronoArchiveKit` checkouts (or within `OpenSwiftUI-Mono`), `Package.swift` resolves local checkouts automatically; standalone clones fall back to remote `OpenSwiftUI-spm` (`0.28.0`+) and `ChronoArchiveKit` (`0.0.2`+).

```sh
# Run the CLI
mise exec -- swift run chrono-explorer discover
mise exec -- swift run chrono-explorer inspect path/to/widget.chrono-timeline --display-list
mise exec -- swift run chrono-explorer attachments path/to/widget.chrono-timeline
mise exec -- swift run chrono-explorer render path/to/widget.chrono-timeline --state 0 -o preview.png
mise exec -- swift run chrono-explorer sample --list
mise exec -- swift run chrono-explorer sample weather -o /tmp/samples

# Package and launch the macOS app bundle
bash Scripts/build-app.sh
open build/ChronoExplorer.app

# Run unit tests
mise exec -- swift test
```

## License

`ChronoExplorer` is released under the [MIT License](LICENSE).
