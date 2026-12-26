@preconcurrency import AVFoundation
import Foundation
import Observation
#if os(iOS)
import UIKit
#endif

@MainActor
@Observable
final class RecitationAudioService: NSObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    private(set) var isRecording = false
    private(set) var isPaused = false
    private(set) var isPlaying = false
    private(set) var recordingElapsed: TimeInterval = 0
    private(set) var playbackTime: TimeInterval = 0
    private(set) var playbackDuration: TimeInterval = 0
    private(set) var playbackWaveform: [Double] = []
    private(set) var playbackURL: URL?
    private(set) var waveform: [Double] = Array(repeating: 0.04, count: 30)
    private(set) var lastError: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?

    var isCapturing: Bool { isRecording || isPaused }

    #if os(iOS)
    var onRecordingInterrupted: (() -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(audioSessionInterrupted(_:)),
            name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance()
        )
    }

    @objc nonisolated private func audioSessionInterrupted(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              raw == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor [weak self] in
            guard self?.isCapturing == true else { return }
            self?.onRecordingInterrupted?()
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        recordingEndedUnexpectedly(ObjectIdentifier(recorder))
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        recordingEndedUnexpectedly(ObjectIdentifier(recorder))
    }

    nonisolated private func recordingEndedUnexpectedly(_ recorderID: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, let recorder, ObjectIdentifier(recorder) == recorderID, isCapturing else { return }
            onRecordingInterrupted?()
        }
    }

    func beginRecording(at url: URL) async -> Bool {
        guard await requestPermission() else {
            lastError = "Microphone access is required to record a recitation."
            return false
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            resetPlayback()
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord() else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
            guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
            self.recorder = recorder
            isRecording = true
            isPaused = false
            recordingElapsed = 0
            waveform = Array(repeating: 0.04, count: 30)
            lastError = nil
            beginMetering()
            return true
        } catch {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            lastError = error.localizedDescription
            return false
        }
    }
    #endif

    func pauseRecording() {
        guard isRecording else { return }
        recordingElapsed = max(recordingElapsed, recorder?.currentTime ?? 0)
        recorder?.pause()
        isRecording = false
        isPaused = true
        meterTask?.cancel()
        meterTask = nil
    }

    func resumeRecording() {
        guard isPaused, recorder?.record() == true else { return }
        isPaused = false
        isRecording = true
        beginMetering()
    }

    @discardableResult
    func stopRecording() -> TimeInterval {
        let recorder = self.recorder
        let elapsed = max(recorder?.currentTime ?? 0, recordingElapsed)
        self.recorder = nil
        recorder?.stop()
        meterTask?.cancel()
        meterTask = nil
        isRecording = false
        isPaused = false
        recordingElapsed = recorder.flatMap { try? AVAudioPlayer(contentsOf: $0.url).duration } ?? elapsed
#if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
#endif
        return recordingElapsed
    }

    func togglePlayback(url: URL) {
        if isPlaying {
            pausePlayback()
            return
        }
        do {
#if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
#endif
            try configurePlayer(url: url)
            if let player, player.currentTime >= player.duration - 0.01 {
                player.currentTime = 0
                playbackTime = 0
            }
            player?.play()
            isPlaying = true
            playbackDuration = player?.duration ?? 0
            lastError = nil
            beginPlaybackUpdates()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func preparePlayback(url: URL, cachedWaveform: [Double] = []) async {
        do {
            try configurePlayer(url: url)
            if !cachedWaveform.isEmpty {
                playbackWaveform = cachedWaveform
                return
            }
            let peaks = try await Task.detached(priority: .utility) {
                try Self.extractWaveform(from: url)
            }.value
            guard playbackURL == url else { return }
            playbackWaveform = peaks
        } catch {
            lastError = error.localizedDescription
        }
    }

    func pausePlayback() {
        player?.pause()
        isPlaying = false
        playbackTask?.cancel()
        playbackTask = nil
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(0, time), player.duration)
        playbackTime = player.currentTime
    }

    func skip(by seconds: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(0, player.currentTime + seconds), player.duration)
        playbackTime = player.currentTime
    }

    func resetPlayback() {
        player?.stop()
        player?.currentTime = 0
        isPlaying = false
        playbackTime = 0
        playbackTask?.cancel()
        playbackTask = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        playbackTime = player.duration
        playbackTask?.cancel()
    }

    private func configurePlayer(url: URL) throws {
        guard player?.url != url else { return }
        player?.stop()
        playbackTask?.cancel()
        let next = try AVAudioPlayer(contentsOf: url)
        next.delegate = self
        next.prepareToPlay()
        player = next
        playbackURL = url
        playbackTime = 0
        playbackDuration = next.duration
        playbackWaveform = []
        isPlaying = false
        lastError = nil
    }

    private func beginMetering() {
        meterTask?.cancel()
        meterTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, self.isCapturing else { break }
                guard self.isRecording, let recorder = self.recorder else { continue }
                self.recordingElapsed = recorder.currentTime
                #if os(iOS)
                if UIApplication.shared.applicationState == .background {
                    try? await Task.sleep(for: .milliseconds(215))
                    continue
                }
                #endif
                recorder.updateMeters()
                let decibels = Double(recorder.averagePower(forChannel: 0))
                let normalized = max(0.04, min(1, pow(10, decibels / 35)))
                self.waveform.append(normalized)
                if self.waveform.count > 30 { self.waveform.removeFirst(self.waveform.count - 30) }
            }
        }
    }

    private func beginPlaybackUpdates() {
        playbackTask?.cancel()
        playbackTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.isPlaying, let player = self.player else { break }
                self.playbackTime = player.currentTime
                self.playbackDuration = player.duration
            }
        }
    }

    #if os(iOS)
    private func requestPermission() async -> Bool {
        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
    #endif

    nonisolated private static func extractWaveform(from url: URL, binCount: Int = 512) throws -> [Double] {
        let file = try AVAudioFile(
            forReading: url,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let totalFrames = max(Int64(file.length), 1)
        let channels = max(Int(file.processingFormat.channelCount), 1)
        let capacity: AVAudioFrameCount = 8_192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity) else {
            return []
        }
        var peaks = [Double](repeating: 0.025, count: binCount)
        var frameOffset: Int64 = 0

        while frameOffset < totalFrames {
            let remaining = totalFrames - frameOffset
            try file.read(into: buffer, frameCount: AVAudioFrameCount(min(Int64(capacity), remaining)))
            let frames = Int(buffer.frameLength)
            guard frames > 0, let channelData = buffer.floatChannelData else { break }
            for frame in 0..<frames {
                let bin = min(binCount - 1, Int((frameOffset + Int64(frame)) * Int64(binCount) / totalFrames))
                var amplitude: Float = 0
                for channel in 0..<channels {
                    amplitude = max(amplitude, abs(channelData[channel][frame]))
                }
                peaks[bin] = max(peaks[bin], min(1, Double(amplitude)))
            }
            frameOffset += Int64(frames)
        }
        return peaks
    }
}
