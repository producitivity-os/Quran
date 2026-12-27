import Foundation
import Observation
import ProductivityRoutineKit
import QvpKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension QuranReaderModel {
    func configure(_ page: QvpPage) {
        applyTheme(to: page)
        hideEngineAyahMarks(on: page)
        hideEngineSurahHeaders(on: page)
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

    func configureCanvas(_ controller: QvpCanvasController) {
        controller.hostScrolls = true
        controller.zoomEnabled = false
        controller.padSide = 8
        controller.padTop = 10
        controller.padBottom = 10
    }

    func applyTheme(to page: QvpPage) {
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

    /// Hide the engine-rendered ayah medallion so the app-owned `AyahMarkersOverlay` draws it.
    /// PathKind raw values: 2 = AyahNumber, 3 = AyahMarkOrnament (QvpKit `Selector.kind`).
    func hideEngineAyahMarks(on page: QvpPage) {
        page.hide(.kind(2))
        page.hide(.kind(3))
    }

    func selectAyahFromMarker(surah: Int, ayah: Int) {
        guard let page = currentPage, surah > 0, ayah > 0 else { return }
        selectAyah(AyahReference(surah: surah, ayah: ayah), on: page, presentActions: true)
    }

    /// Hide the engine-drawn surah header ink so the app-owned `SurahHeadersOverlay` draws
    /// the ornamental banner in the same page row.
    func hideEngineSurahHeaders(on page: QvpPage) {
        for header in page.surahHeaders() where header.decoration >= 0 {
            page.hide(.decorationIndex(header.decoration))
        }
    }

    func updateSelectionGestureAvailability() {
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

    func hitTestViewPoint(_ point: CGPoint, options: QvpHitOptions) -> QvpHit? {
        guard let page = currentPage else { return nil }
        let scale = pageController.viewScale
        let x = (point.x - pageController.viewOx) / scale
        let y = (point.y - pageController.viewOy) / scale
        return page.hitTestView(Float(x), Float(y), options)
    }

    func applyDraggedSelection(anchor: Int, focus: Int, on page: QvpPage) {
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

    func selectAyah(_ ayah: AyahReference, on page: QvpPage, presentActions: Bool) {
        let indices = page.targetWords(Target.ayah(ayah.surah, ayah.ayah))
        selectWords(indices, on: page, presentActions: presentActions)
    }

    func selectWords(_ indices: [Int], on page: QvpPage, presentActions: Bool, aggregate: Bool? = nil) {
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

    func replaceOrAggregateSelection(_ indices: [Int], on page: QvpPage) {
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

    func combinedSelectionIndices(with indices: [Int], on page: QvpPage, base: ReaderSelection?) -> [Int] {
        let valid = Set(indices.filter { page.words.indices.contains($0) })
        guard let base else { return valid.sorted() }
        let existingKeys = Set(base.wordKeys)
        let existing = page.words.compactMap { word -> Int? in
            let key = QuranWordKey(surah: word.surah, ayah: word.ayah, word: word.word)
            return existingKeys.contains(key) ? word.index : nil
        }
        return valid.union(existing).sorted()
    }

    func paintSelection(_ indices: [Int], on page: QvpPage) {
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

    var shouldAggregateSelection: Bool {
        #if os(macOS)
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        return flags.contains(.shift) || flags.contains(.command)
        #else
        return false
        #endif
    }

    func updateSelection(_ indices: [Int], on page: QvpPage) {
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

    func collectBrushGlyph(at point: CGPoint) {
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

    func erase(glyphs erased: Set<QuranGlyphKey>, fromSessionAt sessionIndex: Int) {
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

    func removeBrushPreviewStyles() {
        guard let page = currentPage else {
            brushPreviewStyleHandles = []
            return
        }
        for handle in brushPreviewStyleHandles { _ = page.removeStyle(handle) }
        brushPreviewStyleHandles = []
    }

    func cancelCorrectionBrush(rebuild: Bool) {
        removeBrushPreviewStyles()
        activeBrushGlyphs = []
        lastBrushPoint = nil
        if rebuild { rebuildMistakeHighlights() }
    }

    func rebuildMistakeHighlights() {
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

    func rebuildStudyHighlights() {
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

    static func markerColor(_ kind: AyahMarkerKind) -> UInt32 {
        switch kind {
        case .read: 0x2f80ed2e
        case .memorized: 0x00905138
        case .revision: 0xf59e0b38
        case .khatmah: 0x8b5cf638
        }
    }

    func recordReadingPosition() {
        guard let word = currentPage?.words.first else { return }
        let position = RecentReadingPosition(id: UUID(), page: pageNumber, ayah: AyahReference(surah: word.surah, ayah: word.ayah), readAt: .now)
        archive.readingPage = pageNumber
        archive.recentPositions.removeAll { $0.page == pageNumber }
        archive.recentPositions.insert(position, at: 0)
        archive.recentPositions = Array(archive.recentPositions.prefix(12))
        schedulePersistAndSync()
    }

    @discardableResult
    func schedulePersistAndSync(shouldSync: Bool = true) -> Task<Bool, Never>? {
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

    func refreshProgress() {
        progressByPage = Dictionary(uniqueKeysWithValues: (1...604).map { ($0, calculatePageProgress($0)) })
    }

    func calculatePageProgress(_ page: Int) -> PageProgress {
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

    func references(on page: Int) -> [AyahReference] {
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

    func startDate(for period: RecitationStatsPeriod, now: Date) -> Date? {
        let calendar = Calendar.current
        return switch period {
        case .day: calendar.startOfDay(for: now)
        case .week: calendar.dateInterval(of: .weekOfYear, for: now)?.start
        case .month: calendar.dateInterval(of: .month, for: now)?.start
        case .year: calendar.dateInterval(of: .year, for: now)?.start
        case .lifetime: nil
        }
    }

    func currentStreak(now: Date) -> Int {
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

    static func range(_ range: QuranTextRange, touches ayah: AyahReference) -> Bool {
        range.start.ayahReference <= ayah && range.end.ayahReference >= ayah
    }

    static func mergedMistakes(_ input: [QuranMistakeRange]) -> [QuranMistakeRange] {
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

    static func localDateIdentifier(_ date: Date = .now) -> String {
        let values = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(values.year ?? 0)-\(values.month ?? 0)-\(values.day ?? 0)"
    }

    static var deviceName: String {
#if os(macOS)
        Host.current().localizedName ?? "Mac"
#else
        UIDevice.current.name
#endif
    }
}
