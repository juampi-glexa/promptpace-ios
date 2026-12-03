@preconcurrency import AVFoundation
import Foundation

enum AudioRecordingEvent: Sendable {
    case interrupted
    case finished(succeeded: Bool)
}

protocol AudioRecording: Actor {
    nonisolated var url: URL { get }
    nonisolated var events: AsyncStream<AudioRecordingEvent> { get }
    var isRecording: Bool { get }
    func powerDecibels() -> Float
    func stop()
}

actor AudioCaptureRecording: AudioRecording {
    nonisolated let url: URL
    nonisolated let events: AsyncStream<AudioRecordingEvent>
    private var recorder: AVAudioRecorder?
    private let delegate: AudioRecorderDelegate
    private var observers: [NSObjectProtocol] = []
    private var stopped = false
    var isRecording: Bool { recorder?.isRecording == true }

    init(url: URL) {
        self.url = url
        let stream = AsyncStream<AudioRecordingEvent>.makeStream(bufferingPolicy: .unbounded)
        events = stream.stream
        delegate = AudioRecorderDelegate(continuation: stream.continuation)
        continuation = stream.continuation
    }

    private let continuation: AsyncStream<AudioRecordingEvent>.Continuation

    nonisolated static func make(url: URL) async throws -> AudioCaptureRecording {
        let recording = AudioCaptureRecording(url: url)
        try await recording.start()
        return recording
    }

    private func start() throws {
        let continuation = continuation
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            self.recorder = recorder
            recorder.delegate = delegate
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(), recorder.record() else {
                recorder.stop()
                throw PromptPaceError.recordingFailed
            }
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            continuation.finish()
            throw PromptPaceError.recordingFailed
        }
        // Any interruption terminates this take. Resuming the system audio session
        // must never silently resume capture or append to a different take.
        observers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: nil
        ) { notification in
            if let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               value == AVAudioSession.InterruptionType.began.rawValue {
                continuation.yield(.interrupted)
            }
        })
        for name in [AVAudioSession.mediaServicesWereResetNotification, AVAudioSession.mediaServicesWereLostNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { _ in
                continuation.yield(.interrupted)
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: nil
        ) { notification in
            if let value = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               value == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                continuation.yield(.interrupted)
            }
        })
    }

    func powerDecibels() -> Float {
        guard let recorder else { return -160 }
        recorder.updateMeters()
        return recorder.averagePower(forChannel: 0)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        recorder?.stop()
        recorder?.delegate = nil
        recorder = nil
        delegate.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private final class AudioRecorderDelegate: NSObject, AVAudioRecorderDelegate, Sendable {
    private let continuation: AsyncStream<AudioRecordingEvent>.Continuation
    init(continuation: AsyncStream<AudioRecordingEvent>.Continuation) { self.continuation = continuation }
    func finish() { continuation.finish() }
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        continuation.yield(.finished(succeeded: flag))
    }
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        continuation.yield(.finished(succeeded: false))
    }
}
