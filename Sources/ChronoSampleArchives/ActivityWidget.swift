import ChronoArchiveCore
import Foundation
import OpenSwiftUI

enum ActivityWidget: SampleWidget {
    struct Entry: SampleEntry {
        var date: Date
        var calories: Int
        var exerciseMinutes: Int
        var standHours: Int
    }

    static let calorieGoal = 600
    static let exerciseGoal = 30
    static let standGoal = 12

    static let id = "activity"
    static let name = "Activity"
    static let family = ChronoWidgetFamily.systemSmall

    static var entries: [Entry] {
        [
            Entry(date: SampleDay.time(9, 30), calories: 150, exerciseMinutes: 8, standHours: 3),
            Entry(date: SampleDay.time(14, 30), calories: 384, exerciseMinutes: 22, standHours: 8),
            Entry(date: SampleDay.time(20), calories: 624, exerciseMinutes: 34, standHours: 12),
        ]
    }

    static func content(for entry: Entry) -> ActivityView {
        ActivityView(entry: entry)
    }
}

struct ActivityView: View {
    var entry: ActivityWidget.Entry

    @Environment(\.colorScheme) private var colorScheme

    private let move = Color(red: 0.93, green: 0.20, blue: 0.32)
    private let exercise = Color(red: 0.35, green: 0.70, blue: 0.22)
    private let stand = Color(red: 0.10, green: 0.62, blue: 0.80)

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Ring(progress: progress(entry.calories, of: ActivityWidget.calorieGoal), color: move)
                Ring(progress: progress(entry.exerciseMinutes, of: ActivityWidget.exerciseGoal), color: exercise)
                    .padding(11)
                Ring(progress: progress(entry.standHours, of: ActivityWidget.standGoal), color: stand)
                    .padding(22)
            }
            .frame(width: 78, height: 78)
            Spacer()
            ArchivedText("\(entry.calories) cal", size: 20, weight: .semibold, color: isDark ? .white : .black)
            ArchivedText(
                "of \(ActivityWidget.calorieGoal)",
                size: 13,
                color: isDark ? .white.opacity(0.65) : .black.opacity(0.6)
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(isDark ? Color(red: 0.11, green: 0.11, blue: 0.12) : .white)
    }

    private func progress(_ value: Int, of goal: Int) -> CGFloat {
        min(1, CGFloat(value) / CGFloat(goal))
    }
}

private struct Ring: View {
    var progress: CGFloat
    var color: Color

    private let lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
    }
}
