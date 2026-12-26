import ChronoArchiveCore
import Foundation
import OpenSwiftUI

enum WeatherWidget: SampleWidget {
    struct Entry: SampleEntry {
        struct Hour {
            var hour: Int
            var temperature: Int
            var symbol: String
        }

        var date: Date
        var condition: String
        var hours: [Hour]
        var isNight = false
    }

    static let id = "weather"
    static let name = "Weather"
    static let family = ChronoWidgetFamily.systemMedium

    static var entries: [Entry] {
        [
            Entry(date: SampleDay.time(9), condition: "Sunny", hours: [
                .init(hour: 9, temperature: 14, symbol: "sun.max.fill"),
                .init(hour: 11, temperature: 17, symbol: "sun.max.fill"),
                .init(hour: 13, temperature: 19, symbol: "cloud.sun.fill"),
                .init(hour: 15, temperature: 19, symbol: "cloud.sun.fill"),
                .init(hour: 17, temperature: 17, symbol: "cloud.fill"),
            ]),
            Entry(date: SampleDay.time(15), condition: "Partly cloudy", hours: [
                .init(hour: 15, temperature: 19, symbol: "cloud.sun.fill"),
                .init(hour: 17, temperature: 17, symbol: "cloud.fill"),
                .init(hour: 19, temperature: 15, symbol: "cloud.rain.fill"),
                .init(hour: 21, temperature: 13, symbol: "cloud.rain.fill"),
                .init(hour: 23, temperature: 12, symbol: "cloud.moon.fill"),
            ]),
            Entry(date: SampleDay.time(21), condition: "Light rain", hours: [
                .init(hour: 21, temperature: 13, symbol: "cloud.rain.fill"),
                .init(hour: 23, temperature: 12, symbol: "cloud.moon.fill"),
                .init(hour: 1, temperature: 11, symbol: "moon.stars.fill"),
                .init(hour: 3, temperature: 10, symbol: "moon.stars.fill"),
                .init(hour: 5, temperature: 10, symbol: "moon.stars.fill"),
            ], isNight: true),
        ]
    }

    static func content(for entry: Entry) -> WeatherView {
        WeatherView(entry: entry)
    }
}

struct WeatherView: View {
    var entry: WeatherWidget.Entry

    @Environment(\.colorScheme) private var colorScheme

    private var sky: [Color] {
        switch (entry.isNight, colorScheme) {
        case (true, _):
            [Color(red: 0.06, green: 0.08, blue: 0.20), Color(red: 0.17, green: 0.19, blue: 0.36)]
        case (false, .dark):
            [Color(red: 0.08, green: 0.22, blue: 0.40), Color(red: 0.16, green: 0.36, blue: 0.52)]
        default:
            [Color(red: 0.16, green: 0.45, blue: 0.78), Color(red: 0.36, green: 0.64, blue: 0.86)]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    ArchivedText("Lisbon", size: 15, weight: .semibold, color: .white)
                    ArchivedText("\(entry.hours[0].temperature)°", size: 40, weight: .light, color: .white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    WeatherSymbol(name: entry.hours[0].symbol, size: 22)
                    ArchivedText(entry.condition, size: 13, weight: .medium, color: .white)
                }
            }
            Spacer()
            HStack(spacing: 0) {
                ForEach(entry.hours.indices, id: \.self) { index in
                    if index > 0 { Spacer() }
                    HourColumn(hour: entry.hours[index])
                }
            }
        }
        .padding(16)
        .background(LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom))
    }
}

private struct HourColumn: View {
    var hour: WeatherWidget.Entry.Hour

    var body: some View {
        VStack(spacing: 4) {
            ArchivedText("\(hour.hour)", size: 12, color: .white.opacity(0.8))
            WeatherSymbol(name: hour.symbol, size: 14)
            ArchivedText("\(hour.temperature)°", size: 13, weight: .medium, color: .white)
        }
        .frame(width: 36)
    }
}

private struct WeatherSymbol: View {
    var name: String
    var size: CGFloat

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size))
            .foregroundColor(name.hasPrefix("sun") ? Color(red: 1, green: 0.86, blue: 0.40) : .white)
            .frame(height: size + 4)
    }
}
