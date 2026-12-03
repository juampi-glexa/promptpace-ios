@preconcurrency import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class CaptureController: NSObject {
    var session: AVCaptureSession { videoSession.previewSource.session }
    private(set) var isTransitioning = false
    private(set) var isVideoReady = false
    private(set) var isValidatingReview = false
    private(set) var canSaveReview = false
    private(set) var canPlayReview = false
    private(set) var state = CaptureState.preparing
    private(set) var isSpeaking = false
    private(set) var elapsedSeconds = 0
    private(set) var error: PromptPaceError?
    private(set) var lensPosition = AVCaptureDevice.Position.front

    private let videoSession: any VideoCaptureControlling
    private var videoTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var videoGeneration = 0
    private var activeVideoURL: URL?
    private var videoVoiceStartTimestamp: Double?
    private var isClosed = false
    private var isSuspended = false
    private let removeTemporaryRecording: @Sendable (URL) async throws(PromptPaceError) -> Void
    private let permissionGranted: @MainActor (AVMediaType) -> Bool
    private let requestPermission: @MainActor (AVMediaType) async -> Bool
    private let makeAudioRecorder: @MainActor (URL) async throws -> any AudioRecording
    private var audioTask: Task<Void, Never>?
    private let recoverTemporaryRecording: @Sendable (URL, MediaKind) async -> Void
    private var recoveryTask: Task<Void, Never>?
    private let validateRecording: @Sendable (URL, MediaKind) async -> Bool
    private var validationTask: Task<Void, Never>?
    private var validationGeneration = 0
    private var audioEventTask: Task<Void, Never>?
    private var audioGeneration = 0
    private var isMeterOnly = false
    private let audioTimestamp: @MainActor () -> Double
    private var permissionGeneration = 0
    private var authorizedRequirements: CaptureRequirements?
    private var audioRecorder: (any AudioRecording)?
    private var timerTask: Task<Void, Never>?
    private var meterTask: Task<Void, Never>?
    private var voiceGate = VoiceActivityGate()

    var isRecording: Bool { state == .recording && !isSuspended && !isTransitioning }
    var isReviewing: Bool {
        if case .review = state { return true }
        return false
    }

    init(
        permissionGranted: @escaping @MainActor (AVMediaType) -> Bool = { AVCaptureDevice.authorizationStatus(for: $0) == .authorized },
        requestPermission: @escaping @MainActor (AVMediaType) async -> Bool = CaptureController.requestAccess,
        makeAudioRecorder: @escaping @MainActor (URL) async throws -> any AudioRecording = { try await AudioCaptureRecording.make(url: $0) },
        recoverTemporaryRecording: @escaping @Sendable (URL, MediaKind) async -> Void = { _, _ in },
        validateRecording: @escaping @Sendable (URL, MediaKind) async -> Bool = { await MediaAssetValidator.isPlayable($0, kind: $1) },
        videoSession: any VideoCaptureControlling = VideoCaptureSession(),
        audioTimestamp: @escaping @MainActor () -> Double = { CMClockGetTime(CMClockGetHostTimeClock()).seconds },
        removeTemporaryRecording: @escaping @Sendable (URL) async throws(PromptPaceError) -> Void = CaptureController.removeTemporaryFile
    ) {
        self.permissionGranted = permissionGranted
        self.requestPermission = requestPermission
        self.makeAudioRecorder = makeAudioRecorder
        self.validateRecording = validateRecording
        self.recoverTemporaryRecording = recoverTemporaryRecording
        self.videoSession = videoSession
        self.audioTimestamp = audioTimestamp
        self.removeTemporaryRecording = removeTemporaryRecording
        super.init()
    }

    func hasPermissions(for requirements: CaptureRequirements) -> Bool {
        (!requirements.camera || permissionGranted(.video)) &&
        (!requirements.microphone || permissionGranted(.audio))
    }

    func requestPermissions(for requirements: CaptureRequirements) async -> Bool {
        guard !isClosed, !isSuspended else { return false }
        permissionGeneration += 1
        let generation = permissionGeneration
        authorizedRequirements = nil
        error = nil
        let permissions: [(Bool, AVMediaType, PromptPaceError)] = [
            (requirements.camera, .video, .cameraPermissionDenied),
            (requirements.microphone, .audio, .microphonePermissionDenied)
        ]
        for (required, mediaType, failure) in permissions where required {
            guard !Task.isCancelled, generation == permissionGeneration else { return false }
            let granted = await requestPermission(mediaType)
            guard !Task.isCancelled, generation == permissionGeneration else { return false }
            guard granted else {
                error = failure
                return false
            }
        }
        guard !Task.isCancelled, generation == permissionGeneration else { return false }
        authorizedRequirements = requirements
        return true
    }

    private func prepareVideoSession(frontCamera: Bool) -> Task<Void, Never> {
        observeVideoEventsIfNeeded()
        videoGeneration += 1
        let generation = videoGeneration
        isTransitioning = true
        isVideoReady = false
        return enqueueVideoOperation { controller in
            guard !controller.isClosed, !controller.isSuspended, generation == controller.videoGeneration else { return }
            do {
                try await controller.videoSession.prepare(frontCamera: frontCamera)
                guard !controller.isClosed, !controller.isSuspended, generation == controller.videoGeneration else { return }
                controller.lensPosition = frontCamera ? .front : .back
                controller.isVideoReady = true
                controller.error = nil
            } catch {
                guard !controller.isClosed, !controller.isSuspended, generation == controller.videoGeneration else { return }
                controller.error = .captureUnavailable
            }
            controller.isTransitioning = false
        }
    }

    func switchCamera() {
        guard !isClosed, !isSuspended, !isTransitioning, state == .preparing,
              authorizedRequirements?.camera == true else { return }
        _ = prepareVideoSession(frontCamera: lensPosition != .front)
    }

    func prepare(for mode: DisplayMode, voiceEnabled: Bool) async {
        guard !isClosed, !isSuspended, state == .preparing, activeVideoURL == nil else { return }
        let requirements = CaptureRequirements(mode: mode, voiceEnabled: voiceEnabled)
        guard await requestPermissions(for: requirements) else { return }
        if mode == .video {
            let preparation = prepareVideoSession(frontCamera: lensPosition == .front)
            let generation = videoGeneration
            await preparation.value
            if Task.isCancelled, generation == videoGeneration {
                authorizedRequirements = nil
                stopSession()
                await waitForVideoOperations()
            }
        } else {
            stopSession()
            await waitForVideoOperations()
        }
    }

    func start(mode: DisplayMode, voiceEnabled: Bool, pauseSensitivityMilliseconds: Int) {
        guard !isClosed, !isSuspended, !isTransitioning, state == .preparing, activeVideoURL == nil,
              authorizedRequirements == CaptureRequirements(mode: mode, voiceEnabled: voiceEnabled)
        else { return }
        error = nil
        elapsedSeconds = 0
        voiceGate = VoiceActivityGate(
            requiredSilenceDuration: Double(pauseSensitivityMilliseconds) / 1_000
        )
        switch mode {
        case .video:
            startVideoRecording()
        case .audio:
            startAudioRecording(temporaryURL: Self.temporaryURL(extension: "m4a"))
        case .textOnly:
            if voiceEnabled {
                startAudioRecording(temporaryURL: URL(fileURLWithPath: "/dev/null"), isMeterOnly: true)
            } else {
                state = .recording
                startTimer()
            }
        }
    }

    func stop(mode: DisplayMode) {
        guard !isTransitioning, state == .recording else { return }
        stopTimer()
        isSpeaking = false
        videoVoiceStartTimestamp = nil
        switch mode {
        case .video:
            isTransitioning = true
            enqueueVideoOperation { controller in await controller.videoSession.stopRecording() }
        case .audio:
            finishAudioRecording(interrupted: false)
        case .textOnly:
            stopAudioRecorder()
            state = .preparing
        }
    }

    func discardReview() async {
        guard case let .review(url, kind) = state, !isTransitioning else { return }
        let couldPlay = canPlayReview
        let wasValidating = isValidatingReview
        let wasInterrupted = error == .recordingInterrupted
        cancelValidation()
        isTransitioning = true
        error = nil
        do {
            try await removeTemporaryRecording(url)
            elapsedSeconds = 0
            canSaveReview = false
            state = .preparing
        } catch {
            let playbackReadyBeforeRetry = canPlayReview
            if wasValidating {
                beginReview(url: url, kind: kind, interrupted: wasInterrupted)
                canPlayReview = couldPlay || playbackReadyBeforeRetry
            }
            self.error = .discardFailed
        }
        isTransitioning = false
        if state == .preparing, !isSuspended {
            // Returning from background may have invalidated authorization while
            // the previous take was still finishing. Restore preparation only.
            await prepare(for: kind == .video ? .video : .audio, voiceEnabled: false)
        }
    }

    nonisolated private static func removeTemporaryFile(_ url: URL) async throws(PromptPaceError) {
        do { try FileManager.default.removeItem(at: url) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { return }
        catch { throw .discardFailed }
    }

    func suspend(mode: DisplayMode) {
        guard !isClosed, !isSuspended else { return }
        isSuspended = true
        permissionGeneration += 1
        videoGeneration += 1
        authorizedRequirements = nil
        stopTimer()
        isSpeaking = false
        videoVoiceStartTimestamp = nil
        if mode != .video, state == .recording { stop(mode: mode) }
        if mode == .video, state == .recording { state = .preparing }
        stopAudioRecorder()
        isVideoReady = false
        // Stop pending video startup as well as an active take. Its completion
        // event remains owned and can recover a review instead of deleting it.
        if mode == .video { isTransitioning = activeVideoURL != nil }
        enqueueVideoOperation { controller in
            await controller.videoSession.stopRecording()
            await controller.videoSession.stop()
            if mode == .video, controller.activeVideoURL == nil { controller.isTransitioning = false }
        }
    }

    func resume() {
        guard !isClosed else { return }
        isSuspended = false
    }

    func markReviewSaved() {
        cancelValidation()
        canSaveReview = false
        elapsedSeconds = 0
        state = .preparing
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        permissionGeneration += 1
        videoGeneration += 1
        authorizedRequirements = nil
        isVideoReady = false
        isTransitioning = false
        stopTimer()
        cancelValidation()
        if audioRecorder != nil, !isMeterOnly { finishAudioRecording(interrupted: true) }
        else { stopAudioRecorder() }
        videoVoiceStartTimestamp = nil
        isSpeaking = false
        if case let .review(url, kind) = state {
            let recover = recoverTemporaryRecording
            recoveryTask = Task { await recover(url, kind) }
        }
        // A screen may close while AVFoundation is still finalizing. Keep its
        // event owner until the file callback, then retain the take in Gallery.
        enqueueVideoOperation { controller in
            if controller.activeVideoURL != nil {
                await controller.videoSession.stopRecording()
                await controller.videoSession.stop()
            }
            if controller.activeVideoURL == nil {
                controller.eventTask?.cancel()
                controller.eventTask = nil
                await controller.videoSession.close()
            }
        }
    }

    private static func requestAccess(_ mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: mediaType)
        default: false
        }
    }

    private func startVideoRecording() {
        guard isVideoReady else { return }
        isTransitioning = true
        let generation = videoGeneration
        let url = Self.temporaryURL(extension: "mov")
        activeVideoURL = url
        enqueueVideoOperation { controller in
            guard !controller.isClosed, !controller.isSuspended, generation == controller.videoGeneration else {
                // No recording was started, so no completion callback can clear
                // this identity. A started take is retained by the later guard.
                if controller.activeVideoURL == url {
                    controller.activeVideoURL = nil
                    controller.isTransitioning = false
                }
                return
            }
            do {
                try await controller.videoSession.startRecording(to: url)
                guard !controller.isClosed, !controller.isSuspended, generation == controller.videoGeneration,
                      controller.activeVideoURL == url else { return }
                controller.state = .recording
                controller.videoVoiceStartTimestamp = controller.audioTimestamp()
                controller.startTimer()
            } catch {
                // A failed start has no guaranteed completion event, including
                // when suspension invalidated its result while awaiting the actor.
                if controller.activeVideoURL == url {
                    controller.activeVideoURL = nil
                    controller.isTransitioning = false
                }
                guard !controller.isClosed, !controller.isSuspended, generation == controller.videoGeneration else { return }
                controller.error = .recordingFailed
            }
            controller.isTransitioning = false
        }
    }

    private func startAudioRecording(temporaryURL: URL, isMeterOnly: Bool = false) {
        isTransitioning = true
        audioGeneration += 1
        let generation = audioGeneration
        let make = makeAudioRecorder
        enqueueAudioOperation { controller in
            do {
                let recorder = try await make(temporaryURL)
                guard !controller.isClosed, !controller.isSuspended,
                      generation == controller.audioGeneration else {
                    await recorder.stop()
                    if !isMeterOnly { await controller.recoverTemporaryRecording(temporaryURL, .audio) }
                    if !controller.isClosed, controller.audioRecorder == nil, controller.state == .preparing {
                        controller.isTransitioning = false
                    }
                    return
                }
                controller.audioRecorder = recorder
                controller.isMeterOnly = isMeterOnly
                let events = recorder.events
                controller.audioEventTask = Task { [weak controller] in
                    for await event in events {
                        guard let controller, !Task.isCancelled, !controller.isClosed,
                              generation == controller.audioGeneration else { return }
                        controller.receiveAudioEvent(event)
                    }
                }
                controller.isTransitioning = false
                controller.state = .recording
                controller.startMetering()
                controller.startTimer()
            } catch {
                guard !controller.isClosed, !controller.isSuspended,
                      generation == controller.audioGeneration else { return }
                controller.isTransitioning = false
                controller.error = .recordingFailed
            }
        }
    }

    private func startMetering() {
        meterTask?.cancel()
        let generation = audioGeneration
        meterTask = Task { [weak self] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                do { try await clock.sleep(for: .milliseconds(50)) }
                catch { return }
                guard let self, let recorder = self.audioRecorder else { return }
                let recording = await recorder.isRecording
                guard generation == self.audioGeneration, !Task.isCancelled else { return }
                guard recording else {
                    self.finishAudioRecording(interrupted: true)
                    return
                }
                let power = await recorder.powerDecibels()
                guard generation == self.audioGeneration, !Task.isCancelled else { return }
                self.updateVoiceActivity(powerDecibels: power, delta: 0.05)
            }
        }
    }

    private func updateVoiceActivity(powerDecibels: Float, delta: Double) {
        isSpeaking = voiceGate.update(powerDecibels: powerDecibels, deltaSeconds: delta)
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                do {
                    try await clock.sleep(for: .seconds(1))
                    self?.elapsedSeconds += 1
                } catch { return }
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }

    private func stopAudioRecorder() {
        meterTask?.cancel()
        meterTask = nil
        audioGeneration += 1
        audioEventTask?.cancel()
        audioEventTask = nil
        guard let recorder = audioRecorder else { return }
        audioRecorder = nil
        enqueueAudioOperation { _ in await recorder.stop() }
    }

    // Chaining preserves user-intent order across actor hops. Replaced operations
    // are invalidated by generation, while queued teardown is never cancelled.
    @discardableResult
    private func enqueueVideoOperation(
        _ operation: @escaping @MainActor (CaptureController) async -> Void
    ) -> Task<Void, Never> {
        let previous = videoTask
        let task = Task { [self] in
            await previous?.value
            await operation(self)
        }
        videoTask = task
        return task
    }

    private func stopSession(blocksPreparation: Bool = true) {
        videoGeneration += 1
        let generation = videoGeneration
        isVideoReady = false
        if blocksPreparation { isTransitioning = true }
        enqueueVideoOperation { controller in
            await controller.videoSession.stop()
            if !blocksPreparation, !controller.isClosed, generation == controller.videoGeneration, controller.isReviewing {
                controller.canPlayReview = true
            }
            if blocksPreparation, !controller.isClosed, generation == controller.videoGeneration {
                controller.isTransitioning = false
            }
        }
    }

    private func observeVideoEventsIfNeeded() {
        guard eventTask == nil else { return }
        let events = videoSession.events
        eventTask = Task { [self] in
            for await event in events {
                guard !Task.isCancelled else { return }
                if self.isClosed {
                    if case let .finished(url, _) = event, url == self.activeVideoURL {
                        self.activeVideoURL = nil
                        await self.recoverTemporaryRecording(url, .video)
                        await self.videoSession.close()
                        self.eventTask = nil
                        return
                    }
                    continue
                }
                switch event {
                case let .audioLevel(level):
                    self.receiveVideoAudioLevel(level)
                case let .finished(url, succeeded):
                    self.receiveVideoCompletion(url: url, succeeded: succeeded)
                case .interrupted:
                    self.isVideoReady = false
                    self.error = .recordingInterrupted
                    if self.state == .recording, !self.isTransitioning { self.stop(mode: .video) }
                }
            }
        }
    }

    func receiveVideoAudioLevel(_ level: AudioLevelSample) {
        guard !isClosed, state == .recording, !isTransitioning,
              let start = videoVoiceStartTimestamp, level.timestampSeconds >= start else { return }
        updateVoiceActivity(powerDecibels: level.powerDecibels, delta: level.durationSeconds)
    }

    func receiveVideoCompletion(url: URL, succeeded: Bool) {
        guard !isClosed else { return }
        guard url == activeVideoURL else {
            // A duplicate terminal callback must not delete the take being reviewed.
            if case let .review(reviewURL, _) = state, reviewURL == url { return }
            return
        }
        activeVideoURL = nil
        videoVoiceStartTimestamp = nil
        isTransitioning = false
        stopTimer()
        isSpeaking = false
        if FileManager.default.fileExists(atPath: url.path) {
            beginReview(url: url, kind: .video, interrupted: !succeeded || error == .recordingInterrupted)
            stopSession(blocksPreparation: false)
        } else {
            state = .preparing
            error = .recordingFailed
        }
    }

    private func receiveAudioEvent(_ event: AudioRecordingEvent) {
        switch event {
        case .interrupted: finishAudioRecording(interrupted: true)
        case let .finished(succeeded): finishAudioRecording(interrupted: !succeeded)
        }
    }

    private func finishAudioRecording(interrupted: Bool) {
        guard let recorder = audioRecorder else { return }
        let url = recorder.url
        let meterOnly = isMeterOnly
        stopTimer()
        isSpeaking = false
        isTransitioning = true
        audioRecorder = nil
        audioGeneration += 1
        audioEventTask?.cancel(); audioEventTask = nil
        meterTask?.cancel(); meterTask = nil
        enqueueAudioOperation { controller in
            await recorder.stop()
            if controller.isClosed {
                if !meterOnly { await controller.recoverTemporaryRecording(url, .audio) }
                return
            }
            controller.isTransitioning = false
            if meterOnly {
                controller.state = .preparing
                if interrupted { controller.error = .recordingInterrupted }
            } else {
                controller.beginReview(url: url, kind: .audio, interrupted: interrupted)
            }
        }
    }

    @discardableResult
    private func enqueueAudioOperation(_ operation: @escaping @MainActor (CaptureController) async -> Void) -> Task<Void, Never> {
        let preceding = audioTask
        let task = Task { [self] in
            await preceding?.value
            await operation(self)
        }
        audioTask = task
        return task
    }

    func waitForAudioOperations() async { await audioTask?.value }

    private func beginReview(url: URL, kind: MediaKind, interrupted: Bool) {
        cancelValidation()
        state = .review(url: url, kind: kind)
        canSaveReview = false
        canPlayReview = kind == .audio
        isValidatingReview = true
        error = interrupted ? .recordingInterrupted : nil
        let generation = validationGeneration
        let validate = validateRecording
        validationTask = Task { [weak self] in
            let playable = await validate(url, kind)
            guard let self, !Task.isCancelled, !self.isClosed,
                  generation == self.validationGeneration,
                  self.state == .review(url: url, kind: kind) else { return }
            self.isValidatingReview = false
            self.canSaveReview = playable
            if !playable { self.error = .invalidRecording }
            self.validationTask = nil
        }
    }

    private func cancelValidation() {
        validationGeneration += 1
        validationTask?.cancel()
        validationTask = nil
        isValidatingReview = false
    }

    func waitForClosedVideoFinalization() async {
        guard isClosed else { return }
        await eventTask?.value
    }

    func waitForRecovery() async { await recoveryTask?.value }

    func waitForReviewValidation() async {
        await validationTask?.value
    }

    func waitForVideoOperations() async {
        await videoTask?.value
    }

    private static func temporaryURL(extension fileExtension: String) -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
            .appendingPathExtension(fileExtension)
    }
}
