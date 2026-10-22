import Foundation
#if os(macOS)
import Security
#endif

struct QuranStorage: Sendable {
    static let appGroupID = "A44TG8C84Y.com.productivitysuite.shared"

    let rootURL: URL
    let recordingsURL: URL
    let referenceAudioCacheURL: URL
    let studyURL: URL
    let legacyHistoryURL: URL
    let cloudStateURL: URL
    let usesAppGroup: Bool

    init(fileManager: FileManager = .default, fallbackRootURL: URL? = nil) throws {
        let rootURL: URL
        let usesAppGroup: Bool
        if Self.canUseAppGroup,
           let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) {
            rootURL = container.appendingPathComponent("Quran", isDirectory: true)
            usesAppGroup = true
        } else {
            if let fallbackRootURL {
                rootURL = fallbackRootURL
            } else {
                let support = try fileManager.url(
                    for: .applicationSupportDirectory,
                    in: .userDomainMask,
                    appropriateFor: nil,
                    create: true
                )
                rootURL = support.appendingPathComponent("Productivity OS/Quran", isDirectory: true)
            }
            usesAppGroup = false
        }

        try self.init(rootURL: rootURL, usesAppGroup: usesAppGroup, fileManager: fileManager)
    }

    init(rootURL: URL, fileManager: FileManager = .default) throws {
        try self.init(rootURL: rootURL, usesAppGroup: false, fileManager: fileManager)
    }

    private init(rootURL: URL, usesAppGroup: Bool, fileManager: FileManager) throws {
        self.rootURL = rootURL
        self.usesAppGroup = usesAppGroup
        recordingsURL = rootURL.appendingPathComponent("Recordings", isDirectory: true)
        referenceAudioCacheURL = rootURL.appendingPathComponent("ReferenceAudioCache", isDirectory: true)
        studyURL = rootURL.appendingPathComponent("study-state.json")
        legacyHistoryURL = rootURL.appendingPathComponent("recitations.json")
        cloudStateURL = rootURL.appendingPathComponent("CloudKit/state.json")
        try fileManager.createDirectory(at: recordingsURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: referenceAudioCacheURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: cloudStateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    func recordingURL(filename: String) -> URL { recordingsURL.appendingPathComponent(filename) }

    func referenceAudioURL(for ayah: AyahReference) -> URL {
        referenceAudioCacheURL.appendingPathComponent(String(format: "%03d%03d.mp3", ayah.surah, ayah.ayah))
    }

    private static var canUseAppGroup: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(
                  task,
                  "com.apple.security.application-groups" as CFString,
                  nil
              ) as? [String] else {
            return false
        }
        return groups.contains(appGroupID)
        #else
        return true
        #endif
    }
}

actor QuranStudyStore {
    private let storage: QuranStorage
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(storage: QuranStorage) {
        self.storage = storage
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        decoder = JSONDecoder()
    }

    func load() throws -> QuranStudyArchive {
        var archive: QuranStudyArchive
        if FileManager.default.fileExists(atPath: storage.studyURL.path) {
            do {
                archive = try decoder.decode(QuranStudyArchive.self, from: Data(contentsOf: storage.studyURL))
            } catch {
                preserveUnreadableStudyFile()
                archive = QuranStudyArchive()
            }
        } else {
            archive = QuranStudyArchive()
        }
        return try migrateLegacyHistory(into: archive)
    }

    func save(_ archive: QuranStudyArchive) throws {
        try encoder.encode(archive).write(to: storage.studyURL, options: .atomic)
    }

    private func migrateLegacyHistory(into input: QuranStudyArchive) throws -> QuranStudyArchive {
        guard FileManager.default.fileExists(atPath: storage.legacyHistoryURL.path) else {
            return input
        }
        guard let data = try? Data(contentsOf: storage.legacyHistoryURL),
              let legacy = try? decoder.decode([RecitationRecord].self, from: data) else {
            return input
        }
        var archive = input
        for record in legacy where !archive.migratedLegacyRecordIDs.contains(record.id) {
            archive.sessions.append(RecitationSession(
                id: record.id,
                createdAt: record.createdAt,
                completedAt: record.createdAt,
                updatedAt: record.createdAt,
                range: nil,
                rangeLabel: record.rangeLabel,
                ayahs: [],
                pageNumbers: [],
                audioFilename: record.audioFilename,
                originDeviceName: "This device",
                duration: record.duration
            ))
            archive.migratedLegacyRecordIDs.insert(record.id)
        }
        if archive.migratedLegacyRecordIDs != input.migratedLegacyRecordIDs {
            try save(archive)
        }
        return archive
    }

    private func preserveUnreadableStudyFile() {
        let fileManager = FileManager.default
        let recoveryURL = storage.rootURL
            .appendingPathComponent("study-state-recovery-\(UUID().uuidString.lowercased()).json")
        try? fileManager.moveItem(at: storage.studyURL, to: recoveryURL)
    }
}
