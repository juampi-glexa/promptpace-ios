import Foundation
import SwiftUI
import Testing
@testable import PromptPace

@MainActor
struct TakeReviewModelTests {
    @Test func saveIsRejectedWhileDiscardIsPending() {
        let capture = ReviewTestSession()
        let review = model(capture: capture)
        review.discard()
        review.save()
        #expect(review.isDiscarding)
        #expect(!review.isSaving)
        #expect(review.savedKind == nil)
        #expect(capture.isReviewing)
        review.cancel()
    }

    @Test func discardIsRejectedWhileSaveIsPending() {
        let capture = ReviewTestSession()
        let review = model(capture: capture)
        review.save()
        review.discard()
        #expect(review.isSaving)
        #expect(!review.isDiscarding)
        #expect(capture.discardCount == 0)
        review.cancel()
    }

    @Test func transitionRejectsSaveAndDiscard() {
        let capture = ReviewTestSession()
        capture.isTransitioning = true
        let review = model(capture: capture)
        review.save()
        review.discard()
        #expect(!review.isSaving)
        #expect(!review.isDiscarding)
        #expect(capture.isReviewing)
        #expect(capture.discardCount == 0)
    }

    @Test func invalidOrUnvalidatedTakeCannotBeSavedButCanBeDiscarded() {
        let capture = ReviewTestSession()
        capture.canSaveReview = false
        capture.isValidatingReview = true
        let review = model(capture: capture)
        review.save()
        #expect(!review.isSaving)
        review.discard()
        #expect(review.isDiscarding)
        review.cancel()
    }

    private func model(capture: ReviewTestSession) -> TakeReviewModel {
        let app = AppModel(scriptRepository: ReviewTestScripts(), mediaRepository: ReviewTestMedia(),
                           settingsRepository: ReviewTestSettings(), photoLibrary: FakePhotoLibrary())
        return TakeReviewModel(app: app, capture: capture, title: "Take")
    }
}

@MainActor
private final class ReviewTestSession: RecordingSession {
    var cameraPreview: AnyView { AnyView(EmptyView()) }
    var state = CaptureState.review(url: URL(fileURLWithPath: "/unused/test.mov"), kind: .video)
    var isRecording = false
    var isReviewing: Bool { if case .review = state { true } else { false } }
    var isSpeaking = false
    var elapsedSeconds = 0
    var isTransitioning = false
    var isVideoReady = false
    var isValidatingReview = false
    var canSaveReview = true
    var canPlayReview = true
    var error: PromptPaceError?
    var discardCount = 0
    func hasPermissions(for requirements: CaptureRequirements) -> Bool { true }
    func prepare(for mode: DisplayMode, voiceEnabled: Bool) async {}
    func start(mode: DisplayMode, voiceEnabled: Bool, pauseSensitivityMilliseconds: Int) {}
    func stop(mode: DisplayMode) {}
    func switchCamera() {}
    func discardReview() async { discardCount += 1 }
    func markReviewSaved() { state = .preparing }
    func suspend(mode: DisplayMode) {}
    func resume() {}
    func close() {}
    func keepScreenAwake(_ enabled: Bool) {}
}

private actor ReviewTestScripts: ScriptRepository {
    func list() -> [Script] { [] }
    func script(id: UUID) -> Script? { nil }
    func upsert(_ script: Script) {}
    func delete(id: UUID) {}
}

private actor ReviewTestMedia: MediaRepository {
    func list() -> [MediaRecording] { [] }
    func saveTemporaryRecording(at source: URL, title: String?, kind: MediaKind) throws { throw CancellationError() }
    func rename(_ recording: MediaRecording, to title: String) {}
    func delete(_ recording: MediaRecording) {}
}

private actor ReviewTestSettings: SettingsRepository {
    func load() -> TeleprompterSettings { .init() }
    func save(_ settings: TeleprompterSettings) {}
    func markEarlyAdopterIfNeeded() {}
    func recordSavedRecording() -> Bool { false }
    func snoozeRatePrompt() {}
    func disableRatePrompt() {}
}
