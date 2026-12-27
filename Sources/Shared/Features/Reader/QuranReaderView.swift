import QvpKit
import SwiftUI
#if os(macOS)
import AppKit
#endif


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
    @State private var settingsDrawerIsOpen = false
    #else
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    #endif
    @State private var pageDragOffset: CGFloat = 0
    @State private var pageTurnOpacity = 1.0
    @State private var isTurningPage = false
    @State private var readerFullFrame: CGRect = .zero
    @State private var readerSafeFrame: CGRect = .zero
    @State private var readerSafeAreaInsets = EdgeInsets()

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
                settingsDrawerIsOpen = false
                #endif
            }
        }
        .onChange(of: model.showsLocator) { _, shows in
            #if os(iOS)
            if shows { settingsDrawerIsOpen = false }
            #endif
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
            .accessibilityHidden(sidebarIsOpen || settingsDrawerIsOpen)
            .overlay(alignment: .topLeading) {
                if sidebarIsOpen { phoneSidebar }
            }
            .overlay {
                SettingsSidebarDrawer(
                    isOpen: settingsDrawerIsOpen,
                    reduceMotion: reduceMotion
                ) {
                    settingsDrawerIsOpen = false
                }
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
                .foregroundStyle(readerInk)
                .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
    }

    private func toggleSidebar() {
        settingsDrawerIsOpen = false
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.26)) { sidebarIsOpen.toggle() }
    }

    private func toggleSettingsDrawer() {
        if sidebarIsOpen {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.26)) { sidebarIsOpen = false }
        }
        settingsDrawerIsOpen.toggle()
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
                            if destination == .settings {
                                withAnimation(reduceMotion ? nil : .smooth(duration: 0.20)) {
                                    sidebarIsOpen = false
                                }
                                settingsDrawerIsOpen = true
                            } else {
                                sidebarDestination = destination
                                toggleSidebar()
                            }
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
        #if os(iOS)
        ZStack {
            GeometryReader { geometry in
                let fullFrame = geometry.frame(in: .global)
                ZStack {
                    readerBackground
                    if colorScheme == .light {
                        quranLightPaperColor
                    }
                    pageViewer(
                        topInset: readerInsets.top,
                        bottomInset: readerInsets.bottom
                    )
                    ReaderGradientScrims(
                        topHeight: readerInsets.top + 70,
                        bottomHeight: readerInsets.bottom + 64,
                        isDark: colorScheme == .dark
                    )
                }
                .onAppear { readerFullFrame = fullFrame }
                .onChange(of: fullFrame) { _, newFrame in readerFullFrame = newFrame }
            }
            .ignoresSafeArea()

            // The page intentionally ignores the safe area so its paper reaches every edge.
            // Read the un-ignored safe-area frame alongside it to learn how much chrome
            // (status bar, floating glass bars, home indicator) the page content must clear.
            GeometryReader { geometry in
                let safeFrame = geometry.frame(in: .global)
                let safeInsets = geometry.safeAreaInsets
                Color.clear
                    .onAppear {
                        readerSafeFrame = safeFrame
                        readerSafeAreaInsets = safeInsets
                    }
                    .onChange(of: safeFrame) { _, newFrame in
                        readerSafeFrame = newFrame
                        readerSafeAreaInsets = safeInsets
                    }
                    .onChange(of: safeInsets) { _, newInsets in
                        readerSafeFrame = safeFrame
                        readerSafeAreaInsets = newInsets
                    }
            }
            .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            QuranReaderTopBar(isSettingsOpen: settingsDrawerIsOpen) { toggleSettingsDrawer() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            QuranReaderBottomBar()
        }
        #else
        // macOS keeps its native window toolbar and playback dock as the documented
        // platform limitation for the floating glass chrome.
        NavigationStack {
            ZStack {
                GeometryReader { geometry in
                    let fullFrame = geometry.frame(in: .global)
                    ZStack {
                        readerBackground
                        if colorScheme == .light {
                            quranLightPaperColor
                        }
                        pageViewer(
                            topInset: readerInsets.top,
                            bottomInset: readerInsets.bottom
                        )
                    }
                    .onAppear { readerFullFrame = fullFrame }
                    .onChange(of: fullFrame) { _, newFrame in readerFullFrame = newFrame }
                }

                GeometryReader { geometry in
                    let safeFrame = geometry.frame(in: .global)
                    let safeInsets = geometry.safeAreaInsets
                    Color.clear
                        .onAppear {
                            readerSafeFrame = safeFrame
                            readerSafeAreaInsets = safeInsets
                        }
                        .onChange(of: safeFrame) { _, newFrame in
                            readerSafeFrame = newFrame
                            readerSafeAreaInsets = safeInsets
                        }
                        .onChange(of: safeInsets) { _, newInsets in
                            readerSafeFrame = safeFrame
                            readerSafeAreaInsets = newInsets
                        }
                }
                .allowsHitTesting(false)
            }
            .navigationTitle("")
            .toolbar { readerToolbar }
            .safeAreaInset(edge: .bottom, spacing: 0) { ReaderPlaybackDock() }
        }
        #endif
    }

    /// Insets covered by the overlaid chrome. Depending on how SwiftUI proposes the
    /// safe-area geometry, the inset is either reported directly or visible as the gap
    /// between the full-bleed frame and the safe-area frame; use whichever is larger.
    private var readerInsets: EdgeInsets {
        guard readerFullFrame.width > 0, readerFullFrame.height > 0,
              readerSafeFrame.width > 0, readerSafeFrame.height > 0 else {
            return EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        }
        let topByFrame = max(0, readerSafeFrame.minY - readerFullFrame.minY)
        let bottomByFrame = max(0, readerFullFrame.maxY - readerSafeFrame.maxY)
        return EdgeInsets(
            top: max(readerSafeAreaInsets.top, topByFrame),
            leading: 0,
            bottom: max(readerSafeAreaInsets.bottom, bottomByFrame),
            trailing: 0
        )
    }

    private var readerInk: Color {
        Color(cgColor: QvpColor.cgColor(model.inkColor))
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
                let direction = QuranPageNavigation.offset(forHorizontalTranslation: horizontal)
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
            pageDragOffset = direction > 0 ? travel : -travel
            pageTurnOpacity = 0.18
        }
        try? await Task.sleep(for: .milliseconds(120))
        await model.movePage(by: direction)
        pageDragOffset = direction > 0 ? -travel : travel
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
                    Text(model.toolbarTitle)
                        .font(.headline)
                        .foregroundStyle(readerInk)
                    Text(model.toolbarSubtitle)
                        .font(.caption2)
                        .foregroundStyle(readerInk.opacity(0.62))
                }
                .frame(minWidth: 170)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open chapters, parts, bookmarks, notes, and recent reading")
            .accessibilityValue(model.toolbarSubtitle)
            .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showsSearch = true } label: {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(readerInk)
            }
                .help("Search the Quran")
                .disabled(model.shouldMaskWords || model.isStartingRecording)
        }
    }
}
