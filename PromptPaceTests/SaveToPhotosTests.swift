import Foundation
import Testing
@testable import PromptPace

actor FakePhotoLibrary: PhotoLibrarySaving {
    enum Outcome: Sendable {
        case saved
        case failure(PhotoLibraryError)
        case cancelled
        case blocked
    }

    private let outcome: Outcome
    private(set) var savedURLs: [URL] = []
    private(set) var callCount = 0
    private let started = AsyncStream<Void>.makeStream()
    private let released = AsyncStream<Void>.makeStream()

    init(outcome: Outcome = .saved) { self.outcome = outcome }

    func waitUntilStarted() async { for await _ in started.stream { break } }
    func release() { released.continuation.yield(()); released.continuation.finish() }

    func saveVideo(at url: URL) async throws {
        callCount += 1
        switch outcome {
        case .blocked:
            started.continuation.yield(())
            started.continuation.finish()
            for await _ in released.stream { break }
            savedURLs.append(url)
        case .saved: savedURLs.append(url)
        case .failure(let error): throw error
        case .cancelled: throw CancellationError()
        }
    }
}

@MainActor
struct SaveToPhotosTests {
    private let video = MediaRecording(url: URL(fileURLWithPath: "/take.mov"), title: "Take", date: .distantPast, kind: .video)
    private let audio = MediaRecording(url: URL(fileURLWithPath: "/take.m4a"), title: "Take", date: .distantPast, kind: .audio)

    private func makeModel(_ library: FakePhotoLibrary) -> AppModel {
        AppModel(scriptRepository: NoScripts(), mediaRepository: NoMedia(), settingsRepository: NoSettings(),
                 photoLibrary: library)
    }

    @Test func authorizedLibrarySavesVideoAndReportsSuccess() async {
        let library = FakePhotoLibrary()
        let model = makeModel(library)
        await model.saveToPhotos(video)
        #expect(model.photoLibraryAlert == .saved)
        #expect(model.errorMessage == nil)
        #expect(await library.savedURLs == [video.url])
        #expect(!model.isSavingToPhotos)
    }

    @Test func deniedAccessShowsSettingsAlertInsteadOfError() async {
        let library = FakePhotoLibrary(outcome: .failure(.accessDenied))
        let model = makeModel(library)
        await model.saveToPhotos(video)
        #expect(model.photoLibraryAlert == .accessDenied)
        #expect(model.errorMessage == nil)
        #expect(!model.isSavingToPhotos)
    }

    @Test func restrictedAccessShowsInformationalAlert() async {
        let library = FakePhotoLibrary(outcome: .failure(.accessRestricted))
        let model = makeModel(library)
        await model.saveToPhotos(video)
        #expect(model.photoLibraryAlert == .accessRestricted)
        #expect(model.errorMessage == nil)
    }

    @Test func concurrentSavesReachTheLibraryOnce() async {
        let library = FakePhotoLibrary(outcome: .blocked)
        let model = makeModel(library)
        let first = Task { await model.saveToPhotos(video) }
        await library.waitUntilStarted()
        #expect(model.isSavingToPhotos)
        await model.saveToPhotos(video)
        await library.release()
        await first.value
        #expect(await library.callCount == 1)
        #expect(await library.savedURLs == [video.url])
        #expect(model.photoLibraryAlert == .saved)
        #expect(!model.isSavingToPhotos)
    }

    @Test func saveFailureReportsErrorMessage() async {
        let library = FakePhotoLibrary(outcome: .failure(.saveFailed))
        let model = makeModel(library)
        await model.saveToPhotos(video)
        #expect(model.photoLibraryAlert == nil)
        #expect(model.errorMessage == String(localized: "error_save_to_photos"))
        #expect(!model.isSavingToPhotos)
    }

    @Test func cancellationIsNotReportedToTheUser() async {
        let library = FakePhotoLibrary(outcome: .cancelled)
        let model = makeModel(library)
        await model.saveToPhotos(video)
        #expect(model.photoLibraryAlert == nil)
        #expect(model.errorMessage == nil)
        #expect(!model.isSavingToPhotos)
    }

    @Test func audioRecordingsAreNeverSentToThePhotoLibrary() async {
        let library = FakePhotoLibrary()
        let model = makeModel(library)
        await model.saveToPhotos(audio)
        #expect(model.photoLibraryAlert == nil)
        #expect(await library.savedURLs.isEmpty)
    }
}

private actor NoScripts: ScriptRepository {
    func list() -> [Script] { [] }
    func script(id: UUID) -> Script? { nil }
    func upsert(_ script: Script) { }
    func delete(id: UUID) { }
}

private actor NoMedia: MediaRepository {
    func list() -> [MediaRecording] { [] }
    func saveTemporaryRecording(at source: URL, title: String?, kind: MediaKind) { }
    func rename(_ recording: MediaRecording, to title: String) { }
    func delete(_ recording: MediaRecording) { }
}

private actor NoSettings: SettingsRepository {
    func load() -> TeleprompterSettings { .init() }
    func save(_ settings: TeleprompterSettings) { }
    func markEarlyAdopterIfNeeded() { }
    func recordSavedRecording() -> Bool { false }
    func snoozeRatePrompt() { }
    func disableRatePrompt() { }
}
