import Foundation

actor FileScriptRepository: ScriptRepository {
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileURL: URL? = nil) {
        let baseURL = fileURL?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "PromptPace", directoryHint: .isDirectory)
        self.fileURL = fileURL ?? baseURL.appending(path: "scripts.json")
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .deferredToDate
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
    }

    func list() throws -> [Script] {
        try load().sorted { $0.updatedAt > $1.updatedAt }
    }

    func script(id: UUID) throws -> Script? {
        try load().first { $0.id == id }
    }

    func upsert(_ script: Script) throws {
        var scripts = try load()
        if let index = scripts.firstIndex(where: { $0.id == script.id }) {
            scripts[index] = script
        } else {
            scripts.append(script)
        }
        try persist(scripts)
    }

    func delete(id: UUID) throws {
        var scripts = try load()
        scripts.removeAll { $0.id == id }
        try persist(scripts)
    }

    private func load() throws -> [Script] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        do {
            return try decoder.decode([Script].self, from: Data(contentsOf: fileURL))
        } catch {
            throw PromptPaceError.persistenceFailed
        }
    }

    private func persist(_ scripts: [Script]) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try encoder.encode(scripts).write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            throw PromptPaceError.persistenceFailed
        }
    }
}
