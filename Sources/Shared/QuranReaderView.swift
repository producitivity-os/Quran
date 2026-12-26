import QvpKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

private let quranAccent = Color(red: 0, green: 144 / 255, blue: 81 / 255)
private let quranDarkReaderBackground = Color(red: 0.055, green: 0.065, blue: 0.06)

private enum QuranSidebarDestination: String, Hashable, CaseIterable {
    case reader
    #if os(iOS)
    case recitations
    #endif
    case statistics
    case settings

    var title: String {
        switch self {
        case .reader: "Reader"
        #if os(iOS)
        case .recitations: "Recitations"
        #endif
        case .statistics: "Statistics"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .reader: "book.pages"
        #if os(iOS)
        case .recitations: "waveform"
        #endif
        case .statistics: "chart.bar.xaxis"
        case .settings: "gearshape"
        }
    }
}

struct QuranReaderView: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.scenePhase) private var scenePhase
    #endif
    @State private var sidebarDestination: QuranSidebarDestination? = .reader
    #if os(iOS)
    @State private var sidebarIsOpen = false
    #else
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    #endif
    @State private var pageDragOffset: CGFloat = 0
    @State private var pageTurnOpacity = 1.0
    @State private var isTurningPage = false

    var body: some View {
        @Bindable var model = model
        navigation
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
        #if os(iOS)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.deviceSync?.resume() } }
        }
        #endif
        .onChange(of: model.selectedSessionID) { _, session in
            if session != nil && (model.recordingPhase == .correction || model.recordingPhase == .completed) {
                sidebarDestination = .reader
            }
        }
        .onChange(of: model.recordingPhase) { _, phase in
            if phase == .recording || phase == .awaitingSave {
                sidebarDestination = .reader
                #if os(iOS)
                sidebarIsOpen = false
                #endif
            }
        }
        .alert("Quran", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .tint(quranAccent)
    }

    private var navigation: some View {
        #if os(iOS)
        detail
            .accessibilityHidden(sidebarIsOpen)
            .overlay(alignment: .topLeading) {
                if sidebarIsOpen { phoneSidebar }
            }
        #else
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $sidebarDestination) {
                ForEach(QuranSidebarDestination.allCases, id: \.self) { destination in
                    NavigationLink(value: destination) {
                        Label(destination.title, systemImage: destination.symbol)
                    }
                }
                Button("Recitations", systemImage: "waveform") { model.showsHistory = true }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 250)
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        switch sidebarDestination ?? .reader {
        case .reader:
            readerScreen
        #if os(iOS)
        case .recitations:
            NavigationStack {
                RecitationsList()
                    .navigationTitle("Recitations")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { sidebarToggle }
            }
        #endif
        case .statistics:
            QuranProgressView(isEmbedded: true, onToggleSidebar: phoneSidebarAction) {
                sidebarDestination = .reader
            }
        case .settings:
            NavigationStack {
                QuranSettingsView(isEmbedded: true)
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { sidebarToggle }
                    #endif
            }
        }
    }

    private var phoneSidebarAction: (() -> Void)? {
        #if os(iOS)
        { toggleSidebar() }
        #else
        nil
        #endif
    }

    #if os(iOS)
    private var sidebarToggle: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Show Sidebar", systemImage: "sidebar.left") { toggleSidebar() }
                .labelStyle(.iconOnly)
                .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
    }

    private func toggleSidebar() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.26)) { sidebarIsOpen.toggle() }
    }

    private var phoneSidebar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.26)
                    .ignoresSafeArea()
                    .onTapGesture { toggleSidebar() }
                    .accessibilityHidden(true)
                    .transition(.opacity)

                VStack(alignment: .leading, spacing: 8) {
                    Button("Hide Sidebar", systemImage: "sidebar.left") { toggleSidebar() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.bordered)
                        .padding(.bottom, 8)

                    ForEach(QuranSidebarDestination.allCases, id: \.self) { destination in
                        Button {
                            sidebarDestination = destination
                            toggleSidebar()
                        } label: {
                            Label(destination.title, systemImage: destination.symbol)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background {
                                    if sidebarDestination == destination {
                                        RoundedRectangle(cornerRadius: 10).fill(quranAccent.opacity(0.14))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(sidebarDestination == destination ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(width: min(300, geometry.size.width * 0.80), height: geometry.size.height)
                .background {
                    Rectangle().fill(.regularMaterial).ignoresSafeArea(edges: .vertical)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Sidebar")
                .accessibilityAction(.escape) { toggleSidebar() }
                .transition(.move(edge: .leading))
            }
        }
    }
    #endif

    private var readerScreen: some View {
        NavigationStack {
            GeometryReader { geometry in
                ZStack {
                    readerBackground
                    if colorScheme == .light {
                        Color(cgColor: QvpColor.cgColor(QuranReaderModel.lightPaperColor))
                    }
                    pageViewer(
                        topInset: geometry.safeAreaInsets.top,
                        bottomInset: geometry.safeAreaInsets.bottom
                    )
                }
                #if os(iOS)
                .ignoresSafeArea()
                #endif
            }
            .navigationTitle("")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                sidebarToggle
                #endif
                readerToolbar
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomArea }
        }
    }

    private var readerBackground: Color {
        colorScheme == .dark ? quranDarkReaderBackground : Color(red: 0.94, green: 0.925, blue: 0.87)
    }

    @ViewBuilder
    private func pageViewer(topInset: CGFloat, bottomInset: CGFloat) -> some View {
        #if os(iOS)
        if !reduceMotion, model.currentPage != nil {
            QuranCoreImagePageCurl(
                model: model,
                pageNumber: model.pageNumber,
                turnRequest: model.pageTurnRequest,
                colorScheme: colorScheme,
                topInset: topInset,
                bottomInset: bottomInset
            ) { number, preview in
                QuranReadingPage(
                    number: number,
                    preview: preview,
                    topInset: topInset,
                    bottomInset: bottomInset
                )
                .environment(model)
                .tint(quranAccent)
            }
        } else {
            swipeablePage(topInset: topInset, bottomInset: bottomInset)
        }
        #else
        swipeablePage(topInset: topInset, bottomInset: bottomInset)
        #endif
    }

    private func swipeablePage(topInset: CGFloat, bottomInset: CGFloat) -> some View {
        GeometryReader { geometry in
            QuranReadingPage(
                dragOffset: pageDragOffset,
                turnOpacity: pageTurnOpacity,
                topInset: topInset,
                bottomInset: bottomInset
            )
                .simultaneousGesture(pageSwipeGesture)
                #if os(macOS)
                .background {
                    MacTrackpadPageSwipeMonitor { direction in
                        model.requestPageMove(by: direction)
                    }
                }
                #endif
                .onChange(of: model.pageTurnRequest) { oldValue, newValue in
                    let direction = newValue > oldValue ? 1 : -1
                    Task { await turnPage(by: direction, width: geometry.size.width) }
                }
        }
    }

    private var pageSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard !reduceMotion, !isTurningPage, model.correctionBrushTool == nil,
                      abs(value.translation.width) > abs(value.translation.height) * 1.25 else { return }
                pageDragOffset = min(max(value.translation.width, -72), 72)
            }
            .onEnded { value in
                guard !isTurningPage, model.correctionBrushTool == nil else { return }
                let horizontal = value.predictedEndTranslation.width
                guard abs(horizontal) > 65, abs(horizontal) > abs(value.predictedEndTranslation.height) * 1.2 else {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.88)) {
                        pageDragOffset = 0
                    }
                    return
                }
                // The Mushaf reads right-to-left: a leftward swipe advances.
                let direction = horizontal < 0 ? 1 : -1
                guard (1...604).contains(model.pageNumber + direction) else {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.88)) {
                        pageDragOffset = 0
                    }
                    return
                }
                model.requestPageMove(by: direction)
            }
    }

    @MainActor
    private func turnPage(by direction: Int, width: CGFloat) async {
        guard !isTurningPage else { return }
        let target = model.pageNumber + direction
        guard (1...604).contains(target) else {
            pageDragOffset = 0
            return
        }
        if reduceMotion {
            pageDragOffset = 0
            await model.movePage(by: direction)
            return
        }

        isTurningPage = true
        let travel = min(max(width * 0.16, 44), 90)
        withAnimation(.easeIn(duration: 0.12)) {
            pageDragOffset = direction > 0 ? -travel : travel
            pageTurnOpacity = 0.18
        }
        try? await Task.sleep(for: .milliseconds(120))
        await model.movePage(by: direction)
        pageDragOffset = direction > 0 ? travel : -travel
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            pageDragOffset = 0
            pageTurnOpacity = 1
        }
        try? await Task.sleep(for: .milliseconds(330))
        isTurningPage = false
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
            .accessibilityValue(model.toolbarSubtitle)
            .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showsSearch = true } label: { Image(systemName: "magnifyingglass") }
                .help("Search the Quran")
                .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
    }

    private var bottomArea: some View {
        playbackDock
    }

    private var playbackDock: some View {
        QuranGlassPanel(isPill: model.recordingPhase == .idle) {
            Group {
                if model.recordingPhase == .recording || model.recordingPhase == .paused {
                    RecorderCard()
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else if model.recordingPhase == .awaitingSave {
                    RecordingDecisionControls()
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
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
}

private struct QuranReadingPage: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    var number: Int? = nil
    var preview: QvpCanvasController? = nil
    var dragOffset: CGFloat = 0
    var turnOpacity = 1.0
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0

    var body: some View {
        let visibleNumber = number ?? model.pageNumber
        let isCurrentPage = visibleNumber == model.pageNumber
        let controller = isCurrentPage ? model.pageController : preview
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            #if os(iOS)
            let height = max(geometry.size.height, width * 550 / 345)
            let fitsViewport = height <= geometry.size.height + 0.5
            #else
            let height = width * 550 / 345
            #endif
            let content = pageContent(
                controller: controller,
                width: width,
                height: height,
                viewportHeight: geometry.size.height,
                visibleNumber: visibleNumber,
                isCurrentPage: isCurrentPage
            )
            .id(visibleNumber)
            #if os(iOS)
            if fitsViewport {
                // With no vertical overflow there is no scroll view to take the horizontal
                // swipe away from the page curl's pan gesture.
                content
            } else {
                ScrollView(.vertical) { content }
                    .scrollIndicators(.visible)
                    .scrollDisabled(!isCurrentPage)
                    .scrollBounceBehavior(.basedOnSize)
            }
            #else
            ScrollView(.vertical) { content }
                .scrollIndicators(.visible)
                .scrollDisabled(!isCurrentPage)
                .scrollBounceBehavior(.basedOnSize)
            #endif
        }
        .background {
            // UIKit needs an opaque sheet to curl, and on iOS the paper fills the full screen.
            if number != nil {
                #if os(iOS)
                Color(cgColor: QvpColor.cgColor(model.paperColor))
                #else
                colorScheme == .dark
                    ? quranDarkReaderBackground
                    : Color(cgColor: QvpColor.cgColor(QuranReaderModel.lightPaperColor))
                #endif
            }
        }
    }

    @ViewBuilder
    private func pageContent(
        controller: QvpCanvasController?,
        width: CGFloat,
        height: CGFloat,
        viewportHeight: CGFloat,
        visibleNumber: Int,
        isCurrentPage: Bool
    ) -> some View {
        if let controller, controller.page != nil {
            let angle = Double(dragOffset / width) * 7
            pageCanvas(controller, number: visibleNumber, interactive: isCurrentPage)
                .frame(width: width, height: height)
                .offset(x: dragOffset)
                .opacity(turnOpacity)
                .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
                .shadow(color: .black.opacity(abs(dragOffset / width) * 0.18), radius: 14)
                #if os(iOS)
                .onAppear {
                    configurePageLayout(controller, viewportHeight: viewportHeight)
                }
                .onChange(of: viewportHeight) { _, newHeight in
                    configurePageLayout(controller, viewportHeight: newHeight)
                }
                #endif
        } else if isCurrentPage {
            Group {
                if model.isLoadingPage || !model.isPrepared {
                    ProgressView("Opening the offline Mushaf…")
                } else {
                    ContentUnavailableView {
                        Label("Page unavailable", systemImage: "book.closed")
                    } description: {
                        Text(model.pageLoadError ?? "The bundled page could not be opened.")
                    } actions: {
                        Button("Try Again") { Task { await model.loadPage() } }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: viewportHeight)
        }
    }

    #if os(iOS)
    private func configurePageLayout(_ controller: QvpCanvasController, viewportHeight: CGFloat) {
        let top = topInset + 10
        let bottom = bottomInset + 10
        if controller.padTop != top { controller.padTop = top }
        if controller.padBottom != bottom { controller.padBottom = bottom }
        if controller.hostViewportHeight != viewportHeight {
            controller.hostViewportHeight = viewportHeight
        }
    }
    #endif

    @ViewBuilder
    private func pageCanvas(_ controller: QvpCanvasController, number: Int, interactive: Bool) -> some View {
        if interactive {
            QvpPageCanvas(controller: controller)
                .opacity(model.shouldMaskWords ? 0 : 1)
                .allowsHitTesting(!model.shouldMaskWords)
                .accessibilityHidden(model.shouldMaskWords)
                .accessibilityLabel("Quran page \(number) of 604")
                .highPriorityGesture(
                    DragGesture(minimumDistance: 4, coordinateSpace: .local)
                        .onChanged { model.updateCorrectionBrush(at: $0.location) }
                        .onEnded { _ in model.endCorrectionBrush() },
                    including: model.recordingPhase == .correction && model.correctionBrushTool != nil ? .all : .none
                )
                .contextMenu { selectionMenu }
        } else {
            QvpPageCanvas(controller: controller)
                .opacity(model.shouldMaskWords ? 0 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var selectionMenu: some View {
        if model.selection != nil {
            Button("Ayah Actions", systemImage: "ellipsis.circle") { model.showActionsForSelection() }
            #if os(iOS)
            Button("Record from This Ayah", systemImage: "mic") { Task { await model.startRecording() } }
            #endif
            Button("Copy", systemImage: "doc.on.doc") { model.copySelection() }
            if model.recordingPhase == .correction {
                Button("Mark Mistake", systemImage: "exclamationmark.triangle") { model.markSelectionAsMistake() }
            }
        }
    }
}

private struct IdleControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        #if os(iOS)
        HStack(spacing: 8) {
            Text(model.selectedAyah.map { "Start at \($0.description)" } ?? "Tap a starting ayah")
                .font(.subheadline)
                .padding(.leading, 8)
            GlassIconButton(symbol: "mic.fill", label: "Record from the selected ayah", prominent: true, size: 44) {
                Task { await model.startRecording() }
            }
            .disabled(model.selectedAyah == nil || model.isStartingRecording)
        }
        #else
        GlassActionButton(title: "Review Recitations", symbol: "waveform") { model.showsHistory = true }
        #endif
    }
}

private struct RecordingDecisionControls: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            Text("Save recording for Mac review?")
                .font(.subheadline.weight(.medium))
            HStack(spacing: 12) {
                GlassActionButton(title: "Discard", symbol: "trash") {
                    Task { await model.finishRecording(save: false) }
                }
                GlassActionButton(title: "Save", symbol: "checkmark", prominent: true) {
                    Task { await model.finishRecording(save: true) }
                }
            }
            .disabled(model.isResolvingRecording)
        }
    }
}

private struct RecorderCard: View {
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label(model.recordingPhase == .paused ? "Paused" : "Recording",
                      systemImage: model.recordingPhase == .paused ? "pause.circle" : "record.circle.fill")
                    .foregroundStyle(model.recordingPhase == .paused ? Color.secondary : Color.red)
                Text(Duration.seconds(model.audio.recordingElapsed), format: .time(pattern: .minuteSecond))
                    .monospacedDigit()
                    .accessibilityLabel("Elapsed recording time")
            }
            .font(.headline)
            WaveformView(values: model.audio.waveform, frozen: model.recordingPhase == .paused)
                .frame(height: 42)
            HStack(spacing: 16) {
                GlassActionButton(
                    title: model.recordingPhase == .paused ? "Resume" : "Pause",
                    symbol: model.recordingPhase == .paused ? "play.fill" : "pause.fill"
                ) { model.toggleRecordingPause() }
                GlassActionButton(title: "Stop", symbol: "stop.fill", prominent: true, tint: .red) {
                    model.stopRecording()
                }
            }
        }
        .frame(maxWidth: 370)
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
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                GlassIconButton(symbol: "arrow.counterclockwise", label: "Reset playback", size: 36) { model.audio.resetPlayback() }
                GlassIconButton(symbol: "gobackward.10", label: "Back 10 seconds", size: 36) { model.audio.skip(by: -10) }
                GlassIconButton(
                    symbol: model.audio.isPlaying ? "pause.fill" : "play.fill",
                    label: model.audio.isPlaying ? "Pause recording" : "Play recording",
                    prominent: true,
                    size: 44
                ) { model.togglePlayback() }
                GlassIconButton(symbol: "goforward.10", label: "Forward 10 seconds", size: 36) { model.audio.skip(by: 10) }
                if model.recordingPhase == .correction {
                    GlassIconButton(symbol: "checkmark", label: "Complete correction", prominent: true, size: 36) {
                        model.completeCorrection()
                    }
                        .disabled(!model.canCompleteCorrection)
                } else {
                    GlassIconButton(symbol: "xmark", label: "Close review", prominent: true, size: 36) {
                        model.resetRecitation()
                    }
                }
            }

            if model.recordingPhase == .correction {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) {
                        brushButtons
                        ayahPickerControls
                        addMarkerButton
                        removeMarkerButton
                    }
                    HStack(spacing: 6) {
                        brushButtons
                        ayahMenu
                        addMarkerButton
                        removeMarkerButton
                    }
                }
            }

            AyahAudioTrack()
        }
        .frame(maxWidth: 820)
    }

    @ViewBuilder
    private var brushButtons: some View {
        correctionToolButton(.mark, title: "Mistake", symbol: "highlighter")
        correctionToolButton(.erase, title: "Erase", symbol: "eraser.fill")
    }

    @ViewBuilder
    private var ayahPickerControls: some View {
        GlassIconButton(symbol: "chevron.left", label: "Previous ayah", size: 34) {
            model.moveCorrectionAyah(by: -1)
        }
        ayahMenu
        GlassIconButton(symbol: "chevron.right", label: "Next ayah", size: 34) {
            model.moveCorrectionAyah(by: 1)
        }
    }

    private var addMarkerButton: some View {
        GlassIconButton(symbol: "plus.circle.fill", label: model.nextReviewAyah.map { "Mark start of ayah \($0)" } ?? "Add ayah start marker", size: 34) {
            model.addAyahStartMarker()
        }
        .disabled(model.nextReviewAyah == nil)
    }

    private var removeMarkerButton: some View {
        GlassIconButton(symbol: "minus.circle", label: "Remove last ayah start marker", size: 34) {
            model.removeLastAyahStartMarker()
        }
        .disabled(model.ayahBoundaries.count < 2)
    }

    @ViewBuilder
    private func correctionToolButton(_ tool: CorrectionBrushTool, title: String, symbol: String) -> some View {
        if model.correctionBrushTool == tool {
            correctionToolButtonBase(tool, title: title, symbol: symbol)
                .buttonStyle(.borderedProminent)
        } else {
            correctionToolButtonBase(tool, title: title, symbol: symbol)
                .buttonStyle(.bordered)
        }
    }

    private func correctionToolButtonBase(_ tool: CorrectionBrushTool, title: String, symbol: String) -> some View {
        Button { model.toggleCorrectionBrush(tool) } label: {
            Label(title, systemImage: symbol).font(.caption.weight(.semibold))
        }
        .controlSize(.small)
        .tint(quranAccent)
        .help(model.correctionBrushTool == tool ? "Turn off \(title.lowercased()) brush to scroll or select" : "Turn on \(title.lowercased()) brush")
    }

    @ViewBuilder
    private var ayahMenu: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            ayahMenuButton.buttonStyle(.glass)
        } else {
            ayahMenuButton.buttonStyle(.bordered)
        }
    }

    private var ayahMenuButton: some View {
        Menu {
            ForEach(model.correctionAyahs) { ayah in
                Button(ayah.description) { model.selectCorrectionAyah(ayah) }
            }
        } label: {
            HStack(spacing: 5) {
                Text("Ayah \(model.displayedCorrectionAyah?.description ?? "—")")
                    .monospacedDigit()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 92)
        }
        .accessibilityLabel("Choose the ayah at the playhead")
    }
}

private struct AyahAudioTrack: View {
    @Environment(QuranReaderModel.self) private var model
    @State private var draggingBoundary: AyahReference?

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geometry in
                ZStack {
                    Canvas { context, size in
                        drawSegments(context: &context, size: size)
                        drawWaveform(context: &context, size: size)
                        drawPlayhead(context: &context, size: size)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("ayah-audio-track"))
                            .onChanged { value in
                                guard draggingBoundary == nil, geometry.size.width > 0 else { return }
                                model.seekPlayback(to: time(at: value.location.x, width: geometry.size.width))
                            }
                    )

                    ForEach(Array(model.ayahBoundaries.dropFirst())) { boundary in
                        boundaryMarker(boundary, width: geometry.size.width)
                    }
                }
                .coordinateSpace(name: "ayah-audio-track")
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .frame(height: 48)

            HStack {
                Text(Duration.seconds(model.audio.playbackTime), format: .time(pattern: .minuteSecond))
                Spacer()
                Text(model.displayedCorrectionAyah.map { "Ayah \($0.description)" } ?? "Unassigned")
                    .fontWeight(.semibold)
                Spacer()
                Text(Duration.seconds(model.audio.playbackDuration), format: .time(pattern: .minuteSecond))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recitation audio track")
    }

    private func boundaryMarker(_ boundary: AyahAudioBoundary, width: CGFloat) -> some View {
        let x = xPosition(for: boundary.startTime, width: width)
        return VStack(spacing: 1) {
            Text("\(boundary.ayah.ayah)")
                .font(.caption2.bold())
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(quranAccent, in: Capsule())
                .foregroundStyle(.white)
            Capsule()
                .fill(quranAccent)
                .frame(width: 3, height: 29)
        }
        .frame(width: 28, height: 48)
        .position(x: x, y: 23)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("ayah-audio-track"))
                .onChanged { value in
                    if draggingBoundary != boundary.ayah {
                        draggingBoundary = boundary.ayah
                        model.beginAyahBoundaryEdit(boundary.ayah)
                    }
                    model.moveAyahBoundary(boundary.ayah, to: time(at: value.location.x, width: width))
                }
                .onEnded { _ in
                    draggingBoundary = nil
                    model.finishAyahBoundaryEdit()
                }
        )
        .accessibilityLabel("Start of ayah \(boundary.ayah.description)")
        .accessibilityValue(Duration.seconds(boundary.startTime).formatted(.time(pattern: .minuteSecond)))
        .accessibilityHint("Drag horizontally to adjust the ayah start")
    }

    private func drawSegments(context: inout GraphicsContext, size: CGSize) {
        let boundaries = model.ayahBoundaries
        guard model.audio.playbackDuration > 0 else { return }
        for (index, boundary) in boundaries.enumerated() {
            let start = xPosition(for: boundary.startTime, width: size.width)
            let endTime = index + 1 < boundaries.count ? boundaries[index + 1].startTime : model.audio.playbackDuration
            let end = xPosition(for: endTime, width: size.width)
            context.fill(
                Path(CGRect(x: start, y: 0, width: max(1, end - start), height: size.height)),
                with: .color(quranAccent.opacity(index.isMultiple(of: 2) ? 0.10 : 0.17))
            )
        }
    }

    private func drawWaveform(context: inout GraphicsContext, size: CGSize) {
        let values = model.waveformPeaks
        guard !values.isEmpty, size.width > 0 else {
            var line = Path()
            line.move(to: CGPoint(x: 8, y: size.height / 2))
            line.addLine(to: CGPoint(x: size.width - 8, y: size.height / 2))
            context.stroke(line, with: .color(.secondary.opacity(0.35)), lineWidth: 1)
            return
        }
        let bars = max(1, Int(size.width / 4))
        let midY = size.height / 2
        for index in 0..<bars {
            let source = min(values.count - 1, index * values.count / bars)
            let height = max(2, min(size.height - 8, values[source] * (size.height - 8)))
            let x = (CGFloat(index) + 0.5) * size.width / CGFloat(bars)
            var bar = Path()
            bar.move(to: CGPoint(x: x, y: midY - height / 2))
            bar.addLine(to: CGPoint(x: x, y: midY + height / 2))
            context.stroke(bar, with: .color(.primary.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }

    private func drawPlayhead(context: inout GraphicsContext, size: CGSize) {
        let x = xPosition(for: model.audio.playbackTime, width: size.width)
        var playhead = Path()
        playhead.move(to: CGPoint(x: x, y: 0))
        playhead.addLine(to: CGPoint(x: x, y: size.height))
        context.stroke(playhead, with: .color(.white.opacity(0.95)), lineWidth: 2)
    }

    private func xPosition(for time: TimeInterval, width: CGFloat) -> CGFloat {
        guard model.audio.playbackDuration > 0 else { return 0 }
        return width * min(max(time / model.audio.playbackDuration, 0), 1)
    }

    private func time(at x: CGFloat, width: CGFloat) -> TimeInterval {
        guard width > 0 else { return 0 }
        return model.audio.playbackDuration * min(max(x / width, 0), 1)
    }
}

private struct QuranGlassPanel<Content: View>: View {
    let isPill: Bool
    private let content: Content

    init(isPill: Bool = false, @ViewBuilder content: () -> Content) {
        self.isPill = isPill
        self.content = content()
    }

    private var shape: AnyShape {
        isPill ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            GlassEffectContainer(spacing: 6) {
                content
                    .padding(.horizontal, isPill ? 8 : 12)
                    .padding(.vertical, isPill ? 6 : 9)
                    .glassEffect(.regular, in: shape)
            }
        } else {
            content
                .padding(.horizontal, isPill ? 8 : 12)
                .padding(.vertical, isPill ? 6 : 9)
                .background(.ultraThinMaterial, in: shape)
                .overlay { shape.stroke(.white.opacity(0.28), lineWidth: 0.8) }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        }
    }
}

private struct GlassIconButton: View {
    let symbol: String
    let label: String
    var prominent = false
    var selected = false
    var size: CGFloat = 48
    let action: () -> Void

    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            if prominent || selected {
                baseButton
                    .buttonStyle(.glassProminent)
                    .tint(quranAccent)
            } else {
                baseButton.buttonStyle(.glass)
            }
        } else {
            baseButton
                .buttonStyle(.plain)
                .background {
                    Circle()
                        .fill(prominent || selected ? AnyShapeStyle(quranAccent.gradient) : AnyShapeStyle(.ultraThinMaterial))
                        .overlay { Circle().stroke(.white.opacity(0.34), lineWidth: 0.8) }
                }
                .foregroundStyle(prominent || selected ? .white : .primary)
        }
    }

    private var baseButton: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonBorderShape(.circle)
        .contentShape(Circle())
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct GlassActionButton: View {
    let title: String
    var symbol: String?
    var prominent = false
    var tint = quranAccent
    let action: () -> Void

    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            if prominent {
                baseButton.buttonStyle(.glassProminent).tint(tint)
            } else {
                baseButton.buttonStyle(.glass)
            }
        } else if prominent {
            baseButton.buttonStyle(.borderedProminent).tint(tint)
        } else {
            baseButton.buttonStyle(.bordered)
        }
    }

    private var baseButton: some View {
        Button(action: action) {
            if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
        }
        .fontWeight(.semibold)
        .controlSize(.large)
    }
}

#if os(macOS)
private struct MacTrackpadPageSwipeMonitor: NSViewRepresentable {
    var onSwipe: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSwipe: onSwipe)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(in: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onSwipe = onSwipe
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    @MainActor
    final class Coordinator {
        var onSwipe: (Int) -> Void
        private weak var view: NSView?
        private var monitor: Any?
        private var horizontalDistance: CGFloat = 0
        private var didFire = false

        init(onSwipe: @escaping (Int) -> Void) {
            self.onSwipe = onSwipe
        }

        func install(in view: NSView) {
            self.view = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self, weak view] event in
                guard let self, let view, event.window === view.window else { return event }
                let point = view.convert(event.locationInWindow, from: nil)
                guard view.bounds.contains(point) else { return event }
                self.handle(event)
                return event
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) {
            if event.type == .swipe {
                guard abs(event.deltaX) > abs(event.deltaY), event.deltaX != 0 else { return }
                onSwipe(event.deltaX > 0 ? 1 : -1)
                return
            }

            guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
            if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
                horizontalDistance = 0
                didFire = false
            }
            // Keep physical page directions when the system's scroll preference is reversed.
            let x = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaX : event.scrollingDeltaX
            let y = event.scrollingDeltaY
            guard abs(x) > abs(y) * 1.25 else { return }
            horizontalDistance += x
            if !didFire, abs(horizontalDistance) > 70 {
                didFire = true
                onSwipe(horizontalDistance > 0 ? 1 : -1)
            }
        }
    }
}
#endif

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
                    #if os(macOS)
                    ForEach(model.sessions.filter { session in
                        guard let ayah = model.selectedAyah else { return false }
                        return session.ayahs.contains(ayah)
                    }) { session in
                        Button {
                            dismiss()
                            Task { await model.chooseSession(session) }
                        } label: {
                            Label("Recording · \(session.createdAt.formatted(date: .abbreviated, time: .shortened))", systemImage: session.audioFilename == nil ? "icloud.slash" : "waveform")
                        }
                        .disabled(!model.hasRecordingAudio(session))
                    }
                    #endif
                }
                #if os(iOS)
                Section("Revision") {
                    Button {
                        dismiss()
                        Task { await model.startRecording() }
                    } label: { Label("Record from This Ayah", systemImage: "mic") }
                    .disabled(model.recordingPhase != .idle || model.isStartingRecording)
                }
                #endif
                Section("Study") {
                    ForEach(AyahMarkerKind.allCases) { kind in
                        let isMarked = model.selectionHasMarker(kind)
                        Button { model.toggleMarker(kind) } label: {
                            Label(isMarked ? "Remove \(kind.label)" : "Mark as \(kind.label)", systemImage: isMarked ? "checkmark.circle.fill" : kind.symbol)
                        }
                    }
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
        #if os(macOS)
        .frame(minWidth: 470, minHeight: 520)
        #endif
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

    var body: some View {
        NavigationStack {
            RecitationsList { dismiss() }
                .navigationTitle("Recitations")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 480)
        #endif
    }
}

private struct RecitationsList: View {
    @Environment(QuranReaderModel.self) private var model
    var onOpen: () -> Void = {}

    var body: some View {
        List(model.sessions) { session in
            #if os(macOS)
            Button {
                onOpen()
                Task { await model.chooseSession(session) }
            } label: {
                recitationRow(session)
            }
            .buttonStyle(.plain)
            .disabled(!model.hasRecordingAudio(session))
            #else
            recitationRow(session)
            #endif
        }
        .overlay {
            if model.sessions.isEmpty {
                ContentUnavailableView("No recitations", systemImage: "mic.slash",
                                       description: Text("Record on your iPhone to add a recitation."))
            }
        }
    }

    private func recitationRow(_ session: RecitationSession) -> some View {
        HStack(spacing: 12) {
            Image(systemName: session.completedAt == nil ? "waveform" : "checkmark.circle.fill")
                .font(.title2).foregroundStyle(quranAccent)
            VStack(alignment: .leading, spacing: 4) {
                Text(session.rangeLabel).font(.headline)
                Text(session.createdAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                Text(sessionStatus(session)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Duration.seconds(session.duration), format: .time(pattern: .minuteSecond))
                .monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func sessionStatus(_ session: RecitationSession) -> String {
        #if os(macOS)
        if !model.hasRecordingAudio(session) {
            return session.audioFilename == nil ? "Audio unavailable" : "Waiting for audio from \(session.originDeviceName)"
        }
        #endif
        return session.completedAt == nil ? "Awaiting Mac review" : "Reviewed"
    }
}

private struct QuranProgressView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(QuranReaderModel.self) private var model
    @State private var period: RecitationStatsPeriod = .lifetime
    var isEmbedded = false
    var onToggleSidebar: (() -> Void)? = nil
    var onOpenPage: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Mushaf Progress").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 7)], spacing: 7) {
                        ForEach(1...604, id: \.self) { page in
                            let progress = model.pageProgress(page)
                            Button {
                                Task {
                                    await model.go(to: page)
                                    if isEmbedded { onOpenPage() } else { dismiss() }
                                }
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
            .navigationTitle(isEmbedded ? "Statistics" : "Progress")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                if let onToggleSidebar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Show Sidebar", systemImage: "sidebar.left", action: onToggleSidebar)
                            .labelStyle(.iconOnly)
                    }
                }
                #endif
                if !isEmbedded {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: isEmbedded ? nil : 700, minHeight: isEmbedded ? nil : 720)
        #endif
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
