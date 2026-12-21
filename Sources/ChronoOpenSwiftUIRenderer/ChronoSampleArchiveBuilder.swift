import AppKit
import ChronoArchiveKit
import CoreGraphics
import Foundation
@_spi(Private) import OpenSwiftUI
@_spi(Private) import OpenSwiftUICore
import UniformTypeIdentifiers

// MARK: - ChronoSampleArchiveBuilder

@MainActor
public enum ChronoSampleArchiveBuilder {
    public struct ShowcaseArchive: Sendable {
        public var fileURL: URL
        public var displayName: String
        public var widgetKind: String
        public var extensionBundleID: String
    }

    public struct SampleSpec: Sendable {
        public var widgetKind: String
        public var extensionBundleID: String
        public var containerBundleID: String
        public var size: CGSize

        public init(
            widgetKind: String = "org.openswiftuiproject.sample.weather",
            extensionBundleID: String = "org.openswiftuiproject.sample.WidgetExtension",
            containerBundleID: String = "org.openswiftuiproject.sample",
            size: CGSize = CGSize(width: 338, height: 158)
        ) {
            self.widgetKind = widgetKind
            self.extensionBundleID = extensionBundleID
            self.containerBundleID = containerBundleID
            self.size = size
        }
    }

    public static func makeSampleTimelineArchiveData(spec: SampleSpec = .init()) throws -> Data {
        try makeWeatherArchiveData(spec: spec)
    }

    public static func writeSampleTimelineArchive(
        to directory: URL,
        spec: SampleSpec = .init()
    ) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let filename = String(
            format: "systemMedium----%.2fw--%.2fh--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline",
            spec.size.width,
            spec.size.height
        )
        let fileURL = directory.appendingPathComponent(filename)
        let data = try makeSampleTimelineArchiveData(spec: spec)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    /// Writes ready-to-use `.chrono-timeline` archives produced via `ChronoArchiveKit` (60fps animations & CAFilters)
    /// and `OpenSwiftUI._ArchivedViewHost` (multi-entry Light/Dark timelines).
    public static func writeShowcaseArchives(to rootDirectory: URL) throws -> [ShowcaseArchive] {
        var results: [ShowcaseArchive] = []

        // 0. 4 Live 60fps & CAFilter FX Archives compiled by ChronoArchiveKit
        for preset in ChronoFXPresets.allPresets() {
            let fxKind = "org.openswiftuiproject.chronoarchivekit.\(preset.id)"
            let fxDir = rootDirectory.appendingPathComponent(preset.id, isDirectory: true)
            try FileManager.default.createDirectory(at: fxDir, withIntermediateDirectories: true)
            let fxURL = fxDir.appendingPathComponent("systemMedium----338.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline")
            let report = try ChronoArchiveCompiler.compile(
                document: preset.document,
                request: .init(
                    targetSize: CGSize(width: 338, height: 158),
                    family: .systemMedium,
                    widgetKind: fxKind,
                    extensionBundleID: "org.openswiftuiproject.chronoarchivekit.FXExtension",
                    containerBundleID: "org.openswiftuiproject.chronoarchivekit"
                )
            )
            try report.archiveData.write(to: fxURL, options: .atomic)
            results.append(ShowcaseArchive(
                fileURL: fxURL,
                displayName: "✦ \(preset.document.title)",
                widgetKind: fxKind,
                extensionBundleID: "org.openswiftuiproject.chronoarchivekit.FXExtension"
            ))
        }

        // 1. Weather Forecast (systemMedium, 6 states: 3 entries x Light/Dark)
        let weatherSpec = SampleSpec(
            widgetKind: "org.openswiftuiproject.showcase.weather",
            extensionBundleID: "org.openswiftuiproject.showcase.Widgets",
            containerBundleID: "org.openswiftuiproject.showcase",
            size: CGSize(width: 338, height: 158)
        )
        let weatherDir = rootDirectory.appendingPathComponent("WeatherForecast", isDirectory: true)
        try FileManager.default.createDirectory(at: weatherDir, withIntermediateDirectories: true)
        let weatherURL = weatherDir.appendingPathComponent("systemMedium----338.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline")
        try makeWeatherArchiveData(spec: weatherSpec).write(to: weatherURL, options: .atomic)
        results.append(ShowcaseArchive(
            fileURL: weatherURL,
            displayName: "Cupertino Weather (OpenSwiftUI)",
            widgetKind: weatherSpec.widgetKind,
            extensionBundleID: weatherSpec.extensionBundleID
        ))

        // 2. Activity Fitness Rings (systemSmall, 6 states: 3 entries x Light/Dark)
        let activityKind = "org.openswiftuiproject.showcase.activity"
        let activityDir = rootDirectory.appendingPathComponent("ActivityRings", isDirectory: true)
        try FileManager.default.createDirectory(at: activityDir, withIntermediateDirectories: true)
        let activityURL = activityDir.appendingPathComponent("systemSmall----158.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline")
        try makeActivityRingsArchiveData(
            widgetKind: activityKind,
            extensionBundleID: "org.openswiftuiproject.showcase.Widgets",
            containerBundleID: "org.openswiftuiproject.showcase"
        ).write(to: activityURL, options: .atomic)
        results.append(ShowcaseArchive(
            fileURL: activityURL,
            displayName: "Activity Rings (OpenSwiftUI)",
            widgetKind: activityKind,
            extensionBundleID: "org.openswiftuiproject.showcase.Widgets"
        ))

        // 3. Schedule Agenda (systemMedium, 4 states: 2 entries x Light/Dark)
        let agendaKind = "org.openswiftuiproject.showcase.agenda"
        let agendaDir = rootDirectory.appendingPathComponent("ScheduleAgenda", isDirectory: true)
        try FileManager.default.createDirectory(at: agendaDir, withIntermediateDirectories: true)
        let agendaURL = agendaDir.appendingPathComponent("systemMedium----338.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline")
        try makeAgendaArchiveData(
            widgetKind: agendaKind,
            extensionBundleID: "org.openswiftuiproject.showcase.Widgets",
            containerBundleID: "org.openswiftuiproject.showcase"
        ).write(to: agendaURL, options: .atomic)
        results.append(ShowcaseArchive(
            fileURL: agendaURL,
            displayName: "Schedule Agenda (OpenSwiftUI)",
            widgetKind: agendaKind,
            extensionBundleID: "org.openswiftuiproject.showcase.Widgets"
        ))

        return results
    }

    // MARK: - 1. Weather Forecast Archive

    fileprivate struct WeatherEntry {
        var timeLabel: String
        var temp: String
        var condition: String
        var highLow: String
        var isNight: Bool
        var hasClouds: Bool
        var hourly: [(String, String)]
    }

    private static func makeWeatherArchiveData(spec: SampleSpec) throws -> Data {
        let entries: [WeatherEntry] = [
            WeatherEntry(
                timeLabel: "09:00",
                temp: "21°",
                condition: "Sunny",
                highLow: "H:26°  L:15°",
                isNight: false,
                hasClouds: false,
                hourly: [("09", "21°"), ("11", "24°"), ("13", "26°"), ("15", "25°"), ("17", "22°")]
            ),
            WeatherEntry(
                timeLabel: "13:00",
                temp: "26°",
                condition: "Partly Cloudy",
                highLow: "H:26°  L:15°",
                isNight: false,
                hasClouds: true,
                hourly: [("13", "26°"), ("15", "25°"), ("17", "22°"), ("19", "19°"), ("21", "17°")]
            ),
            WeatherEntry(
                timeLabel: "20:00",
                temp: "17°",
                condition: "Clear Night",
                highLow: "H:26°  L:15°",
                isNight: true,
                hasClouds: false,
                hourly: [("20", "17°"), ("22", "16°"), ("00", "15°"), ("02", "15°"), ("04", "14°")]
            ),
        ]
        let schemes: [ColorScheme] = [.light, .dark]
        let detectedPrivacy = true

        let delegate = SampleArchiveHostDelegate()
        let host = _ArchivedViewHost(
            content: WeatherCanvasView(entry: entries[0], isDark: false),
            delegate: delegate
        )
        host.size = spec.size
        host.encodesStableDisplayListIdentifiers = true

        let baseDate = Date(timeIntervalSince1970: 1_765_702_800)
        let totalStates = entries.count * schemes.count
        host.auxiliaryData = try makeAuxiliaryData(
            widgetKind: spec.widgetKind,
            familyRaw: 2,
            extensionBundleID: spec.extensionBundleID,
            containerBundleID: spec.containerBundleID,
            entryDates: [
                baseDate,
                baseDate.addingTimeInterval(4 * 3600),
                baseDate.addingTimeInterval(11 * 3600),
            ],
            totalStates: totalStates,
            containsPrivacy: detectedPrivacy,
            urlPrefix: "openswiftui-weather://cupertino/"
        )

        return try host.archiveStates(count: totalStates) { idx in
            let entryIdx = idx / schemes.count
            let isDark = (schemes[idx % schemes.count] == .dark)
            var env = EnvironmentValues()
            env.colorScheme = isDark ? .dark : .light
            env.displayScale = 2.0
            host.environment = env
            host.content = WeatherCanvasView(entry: entries[entryIdx], isDark: isDark)
        }
    }

    // MARK: - 2. Activity Rings Archive

    fileprivate struct ActivityEntry {
        var label: String
        var moveProgress: CGFloat
        var exerciseProgress: CGFloat
        var standProgress: CGFloat
        var moveText: String
        var exerText: String
        var standText: String
    }

    private static func makeActivityRingsArchiveData(
        widgetKind: String,
        extensionBundleID: String,
        containerBundleID: String
    ) throws -> Data {
        let entries: [ActivityEntry] = [
            ActivityEntry(label: "09:30", moveProgress: 0.42, exerciseProgress: 0.35, standProgress: 0.50, moveText: "252/600", exerText: "11/30m", standText: "6/12h"),
            ActivityEntry(label: "14:30", moveProgress: 0.78, exerciseProgress: 0.83, standProgress: 0.75, moveText: "468/600", exerText: "25/30m", standText: "9/12h"),
            ActivityEntry(label: "20:00", moveProgress: 1.04, exerciseProgress: 1.10, standProgress: 1.00, moveText: "624/600", exerText: "33/30m", standText: "12/12h"),
        ]
        let schemes: [ColorScheme] = [.light, .dark]
        let size = CGSize(width: 158, height: 158)

        let host = _ArchivedViewHost(
            content: ActivityCanvasView(entry: entries[0], isDark: false),
            delegate: SampleArchiveHostDelegate()
        )
        host.size = size
        host.encodesStableDisplayListIdentifiers = true

        let baseDate = Date(timeIntervalSince1970: 1_765_704_600)
        let totalStates = entries.count * schemes.count
        host.auxiliaryData = try makeAuxiliaryData(
            widgetKind: widgetKind,
            familyRaw: 1,
            extensionBundleID: extensionBundleID,
            containerBundleID: containerBundleID,
            entryDates: [
                baseDate,
                baseDate.addingTimeInterval(5 * 3600),
                baseDate.addingTimeInterval(10.5 * 3600),
            ],
            totalStates: totalStates,
            containsPrivacy: false,
            urlPrefix: "openswiftui-fitness://rings/"
        )

        return try host.archiveStates(count: totalStates) { idx in
            let entryIdx = idx / schemes.count
            let isDark = (schemes[idx % schemes.count] == .dark)
            var env = EnvironmentValues()
            env.colorScheme = isDark ? .dark : .light
            env.displayScale = 2.0
            host.environment = env
            host.content = ActivityCanvasView(entry: entries[entryIdx], isDark: isDark)
        }
    }

    // MARK: - 3. Schedule Agenda Archive

    private static func makeAgendaArchiveData(
        widgetKind: String,
        extensionBundleID: String,
        containerBundleID: String
    ) throws -> Data {
        let schedules: [[(time: String, title: String, room: String, rgb: (CGFloat, CGFloat, CGFloat))]] = [
            [
                ("10:00", "Widget Archive Review", "Studio B", (0.95, 0.28, 0.36)),
                ("13:30", "OpenSwiftUI Core Sync", "Online", (0.20, 0.56, 0.98)),
                ("16:00", "RenderBox Benchmark", "Lab 3", (0.18, 0.74, 0.48)),
            ],
            [
                ("13:30", "OpenSwiftUI Core Sync", "In Progress", (0.20, 0.56, 0.98)),
                ("16:00", "RenderBox Benchmark", "Lab 3", (0.18, 0.74, 0.48)),
                ("18:00", "Release Notes Wrap-Up", "Docs", (0.96, 0.58, 0.14)),
            ],
        ]
        let schemes: [ColorScheme] = [.light, .dark]
        let size = CGSize(width: 338, height: 158)

        let host = _ArchivedViewHost(
            content: AgendaCanvasView(events: schedules[0], entryIndex: 0, isDark: false),
            delegate: SampleArchiveHostDelegate()
        )
        host.size = size
        host.encodesStableDisplayListIdentifiers = true

        let baseDate = Date(timeIntervalSince1970: 1_765_706_400)
        let totalStates = schedules.count * schemes.count
        host.auxiliaryData = try makeAuxiliaryData(
            widgetKind: widgetKind,
            familyRaw: 2,
            extensionBundleID: extensionBundleID,
            containerBundleID: containerBundleID,
            entryDates: [
                baseDate,
                baseDate.addingTimeInterval(3.5 * 3600),
            ],
            totalStates: totalStates,
            containsPrivacy: false,
            urlPrefix: "openswiftui-calendar://agenda/"
        )

        return try host.archiveStates(count: totalStates) { idx in
            let entryIdx = idx / schemes.count
            let isDark = (schemes[idx % schemes.count] == .dark)
            var env = EnvironmentValues()
            env.colorScheme = isDark ? .dark : .light
            env.displayScale = 2.0
            host.environment = env
            host.content = AgendaCanvasView(events: schedules[entryIdx], entryIndex: entryIdx, isDark: isDark)
        }
    }

    // MARK: - Auxiliary Plist Helper

    private static func makeAuxiliaryData(
        widgetKind: String,
        familyRaw: Int,
        extensionBundleID: String,
        containerBundleID: String,
        entryDates: [Date],
        totalStates: Int,
        containsPrivacy: Bool,
        urlPrefix: String
    ) throws -> Data {
        let entryMetadata = entryDates.map { ["date": $0] }
        var viewMetadata: [[String: Any]] = []
        let schemesCount = 2
        for idx in 0..<totalStates {
            let entryIdx = idx / schemesCount
            viewMetadata.append([
                "containsInteractiveControls": false,
                "containsPrivacyRedactions": containsPrivacy,
                "supportsForeground": false,
                "url": ["relative": "\(urlPrefix)\(entryIdx)"],
            ])
        }

        let auxDict: [String: Any] = [
            "archiveVersion": 1,
            "creationDate": entryDates.first ?? Date(),
            "systemVersion": [
                "platform": 2,
                "sdk": 0x120500,
            ],
            "extensionBundle": [
                "identifier": [
                    "containerBundleIdentifier": containerBundleID,
                    "extensionBundleIdentifier": extensionBundleID,
                ],
                "version": "1.0",
            ],
            "widget": [
                "kind": widgetKind,
                "family": familyRaw,
                "extensionBundleIdentifier": extensionBundleID,
                "containerBundleIdentifier": containerBundleID,
            ],
            "entryMetadata": entryMetadata,
            "environment": [
                "colorScheme": ["light", "dark"],
                "widgetRenderScheme": [
                    ["backgroundViewPolicy": 0, "renderingMode": ["mode": 0]],
                ],
            ],
            "viewMetadata": viewMetadata,
        ]
        return try PropertyListSerialization.data(fromPropertyList: auxDict, format: .binary, options: 0)
    }
}

// MARK: - Canvas Drawing Views (Recorded as Vector RBDL Attachments)

private struct WeatherCanvasView: View {
    var entry: ChronoSampleArchiveBuilder.WeatherEntry
    var isDark: Bool

    var body: some View {
        Canvas { context, size in
            context.withPlatformContext {
                guard let cg = NSGraphicsContext.current?.cgContext else { return }
                let bounds = CGRect(origin: .zero, size: size)

                // Sky gradient
                let topColor: NSColor
                let bottomColor: NSColor
                if entry.isNight || isDark {
                    topColor = NSColor(srgbRed: 0.08, green: 0.12, blue: 0.26, alpha: 1)
                    bottomColor = NSColor(srgbRed: 0.16, green: 0.22, blue: 0.42, alpha: 1)
                } else {
                    topColor = NSColor(srgbRed: 0.16, green: 0.50, blue: 0.92, alpha: 1)
                    bottomColor = NSColor(srgbRed: 0.34, green: 0.68, blue: 0.96, alpha: 1)
                }
                let cs = CGColorSpace(name: CGColorSpace.sRGB)!
                if let grad = CGGradient(
                    colorsSpace: cs,
                    colors: [topColor.cgColor, bottomColor.cgColor] as CFArray,
                    locations: [0, 1]
                ) {
                    cg.drawLinearGradient(
                        grad,
                        start: CGPoint(x: 0, y: 0),
                        end: CGPoint(x: 0, y: bounds.height),
                        options: []
                    )
                }

                // Sun or Moon vector graphic (top-right)
                if entry.isNight {
                    cg.setFillColor(NSColor(srgbRed: 0.98, green: 0.93, blue: 0.65, alpha: 1).cgColor)
                    cg.fillEllipse(in: CGRect(x: 278, y: 18, width: 32, height: 32))
                    cg.setFillColor(topColor.cgColor)
                    cg.fillEllipse(in: CGRect(x: 288, y: 14, width: 26, height: 26))
                } else {
                    cg.setFillColor(NSColor(srgbRed: 1.0, green: 0.84, blue: 0.22, alpha: 1).cgColor)
                    cg.fillEllipse(in: CGRect(x: 276, y: 18, width: 34, height: 34))
                    if entry.hasClouds {
                        cg.setFillColor(NSColor(white: 1.0, alpha: 0.92).cgColor)
                        let cloudPath = NSBezierPath(roundedRect: CGRect(x: 262, y: 34, width: 54, height: 20), xRadius: 10, yRadius: 10)
                        cloudPath.fill()
                        cg.fillEllipse(in: CGRect(x: 272, y: 24, width: 24, height: 22))
                    }
                }

                // Left header & large temperature
                drawString("Cupertino", at: CGPoint(x: 18, y: 14), size: 14, weight: .semibold, color: .white)
                drawString(entry.temp, at: CGPoint(x: 16, y: 31), size: 42, weight: .light, color: .white)

                // Right condition & H/L
                drawRightAligned(entry.condition, rightX: 320, y: 56, size: 12, weight: .semibold, color: .white)
                drawRightAligned("\(entry.highLow) · \(entry.timeLabel)", rightX: 320, y: 73, size: 11, weight: .regular, color: NSColor(white: 1, alpha: 0.85))

                // Divider pill container for 5-hour strip
                cg.setFillColor(NSColor(white: 1.0, alpha: 0.14).cgColor)
                NSBezierPath(roundedRect: CGRect(x: 14, y: 98, width: 310, height: 48), xRadius: 12, yRadius: 12).fill()

                let slotWidth: CGFloat = 310.0 / CGFloat(entry.hourly.count)
                for (i, slot) in entry.hourly.enumerated() {
                    let cx = 14.0 + slotWidth * (CGFloat(i) + 0.5)
                    drawCentered(slot.0, centerX: cx, y: 105, size: 10, weight: .medium, color: NSColor(white: 1, alpha: 0.80))
                    drawCentered(slot.1, centerX: cx, y: 124, size: 13, weight: .semibold, color: .white)
                }
            }
        }
    }
}

private struct ActivityCanvasView: View {
    var entry: ChronoSampleArchiveBuilder.ActivityEntry
    var isDark: Bool

    var body: some View {
        Canvas { context, size in
            context.withPlatformContext {
                guard let cg = NSGraphicsContext.current?.cgContext else { return }
                let bg = isDark
                    ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1)
                    : NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1)
                cg.setFillColor(bg.cgColor)
                cg.fill(CGRect(origin: .zero, size: size))

                let primaryText: NSColor = isDark ? .white : NSColor(white: 0.1, alpha: 1)
                let secondaryText: NSColor = isDark ? NSColor(white: 0.65, alpha: 1) : NSColor(white: 0.45, alpha: 1)

                drawString("Activity", at: CGPoint(x: 14, y: 11), size: 12, weight: .bold, color: primaryText)
                drawRightAligned(entry.label, rightX: 144, y: 12, size: 10, weight: .medium, color: secondaryText)

                // Concentric rings on left
                let center = CGPoint(x: 52, y: 88)
                let rings: [(radius: CGFloat, progress: CGFloat, color: NSColor)] = [
                    (35, entry.moveProgress, NSColor(srgbRed: 0.98, green: 0.07, blue: 0.31, alpha: 1)),
                    (25, entry.exerciseProgress, NSColor(srgbRed: 0.58, green: 0.94, blue: 0.08, alpha: 1)),
                    (15, entry.standProgress, NSColor(srgbRed: 0.00, green: 0.82, blue: 0.96, alpha: 1)),
                ]

                cg.setLineCap(.round)
                for ring in rings {
                    cg.setLineWidth(7.5)
                    cg.setStrokeColor(ring.color.withAlphaComponent(0.20).cgColor)
                    cg.addArc(center: center, radius: ring.radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                    cg.strokePath()

                    let startAngle = -CGFloat.pi / 2
                    let endAngle = startAngle + (.pi * 2 * min(ring.progress, 1.0))
                    cg.setStrokeColor(ring.color.cgColor)
                    cg.addArc(center: center, radius: ring.radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                    cg.strokePath()
                }

                // Right metrics column
                drawString("MOVE", at: CGPoint(x: 98, y: 44), size: 9, weight: .bold, color: NSColor(srgbRed: 0.98, green: 0.07, blue: 0.31, alpha: 1))
                drawString(entry.moveText, at: CGPoint(x: 98, y: 55), size: 11, weight: .semibold, color: primaryText)

                drawString("EXER", at: CGPoint(x: 98, y: 75), size: 9, weight: .bold, color: NSColor(srgbRed: 0.42, green: 0.78, blue: 0.04, alpha: 1))
                drawString(entry.exerText, at: CGPoint(x: 98, y: 86), size: 11, weight: .semibold, color: primaryText)

                drawString("STAND", at: CGPoint(x: 98, y: 106), size: 9, weight: .bold, color: NSColor(srgbRed: 0.00, green: 0.70, blue: 0.88, alpha: 1))
                drawString(entry.standText, at: CGPoint(x: 98, y: 117), size: 11, weight: .semibold, color: primaryText)
            }
        }
    }
}

private struct AgendaCanvasView: View {
    var events: [(time: String, title: String, room: String, rgb: (CGFloat, CGFloat, CGFloat))]
    var entryIndex: Int
    var isDark: Bool

    var body: some View {
        Canvas { context, size in
            context.withPlatformContext {
                guard let cg = NSGraphicsContext.current?.cgContext else { return }
                let bg = isDark
                    ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1)
                    : NSColor.white
                cg.setFillColor(bg.cgColor)
                cg.fill(CGRect(origin: .zero, size: size))

                let primary: NSColor = isDark ? .white : NSColor(white: 0.08, alpha: 1)
                let secondary: NSColor = isDark ? NSColor(white: 0.62, alpha: 1) : NSColor(white: 0.45, alpha: 1)
                let redAccent = NSColor(srgbRed: 0.96, green: 0.23, blue: 0.20, alpha: 1)

                // Left date column
                drawString("MONDAY", at: CGPoint(x: 16, y: 16), size: 10, weight: .bold, color: redAccent)
                drawString("14", at: CGPoint(x: 15, y: 29), size: 38, weight: .light, color: primary)
                drawString(entryIndex == 0 ? "3 Upcoming" : "Next Up", at: CGPoint(x: 16, y: 124), size: 11, weight: .medium, color: secondary)

                // Right event cards
                for (i, ev) in events.enumerated() {
                    let y = 14.0 + CGFloat(i) * 44.0
                    let accent = NSColor(srgbRed: ev.rgb.0, green: ev.rgb.1, blue: ev.rgb.2, alpha: 1)

                    cg.setFillColor(accent.withAlphaComponent(isDark ? 0.18 : 0.12).cgColor)
                    NSBezierPath(roundedRect: CGRect(x: 108, y: y, width: 216, height: 38), xRadius: 8, yRadius: 8).fill()

                    cg.setFillColor(accent.cgColor)
                    NSBezierPath(roundedRect: CGRect(x: 112, y: y + 5, width: 3.5, height: 28), xRadius: 1.75, yRadius: 1.75).fill()

                    drawString(ev.title, at: CGPoint(x: 122, y: y + 5), size: 12, weight: .semibold, color: primary)
                    drawString("\(ev.time) · \(ev.room)", at: CGPoint(x: 122, y: y + 21), size: 10, weight: .medium, color: secondary)
                }
            }
        }
    }
}

// MARK: - Typography Helpers

private func drawString(
    _ text: String,
    at point: CGPoint,
    size: CGFloat,
    weight: NSFont.Weight,
    color: NSColor
) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
    ]
    (text as NSString).draw(at: point, withAttributes: attrs)
}

private func drawRightAligned(
    _ text: String,
    rightX: CGFloat,
    y: CGFloat,
    size: CGFloat,
    weight: NSFont.Weight,
    color: NSColor
) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
    ]
    let measured = (text as NSString).size(withAttributes: attrs)
    (text as NSString).draw(at: CGPoint(x: rightX - measured.width, y: y), withAttributes: attrs)
}

private func drawCentered(
    _ text: String,
    centerX: CGFloat,
    y: CGFloat,
    size: CGFloat,
    weight: NSFont.Weight,
    color: NSColor
) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
    ]
    let measured = (text as NSString).size(withAttributes: attrs)
    (text as NSString).draw(at: CGPoint(x: centerX - measured.width * 0.5, y: y), withAttributes: attrs)
}

private struct SampleArchiveHostDelegate: _ArchivedViewHostDelegate {
    func viewDataNeedsUpdate() {}

    func filteredImage(_ image: CGImage) throws -> CGImage {
        image
    }

    func preferredImageType(for image: CGImage) -> UTType? {
        .png
    }

    func failedToEncodeView(type: any Any.Type) {}
}
