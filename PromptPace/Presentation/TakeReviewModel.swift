import Foundation
import Observation

@MainActor
@Observable
final class TakeReviewModel {
    private(set) var isSaving = false
    private(set) var isDiscarding = false
    private(set) var savedKind: MediaKind?
    private(set) var saveFailed = false
    private let app: AppModel
    private let capture: any RecordingSession
    private let title: String
    private var saveTask: Task<Void, Never>?
    private var discardTask: Task<Void, Never>?

    init(app: AppModel, capture: any RecordingSession, title: String) {
        self.app = app
        self.capture = capture
        self.title = title
    }

    func save() {
        guard !isSaving, !isDiscarding, !capture.isTransitioning, capture.canSaveReview, case let .review(url, kind) = capture.state else { return }
        isSaving = true
        saveFailed = false
        saveTask = Task {
            let saved: Bool
            do { saved = try await app.saveRecording(at: url, title: title.isEmpty ? nil : title, kind: kind) }
            catch is CancellationError { isSaving = false; return }
            catch { assertionFailure("Unexpected recording save error"); isSaving = false; return }
            guard !Task.isCancelled else { return }
            isSaving = false
            saveFailed = !saved
            if saved { capture.markReviewSaved(); savedKind = kind }
            saveTask = nil
        }
    }

    func discard() {
        guard !isSaving, !isDiscarding, !capture.isTransitioning, capture.isReviewing else { return }
        isDiscarding = true
        discardTask = Task {
            await capture.discardReview()
            isDiscarding = false
            discardTask = nil
        }
    }

    func acknowledgeSaved() { savedKind = nil }
    func cancel() {
        saveTask?.cancel(); saveTask = nil
        discardTask?.cancel(); discardTask = nil
    }
}
