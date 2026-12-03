import Foundation
import Testing
@testable import PromptPace

struct FileScriptRepositoryTests {
    @Test
    func upsertListsAndDeletesScript() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let fileURL = directory.appending(path: "scripts.json")
        let repository = FileScriptRepository(fileURL: fileURL)
        let script = Script(title: "Opening", content: "Hello")
        defer { try? FileManager.default.removeItem(at: directory) }

        try await repository.upsert(script)
        let savedScripts = try await repository.list()
        #expect(savedScripts == [script])

        try await repository.delete(id: script.id)
        let remainingScripts = try await repository.list()
        #expect(remainingScripts.isEmpty)
    }
}
