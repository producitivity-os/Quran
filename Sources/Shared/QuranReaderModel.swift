import Foundation
import Observation
import ProductivityCloudKit
import ProductivityRoutineKit
import QvpKit

#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
final class QuranReaderModel {
    static let accent = 0x009051ff as UInt32

    var pageNumber = 1
    var isLoadingPage = false
    var pageLoadError: String?
    var errorMessage: String?
    var isDarkMode = false
    var isPrepared = false

    var selection: ReaderSelection?
    var selectionText = ""
    var revisionRange: QuranTextRange?
    var rangeStart: QuranWordKey?
    var rangeEnd: QuranWordKey?
    var recordingPhase: RecordingPhase = .idle
    var selectedSessionID: UUID?

    var showsLocator = false
    var showsSearch = false
    var showsProgress = false
    var showsAyahActions = false
    var showsHistory = false
    var showsCredits = false
    var noteDraft = ""
    var showsNoteEditor = false
    var searchQuery = ""
    var searchResults: [QuranSearchResult] = []
    var isSearching = false
    var locatorTab = 0
    var scrollCommand = 0
    var cloudStatus = "Local only"

    private(set) var archive = QuranStudyArchive()
    private(set) var progressByPage: [Int: PageProgress] = [:]
    private(set) var currentPage: QvpPage?
    private(set) var atlas: QvpAtlas?
    private(set) var source: QuranPageSource?

    let pageController = QvpCanvasController()
    let audio = RecitationAudioService()

    private var storage: QuranStorage?
    private var studyStore: QuranStudyStore?
    private var searchIndex: QuranSearchIndex?
    private var referenceAudio: ReferenceAudioProvider?
    private var cloudSync: ProductivityCloudSyncEngine?
    private var persistTask: Task<Void, Never>?
    private var activeRecordingFilename: String?
    private var activeCoverage: [QuranRangeAyah] = []
    private var tapSelectionHandle = 0
    private var mistakeHighlightHandles: [Int] = []
    private var pendingSelection: QuranSearchResult?
    private var routineRequest: RoutineActionRequest?

    init() {
        do {
            let pageSource = try QuranPageSource()
            source = pageSource
            atlas = try QvpAtlas(bytes: pageSource.atlasData())
            searchIndex = QuranSearchIndex(source: pageSource)

            let localStorage = try QuranStorage()
            storage = localStorage
            studyStore = QuranStudyStore(storage: localStorage)
            referenceAudio = ReferenceAudioProvider(storage: localStorage)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var surahs: [QvpAtlasSurah] { atlas?.surahs() ?? [] }
    var bookmarks: [QuranBookmark] { archive.bookmarks.filter { $0.archivedAt == nil }.sorted { $0.createdAt > $1.createdAt } }
    var notes: [AyahNote] { archive.notes.filter { $0.archivedAt == nil }.sorted { $0.updatedAt > $1.updatedAt } }
    var sessions: [RecitationSession] { archive.sessions.filter { $0.archivedAt == nil }.sorted { $0.createdAt > $1.createdAt } }
    var recentPositions: [RecentReadingPosition] { archive.recentPositions.sorted { $0.readAt > $1.readAt } }

    var selectedSession: RecitationSession? {
        guard let selectedSessionID else { return nil }
        return archive.sessions.first { $0.id == selectedSessionID }
    }

    var selectedAyah: AyahReference? { selection?.range.start.ayahReference }
    var effectiveRange: QuranTextRange? { revisionRange ?? selection?.range }
    var shouldMaskWords: Bool { recordingPhase == .recording || recordingPhase == .paused }
    var selectionHasMistake: Bool {
        guard let selected = selection, let session = selectedSession else { return false }
        return session.mistakeRanges.contains { $0.range.start <= selected.range.end && selected.range.start <= $0.range.end }
    }

    var selectionLabel: String {
        if let revisionRange { return revisionRange.citation }
        return selection?.citation ?? "Select words or an ayah"
    }

    var currentAyah: AyahReference? {
        selectedAyah ?? currentPage?.words.first.map { AyahReference(surah: $0.surah, ayah: $0.ayah) }
    }

    var currentSurah: QvpAtlasSurah? {
        currentAyah.flatMap { atlas?.surah($0.surah) }
    }

    var toolbarTitle: String {
        guard let ayah = currentAyah else { return "Page \(pageNumber)" }
        return "\(currentSurah?.latin ?? "Surah \(ayah.surah)") · \(ayah.ayah)"
    }

    var toolbarSubtitle: String {
        guard let ayah = currentAyah else { return "Page \(pageNumber) of 604" }
        let juz = atlas?.juzOf(ayah.surah, ayah.ayah)
        return "Page \(pageNumber)" + (juz.map { " · Juz \($0)" } ?? "")
    }

    var creditsText: String { source?.creditsText() ?? "" }

    var paperColor: UInt32 { isDarkMode ? 0x111412ff : 0xfffdf7ff }
    var inkColor: UInt32 { isDarkMode ? 0xf4f1e8ff : 0x171713ff }

    func prepare() async {
        guard !isPrepared, let source else { return }
        do {
            try source.validateBundle()
            if let studyStore {
                archive = try await studyStore.load()
            }
            pageNumber = min(max(archive.readingPage, 1), 604)
            refreshProgress()
            await loadPage()
            isPrepared = true
            await QuranRoutineProvider.publish(using: self)
            if studyStore != nil {
                makeCloudSyncIfAvailable()
                Task { [weak self] in
                    await self?.syncCloud()
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadPage() async {
        guard let source else { return }
        pageNumber = min(max(pageNumber, 1), 604)
        isLoadingPage = true
        pageLoadError = nil
        let requested = pageNumber
        defer {
            if requested == pageNumber {
                isLoadingPage = false
            }
        }
        do {
            let page = try QvpPage(bytes: source.pageData(requested))
            _ = page.attachWords(try source.wordsData(requested))
            guard requested == pageNumber else { return }
            currentPage = page
            tapSelectionHandle = 0
            mistakeHighlightHandles = []
            configure(page)
            pageController.page = page
            applyMaskIfNeeded()
            rebuildMistakeHighlights()
            if let pendingSelection, pendingSelection.page == requested {
                self.pendingSelection = nil
                selectAyah(pendingSelection.ayah, on: page, presentActions: false)
            }
            recordReadingPosition()
        } catch {
            guard requested == pageNumber else { return }
            pageLoadError = error.localizedDescription
        }
    }

    func movePage(by offset: Int) async {
        let next = min(max(pageNumber + offset, 1), 604)
        guard next != pageNumber else { return }
        pageNumber = next
        await loadPage()
    }

    func go(to page: Int, ayah: AyahReference? = nil) async {
        pageNumber = min(max(page, 1), 604)
        if let ayah {
            pendingSelection = QuranSearchResult(page: pageNumber, ayah: ayah, title: ayah.description, excerpt: "", matchingWordKeys: [])
        }
        await loadPage()
        showsLocator = false
        showsSearch = false
    }

    func go(toSurah surah: QvpAtlasSurah) async { await go(to: surah.page, ayah: AyahReference(surah: surah.number, ayah: 1)) }
    func go(toJuz juz: Int) async { if let item = atlas?.juz(juz) { await go(to: item.page, ayah: AyahReference(surah: item.surah, ayah: item.ayah)) } }

    func setDarkMode(_ dark: Bool) {
        guard dark != isDarkMode else { return }
        isDarkMode = dark
        if let page = currentPage {
            applyTheme(to: page)
            pageController.invalidate()
        }
    }

    func setRangeStart() {
        guard let value = selection?.range.start else { return }
        rangeStart = value
        rangeEnd = nil
        revisionRange = nil
    }

    func setRangeEnd() {
        guard let start = rangeStart, let end = selection?.range.end else { return }
        rangeEnd = end
        revisionRange = QuranTextRange(start: start, end: end)
    }

    func useSelectionAsRevisionRange() {
        guard let selected = selection else { return }
        rangeStart = selected.range.start
        rangeEnd = selected.range.end
        revisionRange = selected.range
    }

    func clearSelection() {
        pageController.clearSelection()
        if tapSelectionHandle != 0, let page = currentPage { page.removeHighlight(tapSelectionHandle) }
        tapSelectionHandle = 0
        selection = nil
        selectionText = ""
        pageController.invalidate()
    }

    func showActionsForSelection() {
        guard selection != nil else { return }
        showsAyahActions = true
    }

    func performSearch() async {
        guard let searchIndex else { return }
        isSearching = true
        do {
            let chapterResults = (atlas?.searchSurahs(searchQuery) ?? []).map {
                QuranSearchResult(page: $0.page, ayah: AyahReference(surah: $0.number, ayah: 1), title: "\($0.number). \($0.latin)", excerpt: $0.arabic, matchingWordKeys: [])
            }
            let ayahResults = try await searchIndex.search(searchQuery)
            var seen = Set<String>()
            searchResults = (chapterResults + ayahResults).filter {
                seen.insert("\($0.page):\($0.ayah.description)").inserted
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }

    func chooseSearchResult(_ result: QuranSearchResult) async {
        pendingSelection = result
        await go(to: result.page, ayah: result.ayah)
    }

    func startRecording() async {
        guard recordingPhase == .idle || recordingPhase == .completed else { return }
        guard let range = effectiveRange, let storage, let searchIndex else {
            errorMessage = "Select the words or ayahs you want to revise first."
            return
        }
        do {
            activeCoverage = try await searchIndex.ayahs(in: range)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let filename = "recitation-\(UUID().uuidString).m4a"
        guard await audio.beginRecording(at: storage.recordingURL(filename: filename)) else {
            errorMessage = audio.lastError
            return
        }
        activeRecordingFilename = filename
        selectedSessionID = nil
        recordingPhase = .recording
        applyMaskIfNeeded()
    }

    func toggleRecordingPause() {
        if recordingPhase == .recording {
            audio.pauseRecording()
            recordingPhase = .paused
        } else if recordingPhase == .paused {
            audio.resumeRecording()
            recordingPhase = .recording
        }
    }

    func stopRecording() {
        guard recordingPhase == .recording || recordingPhase == .paused,
              let filename = activeRecordingFilename,
              let range = effectiveRange else { return }
        let duration = audio.stopRecording()
        recordingPhase = .correction
        currentPage?.unmask()
        pageController.invalidate()

        let session = RecitationSession(
            range: range,
            rangeLabel: range.citation,
            ayahs: Array(Set(activeCoverage.map(\.reference))).sorted(),
            pageNumbers: Array(Set(activeCoverage.map(\.page))).sorted(),
            audioFilename: filename,
            originDeviceName: Self.deviceName,
            duration: duration
        )
        archive.sessions.insert(session, at: 0)
        selectedSessionID = session.id
        activeRecordingFilename = nil
        schedulePersistAndSync()
    }

    func togglePlayback(session: RecitationSession? = nil) {
        guard let storage else { return }
        let value = session ?? selectedSession
        guard let value else { return }
        selectedSessionID = value.id
        guard let filename = value.audioFilename,
              FileManager.default.fileExists(atPath: storage.recordingURL(filename: filename).path) else {
            errorMessage = "Audio remains on \(value.originDeviceName)."
            return
        }
        audio.togglePlayback(url: storage.recordingURL(filename: filename))
    }

    func listenToReference() async {
        guard let ayah = selectedAyah, let referenceAudio else { return }
        do {
            let url = try await referenceAudio.localAudio(for: ayah)
            audio.togglePlayback(url: url)
        } catch {
            errorMessage = "Reference audio needs a connection the first time it is played."
        }
    }

    func markSelectionAsMistake() {
        guard recordingPhase == .correction, let selected = selection,
              let sessionID = selectedSessionID,
              let index = archive.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        var ranges = archive.sessions[index].mistakeRanges
        ranges.append(QuranMistakeRange(range: selected.range))
        archive.sessions[index].mistakeRanges = Self.mergedMistakes(ranges)
        archive.sessions[index].updatedAt = .now
        rebuildMistakeHighlights()
        schedulePersistAndSync()
    }

    func removeMistakesIntersectingSelection() {
        guard recordingPhase == .correction, let selected = selection,
              let sessionID = selectedSessionID,
              let index = archive.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        archive.sessions[index].mistakeRanges.removeAll {
            $0.range.start <= selected.range.end && selected.range.start <= $0.range.end
        }
        archive.sessions[index].updatedAt = .now
        rebuildMistakeHighlights()
        schedulePersistAndSync()
    }

    func completeCorrection() {
        guard recordingPhase == .correction, let id = selectedSessionID,
              let index = archive.sessions.firstIndex(where: { $0.id == id }) else { return }
        let completedAt = Date.now
        archive.sessions[index].completedAt = completedAt
        archive.sessions[index].updatedAt = completedAt
        let mistakes = archive.sessions[index].mistakeRanges
        for value in activeCoverage {
            let count = mistakes.filter { Self.range($0.range, touches: value.reference) }.count
            archive.assessments.append(AyahAssessment(
                id: UUID(),
                sessionID: id,
                ayah: value.reference,
                page: value.page,
                mistakeCount: count,
                assessedAt: completedAt,
                updatedAt: completedAt
            ))
        }
        recordingPhase = .completed
        refreshProgress()
        schedulePersistAndSync()
        let request = routineRequest
        routineRequest = nil
        Task { [weak self] in
            if let request {
                await RoutineActionClient.shared.update(request, state: .completed, message: "Quran revision completed")
            }
            if let self { await QuranRoutineProvider.publish(using: self) }
        }
    }

    func resetRecitation() {
        if audio.isCapturing { _ = audio.stopRecording() }
        audio.resetPlayback()
        currentPage?.unmask()
        recordingPhase = .idle
        selectedSessionID = nil
        activeRecordingFilename = nil
        activeCoverage = []
        revisionRange = nil
        rangeStart = nil
        rangeEnd = nil
        clearSelection()
        if let request = routineRequest {
            routineRequest = nil
            Task {
                await RoutineActionClient.shared.update(request, state: .cancelled, message: "Quran revision cancelled")
            }
        }
    }

    func handleRoutineInvocation(_ url: URL) async {
        do {
            await handleRoutineAction(try await RoutineActionClient.shared.request(from: url))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func handleRoutineAction(_ request: RoutineActionRequest) async {
        guard request.providerID == QuranRoutineProvider.providerID, request.actionID == "recite-today" else { return }
        if !isPrepared { await prepare() }
        do {
            let configuredStart = request.configuration["rangeStart"].flatMap(QuranWordKey.init)
            let configuredEnd = request.configuration["rangeEnd"].flatMap(QuranWordKey.init)
            let target = try (configuredStart.flatMap { start in configuredEnd.map { QuranTextRange(start: start, end: $0) } }
                .map { ($0, Int(request.configuration["page"] ?? "")) }
                ?? { let value = try routineRevisionTarget(); return (value.range, Optional(value.page)) }())
            let range = target.0

            if recordingPhase != .idle && recordingPhase != .completed { resetRecitation() }
            revisionRange = range
            rangeStart = range.start
            rangeEnd = range.end
            routineRequest = request
            await RoutineActionClient.shared.update(request, state: .running, message: "Opening today's Quran revision")
            let page = target.1 ?? atlas?.pageOf(range.start.surah, range.start.ayah) ?? pageNumber
            await go(to: page, ayah: range.start.ayahReference)
            await startRecording()
            if recordingPhase != .recording {
                routineRequest = nil
                await RoutineActionClient.shared.update(request, state: .failed, message: errorMessage ?? "Recording could not start")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    #if os(macOS)
    func dockMenuItems() -> [RoutineDockMenuItem] {
        [RoutineDockMenuItem(providerID: QuranRoutineProvider.providerID, actionID: "recite-today")]
    }
    #endif

    func routineRevisionTarget() throws -> (range: QuranTextRange, page: Int, surahName: String, dateIdentifier: String) {
        guard let source else { throw CocoaError(.fileNoSuchFile) }
        let dateIdentifier = Self.localDateIdentifier()
        if archive.routineRevisionDate == dateIdentifier,
           let range = archive.routineRevisionRange,
           let page = archive.routineRevisionPage {
            return (range, page, atlas?.surah(range.start.surah)?.latin ?? "Quran", dateIdentifier)
        }

        let weakPage = progressByPage.values.filter { $0.rating == .weak }.map(\.page).min()
        let developingPage = progressByPage.values.filter { $0.rating == .developing }.map(\.page).min()
        let page = min(604, max(1, weakPage ?? developingPage ?? archive.readingPage))
        let quranPage = try QvpPage(bytes: source.pageData(page))
        _ = quranPage.attachWords(try source.wordsData(page))
        guard let first = quranPage.words.first, let last = quranPage.words.last else {
            throw CocoaError(.coderReadCorrupt)
        }
        let range = QuranTextRange(
            start: QuranWordKey(surah: first.surah, ayah: first.ayah, word: first.word),
            end: QuranWordKey(surah: last.surah, ayah: last.ayah, word: last.word)
        )
        archive.routineRevisionDate = dateIdentifier
        archive.routineRevisionRange = range
        archive.routineRevisionPage = page
        schedulePersistAndSync(shouldSync: false)
        return (range, page, atlas?.surah(first.surah)?.latin ?? "Quran", dateIdentifier)
    }

    func chooseSession(_ session: RecitationSession) async {
        selectedSessionID = session.id
        recordingPhase = session.completedAt == nil ? .correction : .completed
        if let range = session.range {
            revisionRange = range
            activeCoverage = (try? await searchIndex?.ayahs(in: range)) ?? []
        } else {
            activeCoverage = session.ayahs.map { reference in
                QuranRangeAyah(
                    reference: reference,
                    page: atlas?.pageOf(reference.surah, reference.ayah) ?? session.pageNumbers.first ?? 1
                )
            }
        }
        if let page = session.pageNumbers.first { await go(to: page, ayah: session.ayahs.first) }
        rebuildMistakeHighlights()
    }

    func toggleBookmark() {
        guard let ayah = selectedAyah else { return }
        if let index = archive.bookmarks.firstIndex(where: { $0.ayah == ayah && $0.archivedAt == nil }) {
            archive.bookmarks[index].archivedAt = .now
            archive.bookmarks[index].updatedAt = .now
        } else {
            archive.bookmarks.append(QuranBookmark(ayah: ayah, page: pageNumber, label: "\(currentSurah?.latin ?? "Surah \(ayah.surah)") \(ayah.ayah)"))
        }
        schedulePersistAndSync()
    }

    func beginNote() {
        guard let ayah = selectedAyah else { return }
        noteDraft = notes.first(where: { $0.ayah == ayah })?.body ?? ""
        showsAyahActions = false
        showsNoteEditor = true
    }

    func saveNote() {
        guard let ayah = selectedAyah else { return }
        let body = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = archive.notes.firstIndex(where: { $0.ayah == ayah && $0.archivedAt == nil }) {
            archive.notes[index].body = body
            archive.notes[index].updatedAt = .now
            if body.isEmpty { archive.notes[index].archivedAt = .now }
        } else if !body.isEmpty {
            archive.notes.append(AyahNote(ayah: ayah, body: body))
        }
        showsNoteEditor = false
        schedulePersistAndSync()
    }

    func copySelection() {
        guard !selectionText.isEmpty else { return }
#if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selectionText, forType: .string)
#else
        UIPasteboard.general.string = selectionText
#endif
    }

    func pageProgress(_ page: Int) -> PageProgress {
        progressByPage[page] ?? PageProgress(page: page, totalAyahs: references(on: page).count, assessedAyahs: 0, perfectAyahs: 0, latestMistakeCount: nil)
    }

    func stats(for period: RecitationStatsPeriod, now: Date = .now) -> RecitationStatsSnapshot {
        let start = startDate(for: period, now: now)
        let completed = sessions.filter { session in
            guard let date = session.completedAt else { return false }
            return start.map { date >= $0 } ?? true
        }
        let sessionIDs = Set(completed.map(\.id))
        let assessments = archive.assessments.filter { $0.archivedAt == nil && sessionIDs.contains($0.sessionID) }
        let perfect = assessments.filter(\.isPerfect).count
        let assessedPages = Set(assessments.map(\.page))
        let ratings = progressByPage.values.map(\.rating)
        return RecitationStatsSnapshot(
            period: period,
            sessions: completed.count,
            recordingTime: completed.reduce(0) { $0 + $1.duration },
            ayahsReviewed: assessments.count,
            pagesReviewed: assessedPages.count,
            accuracy: assessments.isEmpty ? 0 : Double(perfect) / Double(assessments.count),
            mistakeCount: completed.reduce(0) { $0 + $1.mistakeRanges.count },
            currentStreak: currentStreak(now: now),
            greenPages: ratings.filter { $0 == .strong }.count,
            yellowPages: ratings.filter { $0 == .developing }.count,
            redPages: ratings.filter { $0 == .weak }.count
        )
    }

    func syncCloud() async {
        guard let cloudSync, let studyStore else {
            cloudStatus = "Local only"
            return
        }
        do {
            cloudStatus = "Syncing"
            await cloudSync.queue(try await studyStore.cloudRecords(from: archive))
            try await cloudSync.synchronize()
            archive = try await studyStore.load()
            refreshProgress()
            cloudStatus = "Up to date"
        } catch {
            cloudStatus = "Local only"
        }
    }

    private func configure(_ page: QvpPage) {
        applyTheme(to: page)
        pageController.hostScrolls = true
        pageController.zoomEnabled = false
        pageController.padSide = 8
        pageController.padTop = 10
        pageController.padBottom = 10
        pageController.selectionEnabled = true
        pageController.selectionBand = QvpColor.withAlpha(Self.accent, 0.24)
        pageController.onWordTap = { [weak self, weak page] word, _ in
            guard let self, let page else { return }
            self.selectAyah(AyahReference(surah: word.surah, ayah: word.ayah), on: page, presentActions: false)
        }
        pageController.onDecorationTap = { [weak self, weak page] decoration, _ in
            guard let self, let page, decoration.surah > 0, decoration.ayah > 0 else { return }
            self.selectAyah(AyahReference(surah: decoration.surah, ayah: decoration.ayah), on: page, presentActions: true)
        }
        pageController.onSelectionChanged = { [weak self, weak page] words in
            guard let self, let page, !words.isEmpty else { return }
            self.updateSelection(words, on: page)
        }
        pageController.onDoubleTap = { [weak self, weak page] hit in
            guard let self, let page, let hit, hit.word >= 0 else { return }
            let word = page.words[hit.word]
            self.selectAyah(AyahReference(surah: word.surah, ayah: word.ayah), on: page, presentActions: true)
        }
        pageController.onEmptyTap = { [weak self] in self?.clearSelection() }
    }

    func selectAyahImmediately(at location: CGPoint) {
        guard let page = currentPage,
              let hit = page.hitTestView(Float(location.x), Float(location.y)),
              hit.word >= 0,
              page.words.indices.contains(hit.word) else { return }
        let word = page.words[hit.word]
        selectAyah(AyahReference(surah: word.surah, ayah: word.ayah), on: page, presentActions: false)
    }

    private func applyTheme(to page: QvpPage) {
        page.setDefaultColor(inkColor)
        _ = page.theme(QvpTheme(
            ink: inkColor,
            diacritics: inkColor,
            dots: inkColor,
            waqf: QvpColor.withAlpha(inkColor, 0.82),
            sifr: inkColor,
            ayahMark: inkColor,
            numeral: inkColor,
            headers: inkColor,
            transitionMs: 0
        ))
        pageController.paperColor = paperColor
    }

    private func selectAyah(_ ayah: AyahReference, on page: QvpPage, presentActions: Bool) {
        let indices = page.targetWords(Target.ayah(ayah.surah, ayah.ayah))
        selectWords(indices, on: page, presentActions: presentActions)
    }

    private func selectWords(_ indices: [Int], on page: QvpPage, presentActions: Bool) {
        guard let first = indices.min(), let last = indices.max() else { return }
        page.select(first, last)
        if tapSelectionHandle != 0 {
            _ = page.moveHighlight(tapSelectionHandle, Target.words(indices))
        } else {
            tapSelectionHandle = page.highlight(Target.words(indices), QvpHighlightStyle(mode: .band, band: QvpColor.withAlpha(Self.accent, 0.24), padX: 0.6, radius: 1.6, layer: QvpLayer.SELECTION))
        }
        updateSelection(indices, on: page)
        pageController.invalidate()
        if presentActions { showsAyahActions = true }
    }

    private func updateSelection(_ indices: [Int], on page: QvpPage) {
        let keys = indices.compactMap { index -> QuranWordKey? in
            guard page.words.indices.contains(index) else { return nil }
            let word = page.words[index]
            return QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word)
        }.sorted()
        guard let first = keys.first, let last = keys.last else { return }
        selection = ReaderSelection(
            range: QuranTextRange(start: first, end: last),
            wordKeys: keys,
            citation: page.citation(indices),
            selectedAt: .now
        )
        selectionText = page.text(Target.words(indices), form: .rasmUthmani) + " (\(page.citation(indices)))"
    }

    private func applyMaskIfNeeded() {
        guard let page = currentPage else { return }
        page.unmask()
        guard shouldMaskWords, let range = effectiveRange else {
            pageController.invalidate()
            return
        }
        let indices = page.words.compactMap { word -> Int? in
            let key = QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word)
            return range.contains(key) ? word.index : nil
        }
        if !indices.isEmpty {
            page.mask(Target.words(indices), .hide)
            page.maskTransition(120)
        }
        pageController.invalidate()
    }

    private func rebuildMistakeHighlights() {
        guard let page = currentPage else { return }
        for handle in mistakeHighlightHandles { _ = page.removeHighlight(handle) }
        mistakeHighlightHandles = []
        guard let session = selectedSession else { pageController.invalidate(); return }
        for mistake in session.mistakeRanges {
            let indices = page.words.compactMap { word -> Int? in
                let key = QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word)
                return mistake.range.contains(key) ? word.index : nil
            }
            guard !indices.isEmpty else { continue }
            let handle = page.highlight(Target.words(indices), QvpHighlightStyle(mode: .band, band: 0xe5484d42, padX: 0.7, radius: 1.6, layer: QvpLayer.HIGHLIGHT))
            mistakeHighlightHandles.append(handle)
        }
        pageController.invalidate()
    }

    private func recordReadingPosition() {
        guard let word = currentPage?.words.first else { return }
        let position = RecentReadingPosition(id: UUID(), page: pageNumber, ayah: AyahReference(surah: word.surah, ayah: word.ayah), readAt: .now)
        archive.readingPage = pageNumber
        archive.recentPositions.removeAll { $0.page == pageNumber }
        archive.recentPositions.insert(position, at: 0)
        archive.recentPositions = Array(archive.recentPositions.prefix(12))
        schedulePersistAndSync(shouldSync: false)
    }

    private func schedulePersistAndSync(shouldSync: Bool = true) {
        guard let studyStore else { return }
        let snapshot = archive
        let previous = persistTask
        persistTask = Task { [weak self] in
            _ = await previous?.result
            do { try await studyStore.save(snapshot) }
            catch { self?.errorMessage = error.localizedDescription }
            if shouldSync { await self?.syncCloud() }
        }
    }

    private func makeCloudSyncIfAvailable() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              cloudSync == nil, ProductivityCloudSyncEngine.isCloudKitAvailable,
              let storage, let studyStore else { return }
        cloudSync = ProductivityCloudSyncEngine(
            containerIdentifier: "iCloud.com.productivitysuite.quran",
            zoneName: "QuranStudy",
            stateURL: storage.cloudStateURL,
            onRemoteChanges: { records, deletions in
                try? await studyStore.applyCloudRecords(records, deletions: deletions)
            }
        )
    }

    private func refreshProgress() {
        progressByPage = Dictionary(uniqueKeysWithValues: (1...604).map { ($0, calculatePageProgress($0)) })
    }

    private func calculatePageProgress(_ page: Int) -> PageProgress {
        let pageAyahs = references(on: page)
        let activeAssessments = archive.assessments.filter { $0.archivedAt == nil && $0.page == page }
        var latest: [AyahReference: AyahAssessment] = [:]
        for assessment in activeAssessments where latest[assessment.ayah].map({ $0.assessedAt < assessment.assessedAt }) ?? true {
            latest[assessment.ayah] = assessment
        }
        let lastSession = sessions.filter { $0.pageNumbers.contains(page) && $0.completedAt != nil }.max { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
        return PageProgress(
            page: page,
            totalAyahs: pageAyahs.count,
            assessedAyahs: latest.count,
            perfectAyahs: latest.values.filter(\.isPerfect).count,
            latestMistakeCount: lastSession?.mistakeRanges.filter { mistake in pageAyahs.contains { Self.range(mistake.range, touches: $0) } }.count
        )
    }

    private func references(on page: Int) -> [AyahReference] {
        guard let range = atlas?.pageRange(page) else { return [] }
        var result: [AyahReference] = []
        var value = AyahReference(surah: range.first.0, ayah: range.first.1)
        let end = AyahReference(surah: range.last.0, ayah: range.last.1)
        while value <= end {
            result.append(value)
            let count = atlas?.surah(value.surah)?.ayahCount ?? value.ayah
            value = value.ayah < count
                ? AyahReference(surah: value.surah, ayah: value.ayah + 1)
                : AyahReference(surah: value.surah + 1, ayah: 1)
        }
        return result
    }

    private func startDate(for period: RecitationStatsPeriod, now: Date) -> Date? {
        let calendar = Calendar.current
        return switch period {
        case .day: calendar.startOfDay(for: now)
        case .week: calendar.dateInterval(of: .weekOfYear, for: now)?.start
        case .month: calendar.dateInterval(of: .month, for: now)?.start
        case .year: calendar.dateInterval(of: .year, for: now)?.start
        case .lifetime: nil
        }
    }

    private func currentStreak(now: Date) -> Int {
        let calendar = Calendar.current
        let days = Set(sessions.compactMap(\.completedAt).map { calendar.startOfDay(for: $0) })
        var cursor = calendar.startOfDay(for: now)
        if !days.contains(cursor), let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) { cursor = yesterday }
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    private static func range(_ range: QuranTextRange, touches ayah: AyahReference) -> Bool {
        range.start.ayahReference <= ayah && range.end.ayahReference >= ayah
    }

    private static func mergedMistakes(_ input: [QuranMistakeRange]) -> [QuranMistakeRange] {
        let sorted = input.sorted { $0.range.start < $1.range.start }
        var result: [QuranMistakeRange] = []
        for item in sorted {
            guard let last = result.last, last.overlaps(item) else {
                result.append(item)
                continue
            }
            result[result.count - 1] = QuranMistakeRange(
                id: last.id,
                range: QuranTextRange(start: min(last.range.start, item.range.start), end: max(last.range.end, item.range.end)),
                createdAt: min(last.createdAt, item.createdAt)
            )
        }
        return result
    }

    private static func localDateIdentifier(_ date: Date = .now) -> String {
        let values = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(values.year ?? 0)-\(values.month ?? 0)-\(values.day ?? 0)"
    }

    private static var deviceName: String {
#if os(macOS)
        Host.current().localizedName ?? "Mac"
#else
        UIDevice.current.name
#endif
    }
}
