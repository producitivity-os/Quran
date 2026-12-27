import SwiftUI

extension View {
    /// Native liquid-glass surface on iOS/macOS 26 with the app's ultra-thin-material fallback.
    @ViewBuilder
    func quranGlassSurface<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            GlassEffectContainer(spacing: 6) {
                glassEffect(.regular, in: shape)
            }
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
        Group {
            if prominent || selected {
                if #available(macOS 26.0, iOS 26.0, *) {
                    button.buttonStyle(.glassProminent).tint(quranAccent)
                } else {
                    button
                        .buttonStyle(.plain)
                        .background {
                            Circle()
                                .fill(quranAccent.gradient)
                                .overlay { Circle().stroke(.white.opacity(0.34), lineWidth: 0.8) }
                        }
                }
            } else {
                // Use the same explicit glass shape as the pills so the circular button's
                // height is exactly `size` with no extra button-style padding.
                button
                    .buttonStyle(.plain)
                    .quranGlassSurface(in: Circle())
            }
        }
        .opacity(isEnabled ? 1 : 0.42)
    }

    private var resolvedForeground: Color {
        foreground ?? (prominent || selected ? .white : .primary)
    }

    private var button: some View {
        Button(action: action) {
            label()
                .frame(width: size, height: size)
                .foregroundStyle(resolvedForeground)
        }
        .buttonBorderShape(.circle)
        .contentShape(Circle())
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
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(foreground)
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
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
