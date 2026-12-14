import ChronoExplorerCore
import CoreGraphics
import Foundation
import Testing

@Suite("ChronoExplorerCore Tests")
struct ChronoExplorerCoreTests {
    @Test("Parses Chrono timeline and snapshot filename metrics")
    func parsesFilenameMetrics() {
        let timeline = ChronoFilenameMetrics.parse(
            filename: "systemMedium----338.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline"
        )
        #expect(timeline.family == "systemMedium")
        #expect(timeline.identifierComponent == nil)
        #expect(timeline.size == CGSize(width: 338, height: 158))
        #expect(timeline.cornerRadius == 21.6)
        #expect(timeline.flags == 0)

        let withIntent = ChronoFilenameMetrics.parse(
            filename: "systemSmall--2474718758988609311----158.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline"
        )
        #expect(withIntent.family == "systemSmall")
        #expect(withIntent.identifierComponent == "2474718758988609311")
        #expect(withIntent.size == CGSize(width: 158, height: 158))

        let snap = ChronoFilenameMetrics.parse(
            filename: "systemSmall--158.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t--0.light.private-exception.snapshot"
        )
        #expect(snap.family == "systemSmall")
        #expect(snap.snapshotAppearance == "light")
        #expect(snap.snapshotPrivacyTag == "private-exception")

        let compactFormat = ChronoFilenameMetrics.parse(
            filename: "systemSmall164.33w-164.33h-27.94r-1VTNgEwDUstZ1uS6fX0#4whja22jdasM+9uwBap5KvY=.chrono-timeline"
        )
        #expect(compactFormat.family == "systemSmall")
        #expect(compactFormat.size == CGSize(width: 164.33, height: 164.33))
        #expect(compactFormat.cornerRadius == 27.94)
    }

    @Test("Resolves NSKeyedArchiver object graphs and distantPast dates")
    func resolvesKeyedArchiverAndDistantPast() throws {
        let payload: NSDictionary = [
            "kind": "CalendarUpNextWidget",
            "urls": [NSURL(string: "calshow:12345")!],
            "placeholderDate": Date.distantPast as NSDate,
        ]
        let keyedData = try NSKeyedArchiver.archivedData(withRootObject: payload, requiringSecureCoding: false)
        let decoded = try KeyedArchiveInspector.decodePlist(from: keyedData, resolveKeyedArchives: true)

        #expect(decoded["kind"]?.stringValue == "CalendarUpNextWidget")
        #expect(decoded["urls"]?[0]?.stringValue == "calshow:12345")
        #expect(decoded["placeholderDate"]?.dateValue == Date.distantPast)
    }

    @Test("Maps entry and multi-axis environment Cartesian product to state indices")
    func mapsAuxiliaryEnvironmentMatrix() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let rawAux: [String: Any] = [
            "archiveVersion": 1,
            "creationDate": now,
            "systemVersion": ["platform": 2, "sdk": 0x120500],
            "entryMetadata": [
                ["date": now],
                ["date": now.addingTimeInterval(3600)],
            ],
            "environment": [
                "colorScheme": ["light", "dark"],
                "redactionReasons": [0, 2],
                "widgetRenderScheme": [
                    ["backgroundViewPolicy": 0, "renderingMode": ["mode": 0]],
                    ["backgroundViewPolicy": 2, "renderingMode": ["mode": 1]],
                ],
                "contentSizeCategory": ["large"],
            ],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: rawAux, format: .binary, options: 0)
        let aux = try ChronoAuxiliaryData.parse(from: data, totalStates: 16)

        #expect(aux.entries.count == 2)
        #expect(aux.environmentPermutationCount == 8)
        #expect(aux.multiValuedAxes.map(\.key) == ["colorScheme", "redactionReasons", "widgetRenderScheme"])
        #expect(aux.systemVersion?.formattedSDK == "18.5")

        // Entry 1 (offset 8), colorScheme=dark (+4), redaction=2 (+2), renderScheme=1 (+1) => state 15
        let idx = aux.stateIndex(
            entryIndex: 1,
            selectedAxisIndices: [
                "colorScheme": 1,
                "redactionReasons": 1,
                "widgetRenderScheme": 1,
            ]
        )
        #expect(idx == 15)
    }

    @Test("Rejects malformed binary archive magic and alignment")
    func rejectsMalformedArchives() {
        #expect(throws: ChronoBinaryArchive.ArchiveError.self) {
            _ = try ChronoBinaryArchive(data: Data([1, 2, 3]))
        }

        let wrongMagic = Data(repeating: 0xAA, count: 32)
        #expect(throws: ChronoBinaryArchive.ArchiveError.self) {
            _ = try ChronoBinaryArchive(data: wrongMagic)
        }
    }

    @Test("Cleans chronod SQLite extension prefix identifiers")
    func cleansChronodIdentifiers() {
        let cleaned = ChronoDatabaseReader.cleanIdentifier("Ƭ\u{01}&::com.apple.Bridge.BridgeWidgetExtension")
        #expect(cleaned == "com.apple.Bridge.BridgeWidgetExtension")
    }
}
