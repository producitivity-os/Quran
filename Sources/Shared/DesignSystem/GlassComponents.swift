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

    /// Native-style press expansion: the whole circular button and its glyph scale to 4/3
    /// around its original centre while staying anchored in place during a drag.
    static let pressedScale: CGFloat = 4.0 / 3.0

    /// Press expansion for wider glass capsules (surah title, page slider, recitation bar).
    static let capsulePressedScale: CGFloat = 1.10

    /// Release-inside tolerance for the press-drag bubble, measured from the button's centre.
    static func isInsideReleaseBounds(translation: CGSize, diameter: CGFloat) -> Bool {
        hypot(translation.width, translation.height) <= diameter * 0.55
    }
}

/// Shared press/drag bubble feedback for glass controls: expands, brightens and lifts in place.
struct GlassBubblePressModifier: ViewModifier {
    let isPressed: Bool
    let pressedScale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
            .brightness(isPressed ? 0.20 : 0)
            .shadow(
                color: .black.opacity(isPressed ? 0.18 : 0.10),
                radius: isPressed ? 16 : 10,
                y: isPressed ? 8 : 4
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68),
                value: isPressed
            )
    }
}

extension View {
    func quranGlassBubblePress(
        _ isPressed: Bool,
        pressedScale: CGFloat = GlassButtonMetrics.capsulePressedScale
    ) -> some View {
        modifier(GlassBubblePressModifier(isPressed: isPressed, pressedScale: pressedScale))
    }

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
    @GestureState private var pressState = GlassPressDragState()
    @FocusState private var isFocused: Bool

    private var resolvedForeground: Color {
        foreground ?? (tinted ? .white : .primary)
    }

    var body: some View {
        configuration.label
            .frame(width: diameter, height: diameter)
            .foregroundStyle(resolvedForeground)
            .quranGlassSurface(
                in: Circle(),
                tint: tinted ? quranAccent : nil,
                interactive: true
            )
            // Match native interactive glass: the entire glass circle + glyph expands around
            // the original centre but stays anchored in place while dragging, then springs back.
            .quranGlassBubblePress(
                pressState.isPressed,
                pressedScale: GlassButtonMetrics.pressedScale
            )
            .contentShape(Circle())
            .zIndex(pressState.isPressed ? 1 : 0)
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
