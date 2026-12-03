import SwiftUI
import UIKit

struct GalleryView: View {
    @Bindable var model: AppModel
    let makePlayback: @MainActor (URL, MediaKind) -> any MediaPlayback
    @State private var playingRecording: MediaRecording?
    @State private var recordingToRename: MediaRecording?
    @State private var recordingToDelete: MediaRecording?
    @State private var newName = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                StudioEyebrow()
                Text("videos_title")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.promptTextPrimary)
                    .accessibilityAddTraits(.isHeader)

                if model.recordings.isEmpty {
                    StudioCard {
                        VStack(alignment: .leading, spacing: 14) {
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(Color.promptAccent)
                                .accessibilityHidden(true)
                            Text("studio_gallery_empty_title")
                                .font(.system(.title3, design: .serif, weight: .semibold))
                                .foregroundStyle(Color.promptTextPrimary)
                            Text("videos_empty")
                                .foregroundStyle(Color.promptTextSecondary)
                        }
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(model.recordings) { recording in recordingCard(recording) }
                    }
                }
            }
            .padding(24)
        }
        .refreshable { await model.refreshRecordings() }
        .background(Color.promptBackground.ignoresSafeArea())
        .promptScreen()
        .task { await model.refreshRecordings() }
        .sheet(item: $playingRecording) { recording in
            GalleryPlaybackView(recording: recording, makePlayback: makePlayback) { playingRecording = nil }
            .presentationDetents([.large])
        }
        .alert("video_rename_title", isPresented: renameBinding) {
            TextField("video_rename_hint", text: $newName)
            Button("action_cancel", role: .cancel) { recordingToRename = nil }
            Button("action_save") {
                guard let recording = recordingToRename else { return }
                recordingToRename = nil
                Task { await model.rename(recording, to: newName) }
            }
        }
        .alert("photos_saved_title", isPresented: photoSavedBinding) {
            Button("action_ok") { model.photoLibraryAlert = nil }
        } message: {
            Text("photos_saved_message")
        }
        .alert("photos_access_title", isPresented: photoAccessBinding) {
            Button("action_cancel", role: .cancel) { model.photoLibraryAlert = nil }
            Button("action_open_settings") {
                model.photoLibraryAlert = nil
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        } message: {
            Text("photos_access_message")
        }
        .alert("photos_restricted_title", isPresented: photoRestrictedBinding) {
            Button("action_ok") { model.photoLibraryAlert = nil }
        } message: {
            Text("photos_restricted_message")
        }
        .confirmationDialog(
            "video_delete_title",
            isPresented: deleteBinding,
            titleVisibility: .visible
        ) {
            Button("action_delete", role: .destructive) {
                guard let recording = recordingToDelete else { return }
                recordingToDelete = nil
                Task { await model.delete(recording) }
            }
            Button("action_cancel", role: .cancel) { recordingToDelete = nil }
        } message: {
            Text("video_delete_confirm")
        }
    }

    private func recordingCard(_ recording: MediaRecording) -> some View {
        StudioCard {
        HStack(spacing: 12) {
            Button {
                playingRecording = recording
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: recording.kind == .audio ? "waveform" : "play.rectangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Color.promptAccent)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(recording.title)
                            .font(.system(.headline, design: .serif))
                            .foregroundStyle(Color.promptTextPrimary)
                            .lineLimit(1)
                        Text(recording.date, format: .dateTime.day(.twoDigits).month(.twoDigits).year().hour().minute())
                            .font(.caption)
                            .foregroundStyle(Color.promptTextSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                ShareLink(item: recording.url) {
                    Label("video_share", systemImage: "square.and.arrow.up")
                }
                if recording.kind == .video {
                    Button("video_save_to_photos", systemImage: "square.and.arrow.down") {
                        Task { await model.saveToPhotos(recording) }
                    }
                }
                Button("video_rename", systemImage: "pencil") {
                    newName = recording.title
                    recordingToRename = recording
                }
                Button("video_delete", systemImage: "trash", role: .destructive) {
                    recordingToDelete = recording
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Color.promptTextSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("studio_options_cd"))
        }
        }
    }

    private var renameBinding: Binding<Bool> {
        Binding(
            get: { recordingToRename != nil },
            set: { if !$0 { recordingToRename = nil } }
        )
    }

    private var photoSavedBinding: Binding<Bool> {
        Binding(
            get: { model.photoLibraryAlert == .saved },
            set: { if !$0, model.photoLibraryAlert == .saved { model.photoLibraryAlert = nil } }
        )
    }

    private var photoAccessBinding: Binding<Bool> {
        Binding(
            get: { model.photoLibraryAlert == .accessDenied },
            set: { if !$0, model.photoLibraryAlert == .accessDenied { model.photoLibraryAlert = nil } }
        )
    }

    private var photoRestrictedBinding: Binding<Bool> {
        Binding(
            get: { model.photoLibraryAlert == .accessRestricted },
            set: { if !$0, model.photoLibraryAlert == .accessRestricted { model.photoLibraryAlert = nil } }
        )
    }

    private var deleteBinding: Binding<Bool> {
        Binding(
            get: { recordingToDelete != nil },
            set: { if !$0 { recordingToDelete = nil } }
        )
    }
}

struct GalleryPlaybackView: View {
    let recording: MediaRecording
    let makePlayback: @MainActor (URL, MediaKind) -> any MediaPlayback
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            MediaReviewPlayer(url: recording.url, kind: recording.kind, makePlayback: makePlayback)
                .id(recording.url)
                .background(recording.kind == .video ? Color.black : Color.clear)
                .foregroundStyle(recording.kind == .video ? Color.white : Color.primary)
                .navigationTitle(recording.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarColorScheme(recording.kind == .video ? .dark : nil, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("action_done", action: onClose) }
                }
        }
    }
}
