import SwiftUI

struct QuranCommands: Commands {
    let model: QuranReaderModel

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Find in Quran") { model.showsSearch = true }
                .keyboardShortcut("f", modifiers: .command)
        }
        CommandMenu("Quran Navigation") {
            Button("Previous Page") { Task { await model.movePage(by: -1) } }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(model.pageNumber == 1)
            Button("Next Page") { Task { await model.movePage(by: 1) } }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(model.pageNumber == 604)
            Divider()
            Button("Scroll Up") { model.scrollCommand -= 1 }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button("Scroll Down") { model.scrollCommand += 1 }
                .keyboardShortcut(.downArrow, modifiers: [])
        }
    }
}
