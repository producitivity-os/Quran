import Foundation
import ProductivitySyncKit

@MainActor
@Observable
final class QuranDeviceSync {
    private let peer: PairedDeviceSyncService
    private let database: DeviceSyncDatabase
    private let storage: QuranStorage
    private weak var model: QuranReaderModel?
    private var started = false
    private var syncing = false
    private var syncPending = false

    private(set) var status = "Not paired"
    private(set) var isPaired = false
    #if os(iOS)
    private(set) var pendingSyncChanges = 0
    #else
    private(set) var conflictCount = 0
    #endif

    init(storage: QuranStorage) throws {
        self.storage = storage
        #if os(macOS)
        let peerRole = PairedDeviceSyncService.Role.desktopApp
        let databaseRole = DeviceSyncDatabaseRole.authority
        #else
        let peerRole = PairedDeviceSyncService.Role.phone
        let databaseRole = DeviceSyncDatabaseRole.replica
        #endif
        peer = PairedDeviceSyncService(role: peerRole, configuration: SuiteSyncApp.quran.configuration)
        let databaseURL = try DeviceSyncDatabase.defaultURL(appID: "quran")
        database = try DeviceSyncDatabase(url: databaseURL, namespace: "quran", role: databaseRole)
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
        Task { [weak self] in await self?.synchronize() }
    }

    #if os(iOS)
    func pairWithSync(_ ticket: SuitePairingTicket) {
        peer.pair(using: ticket)
        status = "Connecting to Sync…"
    }

    func resume() async {
        guard started else { return }
        isPaired = peer.isPaired
        peer.resumeDiscovery()
        await synchronize()
    }
    #endif

    func synchronize() async {
        guard started, let model else { return }
        if syncing {
            syncPending = true
            return
        }
        syncing = true
        defer {
            syncing = false
            if syncPending {
                syncPending = false
                Task { [weak self] in await self?.synchronize() }
            }
        }
        do {
            #if os(macOS)
            try await synchronizeAuthority(model)
            #else
            try await synchronizeReplica(model)
            #endif
        } catch DeviceSyncError.unpairedDevice {
            status = isPaired ? "Waiting for paired device" : "Not paired"
        } catch {
            status = "Sync error: \(error.localizedDescription)"
        }
    }

    func syncNow() async {
        peer.requestSync()
        await synchronize()
    }

    #if os(macOS)
    private func synchronizeAuthority(_ model: QuranReaderModel) async throws {
        status = "Syncing…"
        let localRecords = try model.syncDeviceRecords(storage: storage, includeAudioRequests: true)
        try await database.importAuthority(localRecords)
        let allRecords = try await database.allRecords()
        _ = try await model.applySyncedDeviceRecords(allRecords, storage: storage)
        conflictCount = try await database.conflictCount()
        status = peer.isConnected ? "Up to date" : (isPaired ? "Waiting for paired device" : "Local sync store ready")
        if peer.isConnected {
            peer.requestSync()
        }
    }
    #else
    private func synchronizeReplica(_ model: QuranReaderModel) async throws {
        status = "Syncing…"
        let localRecords = try model.syncDeviceRecords(storage: storage, includeAudioRequests: false)
        try await database.stageReplica(localRecords)
        pendingSyncChanges = try await database.pendingMutationCount()
        let request = try await database.makeRequest(appID: "quran", deviceID: peer.localDeviceID)
        try await peer.send(request)
    }
    #endif

    private func handle(_ event: PairedDeviceSyncService.Event) {
        isPaired = peer.isPaired
        switch event {
        case .searching: status = isPaired || peer.isPairing ? "Looking for Sync…" : "Not paired"
        case .connected(let name): status = "Connected to \(name)"
        case .disconnected: status = isPaired ? "Waiting for paired device" : "Not paired"
        case .paired:
            isPaired = true
            status = "Paired"
        case .error(let message): status = message
        }
    }

    private func receive(_ bundle: DeviceSyncBundle) async throws {
        guard let model else { return }
        guard bundle.appID == "quran",
              bundle.protocolVersion == DeviceSyncBundle.currentProtocolVersion else {
            status = "Sync error: incompatible package"
            throw DeviceSyncError.incompatibleProtocol
        }
        #if os(macOS)
        guard bundle.mode == .request else { throw DeviceSyncDatabaseError.invalidBundle }
        status = "Syncing…"
        do {
            let localRecords = try model.syncDeviceRecords(storage: storage, includeAudioRequests: true)
            try await database.importAuthority(localRecords)
            let response = try await database.handle(bundle, authorityDeviceID: peer.localDeviceID)
            let allRecords = try await database.allRecords()
            _ = try await model.applySyncedDeviceRecords(allRecords, storage: storage)
            conflictCount = try await database.conflictCount()
            try await peer.send(response)
            status = peer.isConnected ? "Up to date" : (isPaired ? "Waiting for paired device" : "Local sync store ready")
        } catch {
            status = "Sync error: \(error.localizedDescription)"
            throw error
        }
        #else
        guard bundle.mode == .response else { throw DeviceSyncDatabaseError.invalidBundle }
        status = "Syncing…"
        do {
            let changedRecords = try await database.apply(bundle)
            pendingSyncChanges = try await database.pendingMutationCount()
            let result = try await model.applySyncedDeviceRecords(changedRecords, storage: storage)
            if !result.requestedAudioSessionIDs.isEmpty {
                await model.prepareSessionsForAudioUpload(result.requestedAudioSessionIDs, storage: storage)
                let localRecords = try model.syncDeviceRecords(storage: storage, includeAudioRequests: false)
                try await database.stageReplica(localRecords)
                pendingSyncChanges = try await database.pendingMutationCount()
            }
            if pendingSyncChanges > 0 {
                let request = try await database.makeRequest(appID: "quran", deviceID: peer.localDeviceID)
                try await peer.send(request)
                status = "Syncing…"
            } else {
                status = "Up to date"
            }
        } catch {
            status = "Sync error: \(error.localizedDescription)"
            throw error
        }
        #endif
    }
}
