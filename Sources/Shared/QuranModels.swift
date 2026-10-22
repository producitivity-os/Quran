import Foundation

struct QuranWordKey: Codable, Hashable, Comparable, Identifiable, Sendable, CustomStringConvertible {
    var surah: Int
    var ayah: Int
    var word: Int

    var id: String { description }
    var description: String { "\(surah):\(ayah):\(word)" }
    var ayahReference: AyahReference { AyahReference(surah: surah, ayah: ayah) }

    init(surah: Int, ayah: Int, word: Int) {
        self.surah = surah
        self.ayah = ayah
        self.word = word
    }

    init?(_ value: String) {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(surah: parts[0], ayah: parts[1], word: parts[2])
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.surah != rhs.surah { return lhs.surah < rhs.surah }
        if lhs.ayah != rhs.ayah { return lhs.ayah < rhs.ayah }
        return lhs.word < rhs.word
    }
}

struct AyahReference: Codable, Hashable, Comparable, Identifiable, Sendable, CustomStringConvertible {
    var surah: Int
    var ayah: Int

    var id: String { description }
    var description: String { "\(surah):\(ayah)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.surah == rhs.surah ? lhs.ayah < rhs.ayah : lhs.surah < rhs.surah
    }
}

struct QuranTextRange: Codable, Hashable, Sendable {
    var start: QuranWordKey
    var end: QuranWordKey

    init(start: QuranWordKey, end: QuranWordKey) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    func contains(_ key: QuranWordKey) -> Bool { key >= start && key <= end }

    var ayahReferences: [AyahReference] {
        if start.surah == end.surah {
            return (start.ayah...end.ayah).map { AyahReference(surah: start.surah, ayah: $0) }
        }
        return [start.ayahReference, end.ayahReference]
    }

    var citation: String {
        if start.surah == end.surah {
            return start.ayah == end.ayah
                ? "\(start.surah):\(start.ayah)"
                : "\(start.surah):\(start.ayah)–\(end.ayah)"
        }
        return "\(start.surah):\(start.ayah)–\(end.surah):\(end.ayah)"
    }
}

struct ReaderSelection: Codable, Hashable, Sendable {
    var range: QuranTextRange
    var wordKeys: [QuranWordKey]
    var citation: String
    var selectedAt: Date
}

enum RecordingPhase: String, Codable, CaseIterable, Sendable {
    case idle
    case recording
    case paused
    case correction
    case completed
}

struct AyahNote: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var ayah: AyahReference
    var body: String
    var createdAt: Date
    var updatedAt: Date
    var archivedAt: Date?

    init(id: UUID = UUID(), ayah: AyahReference, body: String, createdAt: Date = .now, updatedAt: Date = .now, archivedAt: Date? = nil) {
        self.id = id
        self.ayah = ayah
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
    }
}

struct QuranBookmark: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var ayah: AyahReference
    var page: Int
    var label: String
    var createdAt: Date
    var updatedAt: Date
    var archivedAt: Date?

    init(id: UUID = UUID(), ayah: AyahReference, page: Int, label: String, createdAt: Date = .now, updatedAt: Date = .now, archivedAt: Date? = nil) {
        self.id = id
        self.ayah = ayah
        self.page = page
        self.label = label
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
    }
}

struct QuranMistakeRange: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var range: QuranTextRange
    var createdAt: Date

    init(id: UUID = UUID(), range: QuranTextRange, createdAt: Date = .now) {
        self.id = id
        self.range = range
        self.createdAt = createdAt
    }

    func overlaps(_ other: QuranMistakeRange) -> Bool {
        range.start <= other.range.end && other.range.start <= range.end
    }
}

struct RecitationSession: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var createdAt: Date
    var completedAt: Date?
    var updatedAt: Date
    var archivedAt: Date?
    var range: QuranTextRange?
    var rangeLabel: String
    var ayahs: [AyahReference]
    var pageNumbers: [Int]
    var audioFilename: String?
    var originDeviceName: String
    var duration: TimeInterval
    var mistakeRanges: [QuranMistakeRange]

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        completedAt: Date? = nil,
        updatedAt: Date = .now,
        archivedAt: Date? = nil,
        range: QuranTextRange?,
        rangeLabel: String,
        ayahs: [AyahReference],
        pageNumbers: [Int],
        audioFilename: String?,
        originDeviceName: String,
        duration: TimeInterval,
        mistakeRanges: [QuranMistakeRange] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
        self.range = range
        self.rangeLabel = rangeLabel
        self.ayahs = ayahs
        self.pageNumbers = pageNumbers
        self.audioFilename = audioFilename
        self.originDeviceName = originDeviceName
        self.duration = duration
        self.mistakeRanges = mistakeRanges
    }
}

struct AyahAssessment: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var sessionID: UUID
    var ayah: AyahReference
    var page: Int
    var mistakeCount: Int
    var assessedAt: Date
    var updatedAt: Date
    var archivedAt: Date?

    var isPerfect: Bool { mistakeCount == 0 }
}

struct RecentReadingPosition: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var page: Int
    var ayah: AyahReference
    var readAt: Date
}

struct PageProgress: Codable, Hashable, Identifiable, Sendable {
    enum Rating: String, Codable, Sendable { case neutral, strong, developing, weak }

    var page: Int
    var totalAyahs: Int
    var assessedAyahs: Int
    var perfectAyahs: Int
    var latestMistakeCount: Int?

    var id: Int { page }
    var memorizedPercentage: Double { totalAyahs > 0 ? Double(perfectAyahs) / Double(totalAyahs) : 0 }
    var assessedCoverage: Double { totalAyahs > 0 ? Double(assessedAyahs) / Double(totalAyahs) : 0 }
    var rating: Rating {
        guard let latestMistakeCount else { return .neutral }
        if latestMistakeCount == 0 { return .strong }
        if latestMistakeCount <= 2 { return .developing }
        return .weak
    }
}

enum RecitationStatsPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case day = "Day"
    case week = "Week"
    case month = "Month"
    case year = "Year"
    case lifetime = "Lifetime"
    var id: String { rawValue }
}

struct RecitationStatsSnapshot: Codable, Hashable, Sendable {
    var period: RecitationStatsPeriod
    var sessions: Int
    var recordingTime: TimeInterval
    var ayahsReviewed: Int
    var pagesReviewed: Int
    var accuracy: Double
    var mistakeCount: Int
    var currentStreak: Int
    var greenPages: Int
    var yellowPages: Int
    var redPages: Int
}

struct QuranSearchResult: Hashable, Identifiable, Sendable {
    var page: Int
    var ayah: AyahReference
    var title: String
    var excerpt: String
    var matchingWordKeys: [QuranWordKey]

    var id: String { "\(page)-\(ayah.description)-\(matchingWordKeys.first?.description ?? title)" }
}

struct QuranRangeAyah: Hashable, Sendable {
    var reference: AyahReference
    var page: Int
}

struct QuranStudyArchive: Codable, Sendable {
    var version = 2
    var notes: [AyahNote] = []
    var bookmarks: [QuranBookmark] = []
    var sessions: [RecitationSession] = []
    var assessments: [AyahAssessment] = []
    var recentPositions: [RecentReadingPosition] = []
    var readingPage = 1
    var migratedLegacyRecordIDs: Set<UUID> = []
    var routineRevisionDate: String?
    var routineRevisionRange: QuranTextRange?
    var routineRevisionPage: Int?
}

// Version-one history is retained only for an idempotent migration into QuranStudyArchive.
struct AyahRange: Codable, Hashable, Sendable {
    var lowerBound: Int
    var upperBound: Int
}

struct RecitationRecord: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let createdAt: Date
    let audioFilename: String
    let range: AyahRange
    var rangeLabel: String
    var mistakeAyahNumbers: Set<Int>
    var duration: TimeInterval
}
