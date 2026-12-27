import SwiftUI

struct QuranSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    TextField("Arabic text, surah name, or 2:255", text: $model.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await model.performSearch() } }
                    Button("Search") { Task { await model.performSearch() } }.buttonStyle(.borderedProminent)
                }
                .padding()
                if model.isSearching { ProgressView().padding() }
                List(model.searchResults) { result in
                    Button {
                        Task { await model.chooseSearchResult(result); dismiss() }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text(result.title).font(.headline); Spacer(); Text("Page \(result.page)").font(.caption).foregroundStyle(.secondary) }
                            Text(result.excerpt).font(.title3).lineLimit(2).frame(maxWidth: .infinity, alignment: .trailing).environment(\.layoutDirection, .rightToLeft)
                        }.padding(.vertical, 5)
                    }.buttonStyle(.plain)
                }
                .overlay { if !model.isSearching && !model.searchQuery.isEmpty && model.searchResults.isEmpty { ContentUnavailableView.search(text: model.searchQuery) } }
            }
            .navigationTitle("Search Quran")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .frame(minWidth: 620, minHeight: 600)
    }
}
