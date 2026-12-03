import Foundation
import Testing
@testable import PromptPace

struct FileMediaRepositoryTests {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func saveAndRenamePreserveMP4ContentsAndExtension() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "take.mp4")
        let bytes = Data([1, 2, 3])
        try bytes.write(to: source)
        let repository = FileMediaRepository(directoryURL: root.appending(path: "media"))
        try await repository.saveTemporaryRecording(at: source, title: "Opening", kind: .video)
        let saved = try #require(try await repository.list().first)
        #expect(saved.title == "Opening")
        #expect(saved.url.pathExtension == "mp4")
        #expect(!FileManager.default.fileExists(atPath: source.path))
        try await repository.rename(saved, to: "Updated")
        let renamed = try #require(try await repository.list().first)
        #expect(renamed.title == "Updated")
        #expect(renamed.url.pathExtension == "mp4")
        #expect(try Data(contentsOf: renamed.url) == bytes)
    }

    @Test(arguments: ["Mi canción, año 2026", "Mi cancio\u{301}n, an\u{303}o 2026"])
    func renamePreservesAccentedLettersAndCombiningMarks(title: String) async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "take.m4a")
        try Data([1, 2]).write(to: source)
        let repository = FileMediaRepository(directoryURL: root.appending(path: "media"))
        try await repository.saveTemporaryRecording(at: source, title: "Take", kind: .audio)
        let saved = try #require(try await repository.list().first)
        try await repository.rename(saved, to: title)
        let renamed = try #require(try await repository.list().first)
        #expect(renamed.title == title.replacingOccurrences(of: ",", with: ""))
        #expect(try Data(contentsOf: renamed.url) == Data([1, 2]))
    }

    @Test func destinationCollisionPreservesBothRecordings() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let repository = FileMediaRepository(directoryURL: root.appending(path: "media"), makeID: { id })
        let first = root.appending(path: "first.m4a")
        let second = root.appending(path: "second.m4a")
        try Data([1]).write(to: first)
        try Data([2]).write(to: second)
        try await repository.saveTemporaryRecording(at: first, title: "Take", kind: .audio)
        await #expect(throws: PromptPaceError.persistenceFailed) {
            try await repository.saveTemporaryRecording(at: second, title: "Take", kind: .audio)
        }
        let saved = try #require(try await repository.list().first)
        #expect(try Data(contentsOf: saved.url) == Data([1]))
        #expect(try Data(contentsOf: second) == Data([2]))
    }

    @Test func listIgnoresDirectoriesAndReadsLegacyFilenames() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appending(path: "folder.mov"), withIntermediateDirectories: true)
        try Data([1]).write(to: root.appending(path: "PromptPace_Opening_123456.mov"))
        let recordings = try await FileMediaRepository(directoryURL: root).list()
        #expect(recordings.count == 1)
        #expect(recordings.first?.title == "Opening")
    }

    @Test func invalidDirectoryReturnsDomainErrorAndPreservesSource() async throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let blocked = root.appending(path: "blocked")
        let source = root.appending(path: "take.m4a")
        try Data([1]).write(to: blocked)
        try Data([2]).write(to: source)
        let repository = FileMediaRepository(directoryURL: blocked)
        await #expect(throws: PromptPaceError.persistenceFailed) { try await repository.list() }
        await #expect(throws: PromptPaceError.persistenceFailed) {
            try await repository.saveTemporaryRecording(at: source, title: "Take", kind: .audio)
        }
        #expect(try Data(contentsOf: source) == Data([2]))
    }
}
