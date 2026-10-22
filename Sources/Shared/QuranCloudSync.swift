import Foundation
import ProductivityCloudKit

extension QuranStudyStore {
    func cloudRecords(from archive: QuranStudyArchive) throws -> [CloudSyncRecord] {
        var records: [CloudSyncRecord] = []
        let encoder = JSONEncoder()

        records += try archive.notes.map {
            CloudSyncRecord(id: "note-\($0.id.uuidString)", recordType: "QuranNote", updatedAt: $0.updatedAt, archivedAt: $0.archivedAt, payload: try encoder.encode($0))
        }
        records += try archive.bookmarks.map {
            CloudSyncRecord(id: "bookmark-\($0.id.uuidString)", recordType: "QuranBookmark", updatedAt: $0.updatedAt, archivedAt: $0.archivedAt, payload: try encoder.encode($0))
        }
        records += try archive.sessions.map { value in
            var metadata = value
            metadata.audioFilename = nil
            return CloudSyncRecord(id: "session-\(value.id.uuidString)", recordType: "QuranSession", updatedAt: value.updatedAt, archivedAt: value.archivedAt, payload: try encoder.encode(metadata))
        }
        records += try archive.assessments.map {
            CloudSyncRecord(id: "assessment-\($0.id.uuidString)", recordType: "QuranAssessment", updatedAt: $0.updatedAt, archivedAt: $0.archivedAt, payload: try encoder.encode($0))
        }
        if let latest = archive.recentPositions.max(by: { $0.readAt < $1.readAt }) {
            records.append(CloudSyncRecord(id: "reading-position", recordType: "QuranReadingPosition", updatedAt: latest.readAt, payload: try encoder.encode(latest)))
        }
        return records
    }

    func applyCloudRecords(_ records: [CloudSyncRecord], deletions: [String]) throws {
        var archive = try load()
        let decoder = JSONDecoder()

        for record in records {
            switch record.recordType {
            case "QuranNote":
                let remote = try decoder.decode(AyahNote.self, from: record.payload)
                merge(remote, into: &archive.notes, updatedAt: \AyahNote.updatedAt)
            case "QuranBookmark":
                let remote = try decoder.decode(QuranBookmark.self, from: record.payload)
                merge(remote, into: &archive.bookmarks, updatedAt: \QuranBookmark.updatedAt)
            case "QuranSession":
                var remote = try decoder.decode(RecitationSession.self, from: record.payload)
                if let local = archive.sessions.first(where: { $0.id == remote.id }), local.audioFilename != nil {
                    remote.audioFilename = local.audioFilename
                }
                merge(remote, into: &archive.sessions, updatedAt: \RecitationSession.updatedAt)
            case "QuranAssessment":
                let remote = try decoder.decode(AyahAssessment.self, from: record.payload)
                merge(remote, into: &archive.assessments, updatedAt: \AyahAssessment.updatedAt)
            case "QuranReadingPosition":
                let remote = try decoder.decode(RecentReadingPosition.self, from: record.payload)
                if archive.recentPositions.allSatisfy({ $0.readAt < remote.readAt }) {
                    archive.readingPage = remote.page
                    archive.recentPositions.insert(remote, at: 0)
                    archive.recentPositions = Array(archive.recentPositions.prefix(12))
                }
            default:
                break
            }
        }

        for identifier in deletions {
            archive.notes.removeAll { identifier == "note-\($0.id.uuidString)" }
            archive.bookmarks.removeAll { identifier == "bookmark-\($0.id.uuidString)" }
            archive.sessions.removeAll { identifier == "session-\($0.id.uuidString)" }
            archive.assessments.removeAll { identifier == "assessment-\($0.id.uuidString)" }
        }
        try save(archive)
    }

    private func merge<Value: Identifiable>(_ remote: Value, into values: inout [Value], updatedAt: KeyPath<Value, Date>) where Value.ID: Equatable {
        if let index = values.firstIndex(where: { $0.id == remote.id }) {
            if remote[keyPath: updatedAt] > values[index][keyPath: updatedAt] { values[index] = remote }
        } else {
            values.append(remote)
        }
    }
}
