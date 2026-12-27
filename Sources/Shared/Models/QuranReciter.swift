import Foundation

/// A reference recitation voice available to the reader playback bar.
///
/// Only Alafasy is bundled by `ReferenceAudioProvider` today; the type lets the bar and
/// selection screen grow without hard-coding a display name in the views.
struct QuranReciter: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let arabicName: String

    static let alAfasy = QuranReciter(
        id: "alafasy",
        name: "Mishari Al-Afasy",
        arabicName: "مشاري راشد العفاسي"
    )

    static let available: [QuranReciter] = [.alAfasy]
}
