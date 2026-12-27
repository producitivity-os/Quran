import QvpKit
import SwiftUI

/// App-owned ornamental banner replacing the engine-drawn surah header.
struct SurahBannerView: View {
    @Environment(QuranReaderModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let surahName: String
    let surahNumber: Int

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let height = max(geometry.size.height, 1)
            let ink = Color.quranReaderInk(model)
            let fill = colorScheme == .dark
                ? Color.black.opacity(SurahBannerStyle.darkFillOpacity)
                : Color(red: 0.962, green: 0.948, blue: 0.902)
            let border = ink.opacity(colorScheme == .dark
                ? SurahBannerStyle.darkBorderOpacity
                : SurahBannerStyle.lightBorderOpacity)
            let title = ink.opacity(colorScheme == .dark
                ? SurahBannerStyle.darkTitleOpacity
                : SurahBannerStyle.lightTitleOpacity)
            let corner = height * SurahBannerStyle.cornerRadiusRatio
            let outerWidth = max(1, height * SurahBannerStyle.outerBorderWidthRatio)
            let innerWidth = max(0.6, height * SurahBannerStyle.innerBorderWidthRatio)
            let rosetteSize = height * SurahBannerStyle.rosetteSizeRatio
            let rosetteInset = height * SurahBannerStyle.rosetteInsetRatio
            let innerShape = RoundedRectangle(
                cornerRadius: max(1, corner * 0.72),
                style: .continuous
            )

            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(fill)

                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(border, lineWidth: outerWidth)

                innerShape
                    .inset(by: height * SurahBannerStyle.innerInsetRatio)
                    .stroke(border.opacity(0.55), lineWidth: innerWidth)

                HStack(spacing: 0) {
                    FloralRosette(color: border)
                        .frame(width: rosetteSize, height: rosetteSize)
                    Spacer(minLength: height * 0.25)
                    FloralRosette(color: border)
                        .frame(width: rosetteSize, height: rosetteSize)
                }
                .padding(.horizontal, rosetteInset)

                Text(SurahBannerStyle.formattedTitle(for: surahName))
                    .font(.system(
                        size: max(9, height * SurahBannerStyle.calligraphySizeRatio),
                        weight: SurahBannerStyle.calligraphyWeight,
                        design: .serif
                    ))
                    .foregroundStyle(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, height * 1.35)
                    .accessibilityHidden(true)
            }
            .frame(width: width, height: height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Overlays app-owned surah banners at the layout positions reported by QvpKit.
struct SurahHeadersOverlay: View {
    let controller: QvpCanvasController
    @Environment(QuranReaderModel.self) private var model

    var body: some View {
        let _ = controller.layoutRevision
        let scale = controller.viewScale
        let originX = controller.viewOx
        let originY = controller.viewOy

        if let page = controller.page, page.currentLayout != nil {
            let headers = page.surahHeadersView()
            ZStack(alignment: .topLeading) {
                ForEach(headers, id: \.decoration) { header in
                    if let surah = model.atlas?.surah(header.surah) {
                        let x = originX + scale * CGFloat(header.x0)
                        let y = originY + scale * CGFloat(header.y0)
                        let width = max(scale * CGFloat(header.x1 - header.x0), 1)
                        let rowHeight = max(scale * CGFloat(header.y1 - header.y0), 1)
                        let height = max(1, rowHeight * SurahBannerStyle.heightScale)
                        SurahBannerView(surahName: surah.arabic, surahNumber: surah.number)
                            .frame(width: width, height: height)
                            .position(x: x + width / 2, y: y + rowHeight / 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Small floral rosette used at both ends of the ornamental surah banner.
private struct FloralRosette: View {
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            ZStack {
                Circle()
                    .stroke(color.opacity(0.55), lineWidth: max(0.6, size * 0.045))
                    .frame(width: size * 0.94, height: size * 0.94)

                ForEach(0..<8, id: \.self) { index in
                    Ellipse()
                        .fill(color)
                        .frame(width: size * 0.20, height: size * 0.44)
                        .offset(y: -size * 0.24)
                        .rotationEffect(.degrees(Double(index) * 45))
                }

                Circle()
                    .fill(color)
                    .frame(width: size * 0.26, height: size * 0.26)
            }
            .frame(width: size, height: size)
        }
    }
}
