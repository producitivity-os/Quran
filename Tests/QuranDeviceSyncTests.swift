import Foundation
import ProductivitySyncKit
import XCTest
#if os(iOS)
@testable import QuranIOS
#else
@testable import Quran
#endif

final class QuranDeviceSyncTests: XCTestCase {
    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuranDeviceSyncTests-\(UUID().uuidString)", isDirectory: true)
    }

    func testRecordMapperRoundTripsArchiveAndRecordingAsset() throws {
        let phoneRoot = temporaryRoot()
        let macRoot = temporaryRoot()
        defer {
            try? FileManager.default.removeItem(at: phoneRoot)
            try? FileManager.default.removeItem(at: macRoot)
        }
        let phoneStorage = try QuranStorage(rootURL: phoneRoot)
        let macStorage = try QuranStorage(rootURL: macRoot)

        let ayah = AyahReference(surah: 2, ayah: 255)
        let word = QuranWordKey(surah: 2, ayah: 255, word: 1)
        let range = QuranTextRange(start: word, end: word)
        let recordedAt = Date(timeIntervalSince1970: 1_000)
        let session = RecitationSession(
            createdAt: recordedAt,
            completedAt: recordedAt.addingTimeInterval(30),
            updatedAt: recordedAt.addingTimeInterval(30),
            range: range,
            startingAyah: ayah,
            rangeLabel: "2:255",
            ayahs: [ayah],
            pageNumbers: [42],
            audioFilename: "recording-1.m4a",
            originDeviceName: "Test iPhone",
            duration: 30,
            ayahBoundaries: [AyahAudioBoundary(ayah: ayah, startTime: 0)],
            waveformPeaks: [0.1, 0.4, 0.9]
        )
        let audioData = Data("fake m4a audio bytes".utf8)
        let phoneAudioURL = try XCTUnwrap(phoneStorage.syncRecordingURL(filename: "recording-1.m4a"))
        try audioData.write(to: phoneAudioURL)

        var phoneArchive = QuranStudyArchive()
        phoneArchive.notes = [
            AyahNote(id: UUID(), ayah: ayah, body: "A note", createdAt: recordedAt, updatedAt: recordedAt)
        ]
        phoneArchive.bookmarks = [
            QuranBookmark(id: UUID(), ayah: ayah, page: 42, label: "2:255", createdAt: recordedAt, updatedAt: recordedAt)
        ]
        phoneArchive.ayahMarkers = [
            AyahMarker(ayah: ayah, kind: .memorized, createdAt: recordedAt, updatedAt: recordedAt.addingTimeInterval(1))
        ]
        phoneArchive.ayahMarkers[0].archivedAt = recordedAt.addingTimeInterval(2)
        phoneArchive.sessions = [session]
        phoneArchive.assessments = [
            AyahAssessment(id: UUID(), sessionID: session.id, ayah: ayah, page: 42, mistakeCount: 0, assessedAt: recordedAt, updatedAt: recordedAt)
        ]
        phoneArchive.recentPositions = (1...15).map { page in
            RecentReadingPosition(
                id: UUID(),
                page: page,
                ayah: ayah,
                readAt: Date(timeIntervalSince1970: TimeInterval(100 + page))
            )
        }
        phoneArchive.pendingRecording = RecitationSession(
            updatedAt: recordedAt,
            range: nil,
            startingAyah: ayah,
            rangeLabel: "Draft",
            ayahs: [ayah],
            pageNumbers: [42],
            audioFilename: "draft.m4a",
            originDeviceName: "Test iPhone",
            duration: 1
        )

        let roundTrippedArchive = try JSONDecoder().decode(QuranStudyArchive.self, from: JSONEncoder().encode(phoneArchive))
        XCTAssertEqual(roundTrippedArchive.pendingRecording, phoneArchive.pendingRecording)

        let records = try QuranSyncRecordMapper.deviceRecords(
            archive: phoneArchive,
            storage: phoneStorage,
            includeAudioRequests: false
        )
        XCTAssertEqual(records.filter { $0.recordType == QuranSyncRecordMapper.sessionType }.count, 1)
        XCTAssertTrue(records.allSatisfy { !$0.id.contains("draft") })
        let sessionRecord = try XCTUnwrap(records.first { $0.recordType == QuranSyncRecordMapper.sessionType })
        XCTAssertEqual(sessionRecord.assets[QuranSyncRecordMapper.audioAssetName], audioData)

        var macArchive = QuranStudyArchive()
        let result = try QuranSyncRecordMapper.apply(records: records, to: &macArchive, storage: macStorage)
        XCTAssertTrue(result.changed)
        XCTAssertEqual(result.sessionIDs, [session.id])
        XCTAssertEqual(macArchive.sessions, [session])
        XCTAssertEqual(macArchive.notes, phoneArchive.notes)
        XCTAssertEqual(macArchive.bookmarks, phoneArchive.bookmarks)
        XCTAssertEqual(macArchive.assessments, phoneArchive.assessments)
        XCTAssertNotNil(macArchive.ayahMarkers.first?.archivedAt)
        XCTAssertNil(macArchive.pendingRecording)
        XCTAssertEqual(macArchive.recentPositions.count, 12)
        XCTAssertEqual(macArchive.recentPositions.first?.page, 15)

        let macAudioURL = try XCTUnwrap(macStorage.syncRecordingURL(filename: "recording-1.m4a"))
        XCTAssertEqual(try Data(contentsOf: macAudioURL), audioData)

        // A Mac that has session metadata but no local audio emits an AudioRequest.
        let emptyMacStorage = try QuranStorage(rootURL: temporaryRoot())
        defer { try? FileManager.default.removeItem(at: emptyMacStorage.rootURL) }
        let requests = try QuranSyncRecordMapper.deviceRecords(
            archive: macArchive,
            storage: emptyMacStorage,
            includeAudioRequests: true
        ).filter { $0.recordType == QuranSyncRecordMapper.audioRequestType }
        XCTAssertEqual(requests.map(\.id), [session.id.uuidString.lowercased()])
    }

    func testOfflineReplicaRecordingSurvivesRestartAndSyncsDeduplicated() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let phoneStorage = try QuranStorage(rootURL: root.appendingPathComponent("phone", isDirectory: true))
        let macStorage = try QuranStorage(rootURL: root.appendingPathComponent("mac", isDirectory: true))
        let authorityURL = root.appendingPathComponent("mac-records.sqlite")
        let replicaURL = root.appendingPathComponent("phone-records.sqlite")

        let session = RecitationSession(
            updatedAt: Date(timeIntervalSince1970: 2_000),
            range: nil,
            startingAyah: AyahReference(surah: 1, ayah: 1),
            rangeLabel: "1:1",
            ayahs: [AyahReference(surah: 1, ayah: 1)],
            pageNumbers: [1],
            audioFilename: "offline-recording.m4a",
            originDeviceName: "Test iPhone",
            duration: 8
        )
        let audio = Data(repeating: 7, count: 1024)
        try audio.write(to: try XCTUnwrap(phoneStorage.syncRecordingURL(filename: "offline-recording.m4a")))
        var phoneArchive = QuranStudyArchive()
        phoneArchive.sessions = [session]

        let records = try QuranSyncRecordMapper.deviceRecords(
            archive: phoneArchive,
            storage: phoneStorage,
            includeAudioRequests: false
        )
        let replica = try DeviceSyncDatabase(url: replicaURL, namespace: "quran", role: .replica)
        try await replica.stageReplica(records)
        // Staging unchanged state again must deduplicate the outbox.
        try await replica.stageReplica(records)
        let pendingBeforeRestart = try await replica.pendingMutationCount()
        XCTAssertEqual(pendingBeforeRestart, 1)

        // Simulate app termination: reopen the replica database from disk.
        let reopenedReplica = try DeviceSyncDatabase(url: replicaURL, namespace: "quran", role: .replica)
        let pendingAfterRestart = try await reopenedReplica.pendingMutationCount()
        XCTAssertEqual(pendingAfterRestart, 1)
        let request = try await reopenedReplica.makeRequest(appID: "quran", deviceID: "phone")
        XCTAssertEqual(request.mutations.count, 1)
        XCTAssertEqual(request.mutations[0].record.assets[QuranSyncRecordMapper.audioAssetName], audio)

        let authority = try DeviceSyncDatabase(url: authorityURL, namespace: "quran", role: .authority)
        let firstResponse = try await authority.handle(request, authorityDeviceID: "mac")
        let retryResponse = try await authority.handle(request, authorityDeviceID: "mac")
        XCTAssertEqual(firstResponse.conflicts.count, 0)
        XCTAssertEqual(retryResponse.conflicts.count, 0)
        XCTAssertEqual(retryResponse.acknowledgedMutationIDs, request.mutations.map(\.id))

        let allRecords = try await authority.allRecords()
        var macArchive = QuranStudyArchive()
        let applied = try QuranSyncRecordMapper.apply(records: allRecords, to: &macArchive, storage: macStorage)
        XCTAssertEqual(applied.sessionIDs, [session.id])
        XCTAssertEqual(macArchive.sessions, [session])
        let macAudio = try XCTUnwrap(macStorage.syncRecordingURL(filename: "offline-recording.m4a"))
        XCTAssertEqual(try Data(contentsOf: macAudio), audio)

        let appliedChanged = try await reopenedReplica.apply(firstResponse)
        XCTAssertFalse(appliedChanged.isEmpty)
        let pendingAfterApply = try await reopenedReplica.pendingMutationCount()
        XCTAssertEqual(pendingAfterApply, 0)
    }

    func testStaleReplicaEditIsPreservedInAuthorityConflictTable() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let authority = try DeviceSyncDatabase(url: root.appendingPathComponent("mac.sqlite"), namespace: "quran", role: .authority)
        let replica = try DeviceSyncDatabase(url: root.appendingPathComponent("phone.sqlite"), namespace: "quran", role: .replica)

        let id = UUID()
        let initial = DeviceSyncRecord(
            id: id.uuidString.lowercased(),
            recordType: QuranSyncRecordMapper.noteType,
            updatedAt: Date(timeIntervalSince1970: 10),
            payload: Data("v1".utf8)
        )
        try await authority.importAuthority([initial])
        let initialRequest = try await replica.makeRequest(appID: "quran", deviceID: "phone")
        let initialResponse = try await authority.handle(initialRequest, authorityDeviceID: "mac")
        _ = try await replica.apply(initialResponse)

        // Mac advances the record.
        let macEdit = DeviceSyncRecord(
            id: id.uuidString.lowercased(),
            recordType: QuranSyncRecordMapper.noteType,
            updatedAt: Date(timeIntervalSince1970: 20),
            payload: Data("mac edit".utf8)
        )
        try await authority.importAuthority([macEdit])

        // Phone edits from its stale base revision while offline.
        let phoneEdit = DeviceSyncRecord(
            id: id.uuidString.lowercased(),
            recordType: QuranSyncRecordMapper.noteType,
            updatedAt: Date(timeIntervalSince1970: 30),
            payload: Data("phone edit".utf8)
        )
        try await replica.stageReplica([phoneEdit])
        let request = try await replica.makeRequest(appID: "quran", deviceID: "phone")
        XCTAssertEqual(request.mutations[0].baseRevision, 1)

        let response = try await authority.handle(request, authorityDeviceID: "mac")
        XCTAssertEqual(response.conflicts.count, 1)
        let conflictCount = try await authority.conflictCount()
        XCTAssertEqual(conflictCount, 1)
        let forced = try XCTUnwrap(response.records.first { $0.id == id.uuidString.lowercased() })
        XCTAssertEqual(forced.payload, Data("mac edit".utf8))

        _ = try await replica.apply(response)
        let phoneRecords = try await replica.allRecords()
        XCTAssertEqual(phoneRecords.first?.payload, Data("mac edit".utf8))
    }
}
