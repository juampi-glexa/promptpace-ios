import Foundation

protocol ScriptRepository: Sendable {
    func list() async throws -> [Script]
    func script(id: UUID) async throws -> Script?
    func upsert(_ script: Script) async throws
    func delete(id: UUID) async throws
}

protocol SettingsRepository: Sendable {
    func load() async -> TeleprompterSettings
    func save(_ settings: TeleprompterSettings) async
    func markEarlyAdopterIfNeeded() async
    func recordSavedRecording() async -> Bool
    func snoozeRatePrompt() async
    func disableRatePrompt() async
}

protocol MediaRepository: Sendable {
    func list() async throws -> [MediaRecording]
    func saveTemporaryRecording(at source: URL, title: String?, kind: MediaKind) async throws
    func rename(_ recording: MediaRecording, to title: String) async throws
    func delete(_ recording: MediaRecording) async throws
}
