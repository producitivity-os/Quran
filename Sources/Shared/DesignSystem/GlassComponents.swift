import SwiftUI

enum GlassButtonMetrics {
    private static let diameterScale: CGFloat = 1.06
    private static let glyphScale: CGFloat = 0.39

    /// A small diameter/corner-radius bump over the requested size, e.g. 46 → 49.
    static func diameter(for requestedSize: CGFloat) -> CGFloat {
        (requestedSize * diameterScale).rounded()
    }

    /// Glyph size slightly larger than the previous 0.38× diameter while staying proportional.
    static func glyphSize(for requestedSize: CGFloat) -> CGFloat {
        diameter(for: requestedSize) * glyphScale
    }

    /// Maximum overall bubble width while dragging, as a multiple of the button's diameter.
    static let maxBubbleDiameterScale: CGFloat = 1.5

    /// Release-inside tolerance for the press-drag bubble, measured from the button's centre.
    static func isInsideReleaseBounds(translation: CGSize, diameter: CGFloat) -> Bool {
        hypot(translation.width, translation.height) <= diameter * 0.55
    }

    /// Limits the drag-following bubble expansion to 1.5× the button's diameter in the drag
    /// direction. The direction is preserved while the magnitude is clamped.
    static func cappedBubbleTranslation(
        _ translation: CGSize,
        diameter: CGFloat,
        pressedDiameter: CGFloat
    ) -> CGSize {
        let distance = hypot(translation.width, translation.height)
        guard distance > 0 else { return .zero }
        let maxExpansion = max(diameter * maxBubbleDiameterScale - pressedDiameter, 0)
        let cappedDistance = min(distance, maxExpansion)
        let scale = cappedDistance / distance
        return CGSize(width: translation.width * scale, height: translation.height * scale)
    }
}

extension View {
    /// Native liquid-glass surface on iOS/macOS 26 with the app's ultra-thin-material fallback.
    @ViewBuilder
    func quranGlassSurface<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            let glass: Glass = {
                var glass: Glass = .regular
                if interactive { glass = glass.interactive() }
                if let tint { glass = glass.tint(tint) }
                return glass
            }()
            GlassEffectContainer(spacing: 6) {
                glassEffect(glass, in: shape)
            }
        } else if let tint {
            background {
                shape.fill(tint.gradient)
            }
            .overlay { shape.stroke(.white.opacity(0.34), lineWidth: 0.8) }
            .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay { shape.stroke(.white.opacity(0.28), lineWidth: 0.8) }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        }
    }
}

struct QuranGlassPanel<Content: View>: View {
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
        content
            .padding(.horizontal, isPill ? 8 : 12)
            .padding(.vertical, isPill ? 6 : 9)
            .quranGlassSurface(in: shape)
    }
}

struct GlassCircleButton<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    var prominent = false
    var selected = false
    var size: CGFloat = 48
    var foreground: Color?
    let action: () -> Void
    private let label: () -> Label

    init(
        prominent: Bool = false,
        selected: Bool = false,
        size: CGFloat = 48,
        foreground: Color? = nil,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.prominent = prominent
        self.selected = selected
        self.size = size
        self.foreground = foreground
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) {
            label()
        }
        .buttonStyle(
            GlassBubbleButtonStyle(
                diameter: GlassButtonMetrics.diameter(for: size),
                tinted: prominent || selected,
                foreground: foreground
            )
        )
        .opacity(isEnabled ? 1 : 0.42)
    }
}

private struct GlassBubbleButtonStyle: PrimitiveButtonStyle {
    let diameter: CGFloat
    let tinted: Bool
    let foreground: Color?

    func makeBody(configuration: Configuration) -> some View {
        GlassBubbleButtonBody(
            configuration: configuration,
            diameter: diameter,
            tinted: tinted,
            foreground: foreground
        )
    }
}

private struct GlassPressDragState: Equatable {
    var isPressed = false
    var translation = CGSize.zero
}

private struct GlassBubbleButtonBody: View {
    let configuration: PrimitiveButtonStyle.Configuration
    let diameter: CGFloat
    let tinted: Bool
    let foreground: Color?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var pressState = GlassPressDragState()
    @FocusState private var isFocused: Bool

    private var resolvedForeground: Color {
        foreground ?? (tinted ? .white : .primary)
    }

    private var bubbleDiameter: CGFloat {
        diameter * (pressState.isPressed && !reduceMotion ? 1.08 : 1)
    }

    private var cappedTranslation: CGSize {
        GlassButtonMetrics.cappedBubbleTranslation(
            pressState.translation,
            diameter: diameter,
            pressedDiameter: bubbleDiameter
        )
    }

    private var translationDistance: CGFloat {
        hypot(cappedTranslation.width, cappedTranslation.height)
    }

    private var translationAngle: Angle {
        .radians(Double(atan2(cappedTranslation.height, cappedTranslation.width)))
    }

    var body: some View {
        ZStack {
            // The button content stays fixed in its original position while the glass bubble
            // behind it expands in the direction of the drag.
            configuration.label
                .frame(width: diameter, height: diameter)
                .foregroundStyle(resolvedForeground)
        }
        .background(alignment: .center) {
            Capsule()
                .fill(Color.clear)
                .frame(
                    width: bubbleDiameter + translationDistance,
                    height: bubbleDiameter
                )
                .quranGlassSurface(
                    in: Capsule(),
                    tint: tinted ? quranAccent : nil,
                    interactive: true
                )
                .rotationEffect(translationAngle)
                .offset(
                    x: cappedTranslation.width / 2,
                    y: cappedTranslation.height / 2
                )
                .shadow(
                    color: .black.opacity(pressState.isPressed ? 0.18 : 0.10),
                    radius: pressState.isPressed ? 16 : 10,
                    y: pressState.isPressed ? 8 : 4
                )
                .allowsHitTesting(false)
        }
        .brightness(pressState.isPressed ? 0.11 : 0)
        .contentShape(Circle())
        .gesture(pressDragGesture)
        .focusable(isEnabled)
        .focused($isFocused)
        .onKeyPress(.space) {
            activate()
            return .handled
        }
        .onKeyPress(.return) {
            activate()
            return .handled
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) {
            activate()
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72),
            value: pressState.isPressed
        )
    }

    private var pressDragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($pressState) { value, state, _ in
                guard isEnabled else { return }
                state.isPressed = true
                state.translation = value.translation
            }
            .onEnded { value in
                guard isEnabled else { return }
                if GlassButtonMetrics.isInsideReleaseBounds(
                    translation: value.translation,
                    diameter: diameter
                ) {
                    configuration.trigger()
                }
            }
    }

    private func activate() {
        guard isEnabled else { return }
        configuration.trigger()
    }
}

struct GlassIconButton: View {
    let symbol: String
    let label: String
    var prominent = false
    var selected = false
    var size: CGFloat = 48
    var foreground: Color? = nil
    let action: () -> Void

    var body: some View {
        GlassCircleButton(
            prominent: prominent,
            selected: selected,
            size: size,
            foreground: foreground,
            action: action
        ) {
            icon
        }
        .accessibilityLabel(label)
        .help(label)
    }

    @ViewBuilder
    private var icon: some View {
        if let foreground {
            Image(systemName: symbol)
                .font(.system(size: GlassButtonMetrics.glyphSize(for: size), weight: .semibold))
                .foregroundStyle(foreground)
        } else {
            Image(systemName: symbol)
                .font(.system(size: GlassButtonMetrics.glyphSize(for: size), weight: .semibold))
        }
    }
}

struct GlassActionButton: View {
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
