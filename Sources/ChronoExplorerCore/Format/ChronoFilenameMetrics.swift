import CoreGraphics
import Foundation

// MARK: - ChronoFilenameMetrics

public struct ChronoFilenameMetrics: Sendable, Equatable, Codable {
    public var family: String?
    public var identifierComponent: String?
    public var size: CGSize?
    public var cornerRadius: CGFloat?
    public var flags: Int?
    public var snapshotAppearance: String?
    public var snapshotPrivacyTag: String?

    public init(
        family: String? = nil,
        identifierComponent: String? = nil,
        size: CGSize? = nil,
        cornerRadius: CGFloat? = nil,
        flags: Int? = nil,
        snapshotAppearance: String? = nil,
        snapshotPrivacyTag: String? = nil
    ) {
        self.family = family
        self.identifierComponent = identifierComponent
        self.size = size
        self.cornerRadius = cornerRadius
        self.flags = flags
        self.snapshotAppearance = snapshotAppearance
        self.snapshotPrivacyTag = snapshotPrivacyTag
    }

    /// Parses Chrono variant filenames across iOS 17, 18, 26, and 27 formats, e.g.:
    /// - `systemMedium----338.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline`
    /// - `systemSmall--2474718758988609311----158.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t.chrono-timeline`
    /// - `systemLarge----300.00w-300.00h-23.12r-2LmZGpgJAB#8ZQRAueGwTxresmgGmCVJNvXPCeJYIF8=.chrono-timeline`
    /// - `systemSmall164.33w-164.33h-27.94r-1VTNgEwDUstZ1uS6fX0#4whja22jdasM+9uwBap5KvY=.chrono-timeline`
    /// - `systemSmall--158.00w--158.00h--21.60r--0f--0.00t-0.00l-0.00b0.00t--0.light.private-exception.snapshot`
    public static func parse(filename: String) -> ChronoFilenameMetrics {
        let baseName: String
        if let range = filename.range(of: ".chrono-") {
            baseName = String(filename[..<range.lowerBound])
        } else if filename.hasSuffix(".snapshot") {
            baseName = String(filename.dropLast(".snapshot".count))
        } else {
            baseName = (filename as NSString).deletingPathExtension
        }

        var metrics = ChronoFilenameMetrics()

        // 1. Extract leading family prefix (even when directly followed by digits like `systemSmall164.33w`)
        //    or trailing ActivityCacheURLProvider `.fam:medium` / `.fam:small` token
        if let famMatch = baseName.firstMatch(of: /^(system[A-Za-z]+|accessory[A-Za-z]+|small|medium|large|extraLarge)/) {
            metrics.family = String(famMatch.1)
        } else if let actFamMatch = baseName.firstMatch(of: /\.fam:([A-Za-z]+)/) {
            metrics.family = "activity" + String(actFamMatch.1).capitalized
        }

        // 2. Extract numeric width, height, cornerRadius, and flags tokens
        if let wMatch = baseName.firstMatch(of: /(?:^|[-A-Za-z])([0-9]+(?:\.[0-9]+)?)w(?:-|$)/),
           let w = Double(wMatch.1),
           let hMatch = baseName.firstMatch(of: /(?:^|-)([0-9]+(?:\.[0-9]+)?)h(?:-|$)/),
           let h = Double(hMatch.1) {
            metrics.size = CGSize(width: w, height: h)
        } else if let actW = baseName.firstMatch(of: /-w:(?:fix|dyn)-([0-9]+(?:\.[0-9]+)?)/),
                  let w = Double(actW.1),
                  let actH = baseName.firstMatch(of: /-h:(?:fix|dyn)-([0-9]+(?:\.[0-9]+)?)(?:-([0-9]+(?:\.[0-9]+)?))?/) {
            let h = actH.2.flatMap { Double($0) } ?? Double(actH.1) ?? 124.0
            metrics.size = CGSize(width: w, height: h)
        }

        if let rMatch = baseName.firstMatch(of: /(?:^|-)([0-9]+(?:\.[0-9]+)?)r(?:-|$)/),
           let r = Double(rMatch.1) {
            metrics.cornerRadius = CGFloat(r)
        } else if let crMatch = baseName.firstMatch(of: /-cr:([0-9]+(?:\.[0-9]+)?)/),
                  let r = Double(crMatch.1) {
            metrics.cornerRadius = CGFloat(r)
        }

        if let fMatch = baseName.firstMatch(of: /--([0-9]+)f(?:--|$)/),
           let f = Int(fMatch.1) {
            metrics.flags = f
        }

        // 3. Extract optional intent hash between `--<digits>--` or leading Activity UUID
        let doubleDashParts = baseName.components(separatedBy: "--")
        if doubleDashParts.count >= 3 {
            let candidate = doubleDashParts[1]
            if !candidate.isEmpty,
               !candidate.hasSuffix("w"),
               !candidate.hasSuffix("h"),
               candidate.allSatisfy({ $0.isNumber || $0 == "-" }) {
                metrics.identifierComponent = candidate
            }
        } else if let uuidMatch = baseName.firstMatch(of: /^([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})-w:/) {
            metrics.identifierComponent = String(uuidMatch.1)
        }

        // 4. Extract snapshot appearance & privacy tags
        if baseName.contains(".light") {
            metrics.snapshotAppearance = "light"
        } else if baseName.contains(".dark") {
            metrics.snapshotAppearance = "dark"
        }
        for part in baseName.split(separator: ".").map(String.init) {
            if part.contains("private") || part.contains("public") {
                metrics.snapshotPrivacyTag = part
            }
        }

        return metrics
    }
}
