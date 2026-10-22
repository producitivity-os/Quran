import QvpKit
import SwiftUI

private let quranAccent = Color(red: 0, green: 144 / 255, blue: 81 / 255)

struct QuranReaderView: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollStep = 0

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            ZStack {
                readerBackground.ignoresSafeArea()
                pageViewer
            }
            .navigationTitle("Quran")
            .toolbar { readerToolbar }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomArea }
            .sheet(isPresented: $model.showsLocator) { QuranLocatorView() }
            .sheet(isPresented: $model.showsSearch) { QuranSearchView() }
            .sheet(isPresented: $model.showsProgress) { QuranProgressView() }
            .sheet(isPresented: $model.showsAyahActions) { AyahActionView() }
            .sheet(isPresented: $model.showsHistory) { RecitationHistoryView() }
            .sheet(isPresented: $model.showsCredits) { CreditsView() }
            .sheet(isPresented: $model.showsNoteEditor) { NoteEditorView() }
            .task { await model.prepare() }
            .onAppear { model.setDarkMode(colorScheme == .dark) }
            .onChange(of: colorScheme) { _, value in model.setDarkMode(value == .dark) }
            .alert("Quran", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        .tint(quranAccent)
    }

    private var readerBackground: Color {
        colorScheme == .dark ? Color(red: 0.055, green: 0.065, blue: 0.06) : Color(red: 0.94, green: 0.925, blue: 0.87)
    }

    private var pageViewer: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    if model.currentPage != nil {
                        let width = max(geometry.size.width, 1)
                        let height = width * 550 / 345
                        ZStack(alignment: .top) {
                            QvpPageCanvas(controller: model.pageController)
                                .frame(width: width, height: height)
                                .accessibilityLabel("Quran page \(model.pageNumber) of 604")
                                .simultaneousGesture(
                                    SpatialTapGesture().onEnded { value in
                                        model.selectAyahImmediately(at: value.location)
                                    }
                                )
                                .contextMenu { selectionMenu }
                            VStack(spacing: 0) {
                                ForEach(0..<10, id: \.self) { index in
                                    Color.clear.frame(height: height / 10).id("scroll-\(index)")
                                }
                            }
                            .allowsHitTesting(false)
                        }
                        .frame(width: width, height: height)
                        .id("page-\(model.pageNumber)")
                    } else if model.isLoadingPage || !model.isPrepared {
                        ProgressView("Opening the offline Mushaf…")
                            .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    } else {
                        ContentUnavailableView {
                            Label("Page unavailable", systemImage: "book.closed")
                        } description: {
                            Text(model.pageLoadError ?? "The bundled page could not be opened.")
                        } actions: {
                            Button("Try Again") { Task { await model.loadPage() } }
                        }
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    }
                }
                .scrollIndicators(.visible)
                .onChange(of: model.pageNumber) { _, _ in
                    scrollStep = 0
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo("scroll-0", anchor: .top) }
                }
                .onChange(of: model.scrollCommand) { oldValue, newValue in
                    scrollStep = min(max(scrollStep + (newValue > oldValue ? 1 : -1), 0), 9)
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { proxy.scrollTo("scroll-\(scrollStep)", anchor: .top) }
                }
            }
        }
    }

    @ViewBuilder
    private var selectionMenu: some View {
        if model.selection != nil {
            Button("Ayah Actions", systemImage: "ellipsis.circle") { model.showActionsForSelection() }
            Button("Use as Revision Range", systemImage: "text.badge.checkmark") { model.useSelectionAsRevisionRange() }
            Button("Copy", systemImage: "doc.on.doc") { model.copySelection() }
            if model.recordingPhase == .correction {
                Button("Mark Mistake", systemImage: "exclamationmark.triangle") { model.markSelectionAsMistake() }
            }
        }
    }

    @ToolbarContentBuilder
    private var readerToolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Button { model.showsLocator = true } label: {
                VStack(spacing: 1) {
                    Text(model.toolbarTitle).font(.headline)
                    Text(model.toolbarSubtitle).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(minWidth: 170)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open chapters, parts, bookmarks, notes, and recent reading")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { Task { await model.movePage(by: -1) } } label: { Image(systemName: "chevron.left") }
                .disabled(model.pageNumber == 1)
                .help("Previous page")
            Text("\(model.pageNumber)").monospacedDigit().frame(minWidth: 28)
            Button { Task { await model.movePage(by: 1) } } label: { Image(systemName: "chevron.right") }
                .disabled(model.pageNumber == 604)
                .help("Next page")
            Button { model.showsSearch = true } label: { Image(systemName: "magnifyingglass") }
                .help("Search the Quran")
            Button { model.showsProgress = true } label: { Image(systemName: "chart.bar.xaxis") }
                .help("Memorization progress")
            Button { model.showsHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                .help("Recitation history")
        }
    }

    private var bottomArea: some View {
        playbackDock
    }

    private var playbackDock: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.18), quranAccent.opacity(0.045), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .overlay { RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.34), lineWidth: 1) }
                .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
                .padding(.top, 28)

            Group {
                if model.recordingPhase == .recording || model.recordingPhase == .paused {
                    RecorderCard()
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else if model.recordingPhase == .correction || model.recordingPhase == .completed {
                    CorrectionControls()
                        .transition(.opacity)
                } else {
                    IdleControls()
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84), value: model.recordingPhase)
        }
        .frame(height: model.audio.isCapturing ? 170 : 104)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

private struct IdleControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        HStack(spacing: 18) {
            CircleControl(symbol: "arrow.counterclockwise", label: "Reset") { model.resetRecitation() }
            CircleControl(symbol: "gobackward.10", label: "Back 10 seconds") { model.audio.skip(by: -10) }
            Button { Task { await model.startRecording() } } label: {
                Circle()
                    .fill(quranAccent)
                    .overlay { Image(systemName: "mic.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white) }
                    .frame(width: 68, height: 68)
                    .shadow(color: quranAccent.opacity(0.32), radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Record selected Quran words")
            CircleControl(symbol: model.audio.isPlaying ? "pause.fill" : "play.fill", label: "Play recording") { model.togglePlayback(session: model.sessions.first) }
                .disabled(model.sessions.isEmpty)
            CircleControl(symbol: "goforward.10", label: "Forward 10 seconds") { model.audio.skip(by: 10) }
        }
    }
}

private struct RecorderCard: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            Text(Duration.seconds(model.audio.recordingElapsed), format: .time(pattern: .minuteSecond))
                .font(.title3.weight(.semibold)).monospacedDigit()
                .accessibilityLabel("Elapsed recording time")
            WaveformView(values: model.audio.waveform, frozen: model.recordingPhase == .paused)
                .frame(height: 42)
            HStack(spacing: 16) {
                Button { model.toggleRecordingPause() } label: {
                    Label(model.recordingPhase == .paused ? "Resume" : "Pause", systemImage: model.recordingPhase == .paused ? "play.fill" : "pause.fill")
                        .frame(minWidth: 86)
                }
                .buttonStyle(.bordered)
                Button { model.stopRecording() } label: {
                    Label("Stop", systemImage: "stop.fill").frame(minWidth: 86)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 370)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.35)) }
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    }
}

private struct WaveformView: View {
    let values: [Double]
    let frozen: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Capsule()
                    .fill(frozen ? Color.secondary : quranAccent)
                    .frame(width: 3, height: max(3, value * 38))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(frozen ? "Recording paused" : "Live one-second microphone waveform")
    }
}

private struct CorrectionControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        HStack(spacing: 16) {
            CircleControl(symbol: "arrow.counterclockwise", label: "Reset playback") { model.audio.resetPlayback() }
            CircleControl(symbol: "gobackward.10", label: "Back 10 seconds") { model.audio.skip(by: -10) }
            Button { model.togglePlayback() } label: {
                Circle()
                    .fill(quranAccent)
                    .overlay { Image(systemName: model.audio.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white) }
                    .frame(width: 66, height: 66)
                    .shadow(color: quranAccent.opacity(0.3), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            CircleControl(symbol: "goforward.10", label: "Forward 10 seconds") { model.audio.skip(by: 10) }
            if model.recordingPhase == .correction {
                Button("Complete") { model.completeCorrection() }.buttonStyle(.borderedProminent)
            } else {
                Button("New") { model.resetRecitation() }.buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct CircleControl: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay {
                    Circle().fill(
                        LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.04)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                .overlay { Circle().stroke(.white.opacity(0.42), lineWidth: 1) }
                .overlay { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)) }
                .frame(width: 50, height: 50)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct QuranLocatorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Location", selection: $model.locatorTab) {
                    Text("Chapters").tag(0)
                    Text("Parts").tag(1)
                    Text("Bookmarks").tag(2)
                    Text("Notes").tag(3)
                    Text("Recent").tag(4)
                }
                .pickerStyle(.segmented)
                .padding()
                Group {
                    switch model.locatorTab {
                    case 0: chapterList
                    case 1: juzList
                    case 2: bookmarkList
                    case 3: noteList
                    default: recentList
                    }
                }
            }
            .navigationTitle("Go to Quran")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { model.showsCredits = true } label: { Label("Credits", systemImage: "info.circle") }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .frame(minWidth: 560, minHeight: 620)
    }

    private var chapterList: some View {
        List(model.surahs, id: \.number) { surah in
            Button {
                Task { await model.go(toSurah: surah); dismiss() }
            } label: {
                HStack {
                    Text("\(surah.number)").foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                    VStack(alignment: .leading) {
                        Text(surah.latin).font(.headline)
                        Text("\(surah.ayahCount) ayahs · Page \(surah.page)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(surah.arabic).font(.title3)
                }
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
        }
    }

    private var juzList: some View {
        List(1...30, id: \.self) { juz in
            Button {
                Task { await model.go(toJuz: juz); dismiss() }
            } label: {
                HStack { Label("Juz \(juz)", systemImage: "book.pages"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                    .padding(.vertical, 5)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var bookmarkList: some View {
        if model.bookmarks.isEmpty { ContentUnavailableView("No bookmarks", systemImage: "bookmark", description: Text("Bookmark an ayah from its action sheet.")) }
        else {
            List(model.bookmarks) { item in
                Button { Task { await model.go(to: item.page, ayah: item.ayah); dismiss() } } label: {
                    Label(item.label, systemImage: "bookmark.fill").padding(.vertical, 5)
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var noteList: some View {
        if model.notes.isEmpty { ContentUnavailableView("No notes", systemImage: "note.text", description: Text("Add a note from an ayah's action sheet.")) }
        else {
            List(model.notes) { note in
                Button {
                    let page = model.atlas?.pageOf(note.ayah.surah, note.ayah.ayah) ?? 1
                    Task { await model.go(to: page, ayah: note.ayah); dismiss() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.ayah.description).font(.headline)
                        Text(note.body).lineLimit(2).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var recentList: some View {
        if model.recentPositions.isEmpty { ContentUnavailableView("No recent pages", systemImage: "clock") }
        else {
            List(model.recentPositions) { item in
                Button { Task { await model.go(to: item.page, ayah: item.ayah); dismiss() } } label: {
                    HStack {
                        Label("Page \(item.page)", systemImage: "book")
                        Spacer()
                        Text(item.ayah.description).foregroundStyle(.secondary)
                        Text(item.readAt, style: .relative).foregroundStyle(.tertiary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain)
            }
        }
    }
}

private struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(model.creditsText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(24)
            }
            .navigationTitle("Credits and Sources")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 520, minHeight: 480)
    }
}

private struct QuranSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    TextField("Arabic text, surah name, or 2:255", text: $model.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await model.performSearch() } }
                    Button("Search") { Task { await model.performSearch() } }.buttonStyle(.borderedProminent)
                }
                .padding()
                if model.isSearching { ProgressView().padding() }
                List(model.searchResults) { result in
                    Button {
                        Task { await model.chooseSearchResult(result); dismiss() }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text(result.title).font(.headline); Spacer(); Text("Page \(result.page)").font(.caption).foregroundStyle(.secondary) }
                            Text(result.excerpt).font(.title3).lineLimit(2).frame(maxWidth: .infinity, alignment: .trailing).environment(\.layoutDirection, .rightToLeft)
                        }.padding(.vertical, 5)
                    }.buttonStyle(.plain)
                }
                .overlay { if !model.isSearching && !model.searchQuery.isEmpty && model.searchResults.isEmpty { ContentUnavailableView.search(text: model.searchQuery) } }
            }
            .navigationTitle("Search Quran")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .frame(minWidth: 620, minHeight: 600)
    }
}

private struct AyahActionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section(model.selection?.citation ?? "Selected Ayah") {
                    Button { Task { await model.listenToReference() } } label: { Label("Listen to Mishari al-Afasy", systemImage: "play.circle") }
                    ForEach(model.sessions.filter { session in
                        guard let ayah = model.selectedAyah else { return false }
                        return session.ayahs.contains(ayah)
                    }) { session in
                        Button { model.togglePlayback(session: session) } label: {
                            Label("Recording · \(session.createdAt.formatted(date: .abbreviated, time: .shortened))", systemImage: session.audioFilename == nil ? "icloud.slash" : "waveform")
                        }
                    }
                }
                Section("Revision") {
                    Button { model.useSelectionAsRevisionRange(); dismiss() } label: { Label("Revise This Selection", systemImage: "mic") }
                    Button { model.setRangeStart(); dismiss() } label: { Label("Set Range Start", systemImage: "text.insert") }
                    Button { model.setRangeEnd(); dismiss() } label: { Label("Set Range End", systemImage: "text.append") }
                        .disabled(model.rangeStart == nil)
                }
                Section("Study") {
                    Button { model.beginNote() } label: { Label("Add or Edit Note", systemImage: "note.text.badge.plus") }
                    Button { model.toggleBookmark(); dismiss() } label: {
                        Label(model.bookmarks.contains(where: { $0.ayah == model.selectedAyah }) ? "Remove Bookmark" : "Bookmark", systemImage: "bookmark")
                    }
                    if model.recordingPhase == .correction {
                        if model.selectionHasMistake {
                            Button { model.removeMistakesIntersectingSelection(); dismiss() } label: { Label("Remove Mistake Mark", systemImage: "eraser") }
                        } else {
                            Button { model.markSelectionAsMistake(); dismiss() } label: { Label("Mark Mistake", systemImage: "exclamationmark.triangle.fill") }.tint(.red)
                        }
                    }
                }
                Section("Text") {
                    Button { model.copySelection(); dismiss() } label: { Label("Copy", systemImage: "doc.on.doc") }
                    if !model.selectionText.isEmpty {
                        ShareLink(item: model.selectionText) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .navigationTitle(model.selection?.citation ?? "Ayah Actions")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 470, minHeight: 520)
    }
}

private struct NoteEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            TextEditor(text: $model.noteDraft)
                .font(.body)
                .padding()
                .navigationTitle("Note · \(model.selectedAyah?.description ?? "Ayah")")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { model.saveNote(); dismiss() } }
                }
        }
        .frame(minWidth: 480, minHeight: 340)
    }
}

private struct RecitationHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        NavigationStack {
            List(model.sessions) { session in
                Button {
                    Task { await model.chooseSession(session); dismiss() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: session.mistakeRanges.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.title2).foregroundStyle(session.mistakeRanges.isEmpty ? quranAccent : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.rangeLabel).font(.headline)
                            Text(session.createdAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if session.audioFilename == nil { Text("Audio remains on \(session.originDeviceName)").font(.caption).foregroundStyle(.secondary) }
                        Text(Duration.seconds(session.duration), format: .time(pattern: .minuteSecond)).monospacedDigit().foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain)
            }
            .overlay { if model.sessions.isEmpty { ContentUnavailableView("No recitations", systemImage: "mic.slash", description: Text("Select words and record a recitation to see it here.")) } }
            .navigationTitle("Recitation History")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 560, minHeight: 480)
    }
}

private struct QuranProgressView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model
    @State private var period: RecitationStatsPeriod = .lifetime

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Mushaf Progress").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 7)], spacing: 7) {
                        ForEach(1...604, id: \.self) { page in
                            let progress = model.pageProgress(page)
                            Button {
                                Task { await model.go(to: page); dismiss() }
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(page)").font(.caption2.weight(.semibold))
                                    Text(progress.assessedAyahs == 0 ? "—" : progress.memorizedPercentage.formatted(.percent.precision(.fractionLength(0))))
                                        .font(.system(size: 8, weight: .medium)).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(progressColor(progress), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(alignment: .bottom) {
                                    GeometryReader { geo in
                                        Capsule().fill(quranAccent).frame(width: geo.size.width * progress.assessedCoverage, height: 2)
                                    }.frame(height: 2).padding(.horizontal, 3).padding(.bottom, 3)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Page \(page), \(progress.memorizedPercentage.formatted(.percent)), \(progress.assessedCoverage.formatted(.percent)) assessed")
                        }
                    }
                    Divider()
                    Text("Recitation Statistics").font(.title2.bold())
                    Picker("Period", selection: $period) {
                        ForEach(RecitationStatsPeriod.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    StatsGrid(snapshot: model.stats(for: period))
                }
                .padding(24)
            }
            .navigationTitle("Progress")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 700, minHeight: 720)
    }

    private func progressColor(_ progress: PageProgress) -> Color {
        switch progress.rating {
        case .neutral: Color.secondary.opacity(0.12)
        case .strong: quranAccent.opacity(0.28)
        case .developing: Color.yellow.opacity(0.38)
        case .weak: Color.red.opacity(0.28)
        }
    }
}

private struct StatsGrid: View {
    let snapshot: RecitationStatsSnapshot

    private var values: [(String, String, String)] {
        [
            ("Sessions", "\(snapshot.sessions)", "waveform"),
            ("Recording Time", Duration.seconds(snapshot.recordingTime).formatted(.time(pattern: .hourMinuteSecond)), "clock"),
            ("Ayahs Reviewed", "\(snapshot.ayahsReviewed)", "text.book.closed"),
            ("Pages Reviewed", "\(snapshot.pagesReviewed)", "book.pages"),
            ("Accuracy", snapshot.accuracy.formatted(.percent.precision(.fractionLength(0))), "scope"),
            ("Mistakes", "\(snapshot.mistakeCount)", "exclamationmark.triangle"),
            ("Current Streak", "\(snapshot.currentStreak) days", "flame"),
            ("Strong Pages", "\(snapshot.greenPages)", "checkmark.circle"),
            ("Developing Pages", "\(snapshot.yellowPages)", "circle.lefthalf.filled"),
            ("Weak Pages", "\(snapshot.redPages)", "exclamationmark.circle")
        ]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 1)], spacing: 1) {
            ForEach(values, id: \.0) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.1).font(.title2).monospacedDigit()
                        Text(item.0).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: item.2).font(.title2).foregroundStyle(quranAccent)
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}
