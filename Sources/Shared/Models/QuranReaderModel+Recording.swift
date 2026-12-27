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

    func storeBoundaries(_ boundaries: [AyahAudioBoundary], sessionIndex index: Int) {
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

    func ayah(after reference: AyahReference) -> AyahReference? {
        guard let chapter = atlas?.surah(reference.surah) else { return nil }
        if reference.ayah < chapter.ayahCount {
            return AyahReference(surah: reference.surah, ayah: reference.ayah + 1)
        }
        guard let next = atlas?.surah(reference.surah + 1) else { return nil }
        return AyahReference(surah: next.number, ayah: 1)
    }

    func showReviewAyah(_ ayah: AyahReference) {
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

    /// Plays/pauses the reference recitation for the current reading position from the
    /// persistent bottom recitation bar, without starting the microphone recording flow.
    func toggleReferenceRecitation() async {
        if audio.isPlaying {
            audio.pausePlayback()
            return
        }
        guard let ayah = selectedAyah ?? currentAyah, let referenceAudio else { return }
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
}
