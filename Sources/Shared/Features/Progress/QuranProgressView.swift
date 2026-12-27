import SwiftUI

struct QuranProgressView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model
    @State private var period: RecitationStatsPeriod = .lifetime
    var isEmbedded = false
    var onToggleSidebar: (() -> Void)? = nil
    var onOpenPage: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Mushaf Progress").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 7)], spacing: 7) {
                        ForEach(1...604, id: \.self) { page in
                            let progress = model.pageProgress(page)
                            Button {
                                Task {
                                    await model.go(to: page)
                                    if isEmbedded { onOpenPage() } else { dismiss() }
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(page)").font(.caption2.weight(.semibold))
                                    Text(progress.assessedAyahs == 0 ? "—" : progress.memorizedPercentage.formatted(.percent.precision(.fractionLength(0))))
                                        .font(.system(size: 8, weight: .medium)).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(progressColor(progress), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(alignment: .bottom) {
                                    GeometryReader { geo in
                                        Capsule().fill(quranAccent).frame(width: geo.size.width * progress.assessedCoverage, height: 2)
                                    }.frame(height: 2).padding(.horizontal, 3).padding(.bottom, 3)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Page \(page), \(progress.memorizedPercentage.formatted(.percent)), \(progress.assessedCoverage.formatted(.percent)) assessed")
                        }
                    }
                    Divider()
                    Text("Recitation Statistics").font(.title2.bold())
                    Picker("Period", selection: $period) {
                        ForEach(RecitationStatsPeriod.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    StatsGrid(snapshot: model.stats(for: period))
                }
                .padding(24)
            }
            .navigationTitle(isEmbedded ? "Statistics" : "Progress")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                if let onToggleSidebar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Show Sidebar", systemImage: "sidebar.left", action: onToggleSidebar)
                            .labelStyle(.iconOnly)
                    }
                }
                #endif
                if !isEmbedded {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: isEmbedded ? nil : 700, minHeight: isEmbedded ? nil : 720)
        #endif
    }

    private func progressColor(_ progress: PageProgress) -> Color {
        switch progress.rating {
        case .neutral: Color.secondary.opacity(0.12)
        case .strong: quranAccent.opacity(0.28)
        case .developing: Color.yellow.opacity(0.38)
        case .weak: Color.red.opacity(0.28)
        }
    }
}
