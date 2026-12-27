import Foundation
import ProductivitySyncKit

extension QuranReaderModel {
    func syncDeviceRecords(
        storage: QuranStorage,
        includeAudioRequests: Bool
    ) throws -> [DeviceSyncRecord] {
        try QuranSyncRecordMapper.deviceRecords(
            archive: archiveForSync,
            storage: storage,
            includeAudioRequests: includeAudioRequests
        )
    }

    @discardableResult
    func applySyncedDeviceRecords(
        _ records: [DeviceSyncRecord],
        storage: QuranStorage
    ) async throws -> QuranSyncApplyResult {
        var updated = archive
        let result = try QuranSyncRecordMapper.apply(records: records, to: &updated, storage: storage)
        if result.changed {
            archive = updated
            refreshProgress()
            rebuildStudyHighlights()
            rebuildMistakeHighlights()
            if let persisted = schedulePersistAndSync(shouldSync: false) {
                _ = await persisted.value
            }
        }
        if !result.sessionIDs.isEmpty {
            audioAvailabilityRevision &+= 1
        }
        return result
    }

    /// When the Mac reports that a recording asset is missing, refresh the timestamp on locally
    /// available matching sessions so the next replica stage re-sends their audio blobs.
    func prepareSessionsForAudioUpload(
        _ sessionIDs: Set<UUID>,
        storage: QuranStorage
    ) async {
        guard !sessionIDs.isEmpty else { return }
        var updated = archive
        var changed = false
        for index in updated.sessions.indices where sessionIDs.contains(updated.sessions[index].id) {
            guard let filename = updated.sessions[index].audioFilename,
                  let url = storage.syncRecordingURL(filename: filename),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            updated.sessions[index].updatedAt = .now
            changed = true
        }
        guard changed else { return }
        archive = updated
        if let persisted = schedulePersistAndSync(shouldSync: false) {
            _ = await persisted.value
        }
    }
}
