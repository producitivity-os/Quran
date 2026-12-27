import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import SwiftUI
import UIKit

/// Hosts the live page and curl overlay.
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
final class CurlRenderView: UIView {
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
