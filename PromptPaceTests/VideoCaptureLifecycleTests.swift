import AVFoundation
import Foundation
import Testing
@testable import PromptPace

@MainActor
struct VideoCaptureLifecycleTests {
    @Test func stalledCameraShutdownDoesNotBlockDecisionsOrRecovery() async throws {
        let session = TestVideoSession()
        let recovery = RecordingRecoverySpy()
        let capture = CaptureController(requestPermission: { _ in true },
            recoverTemporaryRecording: { url, kind in await recovery.keep(url, kind: kind) },
            validateRecording: { _, _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await session.suspendNextStop()
        capture.receiveVideoCompletion(url: url, succeeded: true)
        await session.waitUntilStopStarts()
        await capture.waitForReviewValidation()
        #expect(capture.isReviewing)
        #expect(!capture.isTransitioning)
        #expect(capture.canSaveReview)
        #expect(!capture.canPlayReview)
        capture.close()
        await capture.waitForRecovery()
        #expect(await recovery.urls == [url])
        #expect(FileManager.default.fileExists(atPath: url.path))
        await session.resumeStop()
        await capture.waitForVideoOperations()
    }

    @Test func duplicateAndFailedCompletionDoNotDeleteRecoverableTake() async throws {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, validateRecording: { _, _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        capture.receiveVideoCompletion(url: url, succeeded: false)
        capture.receiveVideoCompletion(url: url, succeeded: false)
        await capture.waitForReviewValidation()
        await capture.waitForVideoOperations()
        #expect(capture.error == .recordingInterrupted)
        #expect(capture.canSaveReview)
        #expect(capture.canPlayReview)
        #expect(FileManager.default.fileExists(atPath: url.path))
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func closeWhileFinalizingRetainsFailedCompletionAfterScreenDisappears() async throws {
        let session = TestVideoSession()
        let recovery = RecordingRecoverySpy()
        let capture = CaptureController(requestPermission: { _ in true },
            recoverTemporaryRecording: { url, kind in await recovery.keep(url, kind: kind) }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data("incomplete file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        capture.stop(mode: .video)
        await capture.waitForVideoOperations()
        capture.close()
        await capture.waitForVideoOperations()
        await session.emitCompletion(url, succeeded: false)
        await capture.waitForClosedVideoFinalization()
        #expect(await recovery.urls == [url])
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(await session.operations.last == .close)
    }

    @Test func failedDiscardDuringValidationKeepsPlaybackReadinessAndRestartsValidation() async throws {
        let session = TestVideoSession()
        let first = SuspendedValidation()
        let second = SuspendedValidation()
        let validations = OrderedValidations(first: first, second: second)
        let capture = CaptureController(requestPermission: { _ in true },
            validateRecording: { _, _ in await validations.validate() }, videoSession: session,
            removeTemporaryRecording: { _ throws(PromptPaceError) in throw .discardFailed })
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        capture.receiveVideoCompletion(url: url, succeeded: true)
        await first.waitUntilStarted()
        await capture.waitForVideoOperations()
        #expect(capture.canPlayReview)
        await capture.discardReview()
        await second.waitUntilStarted()
        await first.finish(false)
        await second.finish(true)
        await capture.waitForReviewValidation()
        #expect(capture.canPlayReview)
        #expect(capture.canSaveReview)
        #expect(capture.error == .discardFailed)
        #expect(FileManager.default.fileExists(atPath: url.path))
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func cameraShutdownFinishingDuringFailedDiscardPreservesReadiness() async throws {
        let session = TestVideoSession()
        let first = SuspendedValidation()
        let second = SuspendedValidation()
        let deletion = SuspendedValidation()
        let validations = OrderedValidations(first: first, second: second)
        let capture = CaptureController(requestPermission: { _ in true },
            validateRecording: { _, _ in await validations.validate() }, videoSession: session,
            removeTemporaryRecording: { _ throws(PromptPaceError) in
                _ = await deletion.validate()
                throw .discardFailed
            })
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await session.suspendNextStop()
        capture.receiveVideoCompletion(url: url, succeeded: true)
        await first.waitUntilStarted()
        await session.waitUntilStopStarts()
        let discard = Task { await capture.discardReview() }
        await deletion.waitUntilStarted()
        #expect(!capture.canPlayReview)
        await session.resumeStop()
        await capture.waitForVideoOperations()
        #expect(capture.canPlayReview)
        await deletion.finish(false)
        await discard.value
        await second.waitUntilStarted()
        await first.finish(false)
        await second.finish(true)
        await capture.waitForReviewValidation()
        #expect(capture.canPlayReview)
        #expect(capture.canSaveReview)
        #expect(capture.error == .discardFailed)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func failedDiscardKeepsTakeAndSuccessfulRetryDeletesIt() async throws {
        let session = TestVideoSession()
        let deletion = TestTemporaryDeletion()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session,
            removeTemporaryRecording: { url throws(PromptPaceError) in try await deletion.remove(url) })
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data("sample take".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        capture.receiveVideoCompletion(url: url, succeeded: true)
        await capture.waitForVideoOperations()
        await capture.discardReview()
        #expect(capture.state == .review(url: url, kind: .video))
        #expect(capture.error == .discardFailed)
        #expect(FileManager.default.fileExists(atPath: url.path))
        await deletion.allowRemoval()
        await capture.discardReview()
        await capture.waitForVideoOperations()
        #expect(capture.state == .preparing)
        #expect(capture.error == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test(arguments: [false, true]) func defaultDiscardRemovesTemporaryTake(voiceEnabled: Bool) async throws {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: voiceEnabled)
        capture.start(mode: .video, voiceEnabled: voiceEnabled, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data("sample take".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        capture.receiveVideoCompletion(url: url, succeeded: true)
        await capture.waitForVideoOperations()
        await capture.discardReview()
        await capture.waitForVideoOperations()
        #expect(capture.state == .preparing)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        capture.start(mode: .video, voiceEnabled: voiceEnabled, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func backgroundStopsReadingAndDoesNotRestartItOnResume() async {
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: TestVideoSession())
        await capture.prepare(for: .textOnly, voiceEnabled: false)
        capture.start(mode: .textOnly, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        #expect(capture.isRecording)
        capture.suspend(mode: .textOnly)
        capture.suspend(mode: .textOnly)
        await capture.waitForVideoOperations()
        #expect(capture.state == .preparing)
        #expect(!capture.isSpeaking)
        capture.start(mode: .textOnly, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        #expect(!capture.isRecording)
        capture.resume()
        await capture.prepare(for: .textOnly, voiceEnabled: false)
        #expect(!capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func backgroundDuringPreparationStopsCameraAndRejectsStartup() async {
        let session = TestVideoSession()
        await session.suspendNextPreparation()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        let preparation = Task { await capture.prepare(for: .video, voiceEnabled: false) }
        await session.waitUntilPreparationStarts()
        capture.suspend(mode: .video)
        await session.resumePreparation()
        await preparation.value
        await capture.waitForVideoOperations()
        #expect(!capture.isVideoReady)
        #expect(!capture.isTransitioning)
        #expect(capture.state == .preparing)
        #expect(await session.operations == [.prepare(front: true), .stopRecording, .stop])
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func failedStartAfterBackgroundDoesNotWaitForMissingCompletion() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        await session.suspendAndFailNextStart()
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await session.waitUntilStartBegins()
        capture.suspend(mode: .video)
        await session.resumeStart()
        await capture.waitForVideoOperations()
        #expect(!capture.isTransitioning)
        #expect(!capture.isRecording)
        #expect(capture.state == .preparing)
        capture.resume()
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func backgroundBeforeQueuedVideoStartupDoesNotWaitForMissingCompletion() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        capture.suspend(mode: .video)
        await capture.waitForVideoOperations()
        #expect(capture.state == .preparing)
        #expect(!capture.isTransitioning)
        #expect(!capture.isRecording)
        #expect(await session.operations == [.prepare(front: true), .stopRecording, .stop])
        capture.resume()
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test(arguments: [false, true]) func backgroundStopsVideoAndRetainsItsCompletionForReview(voiceEnabled: Bool) async throws {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: voiceEnabled)
        capture.start(mode: .video, voiceEnabled: voiceEnabled, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        let url = try #require(await session.recordedURL)
        try Data("sample take".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        capture.suspend(mode: .video)
        #expect(!capture.isRecording)
        await capture.waitForVideoOperations()
        #expect(await session.operations == [.prepare(front: true), .record, .stopRecording, .stop])
        capture.resume()
        await capture.prepare(for: .video, voiceEnabled: voiceEnabled)
        capture.start(mode: .video, voiceEnabled: voiceEnabled, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(!capture.isRecording)
        #expect(capture.isTransitioning)
        #expect(await session.operations == [.prepare(front: true), .record, .stopRecording, .stop])
        #expect(await session.recordedURL == url)
        capture.receiveVideoCompletion(url: url, succeeded: true)
        await capture.waitForVideoOperations()
        #expect(capture.state == .review(url: url, kind: .video))
        #expect(!capture.isSpeaking)
        capture.resume()
        await capture.prepare(for: .video, voiceEnabled: voiceEnabled)
        #expect(capture.state == .review(url: url, kind: .video))
        #expect(FileManager.default.fileExists(atPath: url.path))
        await capture.discardReview()
        await capture.waitForVideoOperations()
        #expect(capture.state == .preparing)
        #expect(capture.isVideoReady)
        #expect(!capture.isRecording)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        capture.start(mode: .video, voiceEnabled: voiceEnabled, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func voiceUsesBufferDurationAndRejectsAudioOutsideActiveTake() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session, audioTimestamp: { 42 })
        await capture.prepare(for: .video, voiceEnabled: true)
        let oldTimestamp = 41.0
        capture.start(mode: .video, voiceEnabled: true, pauseSensitivityMilliseconds: 200)
        await capture.waitForVideoOperations()
        capture.receiveVideoAudioLevel(.init(powerDecibels: -20, durationSeconds: 0.1, timestampSeconds: oldTimestamp))
        #expect(!capture.isSpeaking)
        let timestamp = 42.0
        capture.receiveVideoAudioLevel(.init(powerDecibels: -20, durationSeconds: 0.1, timestampSeconds: timestamp))
        #expect(capture.isSpeaking)
        capture.receiveVideoAudioLevel(.init(powerDecibels: -160, durationSeconds: 0.2, timestampSeconds: timestamp))
        #expect(!capture.isSpeaking)
        capture.stop(mode: .video)
        await capture.waitForVideoOperations()
        capture.receiveVideoAudioLevel(.init(powerDecibels: -20, durationSeconds: 0.1, timestampSeconds: timestamp))
        #expect(!capture.isSpeaking)
        capture.close()
        await capture.waitForVideoOperations()
        capture.receiveVideoAudioLevel(.init(powerDecibels: -20, durationSeconds: 0.1, timestampSeconds: timestamp))
        #expect(!capture.isSpeaking)
    }

    @Test func permissionGrantPreparesVideoBeforeAllowingRecording() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        #expect(await session.operations == [.prepare(front: true)])
        #expect(capture.isVideoReady)
        #expect(!capture.isTransitioning)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(await session.operations == [.prepare(front: true), .record])
        #expect(capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func failedInitialPreparationDoesNotAuthorizeVideoRecording() async {
        let session = TestVideoSession()
        await session.failNextPreparation()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        #expect(await session.operations == [.prepare(front: true)])
        #expect(!capture.isVideoReady)
        #expect(!capture.isTransitioning)
        #expect(capture.state == .preparing)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func recordingRejectsCameraSwitch() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForVideoOperations()
        capture.switchCamera()
        await capture.waitForVideoOperations()
        #expect(await session.operations == [.prepare(front: true), .record])
        #expect(capture.lensPosition == .front)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func deniedPermissionNeverTouchesVideoSession() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in false }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        capture.switchCamera()
        #expect(await session.operations.isEmpty)
        #expect(!capture.isVideoReady)
        #expect(capture.error == .cameraPermissionDenied)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func cameraSwitchDoesNotOverlapRepeatedSwitchOrRecording() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        await session.suspendNextPreparation()
        capture.switchCamera()
        await session.waitUntilPreparationStarts()
        capture.switchCamera()
        capture.start(mode: .video, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        #expect(capture.isTransitioning)
        #expect(capture.lensPosition == .front)
        #expect(!capture.isRecording)
        await session.resumePreparation()
        await capture.waitForVideoOperations()
        #expect(await session.operations == [.prepare(front: true), .prepare(front: false)])
        #expect(capture.lensPosition == .back)
        #expect(capture.isVideoReady)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func failedCameraSwitchPreservesSelectedLensAndReportsFailure() async {
        let session = TestVideoSession()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        await capture.prepare(for: .video, voiceEnabled: false)
        await session.failNextPreparation()
        capture.switchCamera()
        await capture.waitForVideoOperations()
        #expect(capture.lensPosition == .front)
        #expect(capture.error == .captureUnavailable)
        #expect(!capture.isVideoReady)
        #expect(!capture.isTransitioning)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func closeDuringPreparationRunsAfterStartupAndRejectsItsResult() async {
        let session = TestVideoSession()
        await session.suspendNextPreparation()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        let preparation = Task { await capture.prepare(for: .video, voiceEnabled: false) }
        await session.waitUntilPreparationStarts()
        capture.close()
        capture.close()
        await session.resumePreparation()
        await preparation.value
        await capture.waitForVideoOperations()
        #expect(await session.operations == [.prepare(front: true), .close])
        #expect(!capture.isVideoReady)
        #expect(!capture.isTransitioning)
        #expect(capture.error == nil)
    }

    @Test func cancellationDuringPreparationStopsSessionWithoutPresentingError() async {
        let session = TestVideoSession()
        await session.suspendNextPreparation()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        let preparation = Task { await capture.prepare(for: .video, voiceEnabled: false) }
        await session.waitUntilPreparationStarts()
        preparation.cancel()
        await session.resumePreparation()
        await preparation.value
        #expect(await session.operations == [.prepare(front: true), .stop])
        #expect(!capture.isVideoReady)
        #expect(capture.error == nil)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func modeChangeWaitsForOldCameraBeforeStoppingIt() async {
        let session = TestVideoSession()
        await session.suspendNextPreparation()
        let capture = CaptureController(requestPermission: { _ in true }, videoSession: session)
        let preparation = Task { await capture.prepare(for: .video, voiceEnabled: false) }
        await session.waitUntilPreparationStarts()
        let replacement = Task { await capture.prepare(for: .textOnly, voiceEnabled: false) }
        await session.resumePreparation()
        await preparation.value
        await replacement.value
        #expect(await session.operations == [.prepare(front: true), .stop])
        #expect(!capture.isVideoReady)
        capture.close()
        await capture.waitForVideoOperations()
    }
}

private actor TestVideoSession: VideoCaptureControlling {
    enum Operation: Equatable {
        case prepare(front: Bool), record, stopRecording, stop, close
    }
    nonisolated let previewSource = CapturePreviewSource(session: AVCaptureSession())
    nonisolated let events: AsyncStream<VideoCaptureEvent>
    private let eventsContinuation: AsyncStream<VideoCaptureEvent>.Continuation
    private(set) var operations: [Operation] = []
    private(set) var recordedURL: URL?
    private var shouldSuspend = false
    private var shouldSuspendStart = false
    private var shouldFailStart = false
    private var startContinuation: CheckedContinuation<Void, Never>?
    private var startBeganContinuation: CheckedContinuation<Void, Never>?
    private var shouldSuspendStop = false
    private var stopContinuation: CheckedContinuation<Void, Never>?
    private var stopStarted: CheckedContinuation<Void, Never>?
    private var shouldFail = false
    private var preparationContinuation: CheckedContinuation<Void, Never>?
    private var startedContinuation: CheckedContinuation<Void, Never>?

    init() {
        let stream = AsyncStream<VideoCaptureEvent>.makeStream()
        events = stream.stream
        eventsContinuation = stream.continuation
    }

    func suspendNextPreparation() { shouldSuspend = true }
    func failNextPreparation() { shouldFail = true }

    func waitUntilPreparationStarts() async {
        if preparationContinuation != nil { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }

    func resumePreparation() {
        preparationContinuation?.resume()
        preparationContinuation = nil
    }

    func prepare(frontCamera: Bool) async throws(PromptPaceError) {
        operations.append(.prepare(front: frontCamera))
        if shouldSuspend {
            shouldSuspend = false
            await withCheckedContinuation {
                preparationContinuation = $0
                startedContinuation?.resume()
                startedContinuation = nil
            }
        }
        if shouldFail {
            shouldFail = false
            throw PromptPaceError.captureUnavailable
        }
    }

    func suspendAndFailNextStart() { shouldSuspendStart = true; shouldFailStart = true }
    func waitUntilStartBegins() async {
        if startContinuation != nil { return }
        await withCheckedContinuation { startBeganContinuation = $0 }
    }
    func resumeStart() { startContinuation?.resume(); startContinuation = nil }
    func startRecording(to url: URL) async throws(PromptPaceError) {
        operations.append(.record)
        if shouldSuspendStart {
            shouldSuspendStart = false
            await withCheckedContinuation {
                startContinuation = $0
                startBeganContinuation?.resume()
                startBeganContinuation = nil
            }
        }
        if shouldFailStart { shouldFailStart = false; throw .recordingFailed }
        recordedURL = url
    }
    func stopRecording() { operations.append(.stopRecording) }
    func suspendNextStop() { shouldSuspendStop = true }
    func waitUntilStopStarts() async {
        if stopContinuation != nil { return }
        await withCheckedContinuation { stopStarted = $0 }
    }
    func resumeStop() { stopContinuation?.resume(); stopContinuation = nil }
    func emitCompletion(_ url: URL, succeeded: Bool) { eventsContinuation.yield(.finished(url, succeeded: succeeded)) }
    func stop() async {
        operations.append(.stop)
        if shouldSuspendStop {
            shouldSuspendStop = false
            await withCheckedContinuation {
                stopContinuation = $0; stopStarted?.resume(); stopStarted = nil
            }
        }
    }
    func close() {
        operations.append(.close)
        eventsContinuation.finish()
    }
}

private actor TestTemporaryDeletion {
    private var shouldFail = true
    func allowRemoval() { shouldFail = false }
    func remove(_ url: URL) throws(PromptPaceError) {
        guard !shouldFail else { throw .discardFailed }
        do { try FileManager.default.removeItem(at: url) }
        catch { throw .discardFailed }
    }
}

private actor RecordingRecoverySpy {
    private(set) var urls: [URL] = []
    func keep(_ url: URL, kind: MediaKind) { urls.append(url) }
}

private actor OrderedValidations {
    let first: SuspendedValidation
    let second: SuspendedValidation
    private var count = 0
    init(first: SuspendedValidation, second: SuspendedValidation) { self.first = first; self.second = second }
    func validate() async -> Bool {
        count += 1
        return await (count == 1 ? first : second).validate()
    }
}
