import SwiftUI
import UIKit

/// Hosts one live Quran reading page and turns a hold-still touch into word selection.
@MainActor
final class PageCurlPageHost: UIHostingController<AnyView>, UIGestureRecognizerDelegate {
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
