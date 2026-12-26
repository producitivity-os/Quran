import Foundation
import XCTest
#if os(iOS)
@testable import QuranIOS
#else
@testable import Quran
#endif

final class QuranStorageTests: XCTestCase {
    @MainActor
    func testSelectionPaintsOnlySelectedWordsAndClearsPreviousInk() async throws {
        let model = QuranReaderModel()
        await model.loadPage(recordPosition: false)
        let page = try XCTUnwrap(model.currentPage)
        XCTAssertGreaterThanOrEqual(page.words.count, 3)

        model.pageController.onSelectionChanged?([0, 2])
        let boxes = page.highlightBoxesView()
        XCTAssertEqual(boxes.count, 2)
        XCTAssertTrue(boxes.allSatisfy { $0.color == 0x00683cff && $0.radius > 0 })

        func wordHasWhiteInk(_ index: Int) -> Bool {
            let word = page.words[index]
            return page.styledPaths().contains {
                $0.color == 0xffffffff && (word.firstPath..<(word.firstPath + word.nPaths)).contains($0.path)
            }
        }

        XCTAssertTrue(wordHasWhiteInk(0))
        XCTAssertFalse(wordHasWhiteInk(1))
        XCTAssertTrue(wordHasWhiteInk(2))

        model.pageController.onSelectionChanged?([1])
        XCTAssertFalse(wordHasWhiteInk(0))
        XCTAssertTrue(wordHasWhiteInk(1))
        XCTAssertFalse(wordHasWhiteInk(2))
        model.clearSelection()
        XCTAssertTrue(page.highlightBoxesView().isEmpty)
        XCTAssertFalse(wordHasWhiteInk(1))
    }

    func testStudyStateRoundTripsInLocalStorage() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = try QuranStorage(rootURL: root)
        let store = QuranStudyStore(storage: storage)
        var archive = QuranStudyArchive()
        archive.readingPage = 42

        try await store.save(archive)
        let restored = try await store.load()

        XCTAssertEqual(restored.readingPage, 42)
        XCTAssertFalse(storage.usesAppGroup)
    }

    func testUnreadableStudyStateDoesNotBlockTheReader() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = try QuranStorage(rootURL: root)
        try Data("not valid json".utf8).write(to: storage.studyURL)
        let store = QuranStudyStore(storage: storage)

        let restored = try await store.load()
        let recoveryFiles = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ).filter { $0.lastPathComponent.hasPrefix("study-state-recovery-") }

        XCTAssertEqual(restored.readingPage, 1)
        XCTAssertEqual(recoveryFiles.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.studyURL.path))
    }

    func testGlyphMarksAndAyahAudioSegmentsRoundTrip() throws {
        let firstWord = QuranWordKey(surah: 1, ayah: 1, word: 1)
        let secondWord = QuranWordKey(surah: 1, ayah: 2, word: 3)
        let mistake = QuranMistakeRange(
            range: QuranTextRange(start: firstWord, end: secondWord),
            glyphs: [
                QuranGlyphKey(word: secondWord, pathOffset: 8),
                QuranGlyphKey(word: firstWord, pathOffset: 2)
            ]
        )
        let session = RecitationSession(
            range: mistake.range,
            rangeLabel: "1:1–2",
            ayahs: [AyahReference(surah: 1, ayah: 1), AyahReference(surah: 1, ayah: 2)],
            pageNumbers: [1],
            audioFilename: "recitation.m4a",
            originDeviceName: "Test Mac",
            duration: 12.5,
            mistakeRanges: [mistake],
            ayahBoundaries: [
                AyahAudioBoundary(ayah: AyahReference(surah: 1, ayah: 1), startTime: 0),
                AyahAudioBoundary(ayah: AyahReference(surah: 1, ayah: 2), startTime: 5.25)
            ],
            waveformPeaks: [0.1, 0.7, 0.3]
        )

        let restored = try JSONDecoder().decode(
            RecitationSession.self,
            from: JSONEncoder().encode(session)
        )

        XCTAssertEqual(restored, session)
        XCTAssertEqual(restored.mistakeRanges[0].glyphs?.map(\.pathOffset), [2, 8])
        XCTAssertEqual(restored.audioSegments.count, 2)
        XCTAssertEqual(restored.audioSegments[0].startTime, 0)
        XCTAssertEqual(restored.audioSegments[0].endTime, 5.25)
        XCTAssertEqual(restored.audioSegments[1].startTime, 5.25)
        XCTAssertEqual(restored.audioSegments[1].endTime, 12.5)
    }

    func testVersionTwoSessionDecodesWithoutCorrectionMetadata() throws {
        let word = QuranWordKey(surah: 2, ayah: 255, word: 1)
        let session = RecitationSession(
            range: QuranTextRange(start: word, end: word),
            rangeLabel: "2:255",
            ayahs: [AyahReference(surah: 2, ayah: 255)],
            pageNumbers: [42],
            audioFilename: "old.m4a",
            originDeviceName: "Old Device",
            duration: 9,
            mistakeRanges: [QuranMistakeRange(range: QuranTextRange(start: word, end: word))]
        )
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(session)) as? [String: Any])
        json.removeValue(forKey: "ayahBoundaries")
        json.removeValue(forKey: "waveformPeaks")
        var mistakes = try XCTUnwrap(json["mistakeRanges"] as? [[String: Any]])
        mistakes[0].removeValue(forKey: "glyphs")
        json["mistakeRanges"] = mistakes

        let restored = try JSONDecoder().decode(
            RecitationSession.self,
            from: JSONSerialization.data(withJSONObject: json)
        )

        XCTAssertNil(restored.ayahBoundaries)
        XCTAssertNil(restored.waveformPeaks)
        XCTAssertNil(restored.mistakeRanges[0].glyphs)
        XCTAssertTrue(restored.audioSegments.isEmpty)
    }

    func testAyahMarkersRoundTripAndOlderArchivesDefaultToEmpty() throws {
        var archive = QuranStudyArchive()
        archive.ayahMarkers = [
            AyahMarker(ayah: AyahReference(surah: 2, ayah: 255), kind: .memorized),
            AyahMarker(ayah: AyahReference(surah: 36, ayah: 1), kind: .khatmah)
        ]

        let encoded = try JSONEncoder().encode(archive)
        let restored = try JSONDecoder().decode(QuranStudyArchive.self, from: encoded)
        XCTAssertEqual(restored.ayahMarkers, archive.ayahMarkers)

        var legacyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyJSON.removeValue(forKey: "ayahMarkers")
        let legacy = try JSONDecoder().decode(
            QuranStudyArchive.self,
            from: JSONSerialization.data(withJSONObject: legacyJSON)
        )
        XCTAssertTrue(legacy.ayahMarkers.isEmpty)
    }

    func testSyncPreservesLocalDraftAndMergesReviewedSession() throws {
        let start = AyahReference(surah: 2, ayah: 255)
        let next = AyahReference(surah: 2, ayah: 256)
        let savedAt = Date(timeIntervalSince1970: 10)
        let recorded = RecitationSession(
            updatedAt: savedAt, range: nil, startingAyah: start, rangeLabel: "From 2:255",
            ayahs: [start], pageNumbers: [42], audioFilename: "recorded.m4a",
            originDeviceName: "iPhone", duration: 12,
            ayahBoundaries: [.init(ayah: start, startTime: 0)]
        )
        var phone = QuranStudyArchive()
        phone.pendingRecording = recorded
        let draftSnapshot = QuranSyncSnapshot(archive: phone, requestedAudio: [])
        XCTAssertTrue(draftSnapshot.sessions.isEmpty)
        let restored = try JSONDecoder().decode(QuranStudyArchive.self, from: JSONEncoder().encode(phone))
        XCTAssertEqual(restored.pendingRecording, recorded)

        phone.sessions = [recorded]
        var mac = QuranStudyArchive()
        XCTAssertTrue(QuranSyncSnapshot(archive: phone, requestedAudio: []).merge(into: &mac))
        mac.sessions[0].completedAt = savedAt.addingTimeInterval(5)
        mac.sessions[0].updatedAt = savedAt.addingTimeInterval(5)
        mac.sessions[0].ayahs.append(next)
        mac.sessions[0].ayahBoundaries?.append(.init(ayah: next, startTime: 7))
        let feedback = QuranSyncSnapshot(archive: mac, requestedAudio: [])
        XCTAssertTrue(feedback.merge(into: &phone))
        XCTAssertEqual(phone.pendingRecording, recorded)
        XCTAssertEqual(phone.sessions[0].startingAyah, start)
        XCTAssertEqual(phone.sessions[0].audioSegments.last?.startTime, 7)
        XCTAssertFalse(feedback.merge(into: &phone))
    }

    func testSyncDoesNotRestoreRemovedAyahMarker() {
        let ayah = AyahReference(surah: 1, ayah: 1)
        let first = Date(timeIntervalSince1970: 10)
        var phone = QuranStudyArchive()
        phone.ayahMarkers = [AyahMarker(ayah: ayah, kind: .read, createdAt: first, updatedAt: first)]
        let old = QuranSyncSnapshot(archive: phone, requestedAudio: [])
        var mac = phone
        mac.ayahMarkers[0].updatedAt = first.addingTimeInterval(1)
        mac.ayahMarkers[0].archivedAt = mac.ayahMarkers[0].updatedAt

        XCTAssertTrue(QuranSyncSnapshot(archive: mac, requestedAudio: []).merge(into: &phone))
        XCTAssertFalse(old.merge(into: &phone))
        XCTAssertNotNil(phone.ayahMarkers[0].archivedAt)
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuranStorageTests-\(UUID().uuidString)", isDirectory: true)
    }
}
