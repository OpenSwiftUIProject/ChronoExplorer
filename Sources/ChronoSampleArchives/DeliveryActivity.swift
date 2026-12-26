import ChronoArchiveCore
import Foundation
@_spi(Private) import OpenSwiftUI
@_spi(Private) import OpenSwiftUICore

// MARK: - DeliveryActivity

/// Multi-surface sample Live Activity (`.activity-archive`) encoding Lock Screen Banner (Light & Dark),
/// Smart Stack (`ActivityFamily.small`), and all four Dynamic Island (`JindoViewStates`) surfaces.
@MainActor
enum DeliveryActivity {
    static let id = "delivery"
    static let name = "Order Delivery"
    static let activityUUID = "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
    static let payloadID = "ORD-2049"

    enum Surface {
        case banner(ColorScheme)
        case smartStackSmall
        case islandExpanded
        case islandCompactLeading
        case islandCompactTrailing
        case islandMinimal

        var size: CGSize {
            switch self {
            case .banner: CGSize(width: 370, height: 144)
            case .smartStackSmall: CGSize(width: 158, height: 74)
            case .islandExpanded: CGSize(width: 370, height: 148)
            case .islandCompactLeading: CGSize(width: 68, height: 37)
            case .islandCompactTrailing: CGSize(width: 64, height: 37)
            case .islandMinimal: CGSize(width: 37, height: 37)
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .banner: 23.5
            case .smartStackSmall: 18.0
            case .islandExpanded: 42.0
            case .islandCompactLeading, .islandCompactTrailing, .islandMinimal: 18.5
            }
        }

        var colorScheme: ColorScheme {
            switch self {
            case .banner(let scheme): scheme
            case .smartStackSmall, .islandExpanded, .islandCompactLeading, .islandCompactTrailing, .islandMinimal:
                .dark
            }
        }
    }

    static let surfaces: [Surface] = [
        .banner(.light),
        .banner(.dark),
        .smartStackSmall,
        .islandExpanded,
        .islandCompactLeading,
        .islandCompactTrailing,
        .islandMinimal,
    ]

    static func archive(identity: SampleArchive.Identity) throws -> Data {
        SampleLinkModifier.registerOnce()

        let host = _ArchivedViewHost(
            content: DeliverySurfaceView(surface: surfaces[0]),
            delegate: ArchiveDelegate()
        )
        host.size = surfaces[0].size
        host.encodesStableDisplayListIdentifiers = true
        host.auxiliaryData = try compositeMetadataJSON(identity: identity)

        return try host.archiveStates(count: surfaces.count) { index in
            let surface = surfaces[index]
            host.size = surface.size
            var environment = EnvironmentValues()
            environment.colorScheme = surface.colorScheme
            environment.displayScale = 2
            host.environment = environment
            host.content = DeliverySurfaceView(surface: surface)
        }
    }

    private static func compositeMetadataJSON(identity: SampleArchive.Identity) throws -> Data {
        func entryMetadata(_ surface: Surface, family: Int, hasPrivacy: Bool) -> [String: Any] {
            [
                "metrics": [
                    "bounds": [[0.0, 0.0], [Double(surface.size.width), Double(surface.size.height)]],
                    "cornerRadius": Double(surface.cornerRadius),
                ],
                "containsPrivacyRedactions": hasPrivacy,
                "archivedFamily": family,
            ]
        }

        let json: [String: Any] = [
            "attributesType": "DeliveryAttributes",
            "extensionBundleIdentifier": identity.extensionBundleID,
            "containerBundleIdentifier": identity.containerBundleID,
            "payloadID": payloadID,
            "isAlerting": true,
            "isChatty": false,
            "startViewIndexForRight": 3,
            "left": [
                "id": activityUUID,
                "archivedFamily": 1,
                "viewTags": ["listItem"],
                "environment": [
                    "colorScheme": ["light", "dark"],
                ],
                "viewEntryMetadataByViewIndex": [
                    "0": entryMetadata(surfaces[0], family: 1, hasPrivacy: true),
                    "1": entryMetadata(surfaces[1], family: 1, hasPrivacy: true),
                    "2": entryMetadata(surfaces[2], family: 0, hasPrivacy: false),
                ],
            ],
            "right": [
                "environment": [
                    "colorScheme": ["dark"],
                ],
                "widgetURL": "openswiftui-sample://delivery/\(payloadID)",
                "viewEntryMetadataByViewIndex": [
                    "0": entryMetadata(surfaces[3], family: 1, hasPrivacy: false),
                    "1": entryMetadata(surfaces[4], family: 1, hasPrivacy: false),
                    "2": entryMetadata(surfaces[5], family: 1, hasPrivacy: false),
                    "3": entryMetadata(surfaces[6], family: 1, hasPrivacy: false),
                ],
            ],
        ]
        return try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
    }
}

// MARK: - SampleLinkModifier

struct SampleLinkModifier: _ArchivableViewModifier {
    nonisolated(unsafe) private static var didRegister = false
    var url: String

    static func registerOnce() {
        guard !didRegister else { return }
        didRegister = true
        registerDecoder()
    }

    func body(content: _ViewModifier_Content<Self>) -> some View {
        content
    }
}

// MARK: - Views

private struct DeliverySurfaceView: View {
    var surface: DeliveryActivity.Surface

    private let emerald = Color(red: 0.10, green: 0.75, blue: 0.48)

    var body: some View {
        switch surface {
        case .banner(let scheme):
            bannerView(isDark: scheme == .dark)
        case .smartStackSmall:
            smartStackView
        case .islandExpanded:
            expandedIslandView
        case .islandCompactLeading:
            compactLeadingView
        case .islandCompactTrailing:
            compactTrailingView
        case .islandMinimal:
            minimalView
        }
    }

    private func bannerView(isDark: Bool) -> some View {
        let primary: Color = isDark ? .white : .black
        let secondary: Color = primary.opacity(isDark ? 0.65 : 0.58)
        let cardBackground = isDark
            ? Color(red: 0.10, green: 0.12, blue: 0.15)
            : Color(red: 0.97, green: 0.98, blue: 0.98)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(emerald.opacity(0.18))
                    Image(systemName: "bicycle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(emerald)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    ArchivedText("ROAST & CO. EXPRESS", size: 10, weight: .bold, color: emerald)
                    ArchivedText("Courier arriving in 4 min", size: 15, weight: .semibold, color: primary)
                }
                Spacer()
                ArchivedText("18:45 ETA", size: 12, weight: .semibold, color: emerald)
            }

            RouteBar(progress: 0.74, tint: emerald, track: primary.opacity(0.14))

            HStack {
                HStack(spacing: 8) {
                    ArchivedText("PIN 4829", size: 11, weight: .semibold, color: primary.opacity(0.86))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(primary.opacity(isDark ? 0.12 : 0.07))
                        )
                        .privacySensitive()

                    ArchivedText("0.6 km away", size: 12, color: secondary)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                    ArchivedText("Track Driver", size: 12, weight: .semibold, color: .white)
                }
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule().fill(emerald))
                .modifier(SampleLinkModifier(url: "openswiftui-sample://delivery/\(DeliveryActivity.payloadID)/track"))
            }
        }
        .padding(16)
        .frame(width: 370, height: 144, alignment: .topLeading)
        .background(cardBackground)
    }

    private var expandedIslandView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ArchivedText("ON ROUTE", size: 10, weight: .bold, color: emerald)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(emerald.opacity(0.22)))
                Spacer()
                ArchivedText("4 min", size: 15, weight: .bold, color: emerald)
            }

            VStack(alignment: .leading, spacing: 2) {
                ArchivedText("Iced Matcha & Croissant", size: 15, weight: .semibold, color: .white)
                ArchivedText("Alex M. · Scooter #84", size: 11, color: .white.opacity(0.62))
            }

            RouteBar(progress: 0.78, tint: emerald, track: .white.opacity(0.18))

            HStack {
                ArchivedText("Drop-off at Lobby North", size: 11, color: .white.opacity(0.62))
                Spacer()
                ArchivedText("Call Driver", size: 12, weight: .semibold, color: .black)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Capsule().fill(emerald))
                    .modifier(SampleLinkModifier(url: "openswiftui-sample://delivery/\(DeliveryActivity.payloadID)/call"))
            }
        }
        .padding(18)
        .frame(width: 370, height: 148, alignment: .topLeading)
        .background(Color.black)
    }

    private var smartStackView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArchivedText("ROAST EXPRESS", size: 9, weight: .bold, color: emerald)
            ArchivedText("4 min away", size: 14, weight: .bold, color: .white)
            RouteBar(progress: 0.75, tint: emerald, track: .white.opacity(0.20))
        }
        .padding(12)
        .frame(width: 158, height: 74, alignment: .topLeading)
        .background(Color(red: 0.10, green: 0.12, blue: 0.16))
    }

    private var compactLeadingView: some View {
        HStack(spacing: 5) {
            Image(systemName: "bicycle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(emerald)
            ArchivedText("ORD", size: 11, weight: .bold, color: .white)
        }
        .padding(.horizontal, 10)
        .frame(width: 68, height: 37)
        .background(Color.black)
    }

    private var compactTrailingView: some View {
        HStack(spacing: 5) {
            MiniProgressRing(progress: 0.75, color: emerald)
                .frame(width: 16, height: 16)
            ArchivedText("4m", size: 12, weight: .bold, color: emerald)
        }
        .padding(.horizontal, 8)
        .frame(width: 64, height: 37)
        .background(Color.black)
    }

    private var minimalView: some View {
        ZStack {
            MiniProgressRing(progress: 0.75, color: emerald)
                .frame(width: 24, height: 24)
            ArchivedText("4", size: 10, weight: .bold, color: .white)
        }
        .frame(width: 37, height: 37)
        .background(Color.black)
    }
}

private struct RouteBar: View {
    var progress: CGFloat
    var tint: Color
    var track: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * progress)
            }
        }
        .frame(height: 6)
    }
}

private struct MiniProgressRing: View {
    var progress: CGFloat
    var color: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.26), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
