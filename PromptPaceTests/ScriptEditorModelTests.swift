import Foundation
import Testing
@testable import PromptPace

@MainActor
struct ScriptEditorModelTests {
    private func makeEditor(repository: ControlledScripts) -> (AppModel, ScriptEditorModel) {
        let app = AppModel(scriptRepository: repository, mediaRepository: EmptyMedia(), settingsRepository: EmptySettings(),
            photoLibrary: FakePhotoLibrary())
        return (app, ScriptEditorModel(app: app, script: Script(title: "Title", content: "Original")))
    }

    @Test func laterSaveWaitsForOlderSaveAndKeepsLatestDraft() async throws {
        let repository = ControlledScripts(blockFirstSave: true)
        let (app, editor) = makeEditor(repository: repository)
        let first = Task { await editor.save() }
        await repository.waitForFirstSave()
        editor.draft.content = "Latest"
        let release = Task { await repository.releaseFirstSave() }
        #expect(await editor.save())
        #expect(await first.value)
        await release.value
        #expect(editor.saveState == .saved)
        #expect(app.scripts.count == 1)
        #expect(await repository.list().first?.content == "Latest")
    }

    @Test func deleteWaitsForSaveAndCannotResurrectScript() async throws {
        let repository = ControlledScripts(blockFirstSave: true)
        let (app, editor) = makeEditor(repository: repository)
        let save = Task { await editor.save() }
        await repository.waitForFirstSave()
        let release = Task { await repository.releaseFirstSave() }
        #expect(await editor.delete())
        _ = await save.value
        await release.value
        #expect(await !editor.save())
        #expect(app.scripts.isEmpty)
        #expect(await repository.list().isEmpty)
    }

    @Test func autosavingNewEmptyDraftDoesNotShowFailureOrCreateScript() async {
        let repository = ControlledScripts()
        let (app, editor) = makeEditor(repository: repository)
        editor.draft.title = ""
        editor.draft.content = ""
        #expect(await !editor.save())
        #expect(editor.saveState == .pending)
        #expect(app.scripts.isEmpty)
    }

    @Test func closingNewEmptyDraftDoesNotCreateScript() async {
        let repository = ControlledScripts()
        let (app, editor) = makeEditor(repository: repository)
        editor.draft.title = ""
        editor.draft.content = ""
        #expect(await editor.saveForClosing())
        #expect(app.scripts.isEmpty)
    }

    @Test func closingExistingDraftPersistsClearedContent() async {
        let repository = ControlledScripts()
        let (app, editor) = makeEditor(repository: repository)
        #expect(await editor.save())
        editor.draft.title = ""
        editor.draft.content = ""
        #expect(await editor.saveForClosing())
        #expect(app.scripts.count == 1)
        #expect(await repository.list().first?.content == "")
    }

    @Test func closingClearedDraftWaitsForPendingSaveAndPersistsEmptySnapshot() async {
        let repository = ControlledScripts(blockFirstSave: true)
        let (app, editor) = makeEditor(repository: repository)
        let save = Task { await editor.save() }
        await repository.waitForFirstSave()
        editor.draft.title = ""
        editor.draft.content = ""
        let release = Task { await repository.releaseFirstSave() }
        #expect(await editor.saveForClosing())
        _ = await save.value
        await release.value
        #expect(app.scripts.count == 1)
        #expect(await repository.list().first?.content == "")
    }

    @Test func failedSaveKeepsDraftAndCanRetry() async {
        let repository = ControlledScripts()
        let (_, editor) = makeEditor(repository: repository)
        await repository.failNextSave()
        #expect(await !editor.save())
        #expect(editor.saveState == .failed)
        #expect(editor.draft.content == "Original")
        #expect(await editor.save())
        #expect(editor.saveState == .saved)
    }

    @Test func cancelledSaveDoesNotShowFailure() async {
        let repository = ControlledScripts()
        let (_, editor) = makeEditor(repository: repository)
        await repository.cancelNextSave()
        #expect(await !editor.save())
        #expect(editor.saveState == .pending)
    }

    @Test func failedDeleteAllowsRetryingSave() async {
        let repository = ControlledScripts()
        let (app, editor) = makeEditor(repository: repository)
        #expect(await editor.save())
        await repository.failNextDelete()
        #expect(await !editor.delete())
        editor.draft.content = "Still here"
        #expect(await editor.save())
        #expect(app.scripts.first?.content == "Still here")
    }
}

private actor ControlledScripts: ScriptRepository {
    private var values: [Script] = []
    private var failure: PromptPaceError?
    private var cancels = false
    private var deletionFails = false
    private var blockFirstSave: Bool
    private let started = AsyncStream<Void>.makeStream()
    private let released = AsyncStream<Void>.makeStream()

    init(blockFirstSave: Bool = false) { self.blockFirstSave = blockFirstSave }
    func list() -> [Script] { values }
    func script(id: UUID) -> Script? { values.first { $0.id == id } }
    func failNextSave() { failure = .persistenceFailed }
    func cancelNextSave() { cancels = true }
    func failNextDelete() { deletionFails = true }
    func waitForFirstSave() async { for await _ in started.stream { break } }
    func releaseFirstSave() { released.continuation.yield(()); released.continuation.finish() }
    func upsert(_ script: Script) async throws {
        if blockFirstSave {
            blockFirstSave = false
            started.continuation.yield(())
            started.continuation.finish()
            for await _ in released.stream { break }
        }
        if cancels { cancels = false; throw CancellationError() }
        if let error = failure { failure = nil; throw error }
        values.removeAll { $0.id == script.id }
        values.append(script)
    }
    func delete(id: UUID) throws {
        if deletionFails { deletionFails = false; throw PromptPaceError.persistenceFailed }
        values.removeAll { $0.id == id }
    }
}

private actor EmptyMedia: MediaRepository {
    func list() -> [MediaRecording] { [] }
    func saveTemporaryRecording(at source: URL, title: String?, kind: MediaKind) { }
    func rename(_ recording: MediaRecording, to title: String) { }
    func delete(_ recording: MediaRecording) { }
}

private actor EmptySettings: SettingsRepository {
    func load() -> TeleprompterSettings { .init() }
    func save(_ settings: TeleprompterSettings) { }
    func markEarlyAdopterIfNeeded() { }
    func recordSavedRecording() -> Bool { false }
    func snoozeRatePrompt() { }
    func disableRatePrompt() { }
}
