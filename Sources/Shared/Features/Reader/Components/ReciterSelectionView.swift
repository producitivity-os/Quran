import SwiftUI

/// Recitation selection sheet opened from the recitation player bar.
/// The provider currently ships one reciter; the list is data-driven for future voices.
struct ReciterSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section("Reciters") {
                    ForEach(QuranReciter.available) { reciter in
                        Button {
                            model.referenceReciter = reciter
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reciter.name)
                                        .font(.headline)
                                    Text(reciter.arabicName)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: reciter == model.referenceReciter
                                      ? "checkmark.circle.fill"
                                      : "arrow.down.circle")
                                    .font(.title3)
                                    .foregroundStyle(reciter == model.referenceReciter ? quranAccent : .secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Choose Recitation")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}
