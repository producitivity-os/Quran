import SwiftUI

struct AyahAudioTrack: View {
    @Environment(QuranReaderModel.self) private var model
    @State private var draggingBoundary: AyahReference?

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geometry in
                ZStack {
                    Canvas { context, size in
                        drawSegments(context: &context, size: size)
                        drawWaveform(context: &context, size: size)
                        drawPlayhead(context: &context, size: size)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("ayah-audio-track"))
                            .onChanged { value in
                                guard draggingBoundary == nil, geometry.size.width > 0 else { return }
                                model.seekPlayback(to: time(at: value.location.x, width: geometry.size.width))
                            }
                    )

                    ForEach(Array(model.ayahBoundaries.dropFirst())) { boundary in
                        boundaryMarker(boundary, width: geometry.size.width)
                    }
                }
                .coordinateSpace(name: "ayah-audio-track")
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .frame(height: 48)

            HStack {
                Text(Duration.seconds(model.audio.playbackTime), format: .time(pattern: .minuteSecond))
                Spacer()
                Text(model.displayedCorrectionAyah.map { "Ayah \($0.description)" } ?? "Unassigned")
                    .fontWeight(.semibold)
                Spacer()
                Text(Duration.seconds(model.audio.playbackDuration), format: .time(pattern: .minuteSecond))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recitation audio track")
    }

    private func boundaryMarker(_ boundary: AyahAudioBoundary, width: CGFloat) -> some View {
        let x = xPosition(for: boundary.startTime, width: width)
        return VStack(spacing: 1) {
            Text("\(boundary.ayah.ayah)")
                .font(.caption2.bold())
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(quranAccent, in: Capsule())
                .foregroundStyle(.white)
            Capsule()
                .fill(quranAccent)
                .frame(width: 3, height: 29)
        }
        .frame(width: 28, height: 48)
        .position(x: x, y: 23)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("ayah-audio-track"))
                .onChanged { value in
                    if draggingBoundary != boundary.ayah {
                        draggingBoundary = boundary.ayah
                        model.beginAyahBoundaryEdit(boundary.ayah)
                    }
                    model.moveAyahBoundary(boundary.ayah, to: time(at: value.location.x, width: width))
                }
                .onEnded { _ in
                    draggingBoundary = nil
                    model.finishAyahBoundaryEdit()
                }
        )
        .accessibilityLabel("Start of ayah \(boundary.ayah.description)")
        .accessibilityValue(Duration.seconds(boundary.startTime).formatted(.time(pattern: .minuteSecond)))
        .accessibilityHint("Drag horizontally to adjust the ayah start")
    }

    private func drawSegments(context: inout GraphicsContext, size: CGSize) {
        let boundaries = model.ayahBoundaries
        guard model.audio.playbackDuration > 0 else { return }
        for (index, boundary) in boundaries.enumerated() {
            let start = xPosition(for: boundary.startTime, width: size.width)
            let endTime = index + 1 < boundaries.count ? boundaries[index + 1].startTime : model.audio.playbackDuration
            let end = xPosition(for: endTime, width: size.width)
            context.fill(
                Path(CGRect(x: start, y: 0, width: max(1, end - start), height: size.height)),
                with: .color(quranAccent.opacity(index.isMultiple(of: 2) ? 0.10 : 0.17))
            )
        }
    }

    private func drawWaveform(context: inout GraphicsContext, size: CGSize) {
        let values = model.waveformPeaks
        guard !values.isEmpty, size.width > 0 else {
            var line = Path()
            line.move(to: CGPoint(x: 8, y: size.height / 2))
            line.addLine(to: CGPoint(x: size.width - 8, y: size.height / 2))
            context.stroke(line, with: .color(.secondary.opacity(0.35)), lineWidth: 1)
            return
        }
        let bars = max(1, Int(size.width / 4))
        let midY = size.height / 2
        for index in 0..<bars {
            let source = min(values.count - 1, index * values.count / bars)
            let height = max(2, min(size.height - 8, values[source] * (size.height - 8)))
            let x = (CGFloat(index) + 0.5) * size.width / CGFloat(bars)
            var bar = Path()
            bar.move(to: CGPoint(x: x, y: midY - height / 2))
            bar.addLine(to: CGPoint(x: x, y: midY + height / 2))
            context.stroke(bar, with: .color(.primary.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }

    private func drawPlayhead(context: inout GraphicsContext, size: CGSize) {
        let x = xPosition(for: model.audio.playbackTime, width: size.width)
        var playhead = Path()
        playhead.move(to: CGPoint(x: x, y: 0))
        playhead.addLine(to: CGPoint(x: x, y: size.height))
        context.stroke(playhead, with: .color(.white.opacity(0.95)), lineWidth: 2)
    }

    private func xPosition(for time: TimeInterval, width: CGFloat) -> CGFloat {
        guard model.audio.playbackDuration > 0 else { return 0 }
        return width * min(max(time / model.audio.playbackDuration, 0), 1)
    }

    private func time(at x: CGFloat, width: CGFloat) -> TimeInterval {
        guard width > 0 else { return 0 }
        return model.audio.playbackDuration * min(max(x / width, 0), 1)
    }
}
