import SwiftUI

struct AyahActionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section(model.selection?.citation ?? "Selected Ayah") {
                    Button { Task { await model.listenToReference() } } label: { Label("Listen to Mishari al-Afasy", systemImage: "play.circle") }
                    #if os(macOS)
                    ForEach(model.sessions.filter { session in
                        guard let ayah = model.selectedAyah else { return false }
                        return session.ayahs.contains(ayah)
                    }) { session in
                        Button {
                            dismiss()
                            Task { await model.chooseSession(session) }
                        } label: {
                            Label("Recording · \(session.createdAt.formatted(date: .abbreviated, time: .shortened))", systemImage: session.audioFilename == nil ? "icloud.slash" : "waveform")
                        }
                        .disabled(!model.hasRecordingAudio(session))
                    }
                    #endif
                }
                #if os(iOS)
                Section("Revision") {
                    Button {
                        dismiss()
                        Task { await model.startRecording() }
                    } label: { Label("Record from This Ayah", systemImage: "mic") }
                    .disabled(model.recordingPhase != .idle || model.isStartingRecording)
                }
                #endif
                Section("Study") {
                    ForEach(AyahMarkerKind.allCases) { kind in
                        let isMarked = model.selectionHasMarker(kind)
                        Button { model.toggleMarker(kind) } label: {
                            Label(isMarked ? "Remove \(kind.label)" : "Mark as \(kind.label)", systemImage: isMarked ? "checkmark.circle.fill" : kind.symbol)
                        }
                    }
                    Button { model.beginNote() } label: { Label("Add or Edit Note", systemImage: "note.text.badge.plus") }
                    Button { model.toggleBookmark(); dismiss() } label: {
                        Label(model.bookmarks.contains(where: { $0.ayah == model.selectedAyah }) ? "Remove Bookmark" : "Bookmark", systemImage: "bookmark")
                    }
                    if model.recordingPhase == .correction {
                        if model.selectionHasMistake {
                            Button { model.removeMistakesIntersectingSelection(); dismiss() } label: { Label("Remove Mistake Mark", systemImage: "eraser") }
                        } else {
                            Button { model.markSelectionAsMistake(); dismiss() } label: { Label("Mark Mistake", systemImage: "exclamationmark.triangle.fill") }.tint(.red)
                        }
                    }
                }
                Section("Text") {
                    Button { model.copySelection(); dismiss() } label: { Label("Copy", systemImage: "doc.on.doc") }
                    if !model.selectionText.isEmpty {
                        ShareLink(item: model.selectionText) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .navigationTitle(model.selection?.citation ?? "Ayah Actions")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 470, minHeight: 520)
        #endif
    }
}
