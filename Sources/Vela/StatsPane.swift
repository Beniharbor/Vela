import SwiftUI

/// Usage stats derived from dictation history (Dashboard → Stats).
struct StatsPane: View {
    @ObservedObject var history: HistoryStore

    /// Assumed typing speed for the "time saved" estimate.
    private static let typingWPM = 40.0

    private var records: [TranscriptionRecord] { history.records }
    private var totalWords: Int { history.totalWords }
    private var speakingSeconds: Double { records.reduce(0) { $0 + $1.duration } }

    private var averageWPM: Int {
        speakingSeconds > 0 ? Int((Double(totalWords) / (speakingSeconds / 60)).rounded()) : 0
    }

    private var minutesSaved: Int {
        let typing = Double(totalWords) / Self.typingWPM
        return max(0, Int((typing - speakingSeconds / 60).rounded()))
    }

    private var wordsByDay: [Date: Int] {
        let cal = Calendar.current
        return records.reduce(into: [:]) { $0[cal.startOfDay(for: $1.date), default: 0] += $1.words }
    }

    private var streak: Int {
        let cal = Calendar.current
        let days = wordsByDay
        var day = cal.startOfDay(for: Date())
        // A streak survives until the end of today: start from yesterday if today is empty.
        if days[day] == nil { day = cal.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while days[day] != nil {
            count += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    private var last14: [(day: Date, words: Int)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<14).reversed().map { offset in
            let d = cal.date(byAdding: .day, value: -offset, to: today)!
            return (d, wordsByDay[d] ?? 0)
        }
    }

    private func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneToolbar(title: "Stats", subtitle: "How much you've used Vela") {}
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    let week = history.thisWeek
                    let todayWords = wordsByDay[Calendar.current.startOfDay(for: Date())] ?? 0
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                        StatCard(label: "Words dictated", value: totalWords.formatted(), detail: "all-time")
                        StatCard(label: "Dictations", value: records.count.formatted(), detail: "\(week.sessions) this week")
                        StatCard(label: "Time saved", value: duration(minutesSaved), detail: "vs typing at \(Int(Self.typingWPM)) wpm")
                        StatCard(label: "Speaking speed", value: "\(averageWPM)", detail: "words per minute")
                        StatCard(label: "Day streak", value: "\(streak)", detail: streak == 1 ? "day" : "days in a row")
                        StatCard(label: "Today", value: todayWords.formatted(), detail: "words")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Words per day · last 14 days")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.velaBody)
                        chart
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.velaHeaderBg))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.velaBorder))
                }
                .padding(20)
            }
        }
    }

    private var chart: some View {
        let data = last14
        let peak = max(1, data.map(\.words).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(data, id: \.day) { item in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(item.words > 0 ? Color.velaAccent : Color.black.opacity(0.06))
                        .frame(height: max(3, 110 * CGFloat(item.words) / CGFloat(peak)))
                        .help("\(item.words.formatted()) words")
                    Text(item.day, format: .dateTime.day())
                        .font(.system(size: 10))
                        .foregroundStyle(Color.velaFaint)
                }
                .frame(maxWidth: .infinity, alignment: .bottom)
            }
        }
        .frame(height: 135, alignment: .bottom)
    }
}

private struct StatCard: View {
    let label: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.velaMuted)
            Text(value)
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.5)
                .foregroundStyle(Color.velaInk)
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.velaFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.velaHeaderBg))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.velaBorder))
    }
}
