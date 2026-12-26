import SwiftUI

struct QuranCommands: Commands {
    let model: QuranReaderModel

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Find in Quran") { model.showsSearch = true }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
        CommandMenu("Quran Navigation") {
            Button("Next Page") { model.requestPageMove(by: 1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(model.pageNumber == 604)
            Button("Previous Page") { model.requestPageMove(by: -1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(model.pageNumber == 1)
            Divider()
            Button("Previous Surah") { Task { await model.moveSurah(by: -1) } }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(model.currentSurah?.number == model.surahs.first?.number)
            Button("Next Surah") { Task { await model.moveSurah(by: 1) } }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(model.currentSurah?.number == model.surahs.last?.number)
        }
    }
}
