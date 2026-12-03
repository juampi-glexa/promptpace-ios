@preconcurrency import AVFoundation
import Foundation

// Only the preview layer may use this reference outside the session actor. All
// capture configuration, input/output access and start/stop calls stay on the actor.
struct CapturePreviewSource: @unchecked Sendable {
    let session: AVCaptureSession
}

enum VideoCaptureEvent: Sendable {
    case finished(URL, succeeded: Bool)
    case audioLevel(AudioLevelSample)
    case interrupted
}

protocol VideoCaptureControlling: Actor {
    nonisolated var previewSource: CapturePreviewSource { get }
    nonisolated var events: AsyncStream<VideoCaptureEvent> { get }
    func prepare(frontCamera: Bool) async throws(PromptPaceError)
    func startRecording(to url: URL) async throws(PromptPaceError)
    func stopRecording() async
    func stop() async
    func close() async
}

actor VideoCaptureSession: VideoCaptureControlling {
    nonisolated let previewSource = CapturePreviewSource(session: AVCaptureSession())
    nonisolated let events: AsyncStream<VideoCaptureEvent>
    private let delegate: VideoCaptureDelegate
    private let movieOutput = AVCaptureMovieFileOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let audioMeterQueue = DispatchQueue(label: "PromptPace.AudioMeter")
    private var configuredFrontCamera: Bool?
    private var closed = false
    private var interruptionObservers: [NSObjectProtocol] = []
    private var session: AVCaptureSession { previewSource.session }

    init() {
        // Recording completion must never be dropped behind metering events.
        // The controller drains this stream for the lifetime of the session.
        let stream = AsyncStream<VideoCaptureEvent>.makeStream()
        events = stream.stream
        delegate = VideoCaptureDelegate(continuation: stream.continuation)
        let source = previewSource.session
        interruptionObservers = [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: source, queue: nil) { _ in
                stream.continuation.yield(.interrupted)
            }
        }
    }

    func prepare(frontCamera: Bool) throws(PromptPaceError) {
        guard !closed, !movieOutput.isRecording else { throw PromptPaceError.captureUnavailable }
        if configuredFrontCamera != frontCamera {
            try configure(frontCamera: frontCamera)
        }
        // configure() has committed before starting. These synchronous actor
        // operations cannot interleave with a camera switch, stop, or close.
        if !session.isRunning { session.startRunning() }
        guard session.isRunning else { throw PromptPaceError.captureUnavailable }
    }

    private func configure(frontCamera: Bool) throws(PromptPaceError) {
        let position: AVCaptureDevice.Position = frontCamera ? .front : .back
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let microphone = AVCaptureDevice.default(for: .audio)
        else { throw PromptPaceError.captureUnavailable }

        let cameraInput: AVCaptureDeviceInput
        let microphoneInput: AVCaptureDeviceInput
        do {
            cameraInput = try AVCaptureDeviceInput(device: camera)
            microphoneInput = try AVCaptureDeviceInput(device: microphone)
        } catch {
            throw PromptPaceError.captureUnavailable
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        let previousInputs = session.inputs
        let previousOutputs = session.outputs
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        session.sessionPreset = .high
        do {
            for input in [cameraInput, microphoneInput] {
                guard session.canAddInput(input) else { throw PromptPaceError.captureUnavailable }
                session.addInput(input)
            }
            for output in [movieOutput, audioOutput] as [AVCaptureOutput] {
                guard session.canAddOutput(output) else { throw PromptPaceError.captureUnavailable }
                session.addOutput(output)
            }
            audioOutput.setSampleBufferDelegate(delegate, queue: audioMeterQueue)
            configuredFrontCamera = frontCamera
        } catch {
            // Restore the working camera if the replacement cannot be configured.
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
            previousInputs.forEach(session.addInput)
            previousOutputs.forEach(session.addOutput)
            throw PromptPaceError.captureUnavailable
        }
    }

    func startRecording(to url: URL) throws(PromptPaceError) {
        guard !closed, configuredFrontCamera != nil, session.isRunning, !movieOutput.isRecording else {
            throw PromptPaceError.captureUnavailable
        }
        if let connection = movieOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = configuredFrontCamera == true
        }
        movieOutput.startRecording(to: url, recordingDelegate: delegate)
    }

    func stopRecording() {
        if movieOutput.isRecording { movieOutput.stopRecording() }
    }

    func stop() {
        if session.isRunning { session.stopRunning() }
    }

    func close() {
        guard !closed else { return }
        closed = true
        stopRecording()
        stop()
        interruptionObservers.forEach(NotificationCenter.default.removeObserver)
        audioOutput.setSampleBufferDelegate(nil, queue: nil)
        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        session.commitConfiguration()
        configuredFrontCamera = nil
        delegate.finish()
    }
}

// AVFoundation invokes recording completion on its own queue. This bridge has no
// mutable state: it transfers value events, never framework objects, to the UI.
private final class VideoCaptureDelegate: NSObject, AVCaptureFileOutputRecordingDelegate,
    AVCaptureAudioDataOutputSampleBufferDelegate, Sendable {
    private let continuation: AsyncStream<VideoCaptureEvent>.Continuation

    init(continuation: AsyncStream<VideoCaptureEvent>.Continuation) {
        self.continuation = continuation
    }

    func finish() { continuation.finish() }

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let succeeded = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        // Cleanup of a pending take belongs to its event owner. Never delete a
        // potentially recoverable file merely because its screen disappeared.
        continuation.yield(.finished(outputFileURL, succeeded: succeeded))
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if let level = AudioSampleMeter.measure(sampleBuffer) {
            continuation.yield(.audioLevel(level))
        }
    }
}
