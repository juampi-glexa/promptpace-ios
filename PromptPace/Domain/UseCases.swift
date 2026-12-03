import Foundation

struct ListScripts: Sendable {
    let repository: any ScriptRepository
    func callAsFunction() async throws -> [Script] { try await repository.list() }
}

struct SaveScript: Sendable {
    let repository: any ScriptRepository
    func callAsFunction(_ script: Script) async throws { try await repository.upsert(script) }
}

struct DeleteScript: Sendable {
    let repository: any ScriptRepository
    func callAsFunction(id: UUID) async throws { try await repository.delete(id: id) }
}

struct ListMedia: Sendable {
    let repository: any MediaRepository
    func callAsFunction() async throws -> [MediaRecording] { try await repository.list() }
}
