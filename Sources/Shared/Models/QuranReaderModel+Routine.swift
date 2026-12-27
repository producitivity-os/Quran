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
}
