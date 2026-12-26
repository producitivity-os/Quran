import Foundation

struct QuranStorage: Sendable {
    let rootURL: URL
    let recordingsURL: URL
    let referenceAudioCacheURL: URL
    let studyURL: URL
    let legacyHistoryURL: URL
    let usesAppGroup: Bool

    init(fileManager: FileManager = .default, fallbackRootURL: URL? = nil) throws {
        let rootURL: URL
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

        try self.init(rootURL: rootURL, fileManager: fileManager)
    }

    init(rootURL: URL, fileManager: FileManager = .default) throws {
        self.rootURL = rootURL
        usesAppGroup = false
        recordingsURL = rootURL.appendingPathComponent("Recordings", isDirectory: true)
        referenceAudioCacheURL = rootURL.appendingPathComponent("ReferenceAudioCache", isDirectory: true)
        studyURL = rootURL.appendingPathComponent("study-state.json")
        legacyHistoryURL = rootURL.appendingPathComponent("recitations.json")
        try fileManager.createDirectory(at: recordingsURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: referenceAudioCacheURL, withIntermediateDirectories: true)
    }

    func recordingURL(filename: String) -> URL { recordingsURL.appendingPathComponent(filename) }

    func syncRecordingURL(filename: String) -> URL? {
        guard !filename.isEmpty, !filename.hasPrefix("."), !filename.contains("/"),
              !filename.contains("\\") else { return nil }
        return recordingURL(filename: filename)
    }

    func referenceAudioURL(for ayah: AyahReference) -> URL {
        referenceAudioCacheURL.appendingPathComponent(String(format: "%03d%03d.mp3", ayah.surah, ayah.ayah))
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
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = .atomic
        #endif
        try encoder.encode(archive).write(to: storage.studyURL, options: options)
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
