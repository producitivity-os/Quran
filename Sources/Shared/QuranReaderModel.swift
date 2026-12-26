import Foundation
import Observation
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
    static let lightPaperColor: UInt32 = 0xfffdf7ff

    var pageNumber = 1
    var isLoadingPage = false
    var pageLoadError: String?
    var errorMessage: String?
    var isDarkMode = false
    var isPrepared = false

    var selection: ReaderSelection?
    var selectionText = ""
    var recordingPhase: RecordingPhase = .idle {
        didSet {
            if recordingPhase != .correction { correctionBrushTool = nil }
            updateSelectionGestureAvailability()
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = shouldMaskWords
            recordingActivity.update(phase: recordingPhase, elapsed: audio.recordingElapsed)
            #endif
        }
    }
    var selectedSessionID: UUID?
    var correctionBrushTool: CorrectionBrushTool? {
        didSet {
            if correctionBrushTool == nil { cancelCorrectionBrush() }
            updateSelectionGestureAvailability()
        }
    }
    var correctionAyahSelection: AyahReference?

    var showsLocator = false
    var showsSearch = false
    var showsProgress = false
    var showsAyahActions = false
    var showsHistory = false
    var showsCredits = false
    var showsSettings = false
    var noteDraft = ""
    var showsNoteEditor = false
    var searchQuery = ""
    var searchResults: [QuranSearchResult] = []
    var isSearching = false
    var locatorTab = 0
    var pageTurnRequest = 0
    private(set) var deviceSync: QuranDeviceSync?
    private(set) var isStartingRecording = false
    private(set) var isResolvingRecording = false

    private(set) var archive = QuranStudyArchive()
    private(set) var progressByPage: [Int: PageProgress] = [:]
    private(set) var currentPage: QvpPage?
    private(set) var atlas: QvpAtlas?
    private(set) var source: QuranPageSource?

    let pageController = QvpCanvasController()
    let audio = RecitationAudioService()
    #if os(iOS)
    private let recordingActivity = QuranRecordingActivity()
    #endif
    private var audioAvailabilityRevision = 0

    private var storage: QuranStorage?
    private var studyStore: QuranStudyStore?
    private var searchIndex: QuranSearchIndex?
    private var referenceAudio: ReferenceAudioProvider?
    private var persistTask: Task<Bool, Never>?
    private var activeRecordingFilename: String?
    private var activeStartingAyah: AyahReference?
    private var activeStartingPage: Int?
    private var committingRecordingID: UUID?
    private var selectionHighlightHandles: [Int] = []
    private var selectionAggregationBase: ReaderSelection?
    private var selectionDragIsActive = false
    #if os(iOS)
    private var selectionDragAnchor: Int?
    #endif
    #if os(macOS)
    private var selectionMouseUpMonitor: Any?
    #endif
    private var studyHighlightHandles: [Int] = []
    private var mistakeHighlightHandles: [Int] = []
    private var mistakeStyleHandles: [Int] = []
    private var brushPreviewStyleHandles: [Int] = []
    private var activeBrushGlyphs: Set<QuranGlyphKey> = []
    private var lastBrushPoint: CGPoint?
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
            deviceSync = QuranDeviceSync(storage: localStorage)
            #if os(iOS)
            audio.onRecordingInterrupted = { [weak self] in self?.stopRecording() }
            #endif

            #if os(macOS)
            selectionMouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                self?.selectionDragIsActive = false
                self?.selectionAggregationBase = nil
                return event
            }
            #endif
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var surahs: [QvpAtlasSurah] { atlas?.surahs() ?? [] }
    var bookmarks: [QuranBookmark] { archive.bookmarks.filter { $0.archivedAt == nil }.sorted { $0.createdAt > $1.createdAt } }
    var notes: [AyahNote] { archive.notes.filter { $0.archivedAt == nil }.sorted { $0.updatedAt > $1.updatedAt } }
    var sessions: [RecitationSession] { archive.sessions.filter { $0.archivedAt == nil }.sorted { $0.createdAt > $1.createdAt } }
    var archiveForSync: QuranStudyArchive {
        var snapshot = archive
        if let committingRecordingID { snapshot.sessions.removeAll { $0.id == committingRecordingID } }
        return snapshot
    }
    var recentPositions: [RecentReadingPosition] { archive.recentPositions.sorted { $0.readAt > $1.readAt } }

    var selectedSession: RecitationSession? {
        guard let selectedSessionID else { return nil }
        return archive.sessions.first { $0.id == selectedSessionID }
    }

    var selectedAyah: AyahReference? { selection?.range.start.ayahReference }
    var shouldMaskWords: Bool { recordingPhase == .recording || recordingPhase == .paused }
    var selectionHasMistake: Bool {
        guard let selected = selection, let session = selectedSession else { return false }
        return session.mistakeRanges.contains { $0.range.start <= selected.range.end && selected.range.start <= $0.range.end }
    }

    var selectedAyahs: [AyahReference] {
        let values = selection?.wordKeys.map(\.ayahReference) ?? []
        let unique = Array(Set(values)).sorted()
        return unique.isEmpty ? selectedAyah.map { [$0] } ?? [] : unique
    }

    var correctionAyahs: [AyahReference] { selectedSession?.ayahs.sorted() ?? [] }
    var ayahBoundaries: [AyahAudioBoundary] { selectedSession?.resolvedAyahBoundaries.sorted { $0.startTime < $1.startTime } ?? [] }
    var waveformPeaks: [Double] {
        let stored = selectedSession?.resolvedWaveformPeaks ?? []
        return stored.isEmpty ? audio.playbackWaveform : stored
    }
    var currentPlaybackAyah: AyahReference? {
        ayahBoundaries.last(where: { $0.startTime <= audio.playbackTime + 0.001 })?.ayah
            ?? correctionAyahs.first
    }
    var displayedCorrectionAyah: AyahReference? {
        audio.isPlaying ? currentPlaybackAyah : (correctionAyahSelection ?? currentPlaybackAyah)
    }
    var nextReviewAyah: AyahReference? {
        guard recordingPhase == .correction, let session = selectedSession else { return nil }
        if session.startingAyah != nil {
            guard let last = ayahBoundaries.last else { return session.startingAyah }
            return ayah(after: last.ayah)
        }
        return correctionAyahs.dropFirst(ayahBoundaries.count).first
    }
    var canCompleteCorrection: Bool {
        guard recordingPhase == .correction, let session = selectedSession,
              hasRecordingAudio(session), !ayahBoundaries.isEmpty else { return false }
        return session.startingAyah != nil || ayahBoundaries.map(\.ayah) == session.ayahs.sorted()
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

    var paperColor: UInt32 { isDarkMode ? 0x111412ff : Self.lightPaperColor }
    var inkColor: UInt32 { isDarkMode ? 0xf4f1e8ff : 0x171713ff }

    func selectionHasMarker(_ kind: AyahMarkerKind) -> Bool {
        let ayahs = selectedAyahs
        return !ayahs.isEmpty && ayahs.allSatisfy { ayah in
            archive.ayahMarkers.contains { $0.ayah == ayah && $0.kind == kind && $0.archivedAt == nil }
        }
    }

    func toggleMarker(_ kind: AyahMarkerKind) {
        let ayahs = selectedAyahs
        guard !ayahs.isEmpty else { return }
        let removing = selectionHasMarker(kind)
        let now = Date.now
        for ayah in ayahs {
            if let index = archive.ayahMarkers.firstIndex(where: { $0.ayah == ayah && $0.kind == kind }) {
                guard (archive.ayahMarkers[index].archivedAt == nil) == removing else { continue }
                archive.ayahMarkers[index].updatedAt = now
                archive.ayahMarkers[index].archivedAt = removing ? now : nil
            } else if !removing {
                archive.ayahMarkers.append(AyahMarker(ayah: ayah, kind: kind))
            }
        }
        rebuildStudyHighlights()
        schedulePersistAndSync()
    }

    func prepare() async {
        guard !isPrepared, let source else { return }
        do {
            try source.validateBundle()
            if let studyStore {
                archive = try await studyStore.load()
                archive.version = 4
            }
            #if os(iOS)
            if archive.pendingRecording != nil { recordingPhase = .awaitingSave }
            #endif
            pageNumber = min(max(archive.readingPage, 1), 604)
            refreshProgress()
            await loadPage(recordPosition: false)
            isPrepared = true
            deviceSync?.start(model: self)
            #if os(iOS)
            await recordingActivity.clearPreviousActivities()
            #endif
            await QuranRoutineProvider.publish(using: self)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadPage(recordPosition: Bool = true) async {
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
            let page = try readPage(requested, from: source)
            guard requested == pageNumber else { return }
            currentPage = page
            selectionHighlightHandles = []
            studyHighlightHandles = []
            mistakeHighlightHandles = []
            mistakeStyleHandles = []
            brushPreviewStyleHandles = []
            activeBrushGlyphs = []
            lastBrushPoint = nil
            selection = nil
            selectionText = ""
            selectionAggregationBase = nil
            selectionDragIsActive = false
            #if os(iOS)
            selectionDragAnchor = nil
            #endif
            configure(page)
            pageController.page = page
            rebuildStudyHighlights()
            rebuildMistakeHighlights()
            if let pendingSelection, pendingSelection.page == requested {
                self.pendingSelection = nil
                selectAyah(pendingSelection.ayah, on: page, presentActions: false)
            }
            if recordPosition && recordingPhase != .correction && recordingPhase != .completed {
                recordReadingPosition()
            }
        } catch {
            guard requested == pageNumber else { return }
            currentPage = nil
            pageController.page = nil
            selection = nil
            selectionText = ""
            pageLoadError = error.localizedDescription
        }
    }

    private func readPage(_ number: Int, from source: QuranPageSource) throws -> QvpPage {
        let page = try QvpPage(bytes: source.pageData(number))
        _ = page.attachWords(try source.wordsData(number))
        return page
    }

    #if os(iOS)
    func pagePreview(_ number: Int) -> QvpCanvasController? {
        guard let source, let page = try? readPage(number, from: source) else { return nil }
        let controller = QvpCanvasController()
        configureCanvas(controller)
        applyTheme(to: page)
        controller.paperColor = paperColor
        controller.selectionEnabled = false
        controller.page = page
        return controller
    }
    #endif

    func movePage(by offset: Int) async {
        await movePage(to: pageNumber + offset)
    }

    func movePage(to page: Int) async {
        let next = min(max(page, 1), 604)
        guard next != pageNumber else { return }
        pageNumber = next
        await loadPage()
    }

    func requestPageMove(by offset: Int) {
        guard offset != 0 else { return }
        let next = min(max(pageNumber + offset, 1), 604)
        guard next != pageNumber else { return }
        pageTurnRequest += offset > 0 ? 1 : -1
    }

    func moveSurah(by offset: Int) async {
        guard offset != 0, !surahs.isEmpty else { return }
        let currentNumber = currentPage?.words.first?.surah ?? currentAyah?.surah ?? 1
        let currentIndex = surahs.firstIndex(where: { $0.number == currentNumber }) ?? 0
        let targetIndex = min(max(currentIndex + offset, 0), surahs.count - 1)
        guard targetIndex != currentIndex else { return }
        await go(toSurah: surahs[targetIndex])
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
            pageController.paperColor = paperColor
            pageController.invalidate()
        }
    }

    func clearSelection() {
        pageController.clearSelection()
        if let page = currentPage {
            for handle in selectionHighlightHandles { page.removeHighlight(handle) }
        }
        selectionHighlightHandles = []
        selection = nil
        selectionText = ""
        selectionAggregationBase = nil
        selectionDragIsActive = false
        #if os(iOS)
        selectionDragAnchor = nil
        #endif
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
        #if os(iOS)
        guard recordingPhase == .idle, !isStartingRecording, let storage else { return }
        guard let start = selectedAyah else {
            errorMessage = "Tap the ayah you want to start with."
            return
        }
        isStartingRecording = true
        defer { isStartingRecording = false }
        let startingPage = pageNumber
        let filename = "recitation-\(UUID().uuidString).m4a"
        let url = storage.recordingURL(filename: filename)
        guard await audio.beginRecording(at: url) else {
            try? FileManager.default.removeItem(at: url)
            errorMessage = audio.lastError ?? "Recording could not start."
            return
        }
        activeStartingAyah = start
        activeStartingPage = startingPage
        activeRecordingFilename = filename
        selectedSessionID = nil
        recordingPhase = .recording
        clearSelection()
        #endif
    }

    func toggleRecordingPause() {
        if recordingPhase == .recording {
            audio.pauseRecording()
            if audio.isPaused { recordingPhase = .paused }
        } else if recordingPhase == .paused {
            audio.resumeRecording()
            if audio.isRecording { recordingPhase = .recording }
        }
    }

    func stopRecording() {
        guard shouldMaskWords, let filename = activeRecordingFilename,
              let start = activeStartingAyah, let page = activeStartingPage else { return }
        #if os(iOS)
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Save Quran recording draft") {
            if backgroundTask != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTask)
                backgroundTask = .invalid
            }
        }
        #endif
        let duration = audio.stopRecording()
        archive.pendingRecording = RecitationSession(
            range: nil,
            startingAyah: start,
            rangeLabel: "From \(start.description)",
            ayahs: [start],
            pageNumbers: [page],
            audioFilename: filename,
            originDeviceName: Self.deviceName,
            duration: duration,
            ayahBoundaries: [AyahAudioBoundary(ayah: start, startTime: 0)]
        )
        activeRecordingFilename = nil
        activeStartingAyah = nil
        activeStartingPage = nil
        recordingPhase = .awaitingSave
        let persisted = schedulePersistAndSync(shouldSync: false)
        #if os(iOS)
        Task {
            _ = await persisted?.value
            if backgroundTask != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTask)
                backgroundTask = .invalid
            }
        }
        #endif
    }

    func finishRecording(save: Bool) async {
        guard recordingPhase == .awaitingSave, !isResolvingRecording,
              var draft = archive.pendingRecording else { return }
        if save && (draft.duration <= 0 || !hasRecordingAudio(draft)) {
            errorMessage = "This recording has no audio to save."
            return
        }
        if !save, let filename = draft.audioFilename, let url = storage?.syncRecordingURL(filename: filename),
           FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }
        isResolvingRecording = true
        defer {
            isResolvingRecording = false
            committingRecordingID = nil
        }
        archive.pendingRecording = nil
        if save {
            committingRecordingID = draft.id
            draft.updatedAt = .now
            archive.sessions.insert(draft, at: 0)
        }
        guard let persisted = schedulePersistAndSync(shouldSync: false),
              await persisted.value else {
            archive.sessions.removeAll { $0.id == draft.id }
            archive.pendingRecording = draft
            return
        }
        recordingPhase = .idle
        committingRecordingID = nil
        if let request = routineRequest {
            routineRequest = nil
            await RoutineActionClient.shared.update(
                request, state: save ? .completed : .cancelled,
                message: save ? "Recitation saved for Mac review" : "Recitation discarded"
            )
        }
        if save {
            await QuranRoutineProvider.publish(using: self)
            await deviceSync?.synchronize()
        }
    }

    func hasRecordingAudio(_ session: RecitationSession) -> Bool {
        _ = audioAvailabilityRevision
        guard let storage, let filename = session.audioFilename,
              let url = storage.syncRecordingURL(filename: filename) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func togglePlayback(session: RecitationSession? = nil) {
        #if os(macOS)
        guard let storage else { return }
        let value = session ?? selectedSession
        guard let value else { return }
        selectedSessionID = value.id
        guard hasRecordingAudio(value), let filename = value.audioFilename else {
            errorMessage = "Sync with \(value.originDeviceName) to download this recording."
            return
        }
        audio.togglePlayback(url: storage.recordingURL(filename: filename))
        #endif
    }

    func prepareSelectedSessionAudio() async {
        guard let storage, let session = selectedSession, let filename = session.audioFilename else { return }
        let url = storage.recordingURL(filename: filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        await audio.preparePlayback(url: url, cachedWaveform: session.resolvedWaveformPeaks)
        guard selectedSessionID == session.id, audio.playbackURL == url, !audio.playbackWaveform.isEmpty,
              let index = archive.sessions.firstIndex(where: { $0.id == session.id }),
              archive.sessions[index].resolvedWaveformPeaks.isEmpty else { return }
        archive.sessions[index].waveformPeaks = audio.playbackWaveform
        archive.sessions[index].updatedAt = .now
        schedulePersistAndSync()
    }

    func seekPlayback(to time: TimeInterval) {
        audio.seek(to: time)
        correctionAyahSelection = currentPlaybackAyah
    }

    func selectCorrectionAyah(_ ayah: AyahReference) {
        guard correctionAyahs.contains(ayah) else { return }
        correctionAyahSelection = ayah
        if let boundary = ayahBoundaries.first(where: { $0.ayah == ayah }) {
            audio.seek(to: boundary.startTime)
        }
        showReviewAyah(ayah)
    }

    func moveCorrectionAyah(by offset: Int) {
        guard !correctionAyahs.isEmpty else { return }
        let current = displayedCorrectionAyah ?? correctionAyahs[0]
        let index = correctionAyahs.firstIndex(of: current) ?? 0
        selectCorrectionAyah(correctionAyahs[min(max(index + offset, 0), correctionAyahs.count - 1)])
    }

    func toggleCorrectionBrush(_ tool: CorrectionBrushTool) {
        correctionBrushTool = correctionBrushTool == tool ? nil : tool
    }

    func addAyahStartMarker() {
        guard recordingPhase == .correction, let sessionID = selectedSessionID,
              let nextAyah = nextReviewAyah, let session = selectedSession, hasRecordingAudio(session),
              let filename = session.audioFilename, audio.playbackURL == storage?.recordingURL(filename: filename),
              let index = archive.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        var boundaries = ayahBoundaries
        let timestamp = boundaries.isEmpty ? 0 : audio.playbackTime
        guard timestamp >= (boundaries.last.map { $0.startTime + 0.01 } ?? 0),
              timestamp <= session.duration - 0.01 else {
            errorMessage = "Move playback past the previous ayah before marking the next one."
            return
        }
        boundaries.append(AyahAudioBoundary(ayah: nextAyah, startTime: timestamp))
        storeBoundaries(boundaries, sessionIndex: index)
        correctionAyahSelection = nextAyah
        showReviewAyah(nextAyah)
    }

    func removeLastAyahStartMarker() {
        guard recordingPhase == .correction, ayahBoundaries.count > 1, let sessionID = selectedSessionID,
              let index = archive.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        let boundaries = Array(ayahBoundaries.dropLast())
        storeBoundaries(boundaries, sessionIndex: index)
        correctionAyahSelection = boundaries.last?.ayah
    }

    private func storeBoundaries(_ boundaries: [AyahAudioBoundary], sessionIndex index: Int) {
        archive.sessions[index].ayahBoundaries = boundaries
        if archive.sessions[index].startingAyah != nil {
            let ayahs = boundaries.map(\.ayah)
            archive.sessions[index].ayahs = ayahs
            archive.sessions[index].pageNumbers = Array(Set(ayahs.compactMap {
                atlas?.pageOf($0.surah, $0.ayah)
            })).sorted()
        }
        archive.sessions[index].updatedAt = .now
        schedulePersistAndSync()
    }

    private func ayah(after reference: AyahReference) -> AyahReference? {
        guard let chapter = atlas?.surah(reference.surah) else { return nil }
        if reference.ayah < chapter.ayahCount {
            return AyahReference(surah: reference.surah, ayah: reference.ayah + 1)
        }
        guard let next = atlas?.surah(reference.surah + 1) else { return nil }
        return AyahReference(surah: next.number, ayah: 1)
    }

    private func showReviewAyah(_ ayah: AyahReference) {
        guard let page = atlas?.pageOf(ayah.surah, ayah.ayah) else { return }
        if page == pageNumber, let currentPage {
            let words = currentPage.targetWords(.ayah(ayah.surah, ayah.ayah))
            selectWords(words, on: currentPage, presentActions: false, aggregate: false)
        } else {
            Task { await go(to: page, ayah: ayah) }
        }
    }

    func beginAyahBoundaryEdit(_ ayah: AyahReference) {
        audio.pausePlayback()
        correctionAyahSelection = ayah
    }

    func moveAyahBoundary(_ ayah: AyahReference, to proposedTime: TimeInterval) {
        guard recordingPhase == .correction, let sessionID = selectedSessionID,
              let sessionIndex = archive.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        var boundaries = archive.sessions[sessionIndex].resolvedAyahBoundaries.sorted { $0.startTime < $1.startTime }
        guard let boundaryIndex = boundaries.firstIndex(where: { $0.ayah == ayah }), boundaryIndex > 0 else { return }
        let lower = boundaries[boundaryIndex - 1].startTime + 0.01
        let upper = boundaryIndex + 1 < boundaries.count
            ? boundaries[boundaryIndex + 1].startTime - 0.01
            : archive.sessions[sessionIndex].duration - 0.01
        guard upper >= lower else { return }
        let value = min(max(proposedTime, lower), upper)
        boundaries[boundaryIndex].startTime = value
        archive.sessions[sessionIndex].ayahBoundaries = boundaries
        archive.sessions[sessionIndex].updatedAt = .now
        audio.seek(to: value)
    }

    func finishAyahBoundaryEdit() {
        schedulePersistAndSync()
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

    func updateCorrectionBrush(at point: CGPoint) {
        guard recordingPhase == .correction, currentPage != nil else { return }
        if lastBrushPoint == nil {
            activeBrushGlyphs = []
            removeBrushPreviewStyles()
        }
        let start = lastBrushPoint ?? point
        let distance = hypot(point.x - start.x, point.y - start.y)
        let steps = max(1, Int(ceil(distance / 3)))
        for step in 0...steps {
            let fraction = CGFloat(step) / CGFloat(steps)
            collectBrushGlyph(at: CGPoint(
                x: start.x + (point.x - start.x) * fraction,
                y: start.y + (point.y - start.y) * fraction
            ))
        }
        lastBrushPoint = point
        pageController.invalidate()
    }

    func endCorrectionBrush() {
        guard recordingPhase == .correction, !activeBrushGlyphs.isEmpty,
              let correctionBrushTool,
              let sessionID = selectedSessionID,
              let index = archive.sessions.firstIndex(where: { $0.id == sessionID }) else {
            cancelCorrectionBrush()
            return
        }
        let glyphs = activeBrushGlyphs.sorted()
        if correctionBrushTool == .mark {
            guard let first = glyphs.first?.word, let last = glyphs.last?.word else {
                cancelCorrectionBrush()
                return
            }
            archive.sessions[index].mistakeRanges.append(QuranMistakeRange(
                range: QuranTextRange(start: first, end: last),
                glyphs: glyphs
            ))
        } else {
            erase(glyphs: Set(glyphs), fromSessionAt: index)
        }
        archive.sessions[index].updatedAt = .now
        cancelCorrectionBrush(rebuild: true)
        schedulePersistAndSync()
    }

    func cancelCorrectionBrush() {
        cancelCorrectionBrush(rebuild: true)
    }

    func completeCorrection() {
        guard recordingPhase == .correction, let id = selectedSessionID,
              let index = archive.sessions.firstIndex(where: { $0.id == id }) else { return }
        guard canCompleteCorrection else {
            errorMessage = "Mark the start of every ayah before completing correction."
            return
        }
        let completedAt = Date.now
        archive.sessions[index].completedAt = completedAt
        archive.sessions[index].updatedAt = completedAt
        let mistakes = archive.sessions[index].mistakeRanges
        for ayah in archive.sessions[index].ayahs {
            guard let page = atlas?.pageOf(ayah.surah, ayah.ayah) else { continue }
            let count = mistakes.filter { Self.range($0.range, touches: ayah) }.count
            archive.assessments.append(AyahAssessment(
                id: UUID(),
                sessionID: id,
                ayah: ayah,
                page: page,
                mistakeCount: count,
                assessedAt: completedAt,
                updatedAt: completedAt
            ))
        }
        recordingPhase = .completed
        refreshProgress()
        schedulePersistAndSync()
        Task { [weak self] in
            if let self { await QuranRoutineProvider.publish(using: self) }
        }
    }

    func resetRecitation() {
        guard !shouldMaskWords && recordingPhase != .awaitingSave else { return }
        audio.resetPlayback()
        cancelCorrectionBrush(rebuild: false)
        currentPage?.unmask()
        recordingPhase = .idle
        selectedSessionID = nil
        correctionAyahSelection = nil
        clearSelection()
        rebuildMistakeHighlights()
        if let request = routineRequest {
            routineRequest = nil
            Task {
                await RoutineActionClient.shared.update(request, state: .cancelled, message: "Quran revision cancelled")
            }
        }
    }

    func handleRoutineInvocation(_ url: URL) async {
        if url.host == "recording" { return }
        do {
            await handleRoutineAction(try await RoutineActionClient.shared.request(from: url))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func handleRoutineAction(_ request: RoutineActionRequest) async {
        guard request.providerID == QuranRoutineProvider.providerID, request.actionID == "recite-today" else { return }
        if !isPrepared { await prepare() }
        #if os(macOS)
        showsHistory = true
        await RoutineActionClient.shared.update(request, state: .cancelled, message: "Record on your iPhone, then review the synced recitation here")
        #else
        guard recordingPhase == .idle, !isStartingRecording else {
            await RoutineActionClient.shared.update(request, state: .failed, message: "Finish the active recitation first")
            return
        }
        do {
            let target = try routineRevisionTarget()
            let start = request.configuration["rangeStart"].flatMap(QuranWordKey.init)?.ayahReference
                ?? target.range.start.ayahReference
            let page = Int(request.configuration["page"] ?? "") ?? atlas?.pageOf(start.surah, start.ayah) ?? target.page
            routineRequest = request
            await RoutineActionClient.shared.update(request, state: .running, message: "Opening today's Quran revision")
            await go(to: page, ayah: start)
            await startRecording()
            if recordingPhase != .recording {
                routineRequest = nil
                await RoutineActionClient.shared.update(request, state: .failed, message: errorMessage ?? "Recording could not start")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        #endif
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
        #if os(macOS)
        guard hasRecordingAudio(session) else { return }
        audio.resetPlayback()
        selectedSessionID = session.id
        recordingPhase = session.completedAt == nil ? .correction : .completed
        if session.completedAt == nil, session.resolvedAyahBoundaries.isEmpty,
           let index = archive.sessions.firstIndex(where: { $0.id == session.id }),
           let first = session.ayahs.sorted().first {
            archive.sessions[index].ayahBoundaries = [AyahAudioBoundary(ayah: first, startTime: 0)]
            archive.sessions[index].updatedAt = .now
            schedulePersistAndSync()
        }
        correctionAyahSelection = session.ayahs.sorted().first
        if let page = session.pageNumbers.first {
            await go(to: page, ayah: session.startingAyah ?? session.ayahs.first)
        }
        rebuildMistakeHighlights()
        await prepareSelectedSessionAudio()
        #endif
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

    func applySyncedStudy(_ snapshot: QuranSyncSnapshot) async {
        guard snapshot.merge(into: &archive) else { return }
        refreshProgress()
        rebuildStudyHighlights()
        rebuildMistakeHighlights()
        if let persisted = schedulePersistAndSync(shouldSync: false) {
            _ = await persisted.value
        }
    }

    func syncedRecordingArrived(_ session: RecitationSession) async {
        if !archive.sessions.contains(where: { $0.id == session.id }) {
            archive.sessions.append(session)
            refreshProgress()
            schedulePersistAndSync(shouldSync: false)
        }
        audioAvailabilityRevision &+= 1
    }

    private func configure(_ page: QvpPage) {
        applyTheme(to: page)
        pageController.paperColor = paperColor
        configureCanvas(pageController)
        updateSelectionGestureAvailability()
        // The model paints the single canonical selection. Keeping the engine's temporary
        // drag band transparent prevents tap and drag selections from stacking visually.
        pageController.selectionBand = 0x00000000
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
            self.replaceOrAggregateSelection(words, on: page)
        }
        pageController.onDoubleTap = { [weak self, weak page] hit in
            guard let self, let page, let hit, hit.word >= 0 else { return }
            let word = page.words[hit.word]
            self.selectAyah(AyahReference(surah: word.surah, ayah: word.ayah), on: page, presentActions: true)
        }
        pageController.onEmptyTap = { [weak self] in self?.clearSelection() }
    }

    private func configureCanvas(_ controller: QvpCanvasController) {
        controller.hostScrolls = true
        controller.zoomEnabled = false
        controller.padSide = 8
        controller.padTop = 10
        controller.padBottom = 10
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
    }

    private func updateSelectionGestureAvailability() {
        #if os(iOS)
        // The engine's SwiftUI long-press + sequenced-drag gesture never fails on movement
        // and would compete with the page curl pan. The iOS page host installs a UIKit
        // long-press and drives selection through the model instead; keep the SwiftUI
        // gesture detached.
        pageController.selectionEnabled = false
        #else
        pageController.selectionEnabled = !shouldMaskWords && (recordingPhase != .correction || correctionBrushTool == nil)
        #endif
    }

    #if os(iOS)
    var isSelectionGestureEnabled: Bool {
        !shouldMaskWords && (recordingPhase != .correction || correctionBrushTool == nil)
    }

    func canBeginSelection(atViewPoint point: CGPoint) -> Bool {
        guard isSelectionGestureEnabled, let page = currentPage,
              let hit = hitTestViewPoint(point, options: pageController.hitOptions),
              hit.word >= 0, page.words.indices.contains(hit.word) else { return false }
        return true
    }

    func beginSelection(atViewPoint point: CGPoint) -> Bool {
        guard isSelectionGestureEnabled, let page = currentPage,
              let hit = hitTestViewPoint(point, options: pageController.hitOptions),
              hit.word >= 0, page.words.indices.contains(hit.word) else { return false }
        selectionDragAnchor = hit.word
        applyDraggedSelection(anchor: hit.word, focus: hit.word, on: page)
        return true
    }

    func updateSelectionDrag(atViewPoint point: CGPoint) {
        guard let anchor = selectionDragAnchor, let page = currentPage,
              let hit = hitTestViewPoint(point, options: QvpHitOptions()),
              hit.word >= 0, page.words.indices.contains(hit.word) else { return }
        applyDraggedSelection(anchor: anchor, focus: hit.word, on: page)
    }

    func endSelectionDrag() {
        selectionDragAnchor = nil
    }

    private func hitTestViewPoint(_ point: CGPoint, options: QvpHitOptions) -> QvpHit? {
        guard let page = currentPage else { return nil }
        let scale = pageController.viewScale
        let x = (point.x - pageController.viewOx) / scale
        let y = (point.y - pageController.viewOy) / scale
        return page.hitTestView(Float(x), Float(y), options)
    }

    private func applyDraggedSelection(anchor: Int, focus: Int, on page: QvpPage) {
        page.select(anchor, focus)
        let indices = page.selection()
        guard !indices.isEmpty else { return }
        selectionAggregationBase = nil
        selectionDragIsActive = false
        paintSelection(indices, on: page)
        updateSelection(indices, on: page)
        pageController.invalidate()
    }
    #endif

    private func selectAyah(_ ayah: AyahReference, on page: QvpPage, presentActions: Bool) {
        let indices = page.targetWords(Target.ayah(ayah.surah, ayah.ayah))
        selectWords(indices, on: page, presentActions: presentActions)
    }

    private func selectWords(_ indices: [Int], on page: QvpPage, presentActions: Bool, aggregate: Bool? = nil) {
        let aggregate = aggregate ?? shouldAggregateSelection
        selectionAggregationBase = nil
        selectionDragIsActive = false
        let selectedIndices = combinedSelectionIndices(
            with: indices,
            on: page,
            base: aggregate ? selection : nil
        )
        guard let first = selectedIndices.min(), let last = selectedIndices.max() else { return }
        pageController.clearSelection()
        page.select(first, last)
        paintSelection(selectedIndices, on: page)
        updateSelection(selectedIndices, on: page)
        pageController.invalidate()
        if presentActions { showsAyahActions = true }
    }

    private func replaceOrAggregateSelection(_ indices: [Int], on page: QvpPage) {
        let aggregate = shouldAggregateSelection
        // Qvp begins every long-press drag with its anchor word, so this captures a stable
        // pre-gesture base. Dragging back over words can then shrink the new portion without
        // retaining stale intermediate ranges.
        if !selectionDragIsActive {
            selectionAggregationBase = aggregate ? selection : nil
            selectionDragIsActive = true
        }
        let selectedIndices = combinedSelectionIndices(
            with: indices,
            on: page,
            base: aggregate ? selectionAggregationBase : nil
        )
        guard !selectedIndices.isEmpty else { return }
        paintSelection(selectedIndices, on: page)
        updateSelection(selectedIndices, on: page)
        pageController.invalidate()
    }

    private func combinedSelectionIndices(with indices: [Int], on page: QvpPage, base: ReaderSelection?) -> [Int] {
        let valid = Set(indices.filter { page.words.indices.contains($0) })
        guard let base else { return valid.sorted() }
        let existingKeys = Set(base.wordKeys)
        let existing = page.words.compactMap { word -> Int? in
            let key = QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word)
            return existingKeys.contains(key) ? word.index : nil
        }
        return valid.union(existing).sorted()
    }

    private func paintSelection(_ indices: [Int], on page: QvpPage) {
        // Qvp draws one band per line in each highlight. Separate disjoint runs so
        // extending a selection on Mac doesn't paint over the words between them.
        var runs: [[Int]] = []
        for index in indices {
            if let last = runs.last?.last, index == last + 1 {
                runs[runs.count - 1].append(index)
            } else {
                runs.append([index])
            }
        }
        while selectionHighlightHandles.count > runs.count {
            page.removeHighlight(selectionHighlightHandles.removeLast())
        }
        for (position, run) in runs.enumerated() {
            let target = Target.words(run)
            if selectionHighlightHandles.indices.contains(position) {
                page.moveHighlight(selectionHighlightHandles[position], target)
            } else {
                let style = QvpHighlightStyle(
                    mode: .both, ink: 0xffffffff, band: 0x00683cff,
                    padX: 2.5, radius: 4.5, seam: 0, layer: QvpLayer.SELECTION
                )
                selectionHighlightHandles.append(page.highlight(target, style))
            }
        }
    }

    private var shouldAggregateSelection: Bool {
        #if os(macOS)
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        return flags.contains(.shift) || flags.contains(.command)
        #else
        return false
        #endif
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

    private func collectBrushGlyph(at point: CGPoint) {
        guard let page = currentPage,
              let hit = page.hitTestExactView(Float(point.x), Float(point.y)),
              hit.word >= 0, hit.path >= 0,
              page.words.indices.contains(hit.word) else { return }
        let word = page.words[hit.word]
        let offset = hit.path - word.firstPath
        guard offset >= 0, offset < word.nPaths else { return }
        let glyph = QuranGlyphKey(
            word: QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word),
            pathOffset: offset
        )
        guard activeBrushGlyphs.insert(glyph).inserted else { return }
        let color: UInt32 = correctionBrushTool == .mark ? 0xe5484dff : 0xf59e0bff
        brushPreviewStyleHandles.append(page.style(.path(hit.path), color, layer: QvpLayer.TOP))
    }

    private func erase(glyphs erased: Set<QuranGlyphKey>, fromSessionAt sessionIndex: Int) {
        guard let page = currentPage else { return }
        archive.sessions[sessionIndex].mistakeRanges = archive.sessions[sessionIndex].mistakeRanges.compactMap { mark in
            var existing: Set<QuranGlyphKey>
            if let stored = mark.glyphs, !stored.isEmpty {
                existing = Set(stored)
            } else {
                existing = Set(page.words.flatMap { word -> [QuranGlyphKey] in
                    let key = QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word)
                    guard mark.range.contains(key) else { return [] }
                    return (0..<word.nPaths).map { QuranGlyphKey(word: key, pathOffset: $0) }
                })
            }
            existing.subtract(erased)
            guard let first = existing.min(), let last = existing.max() else { return nil }
            var updated = mark
            updated.glyphs = existing.sorted()
            updated.range = QuranTextRange(start: first.word, end: last.word)
            return updated
        }
    }

    private func removeBrushPreviewStyles() {
        guard let page = currentPage else {
            brushPreviewStyleHandles = []
            return
        }
        for handle in brushPreviewStyleHandles { _ = page.removeStyle(handle) }
        brushPreviewStyleHandles = []
    }

    private func cancelCorrectionBrush(rebuild: Bool) {
        removeBrushPreviewStyles()
        activeBrushGlyphs = []
        lastBrushPoint = nil
        if rebuild { rebuildMistakeHighlights() }
    }

    private func rebuildMistakeHighlights() {
        guard let page = currentPage else { return }
        for handle in mistakeHighlightHandles { _ = page.removeHighlight(handle) }
        for handle in mistakeStyleHandles { _ = page.removeStyle(handle) }
        mistakeHighlightHandles = []
        mistakeStyleHandles = []
        guard let session = selectedSession else { pageController.invalidate(); return }
        for mistake in session.mistakeRanges {
            if let glyphs = mistake.glyphs, !glyphs.isEmpty {
                for glyph in glyphs {
                    let wordIndex = page.findWord(glyph.word.surah, glyph.word.ayah, glyph.word.word)
                    guard wordIndex >= 0, page.words.indices.contains(wordIndex),
                          glyph.pathOffset >= 0, glyph.pathOffset < page.words[wordIndex].nPaths else { continue }
                    mistakeStyleHandles.append(page.style(
                        .wordPath(wordIndex, glyph.pathOffset),
                        0xe5484dff,
                        layer: QvpLayer.HIGHLIGHT
                    ))
                }
                continue
            }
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

    private func rebuildStudyHighlights() {
        guard let page = currentPage else { return }
        for handle in studyHighlightHandles { page.removeHighlight(handle) }
        studyHighlightHandles = []

        for kind in AyahMarkerKind.allCases {
            let markedAyahs = Set(archive.ayahMarkers.lazy.filter { $0.kind == kind && $0.archivedAt == nil }.map(\.ayah))
            let indices = page.words.compactMap { word -> Int? in
                markedAyahs.contains(AyahReference(surah: word.surah, ayah: word.ayah)) ? word.index : nil
            }
            guard !indices.isEmpty else { continue }
            let handle = page.highlight(
                Target.words(indices),
                QvpHighlightStyle(
                    mode: .band,
                    band: Self.markerColor(kind),
                    padX: 0.45,
                    radius: 1.3,
                    layer: QvpLayer.HIGHLIGHT
                )
            )
            studyHighlightHandles.append(handle)
        }
        pageController.invalidate()
    }

    private static func markerColor(_ kind: AyahMarkerKind) -> UInt32 {
        switch kind {
        case .read: 0x2f80ed2e
        case .memorized: 0x00905138
        case .revision: 0xf59e0b38
        case .khatmah: 0x8b5cf638
        }
    }

    private func recordReadingPosition() {
        guard let word = currentPage?.words.first else { return }
        let position = RecentReadingPosition(id: UUID(), page: pageNumber, ayah: AyahReference(surah: word.surah, ayah: word.ayah), readAt: .now)
        archive.readingPage = pageNumber
        archive.recentPositions.removeAll { $0.page == pageNumber }
        archive.recentPositions.insert(position, at: 0)
        archive.recentPositions = Array(archive.recentPositions.prefix(12))
        schedulePersistAndSync()
    }

    @discardableResult
    private func schedulePersistAndSync(shouldSync: Bool = true) -> Task<Bool, Never>? {
        guard let studyStore else { return nil }
        let snapshot = archive
        let previous = persistTask
        let task = Task { [weak self] in
            _ = await previous?.value
            do {
                try await studyStore.save(snapshot)
                return true
            } catch {
                self?.errorMessage = error.localizedDescription
                return false
            }
        }
        persistTask = task
        if shouldSync {
            Task { [weak self] in
                if await task.value { await self?.deviceSync?.synchronize() }
            }
        }
        return task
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
        let glyphSpecific = input.filter(\.isGlyphSpecific)
        let sorted = input.filter { !$0.isGlyphSpecific }.sorted { $0.range.start < $1.range.start }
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
        return (result + glyphSpecific).sorted { $0.range.start < $1.range.start }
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
