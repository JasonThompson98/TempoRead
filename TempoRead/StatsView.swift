import SwiftUI
import Charts

struct StatsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dailyReadingGoalMinutes") private var dailyGoalMinutes = 15
    @AppStorage("yearlyBookGoal") private var yearlyBookGoal = 12
    @State private var showLifetimeResetConfirmation = false

    private var todayMinutes: Double { store.readingSeconds(on: Date()) / 60 }
    private var timeSaved: Double {
        let baselineSeconds = Double(store.aggregateMetrics.totalWords) / 250 * 60
        return max(0, baselineSeconds - store.aggregateMetrics.totalSeconds)
    }
    private var finishedThisYear: Int {
        let calendar = Calendar.current
        return store.books.filter { book in
            guard let completedAt = book.completedAt else { return false }
            return calendar.component(.year, from: completedAt) == calendar.component(.year, from: Date())
        }.count
    }

    private var week: [DailyReading] {
        let calendar = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: Date()) else { return nil }
            return DailyReading(date: date, minutes: store.readingSeconds(on: date) / 60)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                let m = store.aggregateMetrics
                VStack(spacing: 14) {
                    HStack {
                        GoalRing(progress: todayMinutes / Double(max(dailyGoalMinutes, 1)), value: "\(Int(todayMinutes))m", label: "Today")
                        GoalRing(progress: Double(finishedThisYear) / Double(max(yearlyBookGoal, 1)), value: "\(finishedThisYear)", label: "Books this year")
                        GoalRing(progress: min(Double(store.currentStreak) / 7, 1), value: "\(store.currentStreak)", label: "Day streak")
                    }
                    .frame(maxWidth: .infinity)

                    HStack {
                        Stepper("Daily goal: \(dailyGoalMinutes)m", value: $dailyGoalMinutes, in: 5...180, step: 5)
                        Divider()
                        Stepper("Yearly: \(yearlyBookGoal)", value: $yearlyBookGoal, in: 1...100)
                    }
                    .font(.caption)
                }
                .padding(.horizontal)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    MetricCard(title: "Average WPM", value: "\(m.averageWPM)", systemImage: "speedometer")
                    MetricCard(title: "Words read", value: m.totalWords.formatted(), systemImage: "text.word.spacing")
                    MetricCard(title: "Pages read", value: Int(m.pagesRead.rounded(.down)).formatted(), systemImage: "book.pages")
                    MetricCard(title: "Reading time", value: m.totalSeconds.shortDuration, systemImage: "clock")
                    MetricCard(title: "Time saved vs 250 WPM", value: timeSaved.shortDuration, systemImage: "hourglass.bottomhalf.filled")
                }
                .padding()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Last 7 days").font(.title3.bold())
                    Chart {
                        ForEach(week) { day in
                            BarMark(
                                x: .value("Day", day.date, unit: .day),
                                y: .value("Minutes", day.minutes)
                            )
                            .foregroundStyle(.tint)
                        }
                        RuleMark(y: .value("Goal", dailyGoalMinutes))
                            .foregroundStyle(.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(dash: [4]))
                    }
                    .frame(height: 170)
                }
                .padding(.horizontal)

                if !store.activity.sessions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recent sessions").font(.title3.bold())
                        ForEach(store.activity.sessions.sorted(by: { $0.endedAt > $1.endedAt }).prefix(8)) { session in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(store.book(id: session.bookID)?.title ?? "Deleted book").font(.headline).lineLimit(1)
                                    Text("\(session.chapterTitle ?? session.mode.rawValue) • \(session.endedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing) {
                                    Text(session.readingSeconds.shortDuration).font(.subheadline.bold())
                                    Text("\(session.averageWPM) WPM").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    .padding()
                }

                if !store.books.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("By book").font(.title3.bold())
                        ForEach(store.books) { book in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(book.title).font(.headline).lineLimit(1)
                                        Text("\(book.averageWPM) WPM • \(book.readingSeconds.shortDuration) • \(book.progressPercent)%")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    ProgressRing(progress: book.progress, size: 48)
                                }

                                let chapters = store.chapterMetrics(for: book.id)
                                ForEach(chapters) { chapter in
                                    Divider()
                                    HStack {
                                        Text(chapter.chapterTitle)
                                            .font(.caption)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(chapter.averageWPM) WPM • \(chapter.readingSeconds.shortDuration)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(14)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("Reading stats")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(
                "Reset lifetime statistics?",
                isPresented: $showLifetimeResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset lifetime statistics", role: .destructive) {
                    store.resetLifetimeReadingStats()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Reading positions, books, highlights, and notes will be kept.")
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(role: .destructive) {
                            showLifetimeResetConfirmation = true
                        } label: {
                            Label("Reset lifetime statistics", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct DailyReading: Identifiable {
    let date: Date
    let minutes: Double
    var id: Date { date }
}

private struct GoalRing: View {
    let progress: Double
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(.secondary.opacity(0.15), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value).font(.headline.monospacedDigit())
            }
            .frame(width: 78, height: 78)
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}
