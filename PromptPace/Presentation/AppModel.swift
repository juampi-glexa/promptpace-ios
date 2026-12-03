import Foundation
import Observation

enum PhotoLibraryAlert: Equatable {
    case saved
    case accessDenied
    case accessRestricted
}

@MainActor
@Observable
final class AppModel {
    var scripts: [Script] = []
    var recordings: [MediaRecording] = []
    var settings = TeleprompterSettings()
    var shouldShowRatePrompt = false
    var errorMessage: String?
    var photoLibraryAlert: PhotoLibraryAlert?
    private(set) var isSavingToPhotos = false

    private var settingsWrite: Task<Void, Never>?

    private let listScripts: ListScripts
    private let saveScriptUseCase: SaveScript
    private let deleteScriptUseCase: DeleteScript
    private let listMedia: ListMedia
    private let mediaRepository: any MediaRepository
    private let settingsRepository: any SettingsRepository
    private let photoLibrary: any PhotoLibrarySaving

    init(
        scriptRepository: any ScriptRepository,
        mediaRepository: any MediaRepository,
        settingsRepository: any SettingsRepository,
        photoLibrary: any PhotoLibrarySaving
    ) {
        listScripts = ListScripts(repository: scriptRepository)
        saveScriptUseCase = SaveScript(repository: scriptRepository)
        deleteScriptUseCase = DeleteScript(repository: scriptRepository)
        listMedia = ListMedia(repository: mediaRepository)
        self.mediaRepository = mediaRepository
        self.settingsRepository = settingsRepository
        self.photoLibrary = photoLibrary
    }

    func load() async {
        await settingsRepository.markEarlyAdopterIfNeeded()
        settings = await settingsRepository.load()
        await refreshScripts()
        await refreshRecordings()
    }

    func refreshScripts() async {
        do {
            scripts = try await listScripts()
        } catch {
            errorMessage = String(localized: "error_load_scripts")
        }
    }

    @discardableResult
    func saveScript(_ script: Script) async throws -> Bool {
        guard !script.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !script.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || scripts.contains(where: { $0.id == script.id }) else { return false }
        do {
            try await saveScriptUseCase(script)
            scripts.removeAll { $0.id == script.id }
            scripts.append(script)
            scripts.sort { $0.updatedAt > $1.updatedAt }
            return true
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }

    func deleteScript(id: UUID) async {
        do {
            try await deleteScriptUseCase(id: id)
            await refreshScripts()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = String(localized: "error_delete_script")
        }
    }

    func changeSettings(_ change: (inout TeleprompterSettings) -> Void) {
        change(&settings)
        let snapshot = settings
        let preceding = settingsWrite
        let repository = settingsRepository
        // Durable preference writes belong to the app owner, and finish in intent order.
        settingsWrite = Task {
            await preceding?.value
            await repository.save(snapshot)
        }
    }

    func updateSettings(_ updated: TeleprompterSettings) async {
        changeSettings { $0 = updated }
        await settingsWrite?.value
    }

    func refreshRecordings() async {
        do {
            recordings = try await listMedia()
        } catch {
            errorMessage = String(localized: "error_load_media")
        }
    }

    func saveRecording(at url: URL, title: String?, kind: MediaKind) async throws -> Bool {
        do {
            try await mediaRepository.saveTemporaryRecording(at: url, title: title, kind: kind)
            shouldShowRatePrompt = await settingsRepository.recordSavedRecording()
            await refreshRecordings()
            return true
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }

    func rename(_ recording: MediaRecording, to title: String) async {
        do {
            try await mediaRepository.rename(recording, to: title)
            await refreshRecordings()
        } catch {
            errorMessage = String(localized: "error_rename_media")
        }
    }

    func delete(_ recording: MediaRecording) async {
        do {
            try await mediaRepository.delete(recording)
            await refreshRecordings()
        } catch {
            errorMessage = String(localized: "error_delete_media")
        }
    }

    func saveToPhotos(_ recording: MediaRecording) async {
        // A permission prompt may be on screen; ignore repeated taps meanwhile.
        guard recording.kind == .video, !isSavingToPhotos else { return }
        isSavingToPhotos = true
        defer { isSavingToPhotos = false }
        do {
            try await photoLibrary.saveVideo(at: recording.url)
            photoLibraryAlert = .saved
        } catch is CancellationError {
            return
        } catch PhotoLibraryError.accessDenied {
            photoLibraryAlert = .accessDenied
        } catch PhotoLibraryError.accessRestricted {
            photoLibraryAlert = .accessRestricted
        } catch {
            errorMessage = String(localized: "error_save_to_photos")
        }
    }

    func snoozeRatePrompt() async {
        shouldShowRatePrompt = false
        await settingsRepository.snoozeRatePrompt()
    }

    func disableRatePrompt() async {
        shouldShowRatePrompt = false
        await settingsRepository.disableRatePrompt()
    }
}
