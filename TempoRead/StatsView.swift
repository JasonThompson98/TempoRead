import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                let m = store.aggregateMetrics
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    MetricCard(title: "Average WPM", value: "\(m.averageWPM)", systemImage: "speedometer")
                    MetricCard(title: "Words read", value: m.totalWords.formatted(), systemImage: "text.word.spacing")
                    MetricCard(title: "Pages read", value: Int(m.pagesRead.rounded(.down)).formatted(), systemImage: "book.pages")
                    MetricCard(title: "Reading time", value: m.totalSeconds.shortDuration, systemImage: "clock")
                }
                .padding()

                if !store.books.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("By book").font(.title3.bold())
                        ForEach(store.books) { book in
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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
