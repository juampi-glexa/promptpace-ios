import Foundation

actor FileMediaRepository: MediaRepository {
    private let directoryURL: URL
    private let makeID: @Sendable () -> UUID

    init(directoryURL: URL? = nil, makeID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.makeID = makeID
        self.directoryURL = directoryURL
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appending(path: "PromptPace", directoryHint: .isDirectory)
    }

    func list() throws -> [MediaRecording] {
        do {
            return try readRecordings()
        } catch {
            throw PromptPaceError.persistenceFailed
        }
    }

    private func readRecordings() throws -> [MediaRecording] {
        try ensureDirectory()
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )
        return try urls.compactMap { url in
            let kind: MediaKind
            switch url.pathExtension.lowercased() {
            case "mov", "mp4": kind = .video
            case "m4a": kind = .audio
            default: return nil
            }
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true else { return nil }
            return MediaRecording(
                url: url,
                title: Self.displayTitle(for: url),
                date: values.creationDate ?? values.contentModificationDate ?? .distantPast,
                kind: kind
            )
        }
        .sorted { $0.date > $1.date }
    }

    func saveTemporaryRecording(at source: URL, title: String?, kind: MediaKind) throws {
        let fileExtension = source.pathExtension.lowercased()
        let supportedExtensions = kind == .video ? ["mov", "mp4"] : ["m4a"]
        guard supportedExtensions.contains(fileExtension) else { throw PromptPaceError.persistenceFailed }
        do {
            try ensureDirectory()
            let destination = uniqueURL(title: title, fileExtension: fileExtension)
            // Set metadata before moving: a reported failure must leave the review file available.
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete], ofItemAtPath: source.path
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = false
            var mutableSource = source
            try mutableSource.setResourceValues(values)
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            throw PromptPaceError.persistenceFailed
        }
    }

    func rename(_ recording: MediaRecording, to title: String) throws {
        let sanitized = Self.sanitized(title)
        guard !sanitized.isEmpty else { return }
        let destination = uniqueURL(title: sanitized, fileExtension: recording.url.pathExtension)
        do {
            try FileManager.default.moveItem(at: recording.url, to: destination)
        } catch {
            throw PromptPaceError.persistenceFailed
        }
    }

    func delete(_ recording: MediaRecording) throws {
        do {
            try FileManager.default.removeItem(at: recording.url)
        } catch {
            throw PromptPaceError.persistenceFailed
        }
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    private func uniqueURL(title: String?, fileExtension: String) -> URL {
        let fallback = fileExtension.lowercased() == "m4a" ? "Audio" : "Video"
        let sanitizedTitle = Self.sanitized(title ?? fallback)
        let safeTitle = sanitizedTitle.isEmpty ? fallback : sanitizedTitle
        return directoryURL.appending(path: "PromptPace_\(safeTitle)_\(makeID().uuidString).\(fileExtension)")
    }

    private static func sanitized(_ value: String) -> String {
        value
            .components(separatedBy: CharacterSet.alphanumerics.union(.nonBaseCharacters).union(.whitespaces).inverted)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func displayTitle(for url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let components = name.split(separator: "_", maxSplits: 2)
        guard components.count >= 2 else { return name }
        return String(components[1])
    }
}
