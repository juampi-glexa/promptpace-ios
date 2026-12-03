import SwiftUI

struct RecordSetupView: View {
    @Bindable var model: AppModel
    @Binding var selectedScriptID: UUID?
    let onCreateScript: () -> Void
    @State private var isSelectingScript = false

    private var selectedScript: Script? {
        model.scripts.first { $0.id == selectedScriptID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StudioEyebrow()
                Text("studio_prepare_title")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.promptTextPrimary)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                Text("studio_prepare_subtitle")
                    .font(.body)
                    .foregroundStyle(Color.promptTextSecondary)
                    .padding(.top, 10)

                Text("record_select_script")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.promptTextPrimary)
                    .padding(.top, 36)
                    .padding(.bottom, 12)

                Button { isSelectingScript = true } label: {
                    StudioCard {
                        HStack(spacing: 14) {
                            Image(systemName: "doc.text")
                                .foregroundStyle(Color.promptAccent)
                                .accessibilityHidden(true)
                            Text(selectedScriptTitle)
                                .lineLimit(2)
                                .font(.headline)
                                .foregroundStyle(Color.promptTextPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.promptAccent)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.promptBackground.ignoresSafeArea())
        .promptScreen()
        .sheet(isPresented: $isSelectingScript) {
            scriptPicker
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.promptBackground)
        }
    }

    private var selectedScriptTitle: String {
        guard let selectedScript else {
            return String(localized: "record_unselected")
        }
        return selectedScript.title.isEmpty
            ? String(localized: "script_untitled")
            : selectedScript.title
    }

    private var scriptPicker: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("record_select_script")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.promptTextPrimary)
                    .padding(.bottom, 8)

                ForEach(model.scripts) { script in
                    Button {
                        selectedScriptID = script.id
                        isSelectingScript = false
                    } label: {
                        StudioCard {
                            Text(script.title.isEmpty ? String(localized: "script_untitled") : script.title)
                                .font(.system(.headline, design: .serif))
                                .foregroundStyle(Color.promptTextPrimary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                if model.scripts.isEmpty {
                    Text("studio_scripts_empty")
                        .foregroundStyle(Color.promptTextSecondary)
                    StudioPrimaryButton(title: "scripts_new_cd", systemImage: "plus") {
                        isSelectingScript = false
                        onCreateScript()
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 32)
        }
        .background(Color.promptBackground.ignoresSafeArea())
    }
}
