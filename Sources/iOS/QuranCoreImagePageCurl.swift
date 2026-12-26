import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import QvpKit
import QuartzCore
import SwiftUI
import UIKit

/// Interactive iOS page turn built on Core Image's `CIPageCurlTransition`.
///
/// The live Quran page is a SwiftUI hosting controller so word selection and the reading
/// canvas keep working at rest. While the reader drags horizontally, the live page is covered
/// by a render view that feeds snapshots of the current and destination pages through
/// `CIFilter.pageCurlTransition()`; the filter's `time` follows the finger, so dragging back
/// rewinds the curl. Releasing short of the commit threshold animates the curl back to the
/// current page; releasing past it finishes the curl and advances the model.
struct QuranCoreImagePageCurl<Page: View>: UIViewControllerRepresentable {
    let model: QuranReaderModel
    let pageNumber: Int
    let turnRequest: Int
    let colorScheme: ColorScheme
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    let content: (Int, QvpCanvasController?) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> PageCurlContainerController {
        let controller = PageCurlContainerController()
        controller.view.backgroundColor = .clear
        controller.view.clipsToBounds = true
        context.coordinator.attach(to: controller)
        return controller
    }

    func updateUIViewController(_ controller: PageCurlContainerController, context: Context) {
        context.coordinator.update(self, in: controller)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var parent: QuranCoreImagePageCurl
        private weak var container: PageCurlContainerController?
        private var pageHost: PageHost?
        private var curlView: CurlRenderView?
        private var panRecognizer: UIPanGestureRecognizer?

        private var handledTurnRequest: Int
        private var livePageNumber = 0
        private var liveColorScheme: ColorScheme?
        private var liveTopInset: CGFloat = 0
        private var liveBottomInset: CGFloat = 0

        private enum Phase {
            case idle
            case dragging
            case settling
            case committing
        }
        private var phase: Phase = .idle
        private var curlDirection = 0
        private var curlTargetPage = 0
        private var curlProgress: Float = 0
        private var animationTask: Task<Void, Never>?
        private var preloadTask: Task<Void, Never>?

        private struct SnapshotKey: Hashable {
            let page: Int
            let width: Int
            let height: Int
            let dark: Bool
            let topInset: CGFloat
            let bottomInset: CGFloat
            let paperColor: UInt32
        }
        private var snapshotCache: [SnapshotKey: UIImage] = [:]

        init(_ parent: QuranCoreImagePageCurl) {
            self.parent = parent
            handledTurnRequest = parent.turnRequest
            super.init()
        }

        // MARK: - Lifecycle

        func attach(to controller: PageCurlContainerController) {
            container = controller
            let page = makePageHost(number: parent.pageNumber, bounds: controller.view.bounds)
            controller.addChild(page)
            controller.view.addSubview(page.view)
            page.didMove(toParent: controller)
            pageHost = page
            livePageNumber = parent.pageNumber
            liveColorScheme = parent.colorScheme
            liveTopInset = parent.topInset
            liveBottomInset = parent.bottomInset

            let overlay = CurlRenderView(frame: controller.view.bounds)
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.isHidden = true
            overlay.isUserInteractionEnabled = false
            controller.view.addSubview(overlay)
            curlView = overlay

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.cancelsTouchesInView = true
            controller.view.addGestureRecognizer(pan)
            panRecognizer = pan

            controller.onLayout = { [weak self, weak controller] in
                guard let self, let controller else { return }
                self.layout(in: controller)
            }
            layout(in: controller)
            schedulePreloadNeighbors()
        }

        func update(_ parent: QuranCoreImagePageCurl, in controller: PageCurlContainerController) {
            self.parent = parent
            layout(in: controller)

            let appearanceChanged = liveColorScheme != parent.colorScheme
                || liveTopInset != parent.topInset
                || liveBottomInset != parent.bottomInset
            if appearanceChanged {
                invalidateSnapshots(keepingAround: parent.pageNumber)
            }

            let pageChanged = livePageNumber != parent.pageNumber
            if pageChanged || appearanceChanged {
                refreshPageHost(number: parent.pageNumber)
                if pageChanged {
                    invalidateSnapshots(keepingAround: parent.pageNumber)
                    schedulePreloadNeighbors()
                }
            }

            if let panRecognizer {
                let enabled = acceptsCurl
                if panRecognizer.isEnabled != enabled { panRecognizer.isEnabled = enabled }
            }

            processPendingTurnRequest()
        }

        private func layout(in controller: PageCurlContainerController) {
            let bounds = controller.view.bounds
            if let host = pageHost, host.view.frame != bounds {
                host.view.frame = bounds
            }
            if let curlView, curlView.frame != bounds {
                curlView.frame = bounds
            }
        }

        private var acceptsCurl: Bool {
            !parent.model.isStartingRecording
                && parent.model.correctionBrushTool == nil
                && parent.model.currentPage != nil
                && !parent.model.isLoadingPage
                && parent.model.isPrepared
        }

        private var isCurlBusy: Bool { phase != .idle }

        // MARK: - Live page host

        private func makePageHost(number: Int, bounds: CGRect) -> PageHost {
            let root = makeRootView(number: number)
            let host = PageHost(
                number: number,
                model: parent.model,
                colorScheme: parent.colorScheme,
                topInset: parent.topInset,
                bottomInset: parent.bottomInset,
                content: root
            )
            host.view.frame = bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            return host
        }

        private func makeRootView(number: Int) -> AnyView {
            let preview: QvpCanvasController?
            if number == parent.model.pageNumber {
                preview = nil
            } else {
                preview = parent.model.pagePreview(number)
                if let preview {
                    preview.padTop = parent.topInset + 10
                    preview.padBottom = parent.bottomInset + 10
                }
            }
            let page = parent.content(number, preview)
            return AnyView(page.environment(\.colorScheme, parent.colorScheme))
        }

        private func refreshPageHost(number: Int) {
            guard let pageHost else { return }
            let root = makeRootView(number: number)
            pageHost.number = number
            pageHost.colorScheme = parent.colorScheme
            pageHost.topInset = parent.topInset
            pageHost.bottomInset = parent.bottomInset
            pageHost.rootView = root
            livePageNumber = number
            liveColorScheme = parent.colorScheme
            liveTopInset = parent.topInset
            liveBottomInset = parent.bottomInset
        }

        // MARK: - Snapshot capture

        private var screenScale: CGFloat {
            let scale = container?.traitCollection.displayScale ?? 0
            return scale > 0 ? scale : 3
        }

        private func currentPixelSize() -> CGSize {
            let bounds = container?.view.bounds.size ?? .zero
            let scale = screenScale
            return CGSize(
                width: max(1, (bounds.width * scale).rounded()),
                height: max(1, (bounds.height * scale).rounded())
            )
        }

        private func snapshotKey(for page: Int, pixelSize: CGSize) -> SnapshotKey {
            SnapshotKey(
                page: page,
                width: Int(pixelSize.width),
                height: Int(pixelSize.height),
                dark: parent.colorScheme == .dark,
                topInset: parent.topInset,
                bottomInset: parent.bottomInset,
                paperColor: parent.model.paperColor
            )
        }

        private func captureLivePage() -> UIImage? {
            guard let view = pageHost?.view, view.bounds.width > 1, view.bounds.height > 1 else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = screenScale
            format.opaque = true
            format.preferredRange = .standard
            let renderer = UIGraphicsImageRenderer(bounds: view.bounds, format: format)
            return renderer.image { context in
                if !view.drawHierarchy(in: view.bounds, afterScreenUpdates: false) {
                    view.layer.render(in: context.cgContext)
                }
            }
        }

        private func snapshotImage(for page: Int) -> UIImage? {
            let pixelSize = currentPixelSize()
            let key = snapshotKey(for: page, pixelSize: pixelSize)
            if let cached = snapshotCache[key] { return cached }
            guard page >= 1 && page <= 604 else { return nil }

            let image = renderPageSnapshot(page)
            if let image {
                snapshotCache[key] = image
                trimSnapshotCache(keepingAround: parent.pageNumber)
            }
            return image
        }

        private func renderPageSnapshot(_ number: Int) -> UIImage? {
            guard let controller = container else { return nil }
            let pointSize = controller.view.bounds.size
            guard pointSize.width > 1, pointSize.height > 1 else { return nil }

            let preview: QvpCanvasController?
            if number == parent.model.pageNumber {
                preview = nil
            } else {
                preview = parent.model.pagePreview(number)
                if let preview {
                    preview.padTop = parent.topInset + 10
                    preview.padBottom = parent.bottomInset + 10
                } else {
                    return nil
                }
            }

            let page = parent.content(number, preview)
            let root = AnyView(page.environment(\.colorScheme, parent.colorScheme))
            let host = UIHostingController(rootView: root)
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            host.view.frame = CGRect(origin: .zero, size: pointSize)
            host.view.autoresizingMask = []
            host.view.translatesAutoresizingMaskIntoConstraints = true

            controller.addChild(host)
            // Place the snapshot host behind the live page while it lays out; the whole
            // operation is synchronous, so it never flashes on screen.
            controller.view.insertSubview(host.view, at: 0)
            host.didMove(toParent: controller)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()

            let format = UIGraphicsImageRendererFormat()
            format.scale = screenScale
            format.opaque = true
            format.preferredRange = .standard
            let renderer = UIGraphicsImageRenderer(size: pointSize, format: format)
            let image = renderer.image { context in
                if !host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) {
                    host.view.layer.render(in: context.cgContext)
                }
            }

            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
            return image
        }

        private func invalidateSnapshots(keepingAround page: Int) {
            snapshotCache = snapshotCache.filter { key, _ in
                abs(key.page - page) <= 1
            }
        }

        private func trimSnapshotCache(keepingAround page: Int) {
            if snapshotCache.count > 4 {
                snapshotCache = snapshotCache.filter { abs($0.key.page - page) <= 1 }
            }
            if snapshotCache.count > 4 {
                snapshotCache.removeAll()
            }
        }

        private func schedulePreloadNeighbors() {
            preloadTask?.cancel()
            let center = parent.pageNumber
            guard center >= 1 && center <= 604, parent.model.isPrepared else { return }
            preloadTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.parent.pageNumber == center,
                      !self.isCurlBusy else { return }
                if center < 604 { _ = self.snapshotImage(for: center + 1) }
                try? await Task.sleep(for: .milliseconds(1))
                guard !Task.isCancelled, self.parent.pageNumber == center,
                      !self.isCurlBusy else { return }
                if center > 1 { _ = self.snapshotImage(for: center - 1) }
            }
        }

        // MARK: - Gesture

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === panRecognizer,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let container else { return true }
            guard acceptsCurl, !isCurlBusy, pageHost?.isTrackingSelection != true else { return false }
            let translation = pan.translation(in: container.view)
            let velocity = pan.velocity(in: container.view)
            let mostlyHorizontal = abs(translation.x) > abs(translation.y) * 1.15
                || (abs(velocity.x) > abs(velocity.y) * 1.15 && abs(velocity.x) > 80)
            guard mostlyHorizontal else { return false }
            let horizontal = abs(translation.x) > 1 ? translation.x : velocity.x
            guard horizontal != 0 else { return false }
            let direction = horizontal < 0 ? 1 : -1
            guard (1...604).contains(parent.model.pageNumber + direction) else { return false }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard gestureRecognizer === panRecognizer || otherGestureRecognizer === panRecognizer else {
                return false
            }
            // Let the vertical SwiftUI scroll view coexist; only a horizontal pan starts a curl.
            return otherGestureRecognizer is UIPanGestureRecognizer
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let container else { return }
            let translation = pan.translation(in: container.view)
            let velocity = pan.velocity(in: container.view)
            let width = max(container.view.bounds.width, 1)

            switch pan.state {
            case .began:
                let horizontal = abs(translation.x) > 1 ? translation.x : velocity.x
                let direction = horizontal < 0 ? 1 : -1
                beginInteractiveCurl(direction: direction, translationX: translation.x, width: width)

            case .changed:
                guard phase == .dragging else { return }
                updateInteractiveCurl(translationX: translation.x, width: width)

            case .ended, .cancelled, .failed:
                guard phase == .dragging else { return }
                finishInteractiveCurl(
                    translationX: translation.x,
                    velocityX: velocity.x,
                    width: width,
                    cancelled: pan.state == .cancelled || pan.state == .failed
                )

            default:
                break
            }
        }

        private func beginInteractiveCurl(direction: Int, translationX: CGFloat, width: CGFloat) {
            guard phase == .idle, acceptsCurl, container != nil else { return }
            let target = parent.model.pageNumber + direction
            guard (1...604).contains(target) else { return }
            guard let source = captureLivePage(), let targetImage = snapshotImage(for: target) else { return }
            guard prepareCurl(source: source, target: targetImage, direction: direction) else { return }
            curlDirection = direction
            curlTargetPage = target
            phase = .dragging
            curlProgress = progressFor(translationX: translationX, width: width)
            showCurl(at: curlProgress)
        }

        private func updateInteractiveCurl(translationX: CGFloat, width: CGFloat) {
            let progress = progressFor(translationX: translationX, width: width)
            guard abs(progress - curlProgress) > 0.0005 else { return }
            curlProgress = progress
            curlView?.setTime(progress)
        }

        private func progressFor(translationX: CGFloat, width: CGFloat) -> Float {
            let distance = curlDirection > 0 ? -translationX : translationX
            let raw = distance / width
            return Float(min(max(raw, 0), 1))
        }

        private func finishInteractiveCurl(
            translationX: CGFloat,
            velocityX: CGFloat,
            width: CGFloat,
            cancelled: Bool
        ) {
            if cancelled {
                settleCurl(to: 0, commit: false)
                return
            }
            let current = progressFor(translationX: translationX, width: width)
            let predictedTranslation = translationX + velocityX * 0.18
            let predicted = progressFor(translationX: predictedTranslation, width: width)
            let directionalVelocity = curlDirection > 0 ? -velocityX : velocityX
            let shouldCommit = current >= 0.35 || (predicted >= 0.5 && directionalVelocity > 250)
            settleCurl(to: shouldCommit ? 1 : 0, commit: shouldCommit)
        }

        // MARK: - Programmatic turns

        private func processPendingTurnRequest() {
            guard parent.turnRequest != handledTurnRequest else { return }
            guard phase == .idle, acceptsCurl else { return }
            let request = parent.turnRequest
            let offset = request > handledTurnRequest ? 1 : -1
            handledTurnRequest = request
            let target = parent.model.pageNumber + offset
            guard (1...604).contains(target) else { return }

            guard let source = captureLivePage(), let targetImage = snapshotImage(for: target),
                  prepareCurl(source: source, target: targetImage, direction: offset) else {
                // If snapshot rendering is unavailable for any reason, still turn the page.
                Task { @MainActor [weak self] in
                    await self?.parent.model.movePage(to: target)
                }
                return
            }
            curlDirection = offset
            curlTargetPage = target
            phase = .settling
            curlProgress = 0
            showCurl(at: 0)
            animateCurl(from: 0, to: 1, duration: 0.5, easeInOut: true) { [weak self] in
                self?.commitCurl()
            }
        }

        // MARK: - Curl pipeline

        private func prepareCurl(source: UIImage, target: UIImage, direction: Int) -> Bool {
            guard let curlView, let container else { return false }
            let pixelSize = currentPixelSize()
            let extent = CGRect(origin: .zero, size: pixelSize)
            guard let sourceImage = ciImage(from: source, pixelSize: pixelSize),
                  let targetImage = ciImage(from: target, pixelSize: pixelSize) else { return false }
            // The underside of a turning page is in shadow; darken the destination page image
            // a little so the curl has depth instead of looking like a flat second copy.
            let shading = CIFilter.colorControls()
            shading.inputImage = targetImage
            shading.brightness = -0.13
            shading.contrast = 1.03
            shading.saturation = 0.92
            let backside = shading.outputImage?.cropped(to: extent) ?? targetImage
            let angle: CGFloat = direction > 0 ? .pi : 0
            let radius = max(min(pixelSize.width, pixelSize.height) * 0.13, 72)
            curlView.configure(
                source: sourceImage,
                target: targetImage,
                backside: backside,
                angle: angle,
                radius: radius,
                extent: extent
            )
            // Keep the overlay aligned with the container for this gesture.
            curlView.frame = container.view.bounds
            return true
        }

        private func ciImage(from image: UIImage, pixelSize: CGSize) -> CIImage? {
            guard let cgImage = image.cgImage else { return nil }
            var ci = CIImage(cgImage: cgImage)
            let extent = ci.extent
            guard extent.width > 0, extent.height > 0 else { return nil }
            if abs(extent.width - pixelSize.width) > 0.5 || abs(extent.height - pixelSize.height) > 0.5 {
                ci = ci.transformed(by: CGAffineTransform(
                    scaleX: pixelSize.width / extent.width,
                    y: pixelSize.height / extent.height
                ))
            }
            let normalized = ci.extent
            if abs(normalized.origin.x) > 0.01 || abs(normalized.origin.y) > 0.01 {
                ci = ci.transformed(by: CGAffineTransform(
                    translationX: -normalized.origin.x,
                    y: -normalized.origin.y
                ))
            }
            return ci
        }

        private func showCurl(at progress: Float) {
            guard let curlView else { return }
            curlProgress = progress
            pageHost?.view.isUserInteractionEnabled = false
            curlView.isHidden = false
            curlView.superview?.bringSubviewToFront(curlView)
            curlView.setTime(progress)
        }

        private func settleCurl(to value: Float, commit: Bool) {
            phase = .settling
            let from = curlProgress
            let distance = abs(value - from)
            let duration: TimeInterval
            if commit {
                duration = max(0.12, 0.30 * Double(1 - from))
            } else {
                duration = max(0.14, 0.34 * Double(distance))
            }
            animateCurl(from: from, to: value, duration: duration, easeInOut: false) { [weak self] in
                guard let self else { return }
                if commit {
                    self.commitCurl()
                } else {
                    self.cancelCurl()
                }
            }
        }

        private func animateCurl(
            from: Float,
            to: Float,
            duration: TimeInterval,
            easeInOut: Bool,
            completion: @escaping @MainActor () -> Void
        ) {
            animationTask?.cancel()
            let start = CACurrentMediaTime()
            let safeDuration = max(duration, 0.01)
            animationTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    let elapsed = CACurrentMediaTime() - start
                    let fraction = min(max(elapsed / safeDuration, 0), 1)
                    let eased: Double
                    if easeInOut {
                        eased = fraction < 0.5
                            ? 2 * fraction * fraction
                            : 1 - pow(-2 * fraction + 2, 2) / 2
                    } else {
                        eased = 1 - pow(1 - fraction, 3)
                    }
                    let value = from + (to - from) * Float(eased)
                    self?.curlProgress = value
                    self?.curlView?.setTime(value)
                    if fraction >= 1 { break }
                    try? await Task.sleep(for: .milliseconds(8))
                }
                guard !Task.isCancelled else { return }
                completion()
            }
        }

        private func cancelCurl() {
            animationTask = nil
            curlView?.isHidden = true
            curlProgress = 0
            curlDirection = 0
            curlTargetPage = 0
            phase = .idle
            pageHost?.view.isUserInteractionEnabled = true
            processPendingTurnRequest()
        }

        private func commitCurl() {
            animationTask = nil
            phase = .committing
            let target = curlTargetPage
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.parent.model.movePage(to: target)
                guard self.phase == .committing else { return }
                // Refresh the live page behind the opaque target image before removing it.
                self.refreshPageHost(number: target)
                self.container?.view.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(24))
                guard self.phase == .committing else { return }
                self.curlView?.isHidden = true
                self.curlProgress = 0
                self.curlDirection = 0
                self.curlTargetPage = 0
                self.phase = .idle
                self.pageHost?.view.isUserInteractionEnabled = true
                self.invalidateSnapshots(keepingAround: target)
                self.schedulePreloadNeighbors()
                self.processPendingTurnRequest()
            }
        }

        // MARK: - Word selection host

        @MainActor
        final class PageHost: UIHostingController<AnyView>, UIGestureRecognizerDelegate {
            var number: Int
            var colorScheme: ColorScheme
            var topInset: CGFloat
            var bottomInset: CGFloat
            private weak var model: QuranReaderModel?
            private var selectionRecognizer: UILongPressGestureRecognizer?
            private var isSelecting = false
            private(set) var isTrackingSelection = false

            init(
                number: Int,
                model: QuranReaderModel,
                colorScheme: ColorScheme,
                topInset: CGFloat,
                bottomInset: CGFloat,
                content: AnyView
            ) {
                self.number = number
                self.model = model
                self.colorScheme = colorScheme
                self.topInset = topInset
                self.bottomInset = bottomInset
                super.init(rootView: content)
                safeAreaRegions = []
            }

            @MainActor required dynamic init?(coder: NSCoder) {
                fatalError("Quran pages are created by the page controller.")
            }

            override func viewDidLoad() {
                super.viewDidLoad()
                // The engine's selection gesture is a SwiftUI long-press + drag sequence, which
                // never lets movement fail out to an enclosing pan. A UIKit long press fails on
                // movement before its delay, so a swipe still starts the curl; holding still for
                // the delay turns the same touch into word selection.
                let recognizer = UILongPressGestureRecognizer(
                    target: self,
                    action: #selector(handleWordSelection(_:))
                )
                recognizer.minimumPressDuration = 0.35
                recognizer.allowableMovement = 10
                recognizer.cancelsTouchesInView = true
                recognizer.delegate = self
                view.addGestureRecognizer(recognizer)
                selectionRecognizer = recognizer
            }

            func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
                guard gestureRecognizer === selectionRecognizer,
                      let model,
                      model.pageNumber == number,
                      model.isSelectionGestureEnabled else { return false }
                return model.canBeginSelection(atViewPoint: canvasPoint(gestureRecognizer.location(in: view)))
            }

            func gestureRecognizer(
                _ gestureRecognizer: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
            ) -> Bool {
                // Word selection owns the touch once it begins; context menus still receive
                // the same long press.
                if otherGestureRecognizer is UILongPressGestureRecognizer { return true }
                let name = String(describing: type(of: otherGestureRecognizer))
                return name.localizedCaseInsensitiveContains("ContextMenu")
            }

            @objc private func handleWordSelection(_ recognizer: UILongPressGestureRecognizer) {
                guard let model, model.pageNumber == number else { return }
                let point = canvasPoint(recognizer.location(in: view))
                switch recognizer.state {
                case .began:
                    isTrackingSelection = true
                    isSelecting = false
                case .changed:
                    if isSelecting {
                        model.updateSelectionDrag(atViewPoint: point)
                    } else {
                        isSelecting = model.beginSelection(atViewPoint: point)
                    }
                case .ended, .cancelled, .failed:
                    isTrackingSelection = false
                    isSelecting = false
                    model.endSelectionDrag()
                default:
                    break
                }
            }

            /// Points delivered to the page host are in host coordinates. When the page is taller
            /// than the viewport it lives inside SwiftUI's vertical scroll view, whose content
            /// coordinates match the canvas; otherwise the canvas fills the host at its origin.
            private func canvasPoint(_ pointInHost: CGPoint) -> CGPoint {
                guard let scrollView = firstScrollView(in: view) else { return pointInHost }
                return view.convert(pointInHost, to: scrollView)
            }

            private func firstScrollView(in root: UIView) -> UIScrollView? {
                for subview in root.subviews {
                    if let scrollView = subview as? UIScrollView { return scrollView }
                    if let found = firstScrollView(in: subview) { return found }
                }
                return nil
            }
        }
    }
}

// MARK: - Container

final class PageCurlContainerController: UIViewController {
    var onLayout: (() -> Void)?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        onLayout?()
    }
}

// MARK: - Core Image render view

/// Displays the output of `CIFilter.pageCurlTransition()` at an arbitrary `time`.
/// Uses an `MTKView` with a Metal-backed `CIContext` for smooth interactive rendering,
/// falling back to a `UIImageView` if Metal is unavailable.
@MainActor
private final class CurlRenderView: UIView {
    private var filter: (any CIFilter & CIPageCurlTransition)?
    private var extent: CGRect = .zero
    private var time: Float = 0

    private var metalView: MTKView?
    private var metalRenderer: CurlMetalRenderer?
    private var fallbackView: UIImageView?
    private var fallbackContext: CIContext?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false

        if let device = MTLCreateSystemDefaultDevice(),
           let queue = device.makeCommandQueue() {
            let view = MTKView(frame: bounds, device: device)
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.backgroundColor = .clear
            view.isOpaque = false
            view.framebufferOnly = false
            view.isPaused = true
            view.enableSetNeedsDisplay = true
            view.autoResizeDrawable = true
            view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            let renderer = CurlMetalRenderer(
                device: device,
                commandQueue: queue,
                drawableSizeProvider: { [weak view] in view?.drawableSize ?? .zero }
            )
            view.delegate = renderer
            addSubview(view)
            metalView = view
            metalRenderer = renderer
        } else {
            let view = UIImageView(frame: bounds)
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.contentMode = .scaleToFill
            view.backgroundColor = .clear
            addSubview(view)
            fallbackView = view
            fallbackContext = CIContext()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CurlRenderView is created in code.")
    }

    func configure(
        source: CIImage,
        target: CIImage,
        backside: CIImage,
        angle: CGFloat,
        radius: CGFloat,
        extent: CGRect
    ) {
        let filter = CIFilter.pageCurlTransition()
        filter.inputImage = source
        filter.targetImage = target
        filter.backsideImage = backside
        filter.extent = extent
        filter.angle = Float(angle)
        filter.radius = Float(radius)
        filter.time = time
        self.filter = filter
        self.extent = extent
        metalRenderer?.configure(filter: filter, extent: extent)
        if fallbackView != nil { renderFallback() }
    }

    func setTime(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        time = clamped
        filter?.time = clamped
        if let metalRenderer {
            metalRenderer.time = clamped
            metalView?.setNeedsDisplay()
        } else {
            renderFallback()
        }
    }

    private func renderFallback() {
        guard let fallbackView, let fallbackContext, let filter, extent.width > 0, extent.height > 0 else { return }
        filter.time = time
        guard let output = filter.outputImage?.cropped(to: extent),
              let cgImage = fallbackContext.createCGImage(output, from: extent) else { return }
        fallbackView.image = UIImage(cgImage: cgImage, scale: screenScale, orientation: .up)
    }

    private var screenScale: CGFloat {
        let scale = traitCollection.displayScale
        return scale > 0 ? scale : 3
    }
}

@MainActor
private final class CurlMetalRenderer: NSObject, MTKViewDelegate {
    private let commandQueue: MTLCommandQueue
    private let context: CIContext
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let drawableSizeProvider: () -> CGSize

    private var filter: (any CIFilter & CIPageCurlTransition)?
    private var extent: CGRect = .zero
    var time: Float = 0

    init(
        device: MTLDevice,
        commandQueue: MTLCommandQueue,
        drawableSizeProvider: @escaping () -> CGSize
    ) {
        self.commandQueue = commandQueue
        self.context = CIContext(mtlDevice: device)
        self.drawableSizeProvider = drawableSizeProvider
        super.init()
    }

    func configure(filter: (any CIFilter & CIPageCurlTransition), extent: CGRect) {
        self.filter = filter
        self.extent = extent
        self.time = filter.time
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let filter, extent.width > 0, extent.height > 0,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        filter.time = time
        guard let rawOutput = filter.outputImage else { return }
        var output = rawOutput.cropped(to: extent)
        let drawableSize = view.drawableSize.width > 0 && view.drawableSize.height > 0
            ? view.drawableSize
            : drawableSizeProvider()

        // `CIContext.render` to a drawable uses different vertical orientation in the simulator
        // than on device; normalize the simulator output.
        #if targetEnvironment(simulator)
        output = output.transformed(by: CGAffineTransform(
            a: 1, b: 0, c: 0, d: -1,
            tx: 0, ty: extent.height
        ))
        #endif

        let bounds = CGRect(origin: .zero, size: drawableSize)
        let scaleX = bounds.width / extent.width
        let scaleY = bounds.height / extent.height
        if abs(scaleX - 1) > 0.0005 || abs(scaleY - 1) > 0.0005 {
            output = output.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        }

        context.render(
            output,
            to: drawable.texture,
            commandBuffer: commandBuffer,
            bounds: bounds,
            colorSpace: colorSpace
        )
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
