import SwiftUI

struct StatsGrid: View {
    let snapshot: RecitationStatsSnapshot

    private var values: [(String, String, String)] {
        [
            ("Sessions", "\(snapshot.sessions)", "waveform"),
            ("Recording Time", Duration.seconds(snapshot.recordingTime).formatted(.time(pattern: .hourMinuteSecond)), "clock"),
            ("Ayahs Reviewed", "\(snapshot.ayahsReviewed)", "text.book.closed"),
            ("Pages Reviewed", "\(snapshot.pagesReviewed)", "book.pages"),
            ("Accuracy", snapshot.accuracy.formatted(.percent.precision(.fractionLength(0))), "scope"),
            ("Mistakes", "\(snapshot.mistakeCount)", "exclamationmark.triangle"),
            ("Current Streak", "\(snapshot.currentStreak) days", "flame"),
            ("Strong Pages", "\(snapshot.greenPages)", "checkmark.circle"),
            ("Developing Pages", "\(snapshot.yellowPages)", "circle.lefthalf.filled"),
            ("Weak Pages", "\(snapshot.redPages)", "exclamationmark.circle")
        ]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 1)], spacing: 1) {
            ForEach(values, id: \.0) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.1).font(.title2).monospacedDigit()
                        Text(item.0).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: item.2).font(.title2).foregroundStyle(quranAccent)
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}
