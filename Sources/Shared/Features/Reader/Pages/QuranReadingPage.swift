import QvpKit
import SwiftUI

struct QuranReadingPage: View {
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
                    .modifier(HideTopScrollEdgeEffect())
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
                .onChange(of: topInset) { _, _ in
                    configurePageLayout(controller, viewportHeight: viewportHeight)
                }
                .onChange(of: bottomInset) { _, _ in
                    configurePageLayout(controller, viewportHeight: viewportHeight)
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
        ZStack(alignment: .topLeading) {
            QvpPageCanvas(controller: controller)
            AyahMarkersOverlay(
                controller: controller,
                interactive: interactive,
                onSelect: interactive ? { surah, ayah in
                    model.selectAyahFromMarker(surah: surah, ayah: ayah)
                } : nil
            )
            SurahHeadersOverlay(controller: controller)
        }
        .opacity(model.shouldMaskWords ? 0 : 1)
        .allowsHitTesting(interactive && !model.shouldMaskWords)
        .accessibilityHidden(!interactive || model.shouldMaskWords)
        .accessibilityLabel(interactive ? "Quran page \(number) of 604" : "")
        .highPriorityGesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .local)
                .onChanged { model.updateCorrectionBrush(at: $0.location) }
                .onEnded { _ in model.endCorrectionBrush() },
            including: interactive && model.recordingPhase == .correction && model.correctionBrushTool != nil ? .all : .none
        )
        .contextMenu { if interactive { selectionMenu } }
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
