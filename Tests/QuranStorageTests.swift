import Foundation
import XCTest
#if os(iOS)
@testable import QuranIOS
#else
@testable import Quran
#endif

final class QuranStorageTests: XCTestCase {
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

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuranStorageTests-\(UUID().uuidString)", isDirectory: true)
    }
}
