import AVFoundation
import Foundation
import Observation
import Testing
@testable import PromptPace

@MainActor
struct AudioRecordingLifecycleTests {
    @Test(arguments: [AudioRecordingEvent.interrupted, .finished(succeeded: false)])
    func interruptedOrFailedAudioStopsUIAndRetainsPlayablePartialTake(event: AudioRecordingEvent) async throws {
        var recorder: FakeAudioRecording?
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { url in
            let result = FakeAudioRecording(url: url)
            recorder = result
            return result
        }, validateRecording: { _, _ in true })
        await capture.prepare(for: .audio, voiceEnabled: false)
        capture.start(mode: .audio, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForAudioOperations()
        let recording = try #require(recorder)
        defer { try? FileManager.default.removeItem(at: recording.url) }
        try Data([1]).write(to: recording.url)
        #expect(capture.isRecording)
        await recording.emit(event)
        await waitForReview(capture)
        await capture.waitForAudioOperations()
        await capture.waitForReviewValidation()
        #expect(!capture.isRecording)
        #expect(capture.error == .recordingInterrupted)
        #expect(capture.canSaveReview)
        #expect(await recording.stopCount == 1)
        #expect(FileManager.default.fileExists(atPath: recording.url.path))
        capture.resume()
        #expect(capture.isReviewing)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func invalidAudioFileCannotBeSavedAndIsNotDeleted() async throws {
        var recorder: FakeAudioRecording?
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { url in
            let result = FakeAudioRecording(url: url); recorder = result; return result
        })
        await capture.prepare(for: .audio, voiceEnabled: false)
        capture.start(mode: .audio, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForAudioOperations()
        let recording = try #require(recorder)
        try Data().write(to: recording.url)
        defer { try? FileManager.default.removeItem(at: recording.url) }
        capture.stop(mode: .audio)
        capture.stop(mode: .audio)
        await capture.waitForAudioOperations()
        await capture.waitForReviewValidation()
        #expect(capture.isReviewing)
        #expect(capture.error == .invalidRecording)
        #expect(!capture.canSaveReview)
        #expect(FileManager.default.fileExists(atPath: recording.url.path))
        #expect(await recording.stopCount == 1)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func backgroundFinishesAudioWithoutAutomaticallyResuming() async throws {
        var recorder: FakeAudioRecording?
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { url in
            let result = FakeAudioRecording(url: url); recorder = result; return result
        }, validateRecording: { _, _ in true })
        await capture.prepare(for: .audio, voiceEnabled: false)
        capture.start(mode: .audio, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForAudioOperations()
        let recording = try #require(recorder)
        defer { try? FileManager.default.removeItem(at: recording.url) }
        capture.suspend(mode: .audio)
        await capture.waitForAudioOperations()
        await capture.waitForReviewValidation()
        capture.resume()
        #expect(capture.isReviewing)
        #expect(!capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func suspensionDuringVoiceTextStartupCleansUpWithoutAutoResume() async throws {
        let startup = SuspendedValidation()
        var recorder: FakeAudioRecording?
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { url in
            let result = FakeAudioRecording(url: url); recorder = result
            _ = await startup.validate()
            return result
        })
        await capture.prepare(for: .textOnly, voiceEnabled: true)
        capture.start(mode: .textOnly, voiceEnabled: true, pauseSensitivityMilliseconds: 700)
        await startup.waitUntilStarted()
        capture.suspend(mode: .textOnly)
        await startup.finish(true)
        await capture.waitForAudioOperations()
        await capture.waitForVideoOperations()
        #expect(capture.state == .preparing)
        #expect(!capture.isTransitioning)
        #expect(!capture.isRecording)
        let recording = try #require(recorder)
        #expect(await recording.stopCount == 1)
        capture.resume()
        await capture.prepare(for: .textOnly, voiceEnabled: true)
        #expect(!capture.isRecording)
        capture.close()
        await capture.waitForVideoOperations()
    }

    @Test func oldAudioCallbacksDoNotFinishTheNextTake() async throws {
        var recorders: [FakeAudioRecording] = []
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { url in
            let recorder = FakeAudioRecording(url: url); recorders.append(recorder); return recorder
        }, validateRecording: { _, _ in true })
        await capture.prepare(for: .audio, voiceEnabled: false)
        capture.start(mode: .audio, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForAudioOperations()
        let first = try #require(recorders.first)
        try Data([1]).write(to: first.url)
        capture.stop(mode: .audio)
        await capture.waitForAudioOperations()
        await capture.discardReview()
        capture.start(mode: .audio, voiceEnabled: false, pauseSensitivityMilliseconds: 700)
        await capture.waitForAudioOperations()
        await first.emit(.finished(succeeded: false))
        #expect(capture.isRecording)
        #expect(capture.error == nil)
        capture.close()
        await capture.waitForAudioOperations()
        await capture.waitForVideoOperations()
    }

    private func waitForReview(_ capture: CaptureController) async {
        while !capture.isReviewing {
            let changed = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            withObservationTracking { _ = capture.state } onChange: { changed.continuation.yield(()) }
            if capture.isReviewing { break }
            for await _ in changed.stream { break }
            changed.continuation.finish()
        }
    }
}

private actor FakeAudioRecording: AudioRecording {
    nonisolated let url: URL
    nonisolated let events: AsyncStream<AudioRecordingEvent>
    private let continuation: AsyncStream<AudioRecordingEvent>.Continuation
    private(set) var isRecording = true
    private(set) var stopCount = 0
    init(url: URL) {
        self.url = url
        let stream = AsyncStream<AudioRecordingEvent>.makeStream()
        events = stream.stream; continuation = stream.continuation
    }
    func powerDecibels() -> Float { -20 }
    func stop() { stopCount += 1; isRecording = false; continuation.finish() }
    func emit(_ event: AudioRecordingEvent) { continuation.yield(event) }
}
