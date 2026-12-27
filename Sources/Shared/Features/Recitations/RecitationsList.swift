import SwiftUI

struct RecitationsList: View {
    @Environment(QuranReaderModel.self) private var model
    var onOpen: () -> Void = {}

    var body: some View {
        List(model.sessions) { session in
            #if os(macOS)
            Button {
                onOpen()
                Task { await model.chooseSession(session) }
            } label: {
                recitationRow(session)
            }
            .buttonStyle(.plain)
            .disabled(!model.hasRecordingAudio(session))
            #else
            recitationRow(session)
            #endif
        }
        .overlay {
            if model.sessions.isEmpty {
                ContentUnavailableView("No recitations", systemImage: "mic.slash",
                                       description: Text("Record on your iPhone to add a recitation."))
            }
        }
    }

    private func recitationRow(_ session: RecitationSession) -> some View {
        HStack(spacing: 12) {
            Image(systemName: session.completedAt == nil ? "waveform" : "checkmark.circle.fill")
                .font(.title2).foregroundStyle(quranAccent)
            VStack(alignment: .leading, spacing: 4) {
                Text(session.rangeLabel).font(.headline)
                Text(session.createdAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                Text(sessionStatus(session)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Duration.seconds(session.duration), format: .time(pattern: .minuteSecond))
                .monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func sessionStatus(_ session: RecitationSession) -> String {
        #if os(macOS)
        if !model.hasRecordingAudio(session) {
            return session.audioFilename == nil ? "Audio unavailable" : "Waiting for audio from \(session.originDeviceName)"
        }
        #endif
        return session.completedAt == nil ? "Awaiting Mac review" : "Reviewed"
    }
}
