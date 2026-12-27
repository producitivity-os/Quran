import QvpKit
import SwiftUI

/// App-controlled replacement for the engine-rendered ayah medallion.
struct AyahMarkerView: View {
    @Environment(QuranReaderModel.self) private var model
    let number: Int
    let diameter: CGFloat

    var body: some View {
        let ink = Color.quranReaderInk(model)
        let ringWidth = max(1, diameter * QuranAyahMarkerStyle.ringLineWidthRatio)
        ZStack {
            Circle()
                .fill(ink.opacity(QuranAyahMarkerStyle.fillOpacity))
            Circle()
                .stroke(ink.opacity(QuranAyahMarkerStyle.ringOpacity), lineWidth: ringWidth)
            Text("\(number)")
                .font(.system(
                    size: max(7, diameter * QuranAyahMarkerStyle.numeralSizeRatio),
                    weight: QuranAyahMarkerStyle.numeralWeight,
                    design: .rounded
                ))
                .monospacedDigit()
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .foregroundStyle(ink.opacity(QuranAyahMarkerStyle.numeralOpacity))
                .frame(maxWidth: diameter * 0.76)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Overlays app-owned ayah markers at the layout positions reported by QvpKit.
struct AyahMarkersOverlay: View {
    let controller: QvpCanvasController
    let interactive: Bool
    let onSelect: ((Int, Int) -> Void)?

    var body: some View {
        // Read the observable canvas state so markers follow layout, centring and zoom changes.
        let _ = controller.layoutRevision
        let scale = controller.viewScale
        let originX = controller.viewOx
        let originY = controller.viewOy

        if let page = controller.page, page.currentLayout != nil {
            let marks = page.ayahMarksView()
            ZStack(alignment: .topLeading) {
                ForEach(marks, id: \.decoration) { mark in
                    let radius = CGFloat(mark.r) * scale
                    let diameter = QuranAyahMarkerStyle.diameter(engineRadius: radius)
                    let x = originX + scale * CGFloat(mark.cx)
                    let y = originY + scale * CGFloat(mark.cy)
                    marker(for: mark, diameter: diameter)
                        .position(x: x, y: y)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(interactive && onSelect != nil)
        }
    }

    @ViewBuilder
    private func marker(for mark: QvpAyahMark, diameter: CGFloat) -> some View {
        let hitSize = diameter + QuranAyahMarkerStyle.tapPadding * 2
        if interactive, let onSelect {
            Button {
                onSelect(mark.surah, mark.ayah)
            } label: {
                AyahMarkerView(number: mark.ayah, diameter: diameter)
                    .frame(width: hitSize, height: hitSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ayah \(mark.ayah)")
            .accessibilityHint("Shows ayah actions")
        } else {
            AyahMarkerView(number: mark.ayah, diameter: diameter)
                .frame(width: hitSize, height: hitSize)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
