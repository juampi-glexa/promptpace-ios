import Foundation
import Observation

@MainActor
@Observable
final class ScriptEditorModel {
    var draft: Script
    private(set) var saveState: ScriptSaveState = .pending
    private let app: AppModel
    private var operation: Task<Bool, Never>?
    private var deletionRequested = false

    init(app: AppModel, script: Script) {
        self.app = app
        draft = script
    }

    func markChanged() { saveState = .pending }

    func saveForClosing() async -> Bool {
        _ = await operation?.value
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !app.scripts.contains(where: { $0.id == draft.id }) { return true }
        return await save()
    }

    func save() async -> Bool {
        guard !deletionRequested else { return false }
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !app.scripts.contains(where: { $0.id == draft.id }), operation == nil {
            saveState = .pending
            return false
        }
        let snapshot = draft
        let preceding = operation
        saveState = .saving
        let task = Task { [weak self] in
            _ = await preceding?.value
            guard let self, !self.deletionRequested else { return false }
            var value = snapshot
            value.updatedAt = Date()
            let saved: Bool
            do { saved = try await self.app.saveScript(value) }
            catch is CancellationError {
                if self.draft == snapshot { self.saveState = .pending }
                return false
            } catch {
                assertionFailure("Unexpected script save error")
                return false
            }
            if self.draft == snapshot, !self.deletionRequested {
                self.saveState = saved ? .saved : .failed
            }
            return saved
        }
        operation = task
        return await task.value
    }

    func delete() async -> Bool {
        deletionRequested = true
        let preceding = operation
        let task = Task { [weak self] in
            _ = await preceding?.value
            guard let self else { return false }
            await self.app.deleteScript(id: self.draft.id)
            let deleted = !self.app.scripts.contains { $0.id == self.draft.id }
            if !deleted { self.deletionRequested = false }
            return deleted
        }
        operation = task
        return await task.value
    }
}
