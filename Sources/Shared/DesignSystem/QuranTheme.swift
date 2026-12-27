import QvpKit
import SwiftUI

let quranAccent = Color(red: 0, green: 144 / 255, blue: 81 / 255)
let quranDarkReaderBackground = Color(red: 0.055, green: 0.065, blue: 0.06)
let quranLightPaperColor = Color(cgColor: QvpColor.cgColor(0xfffdf7ff))

extension Color {
    /// Page ink for the current reader theme.
    @MainActor
    static func quranReaderInk(_ model: QuranReaderModel) -> Color {
        Color(cgColor: QvpColor.cgColor(model.inkColor))
    }

    /// Page paper for the current reader theme.
    @MainActor
    static func quranReaderPaper(_ model: QuranReaderModel) -> Color {
        Color(cgColor: QvpColor.cgColor(model.paperColor))
    }
}
