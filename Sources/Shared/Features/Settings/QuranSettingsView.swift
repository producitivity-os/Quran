import SwiftUI
#if os(iOS)
import ProductivitySyncKit
#endif

struct QuranSettingsView: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isEmbedded = false

    var body: some View {
        #if os(iOS)
        if isEmbedded {
            settingsForm
                .scrollContentBackground(.hidden)
        } else {
            settingsForm
        }
        #else
        settingsForm
            .frame(
                minWidth: isEmbedded ? nil : 520,
                idealWidth: isEmbedded ? nil : 520,
                minHeight: isEmbedded ? nil : 410,
                idealHeight: isEmbedded ? nil : 410
            )
        #endif
    }

    private var settingsForm: some View {
        Form {
            Section {
                SettingsDetailRow(
                    symbol: "internaldrive.fill",
                    tint: .blue,
                    title: "Storage",
                    detail: "Reading progress, bookmarks, notes, recordings, and correction history remain available offline on this device."
                )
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

            Section {
                SettingsInfoRow(
                    symbol: "book.pages.fill",
                    title: "Current page",
                    value: "\(model.pageNumber) of 604"
                )
                SettingsInfoRow(
                    symbol: "bookmark.fill",
                    tint: .orange,
                    title: "Bookmarks",
                    value: "\(model.bookmarks.count)"
                )
                SettingsInfoRow(
                    symbol: "note.text",
                    tint: .purple,
                    title: "Notes",
                    value: "\(model.notes.count)"
                )
                SettingsInfoRow(
                    symbol: "waveform",
                    tint: .pink,
                    title: "Recitation sessions",
                    value: "\(model.sessions.count)"
                )
            } header: {
                Text("Reading")
            }

            Section {
                SettingsInfoRow(
                    symbol: "book.closed.fill",
                    tint: .indigo,
                    title: "Mushaf",
                    value: "Offline Quran reader"
                )
                SettingsActionRow(
                    symbol: "info.circle.fill",
                    tint: .gray,
                    title: "View Credits"
                ) {
                    if !isEmbedded { dismiss() }
                    model.showsCredits = true
                }
            } header: {
                Text("About")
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
    }
}
