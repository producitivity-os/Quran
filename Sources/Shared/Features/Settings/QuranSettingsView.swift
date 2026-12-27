import SwiftUI
#if os(iOS)
import ProductivitySyncKit
#endif

struct QuranSettingsView: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isEmbedded = false

    var body: some View {
        Form {
            Section("Storage") {
                Text("Reading progress, bookmarks, notes, recordings, and correction history remain available offline on this device.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            #if os(iOS)
            if let sync = model.deviceSync {
                SuiteSyncPairingSection(status: sync.status, pair: sync.pairWithSync)
            }
            #else
            if let sync = model.deviceSync {
                Section("Mac Sync") {
                    LabeledContent("Status", value: sync.status)
                }
            }
            #endif

            Section("Reading") {
                LabeledContent("Current page", value: "\(model.pageNumber) of 604")
                LabeledContent("Bookmarks", value: "\(model.bookmarks.count)")
                LabeledContent("Notes", value: "\(model.notes.count)")
                LabeledContent("Recitation sessions", value: "\(model.sessions.count)")
            }

            Section("About") {
                LabeledContent("Mushaf", value: "Offline Quran reader")
                Button("View Credits") {
                    if !isEmbedded { dismiss() }
                    model.showsCredits = true
                }
            }

            #if os(iOS)
            if !isEmbedded {
                Section {
                    Button("Done") { dismiss() }
                        .frame(maxWidth: .infinity)
                }
            }
            #endif
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(
            minWidth: isEmbedded ? nil : 520,
            idealWidth: isEmbedded ? nil : 520,
            minHeight: isEmbedded ? nil : 410,
            idealHeight: isEmbedded ? nil : 410
        )
        #endif
    }
}
