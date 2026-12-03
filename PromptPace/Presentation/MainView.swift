import StoreKit
import SwiftUI

struct MainView: View {
    @Bindable var model: AppModel
    let makeCapture: @MainActor () -> any RecordingSession
    let makePlayback: @MainActor (URL, MediaKind) -> any MediaPlayback
    @Environment(\.requestReview) private var requestReview
    @State private var selectedTab = 1
    @State private var hidesBottomBar = false
    @State private var editingScript: Script?
    @State private var preparedScriptID: UUID?
    @State private var recordingDestination: RecordingDestination?

    private struct RecordingDestination: Identifiable {
        let id: UUID
        let session: any RecordingSession
    }

    var body: some View {
        Group {
            switch selectedTab {
            case 0:
                NavigationStack {
                    RecordSetupView(model: model, selectedScriptID: $preparedScriptID) {
                        selectedTab = 1
                        editingScript = Script(title: "", content: "")
                    }
                }
            case 2:
                NavigationStack {
                    GalleryView(model: model, makePlayback: makePlayback)
                }
            default:
                NavigationStack {
                    ScriptsView(
                        model: model,
                        hidesBottomBar: $hidesBottomBar,
                        editingScript: $editingScript
                    ) { id in
                        preparedScriptID = id
                        editingScript = nil
                        hidesBottomBar = false
                        presentRecording(id: id)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !hidesBottomBar {
                VStack(spacing: 0) {
                    if selectedTab == 1 {
                        StudioPrimaryButton(title: "scripts_new_cd", systemImage: "plus") {
                            editingScript = Script(title: "", content: "")
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.promptBackground)
                    }
                    if selectedTab == 0 {
                        StudioPrimaryButton(title: "record_prepare_btn", systemImage: "arrow.right") {
                            guard let preparedScriptID else { return }
                            presentRecording(id: preparedScriptID)
                        }
                        .disabled(!model.scripts.contains(where: { $0.id == preparedScriptID }))
                        .accessibilityIdentifier("prepare-recording")
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.promptBackground)
                    }
                    PromptBottomBar(selection: $selectedTab)
                }
            }
        }
        .fullScreenCover(item: $recordingDestination) { destination in
            if let script = model.scripts.first(where: { $0.id == destination.id }) {
                RecordingView(model: model, script: script, capture: destination.session, makePlayback: makePlayback) { selectedTab = 2 }
            }
        }
        .tint(.promptAccent)
        .task { await model.load() }
        .alert("error_title", isPresented: errorBinding) {
            Button("action_ok") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .confirmationDialog(
            "rate_title",
            isPresented: $model.shouldShowRatePrompt,
            titleVisibility: .visible
        ) {
            Button("rate_now") {
                requestReview()
                Task { await model.disableRatePrompt() }
            }
            Button("rate_later") { Task { await model.snoozeRatePrompt() } }
            Button("rate_never", role: .destructive) { Task { await model.disableRatePrompt() } }
        } message: {
            Text("rate_message")
        }
    }

    private func presentRecording(id: UUID) {
        guard let script = model.scripts.first(where: { $0.id == id }) else { return }
        recordingDestination = RecordingDestination(id: script.id, session: makeCapture())
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }
}

private struct PromptBottomBar: View {
    @Binding var selection: Int

    var body: some View {
        HStack {
            tabButton(
                title: "nav_scripts",
                systemImage: "text.book.closed",
                tag: 1
            )
            tabButton(title: "rec_record_cd", systemImage: "record.circle", tag: 0)
            tabButton(
                title: "nav_gallery",
                systemImage: "play.rectangle",
                tag: 2
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(height: 68)
        .background(Color.promptBackground.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Color.promptLine.frame(height: 1) }
    }

    private func tabButton(
        title: LocalizedStringKey,
        systemImage: String,
        tag: Int
    ) -> some View {
        Button {
            selection = tag
        } label: {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .medium))
                    .frame(height: 27)
                Text(title)
                    .font(.system(.caption2, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selection == tag ? Color.promptAccent : Color.promptTextSecondary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == tag ? .isSelected : [])
    }
}
