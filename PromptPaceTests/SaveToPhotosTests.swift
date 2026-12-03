import Foundation
import Testing
@testable import PromptPace

actor FakePhotoLibrary: PhotoLibrarySaving {
    enum Outcome: Sendable {
        case saved
        case failure(PhotoLibraryError)
        case cancelled
    }

    private let outcome: Outcome
    private(set) var savedURLs: [URL] = []

    init(outcome: Outcome = .saved) { self.outcome = outcome }

    func saveVideo(at url: URL) async throws {
        switch outcome {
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
