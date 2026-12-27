import SwiftUI

struct NoteEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            TextEditor(text: $model.noteDraft)
                .font(.body)
                .padding()
                .navigationTitle("Note · \(model.selectedAyah?.description ?? "Ayah")")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { model.saveNote(); dismiss() } }
                }
        }
        .frame(minWidth: 480, minHeight: 340)
    }
}
