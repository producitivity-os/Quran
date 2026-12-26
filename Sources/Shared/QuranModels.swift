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

struct QuranGlyphKey: Codable, Hashable, Comparable, Identifiable, Sendable {
    var word: QuranWordKey
    var pathOffset: Int

    var id: String { "\(word.description):p\(pathOffset)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.word == rhs.word ? lhs.pathOffset < rhs.pathOffset : lhs.word < rhs.word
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
    case awaitingSave
    case correction
    case completed
}

enum CorrectionBrushTool: String, CaseIterable, Identifiable, Sendable {
    case mark
    case erase

    var id: String { rawValue }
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
    /// Nil/empty means the complete word range. New correction-brush marks store exact
    /// Quran Engine path offsets so a mistake can cover only part of a rendered word.
    var glyphs: [QuranGlyphKey]?

    init(id: UUID = UUID(), range: QuranTextRange, createdAt: Date = .now, glyphs: [QuranGlyphKey]? = nil) {
        self.id = id
        self.range = range
        self.createdAt = createdAt
        self.glyphs = glyphs?.isEmpty == true ? nil : glyphs?.sorted()
    }

    func overlaps(_ other: QuranMistakeRange) -> Bool {
        range.start <= other.range.end && other.range.start <= range.end
    }

    var isGlyphSpecific: Bool { glyphs?.isEmpty == false }
}

struct AyahAudioBoundary: Codable, Hashable, Identifiable, Sendable {
    var ayah: AyahReference
    var startTime: TimeInterval

    var id: String { ayah.description }
}

struct AyahAudioSegment: Codable, Hashable, Identifiable, Sendable {
    var ayah: AyahReference
    var startTime: TimeInterval
    var endTime: TimeInterval

    var id: String { ayah.description }
    var duration: TimeInterval { max(0, endTime - startTime) }
}

struct RecitationSession: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var createdAt: Date
    var completedAt: Date?
    var updatedAt: Date
    var archivedAt: Date?
    var range: QuranTextRange?
    var startingAyah: AyahReference?
    var rangeLabel: String
    var ayahs: [AyahReference]
    var pageNumbers: [Int]
    var audioFilename: String?
    var originDeviceName: String
    var duration: TimeInterval
    var mistakeRanges: [QuranMistakeRange]
    /// Start-only, ordered boundaries. Each ayah ends at the next boundary or recording end.
    /// Optional fields keep version-two archives decodable without a destructive migration.
    var ayahBoundaries: [AyahAudioBoundary]?
    var waveformPeaks: [Double]?

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        completedAt: Date? = nil,
        updatedAt: Date = .now,
        archivedAt: Date? = nil,
        range: QuranTextRange?,
        startingAyah: AyahReference? = nil,
        rangeLabel: String,
        ayahs: [AyahReference],
        pageNumbers: [Int],
        audioFilename: String?,
        originDeviceName: String,
        duration: TimeInterval,
        mistakeRanges: [QuranMistakeRange] = [],
        ayahBoundaries: [AyahAudioBoundary]? = nil,
        waveformPeaks: [Double]? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
        self.range = range
        self.startingAyah = startingAyah
        self.rangeLabel = rangeLabel
        self.ayahs = ayahs
        self.pageNumbers = pageNumbers
        self.audioFilename = audioFilename
        self.originDeviceName = originDeviceName
        self.duration = duration
        self.mistakeRanges = mistakeRanges
        self.ayahBoundaries = ayahBoundaries
        self.waveformPeaks = waveformPeaks
    }


    var resolvedAyahBoundaries: [AyahAudioBoundary] { ayahBoundaries ?? [] }
    var resolvedWaveformPeaks: [Double] { waveformPeaks ?? [] }
    var audioSegments: [AyahAudioSegment] {
        let ordered = resolvedAyahBoundaries.sorted { $0.startTime < $1.startTime }
        return ordered.enumerated().map { index, boundary in
            let endTime = index + 1 < ordered.count ? ordered[index + 1].startTime : duration
            return AyahAudioSegment(
                ayah: boundary.ayah,
                startTime: boundary.startTime,
                endTime: max(boundary.startTime, endTime)
            )
        }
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

enum AyahMarkerKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case read
    case memorized
    case revision
    case khatmah

    var id: String { rawValue }

    var label: String {
        switch self {
        case .read: "Read"
        case .memorized: "Memorized"
        case .revision: "Revision"
        case .khatmah: "Khatmah"
        }
    }

    var symbol: String {
        switch self {
        case .read: "book.fill"
        case .memorized: "brain.head.profile.fill"
        case .revision: "arrow.triangle.2.circlepath"
        case .khatmah: "checkmark.seal.fill"
        }
    }
}

struct AyahMarker: Codable, Hashable, Identifiable, Sendable {
    var ayah: AyahReference
    var kind: AyahMarkerKind
    var createdAt: Date
    var updatedAt: Date
    var archivedAt: Date?

    var id: String { "\(ayah.description):\(kind.rawValue)" }

    init(ayah: AyahReference, kind: AyahMarkerKind, createdAt: Date = .now, updatedAt: Date = .now) {
        self.ayah = ayah
        self.kind = kind
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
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
    var version = 4
    var notes: [AyahNote] = []
    var bookmarks: [QuranBookmark] = []
    var ayahMarkers: [AyahMarker] = []
    var sessions: [RecitationSession] = []
    var pendingRecording: RecitationSession?
    var assessments: [AyahAssessment] = []
    var recentPositions: [RecentReadingPosition] = []
    var readingPage = 1
    var migratedLegacyRecordIDs: Set<UUID> = []
    var routineRevisionDate: String?
    var routineRevisionRange: QuranTextRange?
    var routineRevisionPage: Int?

    init() {}

    private enum CodingKeys: String, CodingKey {
        case version, notes, bookmarks, ayahMarkers, sessions, pendingRecording, assessments, recentPositions
        case readingPage, migratedLegacyRecordIDs, routineRevisionDate, routineRevisionRange, routineRevisionPage
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        notes = try container.decodeIfPresent([AyahNote].self, forKey: .notes) ?? []
        bookmarks = try container.decodeIfPresent([QuranBookmark].self, forKey: .bookmarks) ?? []
        ayahMarkers = try container.decodeIfPresent([AyahMarker].self, forKey: .ayahMarkers) ?? []
        sessions = try container.decodeIfPresent([RecitationSession].self, forKey: .sessions) ?? []
        pendingRecording = try container.decodeIfPresent(RecitationSession.self, forKey: .pendingRecording)
        assessments = try container.decodeIfPresent([AyahAssessment].self, forKey: .assessments) ?? []
        recentPositions = try container.decodeIfPresent([RecentReadingPosition].self, forKey: .recentPositions) ?? []
        readingPage = try container.decodeIfPresent(Int.self, forKey: .readingPage) ?? 1
        migratedLegacyRecordIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .migratedLegacyRecordIDs) ?? []
        routineRevisionDate = try container.decodeIfPresent(String.self, forKey: .routineRevisionDate)
        routineRevisionRange = try container.decodeIfPresent(QuranTextRange.self, forKey: .routineRevisionRange)
        routineRevisionPage = try container.decodeIfPresent(Int.self, forKey: .routineRevisionPage)
    }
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
