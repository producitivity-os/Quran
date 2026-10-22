@preconcurrency import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class RecitationAudioService: NSObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    private(set) var isRecording = false
    private(set) var isPaused = false
    private(set) var isPlaying = false
    private(set) var recordingElapsed: TimeInterval = 0
    private(set) var playbackTime: TimeInterval = 0
    private(set) var playbackDuration: TimeInterval = 0
    private(set) var waveform: [Double] = Array(repeating: 0.04, count: 30)
    private(set) var lastError: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?

    var isCapturing: Bool { isRecording || isPaused }

    func beginRecording(at url: URL) async -> Bool {
        guard await requestPermission() else {
            lastError = "Microphone access is required to record a recitation."
            return false
        }
        do {
#if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker])
            try session.setActive(true)
#endif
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
            recorder.prepareToRecord()
            guard recorder.record() else { return false }
            self.recorder = recorder
            isRecording = true
            isPaused = false
            recordingElapsed = 0
            waveform = Array(repeating: 0.04, count: 30)
            lastError = nil
            beginMetering()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func pauseRecording() {
        guard isRecording else { return }
        recorder?.pause()
        recordingElapsed = recorder?.currentTime ?? recordingElapsed
        isRecording = false
        isPaused = true
    }

    func resumeRecording() {
        guard isPaused, recorder?.record() == true else { return }
        isPaused = false
        isRecording = true
    }

    @discardableResult
    func stopRecording() -> TimeInterval {
        let elapsed = recorder?.currentTime ?? recordingElapsed
        recorder?.stop()
        recorder = nil
        meterTask?.cancel()
        meterTask = nil
        isRecording = false
        isPaused = false
        recordingElapsed = max(0, elapsed)
#if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
#endif
        return recordingElapsed
    }

    func togglePlayback(url: URL) {
        if isPlaying {
            player?.pause()
            isPlaying = false
            return
        }
        do {
#if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
#endif
            if player?.url != url {
                player = try AVAudioPlayer(contentsOf: url)
                player?.delegate = self
                player?.prepareToPlay()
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
        playbackTime = 0
        playbackTask?.cancel()
    }

    private func beginMetering() {
        meterTask?.cancel()
        meterTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, self.isCapturing else { break }
                guard self.isRecording, let recorder = self.recorder else { continue }
                recorder.updateMeters()
                self.recordingElapsed = recorder.currentTime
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

    private func requestPermission() async -> Bool {
#if os(iOS)
        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
#else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
#endif
    }
}
