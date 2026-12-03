import SwiftUI

struct ScriptsView: View {
    @Bindable var model: AppModel
    @Binding var hidesBottomBar: Bool
    @Binding var editingScript: Script?
    let onPrepare: (UUID) -> Void
    @State private var scriptToDelete: Script?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                StudioEyebrow()
                Text("studio_welcome_title")
                    .font(.system(.largeTitle, design: .serif))
                    .foregroundStyle(Color.promptTextPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("studio_welcome_subtitle")
                    .font(.body)
                    .foregroundStyle(Color.promptTextSecondary)

                HStack {
                    Text("scripts_title")
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(Color.promptTextPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(model.scripts.count, format: .number)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.promptTextSecondary)
                }
                .padding(.top, 12)

                if model.scripts.isEmpty {
                    StudioCard {
                        VStack(alignment: .leading, spacing: 14) {
                            Image(systemName: "text.book.closed")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(Color.promptAccent)
                                .accessibilityHidden(true)
                            Text("scripts_empty_title")
                                .font(.system(.title3, design: .serif, weight: .semibold))
                                .foregroundStyle(Color.promptTextPrimary)
                            Text("studio_scripts_empty")
                                .font(.body)
                                .foregroundStyle(Color.promptTextSecondary)
                        }
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(model.scripts) { script in scriptCard(script) }
                    }
                }
            }
            .padding(24)
        }
        .promptScreen()
        .navigationDestination(item: $editingScript) { script in
            ScriptEditorView(model: model, script: script, onPrepare: onPrepare)
                .onAppear { hidesBottomBar = true }
                .onDisappear { hidesBottomBar = false }
        }
        .confirmationDialog(
            "script_delete_title",
            isPresented: Binding(
                get: { scriptToDelete != nil },
                set: { if !$0 { scriptToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("action_delete", role: .destructive) {
                guard let id = scriptToDelete?.id else { return }
                scriptToDelete = nil
                Task { await model.deleteScript(id: id) }
            }
            Button("action_cancel", role: .cancel) { scriptToDelete = nil }
        } message: {
            Text("script_delete_confirm")
        }
    }

    private func scriptCard(_ script: Script) -> some View {
        StudioCard {
            HStack(spacing: 12) {
                Button {
                    editingScript = script
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(script.title.isEmpty ? String(localized: "script_untitled") : script.title)
                            .font(.system(.title3, design: .serif, weight: .semibold))
                            .foregroundStyle(Color.promptTextPrimary)
                            .lineLimit(1)

                        Text(script.content)
                            .font(.subheadline)
                            .foregroundStyle(Color.promptTextSecondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    scriptToDelete = script
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.promptTextSecondary)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("edit_delete_cd"))
            }
        }
    }
}

@MainActor
private struct ScriptEditorView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var editor: ScriptEditorModel
    let onPrepare: (UUID) -> Void
    @State private var confirmsDelete = false
    @State private var intent: EditorIntent?

    private enum EditorIntent: Equatable { case done, prepare, delete, retry }

    init(model: AppModel, script: Script, onPrepare: @escaping (UUID) -> Void) {
        self.onPrepare = onPrepare
        self.model = model
        _editor = State(initialValue: ScriptEditorModel(app: model, script: script))
    }

    var body: some View {
        VStack(spacing: 0) {
            editorHeader

            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(editor.saveState.title)
                    .font(.caption2.weight(.bold))
                    .tracking(2.2)
                    .foregroundStyle(Color.promptAccent)
                if editor.saveState == .failed {
                    Button("script_retry") { intent = .retry }
                }
                StudioPrimaryButton(title: "script_prepare") { intent = .prepare }
                    .disabled(editor.draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || intent != nil)

                Text(editor.draft.createdAt == editor.draft.updatedAt ? "edit_new_title" : "edit_edit_title")
                    .font(.system(.largeTitle, design: .serif))
                    .accessibilityAddTraits(.isHeader)

                Text("edit_field_title")
                    .font(.subheadline.weight(.semibold))
                TextField("edit_field_title", text: $editor.draft.title)
                    .textInputAutocapitalization(.sentences)
                    .padding(16)
                    .background(Color.promptSurface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(fieldBorder.allowsHitTesting(false))

                Text("edit_field_content")
                    .font(.subheadline.weight(.semibold))
                TextEditor(text: $editor.draft.content)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(Color.promptSurface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(fieldBorder.allowsHitTesting(false))
                    .frame(minHeight: 320)
                    .accessibilityLabel(Text("edit_field_content"))
            }
            .foregroundStyle(Color.promptTextPrimary)
            .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.promptBackground.ignoresSafeArea())
        .promptScreen()
        .disabled(intent != nil)
        .navigationBarBackButtonHidden(true)
        .task(id: editor.draft) {
            editor.markChanged()
            do { try await Task.sleep(for: .milliseconds(450)) }
            catch is CancellationError { return }
            catch { assertionFailure("Unexpected debounce failure"); return }
            guard intent == nil else { return }
            _ = await editor.save()
        }
        .task(id: intent) {
            guard let action = intent else { return }
            if action == .delete {
                if await editor.delete(), !Task.isCancelled { dismiss() }
            } else {
                let saved = action == .done ? await editor.saveForClosing() : await editor.save()
                if saved && !Task.isCancelled {
                    if action == .prepare { onPrepare(editor.draft.id) }
                    if action == .done { dismiss() }
                }
            }
            intent = nil
        }
        .confirmationDialog("script_delete_title", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("action_delete", role: .destructive) { intent = .delete }
            Button("action_cancel", role: .cancel) { }
        } message: { Text("script_delete_confirm") }
    }

    private var editorHeader: some View {
        HStack {
            Button { intent = .done } label: {
                Image(systemName: "arrow.left")
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("edit_back_cd"))

            Spacer()

            if model.scripts.contains(where: { $0.id == editor.draft.id }) {
                Button {
                    confirmsDelete = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.promptAccent)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("edit_delete_cd"))
            }
        }
        .foregroundStyle(Color.promptTextPrimary)
        .frame(height: 52)
        .padding(.horizontal, 8)
    }

    private var fieldBorder: some View {
        RoundedRectangle(cornerRadius: 14)
            .stroke(Color.promptLine, lineWidth: 1)
    }


}

enum ScriptSaveState: Equatable {
    case pending, saving, saved, failed
    var title: LocalizedStringKey {
        switch self {
        case .pending: "script_pending"
        case .saving: "script_saving"
        case .saved: "script_saved"
        case .failed: "error_save_script"
        }
    }
}
