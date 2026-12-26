import Foundation
import ProductivitySyncKit

struct QuranSyncSnapshot: Codable, Sendable {
    var notes: [AyahNote]
    var bookmarks: [QuranBookmark]
    var markers: [AyahMarker]
    var sessions: [RecitationSession]
    var assessments: [AyahAssessment]
    var recentPositions: [RecentReadingPosition]
    var requestedAudio: Set<UUID>

    init(archive: QuranStudyArchive, requestedAudio: Set<UUID>) {
        notes = archive.notes
        bookmarks = archive.bookmarks
        markers = archive.ayahMarkers
        sessions = archive.sessions
        assessments = archive.assessments
        recentPositions = archive.recentPositions
        self.requestedAudio = requestedAudio
    }

    @discardableResult
    func merge(into archive: inout QuranStudyArchive) -> Bool {
        var changed = Self.merge(notes, into: &archive.notes, updatedAt: \.updatedAt)
        if Self.merge(bookmarks, into: &archive.bookmarks, updatedAt: \.updatedAt) { changed = true }
        if Self.merge(markers, into: &archive.ayahMarkers, updatedAt: \.updatedAt) { changed = true }
        if Self.merge(sessions, into: &archive.sessions, updatedAt: \.updatedAt) { changed = true }
        if Self.merge(assessments, into: &archive.assessments, updatedAt: \.updatedAt) { changed = true }

        let positions = Dictionary(grouping: archive.recentPositions + recentPositions, by: \.page)
            .values.compactMap { $0.max(by: Self.olderPosition) }
            .sorted { Self.olderPosition($1, $0) }
        let recent = Array(positions.prefix(12))
        if recent != archive.recentPositions {
            archive.recentPositions = recent
            if let latest = recent.first { archive.readingPage = latest.page }
            changed = true
        }
        return changed
    }

    private static func olderPosition(_ lhs: RecentReadingPosition, _ rhs: RecentReadingPosition) -> Bool {
        lhs.readAt == rhs.readAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.readAt < rhs.readAt
    }

    private static func merge<Value: Identifiable>(
        _ incoming: [Value],
        into local: inout [Value],
        updatedAt: KeyPath<Value, Date>
    ) -> Bool {
        var indices: [Value.ID: Int] = [:]
        for (index, value) in local.enumerated() { indices[value.id] = index }
        var changed = false
        for value in incoming {
            if let index = indices[value.id] {
                guard value[keyPath: updatedAt] > local[index][keyPath: updatedAt] else { continue }
                local[index] = value
            } else {
                indices[value.id] = local.count
                local.append(value)
            }
            changed = true
        }
        return changed
    }
}

@MainActor
@Observable
final class QuranDeviceSync {
    private let peer: PairedDeviceSyncService
    private let storage: QuranStorage
    private weak var model: QuranReaderModel?
    private var started = false
    private var sending = false
    private var snapshotPending = false
    private var audioPending: Set<UUID> = []
    private var lastRequestedAudio: Set<UUID> = []

    private(set) var status = "Not paired"
    private(set) var isPaired = false

    init(storage: QuranStorage) {
        self.storage = storage
        #if os(macOS)
        let role = PairedDeviceSyncService.Role.desktopApp
        #else
        let role = PairedDeviceSyncService.Role.phone
        #endif
        peer = PairedDeviceSyncService(role: role, configuration: SuiteSyncApp.quran.configuration)
        isPaired = peer.isPaired
        status = isPaired ? "Waiting for paired device" : "Not paired"
    }

    func start(model: QuranReaderModel) {
        guard !started, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        started = true
        self.model = model
        peer.onEvent = { [weak self] event in Task { @MainActor in self?.handle(event) } }
        peer.onReady = { [weak self] in await self?.synchronize() }
        peer.onBundle = { [weak self] bundle in try await self?.receive(bundle) }
        peer.start()
    }

    #if os(iOS)
    func pairWithSync(_ ticket: SuitePairingTicket) {
        peer.pair(using: ticket)
        status = "Connecting to Sync…"
    }
    #endif

    func synchronize() async {
        snapshotPending = true
        await sendPending()
    }

    func syncNow() async {
        peer.requestSync()
        await synchronize()
    }

    #if os(iOS)
    func resume() async {
        guard started else { return }
        isPaired = peer.isPaired
        if peer.isConnected {
            await syncNow()
        } else {
            peer.resumeDiscovery()
        }
    }
    #endif

    private func handle(_ event: PairedDeviceSyncService.Event) {
        isPaired = peer.isPaired
        switch event {
        case .searching: status = isPaired || peer.isPairing ? "Looking for Sync…" : "Not paired"
        case .connected(let name): status = "Connected to \(name)"
        case .disconnected:
            lastRequestedAudio = []
            audioPending = []
            status = isPaired ? "Waiting for paired device" : "Not paired"
        case .paired:
            isPaired = true
            status = "Paired"
        case .error(let message): status = message
        }
    }

    private func sendPending() async {
        guard started, peer.isConnected, !sending, let model else { return }
        sending = true
        status = "Syncing…"
        defer { sending = false }
        let encoder = JSONEncoder()
        do {
            while snapshotPending || !audioPending.isEmpty {
                if snapshotPending {
                    snapshotPending = false
                    let archive = model.archiveForSync
                    let requestedAudio = missingAudio(in: archive)
                    let snapshot = QuranSyncSnapshot(archive: archive, requestedAudio: requestedAudio)
                    lastRequestedAudio = requestedAudio
                    try await send(.init(id: "study", recordType: "Study", updatedAt: .now, payload: encoder.encode(snapshot)))
                    #if os(iOS)
                    let uploaded = uploadedRecordings
                    audioPending.formUnion(archive.sessions.lazy.filter {
                        $0.archivedAt == nil && !uploaded.contains($0.id.uuidString) && self.audioURL(for: $0) != nil
                    }.map(\.id))
                    #endif
                } else if let id = audioPending.popFirst(),
                          let session = model.sessions.first(where: { $0.id == id }),
                          let url = audioURL(for: session) {
                    let data = try await Task.detached(priority: .utility) { try Data(contentsOf: url) }.value
                    try await send(.init(
                        id: id.uuidString, recordType: "Recording", updatedAt: session.updatedAt,
                        payload: encoder.encode(session), assets: ["audio": data]
                    ), requestID: id)
                    audioPending.remove(id)
                    #if os(iOS)
                    if let key = recordingDeliveryKey {
                        UserDefaults.standard.set(Array(uploadedRecordings.union([id.uuidString])), forKey: key)
                    }
                    #endif
                }
            }
            updateStatus()
        } catch DeviceSyncError.unpairedDevice {
            snapshotPending = true
            status = isPaired ? "Waiting for paired device" : "Not paired"
        } catch {
            snapshotPending = true
            status = "Sync error: \(error.localizedDescription)"
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                await self?.sendPending()
            }
        }
    }

    #if os(iOS)
    private var recordingDeliveryKey: String? {
        peer.pairedDeviceID.map { "QuranSync.uploaded-recordings.\($0)" }
    }

    private var uploadedRecordings: Set<String> {
        guard let key = recordingDeliveryKey else { return [] }
        return Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }
    #endif

    private func send(_ record: DeviceSyncRecord, requestID: UUID = UUID()) async throws {
        try await peer.send(.init(appID: "quran", requestID: requestID, deviceID: peer.localDeviceID, records: [record]))
    }

    private func receive(_ bundle: DeviceSyncBundle) async throws {
        guard let model else { return }
        let decoder = JSONDecoder()
        do {
            for record in bundle.records {
                switch record.recordType {
                case "Study":
                    let snapshot = try decoder.decode(QuranSyncSnapshot.self, from: record.payload)
                    let available = Set(model.sessions.filter { audioURL(for: $0) != nil }.map(\.id))
                    audioPending.formUnion(snapshot.requestedAudio.intersection(available))
                    await model.applySyncedStudy(snapshot)
                    if !missingAudio(in: model.archive).isSubset(of: lastRequestedAudio) {
                        snapshotPending = true
                    }
                case "Recording":
                    let session = try decoder.decode(RecitationSession.self, from: record.payload)
                    guard record.id == session.id.uuidString, let filename = session.audioFilename,
                          let url = storage.syncRecordingURL(filename: filename),
                          let data = record.assets["audio"], !data.isEmpty else { throw DeviceSyncError.invalidBundle }
                    if !FileManager.default.fileExists(atPath: url.path) {
                        try await Task.detached(priority: .utility) { try data.write(to: url, options: .atomic) }.value
                    }
                    lastRequestedAudio.remove(session.id)
                    await model.syncedRecordingArrived(session)
                default: break
                }
            }
            await sendPending()
            if !sending { updateStatus() }
        } catch {
            status = "Sync error: \(error.localizedDescription)"
            throw error
        }
    }

    private func audioURL(for session: RecitationSession) -> URL? {
        guard let filename = session.audioFilename, let url = storage.syncRecordingURL(filename: filename),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    private func missingAudio(in archive: QuranStudyArchive) -> Set<UUID> {
        Set(archive.sessions.lazy.filter {
            $0.archivedAt == nil && $0.audioFilename != nil && self.audioURL(for: $0) == nil
        }.map(\.id))
    }

    private func updateStatus() {
        guard let model, peer.isConnected else { return }
        status = missingAudio(in: model.archive).isEmpty ? "Up to date" : "Waiting for recordings"
    }
}
