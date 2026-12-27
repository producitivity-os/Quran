import SwiftUI
#if os(macOS)
import AppKit
#if os(macOS)
struct MacTrackpadPageSwipeMonitor: NSViewRepresentable {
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

#endif
