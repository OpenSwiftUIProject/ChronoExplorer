import ChronoArchiveCore
import Foundation
import OpenSwiftUI

enum AgendaWidget: SampleWidget {
    struct Event {
        var start: Date
        var title: String
        var place: String
        var color: Color
    }

    struct Entry: SampleEntry {
        var date: Date
        var upcoming: [Event]
    }

    static let id = "agenda"
    static let name = "Agenda"
    static let family = ChronoWidgetFamily.systemMedium
    static let containsPrivacySensitiveContent = true

    private static var events: [Event] {
        let red = Color(red: 0.90, green: 0.27, blue: 0.25)
        let blue = Color(red: 0.18, green: 0.48, blue: 0.88)
        let green = Color(red: 0.24, green: 0.62, blue: 0.38)
        return [
            Event(start: SampleDay.time(10), title: "Design review", place: "Studio B", color: red),
            Event(start: SampleDay.time(13, 30), title: "Release sync", place: "Video call", color: blue),
            Event(start: SampleDay.time(16), title: "Rendering benchmarks", place: "Lab 3", color: blue),
            Event(start: SampleDay.time(19), title: "Dinner with Ana", place: "Rua do Alecrim", color: green),
        ]
    }

    static var entries: [Entry] {
        [SampleDay.time(8), SampleDay.time(12), SampleDay.time(17)].map { date in
            Entry(date: date, upcoming: events.filter { $0.start > date })
        }
    }

    static func content(for entry: Entry) -> AgendaView {
        AgendaView(entry: entry)
    }
}

struct AgendaView: View {
    var entry: AgendaWidget.Entry

    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var primary: Color { isDark ? .white : .black }
    private var secondary: Color { primary.opacity(isDark ? 0.65 : 0.6) }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                ArchivedText(
                    entry.date.formatted(.dateTime.weekday(.wide).locale(SampleDay.locale)),
                    size: 13,
                    weight: .semibold,
                    color: Color(red: 0.90, green: 0.27, blue: 0.25)
                )
                ArchivedText(entry.date.formatted(.dateTime.day().locale(SampleDay.locale)), size: 36, color: primary)
            }
            .frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(entry.upcoming.prefix(3).indices, id: \.self) { index in
                    row(entry.upcoming[index])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isDark ? Color(red: 0.11, green: 0.11, blue: 0.12) : .white)
    }

    private func row(_ event: AgendaWidget.Event) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(event.color)
                .frame(width: 8, height: 8)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 1) {
                ArchivedText(event.title, size: 14, weight: .medium, color: primary)
                ArchivedText(
                    "\(event.start.formatted(.dateTime.hour().minute().locale(SampleDay.locale))), \(event.place)",
                    size: 12,
                    color: secondary
                )
                .privacySensitive()
            }
        }
    }
}
