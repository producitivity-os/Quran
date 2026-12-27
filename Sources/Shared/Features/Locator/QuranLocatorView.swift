import SwiftUI

struct QuranLocatorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Location", selection: $model.locatorTab) {
                    Text("Chapters").tag(0)
                    Text("Parts").tag(1)
                    Text("Bookmarks").tag(2)
                    Text("Notes").tag(3)
                    Text("Recent").tag(4)
                }
                .pickerStyle(.segmented)
                .padding()
                Group {
                    switch model.locatorTab {
                    case 0: chapterList
                    case 1: juzList
                    case 2: bookmarkList
                    case 3: noteList
                    default: recentList
                    }
                }
            }
            .navigationTitle("Go to Quran")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { model.showsCredits = true } label: { Label("Credits", systemImage: "info.circle") }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .frame(minWidth: 560, minHeight: 620)
    }

    private var chapterList: some View {
        List(model.surahs, id: \.number) { surah in
            Button {
                Task { await model.go(toSurah: surah); dismiss() }
            } label: {
                HStack {
                    Text("\(surah.number)").foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                    VStack(alignment: .leading) {
                        Text(surah.latin).font(.headline)
                        Text("\(surah.ayahCount) ayahs · Page \(surah.page)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(surah.arabic).font(.title3)
                }
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
        }
    }

    private var juzList: some View {
        List(1...30, id: \.self) { juz in
            Button {
                Task { await model.go(toJuz: juz); dismiss() }
            } label: {
                HStack { Label("Juz \(juz)", systemImage: "book.pages"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                    .padding(.vertical, 5)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var bookmarkList: some View {
        if model.bookmarks.isEmpty { ContentUnavailableView("No bookmarks", systemImage: "bookmark", description: Text("Bookmark an ayah from its action sheet.")) }
        else {
            List(model.bookmarks) { item in
                Button { Task { await model.go(to: item.page, ayah: item.ayah); dismiss() } } label: {
                    Label(item.label, systemImage: "bookmark.fill").padding(.vertical, 5)
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var noteList: some View {
        if model.notes.isEmpty { ContentUnavailableView("No notes", systemImage: "note.text", description: Text("Add a note from an ayah's action sheet.")) }
        else {
            List(model.notes) { note in
                Button {
                    let page = model.atlas?.pageOf(note.ayah.surah, note.ayah.ayah) ?? 1
                    Task { await model.go(to: page, ayah: note.ayah); dismiss() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.ayah.description).font(.headline)
                        Text(note.body).lineLimit(2).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var recentList: some View {
        if model.recentPositions.isEmpty { ContentUnavailableView("No recent pages", systemImage: "clock") }
        else {
            List(model.recentPositions) { item in
                Button { Task { await model.go(to: item.page, ayah: item.ayah); dismiss() } } label: {
                    HStack {
                        Label("Page \(item.page)", systemImage: "book")
                        Spacer()
                        Text(item.ayah.description).foregroundStyle(.secondary)
                        Text(item.readAt, style: .relative).foregroundStyle(.tertiary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain)
            }
        }
    }
}
