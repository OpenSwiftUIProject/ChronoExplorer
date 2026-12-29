# ChronoExplorer

A native macOS application and command-line tool for discovering, inspecting, auditing, unpacking, and rendering Widget and Live Activity archives (`.chrono-timeline`, `.activity-archive`, `.chrono-controls`, `.chrono-relevance`, `.snapshot`, and `chrono.sql`) powered by `OpenSwiftUI`.

![ChronoExplorer showing the Weather sample, its timeline controls, and the state inspector](Screenshots/ChronoExplorer.png)

## Capabilities

- **Archive sources** include Mac widget extensions, iPhone widgets synced to a Mac, explicit imports from a paired iPhone and iOS Simulators. The sidebar and CLI can both filter by source, kind, name and extension bundle ID.
- **Live OpenSwiftUI Rendering**: Hosts archived views directly through `OpenSwiftUI._ArchivedViewStates`, `_ArchivedView`, `NSHostingView`, and `ImageRenderer`, with compatibility decoders for `WidgetKit` and `SwiftUI` archivable modifiers and views—including multi-surface `ActivityKit` Live Activities (Lock Screen Banner, Smart Stack, and Dynamic Island Expanded / Compact Leading / Compact Trailing / Minimal).
- **Matrix Contact Sheet & Hit Map Overlay**: Batch-renders timeline entry × environment permutations (Light, Dark, Lock Screen Privacy, StandBy) and composite Dynamic Island pills side by side, and overlays interactive `DisplayList` hit regions with resolved deep-link / `AppIntent` targets.
- **Automated HIG & 30 MB Jetsam QA Audit**: Audits archives against the 30 MB Widget Extension Jetsam budget, `.containerBackground` adoption, Live Activity Dynamic Island coverage, `.privacySensitive()` redaction, and HIG `28×28` pt interactive tap targets, with self-contained HTML QA report export.
- **Deep Binary & AST Inspection**: Unpacks the `0xD1561A71` attachment table, inspects recursive `DisplayList` Protobuf node trees, resolves `NSKeyedArchiver` UID object graphs (`CHSWidget`, `CHSWidgetDescriptor`, `CHSSessionPlatterDescriptor`, relevance payloads), and exports raw attachments or rendered PNG snapshots.
- **Sample Archives & Bundled Agent Skill**: Builds multi-entry Light/Dark timelines, multi-surface `OpenSwiftUI` and animated `ChronoArchiveSamples` Live Activities, and animated widget timelines on demand, and ships a bundled agent skill (`skills/chrono-explorer/SKILL.md`).

## Choose a source

Select a source above the sidebar, or use `--source` with `discover` or `audit --filter`. Rescan with ⌘R. Scanning reads files already on the Mac and never connects to a phone. The commands below use the executable name. From a SwiftPM debug build you can run `.build/debug/chrono-explorer` instead.

| Sidebar | CLI | What you can inspect |
| --- | --- | --- |
| This Mac | `mac` | Native extensions in `~/Library/Containers/<extension>/Data/SystemData/com.apple.chrono/`, local caches and available `chrono.sql` metadata |
| iPhone Widgets via Mac | `iphone` | Continuity archives already cached on this Mac, grouped by peer and extension |
| iPhone Imports | `device` | Local copies of files explicitly exported by a development app or shared App Group on a paired iPhone |
| Simulators | `simulator` | Plug-in containers, activity replicator, descriptor databases and paired `.snapshot` bitmaps |
| All Sources | `all` | All of the above. The GUI also includes samples and opened files. |

WidgetKit archives a representation of a view for the system to render. [Continuity can transfer that archive to a Mac](https://developer.apple.com/videos/play/wwdc2023/102/) and [route interactive actions back to the iPhone](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities). ChronoExplorer previews archived content locally. It skips foreign App Intent actions during playback and keeps the original bytes for inspection.

### iPhone widgets cached on a Mac

Check [Apple’s prerequisites](https://support.apple.com/guide/mac-help/mchl52be5da5/mac), enable **Use iPhone Widgets** in **Desktop & Dock**, then open the Mac widget gallery. The cache can contain only gallery placeholders and snapshots. A widget in the gallery may have no current timeline on this Mac.

The observed macOS layout uses `~/Library/Group Containers/group.com.apple.chronod/chronod/` for `chrono.sql` and `remoteArchives/<peer>/<extension>/com.apple.chrono/`. These private paths vary with system versions. A Mac and a phone can have the same extension and kind. ChronoExplorer keeps their descriptors separate.

### Widget access on macOS

macOS can list a widget in **This Mac** while denying access to the file itself. It can also block the shared Continuity cache. The packaged app offers an optional Reader for these two sources.

1. Keep **ChronoExplorer.app** and **ChronoExplorer Reader.app** together in the same folder. Open **ChronoExplorer.app**.
2. Choose **File → Widget Access…** or **Set Up Widget Access…** on the blocked file. Click **Open Full Disk Access**.
3. Drag the **blue clock** into the list and enable **ChronoExplorer Reader**. If it’s already listed, use its switch. Leave the main window open.
4. After a drop, ChronoExplorer checks access automatically and retries the blocked widget. Use **Check Again** if you enabled an existing entry. You can also locate the app with **Show in Finder**.

[Full Disk Access](https://support.apple.com/en-us/149699) grants broad system access. The Reader only indexes local widget stores and reads selected archives and comparison snapshots. It runs on demand, verifies the requesting app, sends data over a local socket and exits. No login item is installed. Turn its switch off to revoke access. The CLI, Simulator scans and iPhone development-container imports run independently.

The two apps have separate identities because macOS can attribute a nested helper’s access to its containing app. The packaging script signs the pair together. After an ad hoc rebuild, macOS may ask you to grant access again. For a stable signing identity, set `CODE_SIGN_IDENTITY` before running the script.

For a limited offline copy, run the following from a terminal with access, then choose **File → Open…** and select the resulting `remoteArchives` folder. The export copies only matching archives, omits the database and refuses to overwrite an existing folder. Treat these files as private.

```sh
chrono-explorer discover --source iphone --filter weather --export "$HOME/WidgetPreview"
```

### Import from a physical iPhone

1. Pair the unlocked iPhone with Xcode, enable Developer Mode and install a development build. Use an Xcode version whose `devicectl device info apps` supports `--require-container-access` and `--include-app-group-identifiers`.
2. Export archives to `Documents/ChronoExplorer` in the app, or `Library/Caches/ChronoExplorer` in an accessible App Group. In the ChronoArchiveKit example, choose a sample and surface, then tap **Export to ChronoExplorer** under **Compiled archive**.
3. On the Mac choose **File → Import from iPhone…**, select the device and container, then import. You can change the folder relative to the container. iOS protects system widget storage and other apps’ private files. This workflow reads only development containers offered by Xcode.

```sh
chrono-explorer devices
chrono-explorer devices --device "My iPhone"
chrono-explorer import-device --device "My iPhone" --app com.example.MyApp
chrono-explorer import-device --device "My iPhone" --app-group group.com.example.MyApp --folder Library/Caches/ChronoExplorer
chrono-explorer discover --source device --json
chrono-explorer audit --source device --filter now-playing
```

Reimporting the same phone, container and folder refreshes its local copy. A failed transfer leaves the prior import intact. Copies remain available offline in `~/Library/Caches/org.openswiftuiproject.openswiftui.chronoexplorer/DeviceImports/` until removed or evicted. Rescanning only reads those copies.

For your own development app, save the same bytes that your compiler produced. The following code uses a ChronoArchiveKit compile report in an iOS app.

```swift
let folder = URL.documentsDirectory.appending(path: "ChronoExplorer")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try report.archiveData.write(to: folder.appending(path: "Clock.chrono-timeline"), options: .atomic)
```

Use `.activity-archive` for a compiled Live Activity. A widget extension can write its own archive bytes to the shared App Group instead. Keep exports opt-in and use different filenames for different families.

## Project Structure

| Component | Path | Description |
| --- | --- | --- |
| `ChronoExplorerCore` | `Sources/ChronoExplorerCore` | Binary `0xD1561A71` archive parser, `DisplayList` Protobuf tree inspector, hit-map extractor, HIG/Jetsam auditor, `NSKeyedArchiver` plist & JSON `auxiliaryData` mapper, `.snapshot` ATX loader, SQLite descriptors and source discovery. |
| `ChronoOpenSwiftUIRenderer` | `Sources/ChronoOpenSwiftUIRenderer` | `OpenSwiftUI` archive session, compatibility decoders, `NSHostingView` stage bridge, matrix contact sheet renderer, HTML QA report generator, and `ImageRenderer` PNG exporter. |
| `ChronoSampleArchives` | `Sources/ChronoSampleArchives` | Sample Widget timelines and Live Activity archives shared by the app, CLI, and tests. |
| `ChronoExplorerApp` | `App/Sources`, `App/Resources` | Native macOS GUI (`org.openswiftuiproject.openswiftui.chronoexplorer`). |
| `ChronoExplorerReader` | `Reader/`, `Sources/ChronoWidgetAccess` | Optional, separately signed macOS reader for local widget archives and the Continuity cache. |
| `ChronoExplorerCLI` | `CLI/Sources` | `chrono-explorer` command-line tool (`discover`, `devices`, `import-device`, `inspect`, `audit`, `attachments`, `render`, `sample`). |

## Build & Usage

Use a Swift 6.3 or newer toolchain. When checked out alongside sibling `OpenSwiftUI`, `DarwinPrivateFrameworks`, and `ChronoArchiveKit` checkouts (or within `OpenSwiftUI-Mono`), `Package.swift` resolves local checkouts automatically; standalone clones fall back to remote `OpenSwiftUI-spm` (`0.28.0`+) and `ChronoArchiveKit` (`0.0.4`+).

```sh
# For a source workspace with both sibling packages, use the same OpenSwiftUI in ArchiveKit
if [ -d ../OpenSwiftUI ] && [ -d ../ChronoArchiveKit ]; then
  export CHRONOARCHIVEKIT_OPENSWIFTUI_PATH="$(cd ../OpenSwiftUI && pwd)"
fi

# Run the CLI
mise exec -- swift run chrono-explorer discover
mise exec -- swift run chrono-explorer inspect path/to/widget.chrono-timeline --hit-map --display-list
mise exec -- swift run chrono-explorer audit --filter delivery --matrix-dir /tmp/qa-matrix --html /tmp/qa-report.html
mise exec -- swift run chrono-explorer attachments path/to/widget.chrono-timeline
mise exec -- swift run chrono-explorer render path/to/widget.chrono-timeline --state 0 -o preview.png
mise exec -- swift run chrono-explorer sample --list
mise exec -- swift run chrono-explorer sample weather delivery -o /tmp/samples

# Build both macOS apps, then open the main one. Keep the pair together.
bash Scripts/build-app.sh
open build/ChronoExplorer.app

# Run unit tests
mise exec -- swift test
```

If SwiftPM cannot locate the developer directory using Swift Build, select the intended Xcode toolchain and run `SWIFT_BUILD_SYSTEM=native bash Scripts/build-app.sh`.

## License

`ChronoExplorer` is released under the [MIT License](LICENSE).
