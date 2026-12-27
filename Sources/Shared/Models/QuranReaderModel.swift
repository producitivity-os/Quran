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
    var referenceReciter = QuranReciter.alAfasy
    var deviceSync: QuranDeviceSync?
    var isStartingRecording = false
    var isResolvingRecording = false

    var archive = QuranStudyArchive()
    var progressByPage: [Int: PageProgress] = [:]
    var currentPage: QvpPage?
    var atlas: QvpAtlas?
    var source: QuranPageSource?

    let pageController = QvpCanvasController()
    let audio = RecitationAudioService()
    #if os(iOS)
    let recordingActivity = QuranRecordingActivity()
    #endif
    var audioAvailabilityRevision = 0

    var storage: QuranStorage?
    var studyStore: QuranStudyStore?
    var searchIndex: QuranSearchIndex?
    var referenceAudio: ReferenceAudioProvider?
    var persistTask: Task<Bool, Never>?
    var activeRecordingFilename: String?
    var activeStartingAyah: AyahReference?
    var activeStartingPage: Int?
    var committingRecordingID: UUID?
    var selectionHighlightHandles: [Int] = []
    var selectionAggregationBase: ReaderSelection?
    var selectionDragIsActive = false
    #if os(iOS)
    var selectionDragAnchor: Int?
    #endif
    #if os(macOS)
    var selectionMouseUpMonitor: Any?
    #endif
    var studyHighlightHandles: [Int] = []
    var mistakeHighlightHandles: [Int] = []
    var mistakeStyleHandles: [Int] = []
    var brushPreviewStyleHandles: [Int] = []
    var activeBrushGlyphs: Set<QuranGlyphKey> = []
    var lastBrushPoint: CGPoint?
    var pendingSelection: QuranSearchResult?
    var routineRequest: RoutineActionRequest?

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
            deviceSync = try QuranDeviceSync(storage: localStorage)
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

    func readPage(_ number: Int, from source: QuranPageSource) throws -> QvpPage {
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
        hideEngineAyahMarks(on: page)
        hideEngineSurahHeaders(on: page)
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

}
