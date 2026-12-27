import Foundation
import ProductivitySyncKit

/// Maps Quran's study archive into durable `DeviceSyncDatabase` records (one record type per
/// entity kind) and projects sync records back into the archive.
enum QuranSyncRecordMapper {
    static let noteType = "Note"
    static let bookmarkType = "Bookmark"
    static let markerType = "Marker"
    static let sessionType = "Session"
    static let assessmentType = "Assessment"
    static let recentPositionType = "RecentPosition"
    static let audioRequestType = "AudioRequest"
    static let audioAssetName = "audio"

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static func decoder() -> JSONDecoder { JSONDecoder() }

    static func deviceRecords(
        archive: QuranStudyArchive,
        storage: QuranStorage?,
        includeAudioRequests: Bool
    ) throws -> [DeviceSyncRecord] {
        let encoder = encoder()
        var records: [DeviceSyncRecord] = []

        for note in archive.notes {
            records.append(DeviceSyncRecord(
                id: note.id.uuidString.lowercased(),
                recordType: noteType,
                updatedAt: note.updatedAt,
                archivedAt: note.archivedAt,
                payload: try encoder.encode(note)
            ))
        }
        for bookmark in archive.bookmarks {
            records.append(DeviceSyncRecord(
                id: bookmark.id.uuidString.lowercased(),
                recordType: bookmarkType,
                updatedAt: bookmark.updatedAt,
                archivedAt: bookmark.archivedAt,
                payload: try encoder.encode(bookmark)
            ))
        }
        for marker in archive.ayahMarkers {
            records.append(DeviceSyncRecord(
                id: marker.id,
                recordType: markerType,
                updatedAt: marker.updatedAt,
                archivedAt: marker.archivedAt,
                payload: try encoder.encode(marker)
            ))
        }
        for session in archive.sessions {
            var assets: [String: Data] = [:]
            if let storage, let filename = session.audioFilename,
               let url = storage.syncRecordingURL(filename: filename),
               let data = try? Data(contentsOf: url) {
                assets[audioAssetName] = data
            }
            records.append(DeviceSyncRecord(
                id: session.id.uuidString.lowercased(),
                recordType: sessionType,
                updatedAt: session.updatedAt,
                archivedAt: session.archivedAt,
                payload: try encoder.encode(session),
                assets: assets
            ))
        }
        for assessment in archive.assessments {
            records.append(DeviceSyncRecord(
                id: assessment.id.uuidString.lowercased(),
                recordType: assessmentType,
                updatedAt: assessment.updatedAt,
                archivedAt: assessment.archivedAt,
                payload: try encoder.encode(assessment)
            ))
        }
        for position in archive.recentPositions {
            records.append(DeviceSyncRecord(
                id: position.id.uuidString.lowercased(),
                recordType: recentPositionType,
                updatedAt: position.readAt,
                payload: try encoder.encode(position)
            ))
        }
        if includeAudioRequests, let storage {
            for session in archive.sessions where session.archivedAt == nil {
                guard let filename = session.audioFilename,
                      let url = storage.syncRecordingURL(filename: filename),
                      !FileManager.default.fileExists(atPath: url.path) else { continue }
                let request = QuranAudioRequest(sessionID: session.id, audioFilename: filename)
                records.append(DeviceSyncRecord(
                    id: session.id.uuidString.lowercased(),
                    recordType: audioRequestType,
                    updatedAt: session.updatedAt,
                    payload: try encoder.encode(request)
                ))
            }
        }

        return records.sorted {
            $0.recordType == $1.recordType ? $0.id < $1.id : $0.recordType < $1.recordType
        }
    }

    /// Applies received records to the archive (upserting by stable id, preserving tombstones) and
    /// writes any session audio assets to the local Recordings directory.
    static func apply(
        records: [DeviceSyncRecord],
        to archive: inout QuranStudyArchive,
        storage: QuranStorage?
    ) throws -> QuranSyncApplyResult {
        let decoder = decoder()
        var result = QuranSyncApplyResult()
        var positionsTouched = false

        for record in records {
            switch record.recordType {
            case noteType:
                var value = try decoder.decode(AyahNote.self, from: record.payload)
                if let archivedAt = record.archivedAt { value.archivedAt = archivedAt }
                if upsert(value, into: &archive.notes) { result.changed = true }
            case bookmarkType:
                var value = try decoder.decode(QuranBookmark.self, from: record.payload)
                if let archivedAt = record.archivedAt { value.archivedAt = archivedAt }
                if upsert(value, into: &archive.bookmarks) { result.changed = true }
            case markerType:
                var value = try decoder.decode(AyahMarker.self, from: record.payload)
                if let archivedAt = record.archivedAt { value.archivedAt = archivedAt }
                if upsert(value, into: &archive.ayahMarkers) { result.changed = true }
            case sessionType:
                var session = try decoder.decode(RecitationSession.self, from: record.payload)
                if let archivedAt = record.archivedAt { session.archivedAt = archivedAt }
                let audioWritten = try writeAudioAsset(from: record, session: session, storage: storage)
                if audioWritten { result.sessionIDs.insert(session.id) }
                if upsert(session, into: &archive.sessions) || audioWritten {
                    result.changed = true
                    result.sessionIDs.insert(session.id)
                }
            case assessmentType:
                var value = try decoder.decode(AyahAssessment.self, from: record.payload)
                if let archivedAt = record.archivedAt { value.archivedAt = archivedAt }
                if upsert(value, into: &archive.assessments) { result.changed = true }
            case recentPositionType:
                let value = try decoder.decode(RecentReadingPosition.self, from: record.payload)
                if upsert(value, into: &archive.recentPositions) {
                    positionsTouched = true
                    result.changed = true
                }
            case audioRequestType:
                let request = try decoder.decode(QuranAudioRequest.self, from: record.payload)
                result.requestedAudioSessionIDs.insert(request.sessionID)
            default:
                continue
            }
        }

        if positionsTouched {
            let normalized = normalizedRecentPositions(archive.recentPositions)
            if normalized != archive.recentPositions {
                archive.recentPositions = normalized
                if let latest = normalized.first {
                    archive.readingPage = latest.page
                }
            }
        }
        return result
    }

    private static func writeAudioAsset(
        from record: DeviceSyncRecord,
        session: RecitationSession,
        storage: QuranStorage?
    ) throws -> Bool {
        guard let data = record.assets[audioAssetName], !data.isEmpty,
              let filename = session.audioFilename,
              let url = storage?.syncRecordingURL(filename: filename) else { return false }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: url.path) {
            let size = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
            if size == data.count { return false }
        }
        try data.write(to: url, options: .atomic)
        return true
    }

    private static func upsert<Value: Identifiable & Equatable>(
        _ value: Value,
        into values: inout [Value]
    ) -> Bool where Value.ID: Equatable {
        if let index = values.firstIndex(where: { $0.id == value.id }) {
            guard values[index] != value else { return false }
            values[index] = value
            return true
        }
        values.append(value)
        return true
    }

    private static func normalizedRecentPositions(
        _ positions: [RecentReadingPosition]
    ) -> [RecentReadingPosition] {
        let newestPerPage = Dictionary(grouping: positions, by: \.page).values.compactMap { group in
            group.max { lhs, rhs in
                lhs.readAt == rhs.readAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.readAt < rhs.readAt
            }
        }
        return Array(newestPerPage.sorted { $0.readAt > $1.readAt }.prefix(12))
    }
}

struct QuranAudioRequest: Codable, Equatable, Sendable {
    var sessionID: UUID
    var audioFilename: String
}

struct QuranSyncApplyResult {
    var changed = false
    var sessionIDs: Set<UUID> = []
    var requestedAudioSessionIDs: Set<UUID> = []
}
