import SwiftUI

struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(model.creditsText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(24)
            }
            .navigationTitle("Credits and Sources")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 520, minHeight: 480)
    }
}
