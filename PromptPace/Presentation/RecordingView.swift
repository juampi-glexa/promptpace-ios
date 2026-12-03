import SwiftUI

@MainActor
struct RecordingView: View {
    @Bindable var model: AppModel
    let script: Script
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var capture: any RecordingSession
    let onGallery: () -> Void
    let makePlayback: @MainActor (URL, MediaKind) -> any MediaPlayback
    @State private var confirmsExit = false
    @State private var confirmsFinishingClose = false
    @State private var confirmsDiscard = false
    @State private var closesAfterDiscard = false
    @State private var review: TakeReviewModel

    init(model: AppModel, script: Script, capture: any RecordingSession, makePlayback: @escaping @MainActor (URL, MediaKind) -> any MediaPlayback, onGallery: @escaping () -> Void) {
        self.model = model
        self.script = script
        self.onGallery = onGallery
        self.makePlayback = makePlayback
        _capture = State(initialValue: capture)
        _review = State(initialValue: TakeReviewModel(app: model, capture: capture, title: script.title))
    }
    @State private var showsSettings = false
    @State private var needsPermissions = false
    @State private var requestingPermissions = false

    var body: some View {
        ZStack {
            Color.promptNight.ignoresSafeArea()

            if model.settings.displayMode == .video, !capture.isReviewing {
                capture.cameraPreview
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if !capture.isReviewing {
                LinearGradient(
                    colors: [Color.promptNight.opacity(0.92), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                GeometryReader { proxy in
                    TeleprompterScrollView(
                        text: script.content,
                        settings: model.settings,
                        isRecording: capture.isRecording,
                        isSpeaking: capture.isSpeaking
                    )
                    .frame(width: proxy.size.width * model.settings.textWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .accessibilityHidden(needsPermissions)

            } else {
                reviewContent
            }
        }
        .foregroundStyle(.white)
        .safeAreaInset(edge: .top, spacing: 0) {
            if capture.isReviewing { reviewHeader }
            else if !needsPermissions { topControls }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if capture.isReviewing { reviewFooter }
            else if !needsPermissions { bottomControls }
        }
        .overlay {
            if needsPermissions { permissionPreparation }
        }
        .task(id: PreparationIdentity(requirements: CaptureRequirements(mode: model.settings.displayMode, voiceEnabled: model.settings.voiceScrollEnabled), phase: scenePhase)) {
            guard scenePhase == .active else { return }
            capture.resume()
            guard !capture.isRecording, !capture.isReviewing else { return }
            let requirements = CaptureRequirements(mode: model.settings.displayMode, voiceEnabled: model.settings.voiceScrollEnabled)
            needsPermissions = !capture.hasPermissions(for: requirements)
            if !needsPermissions {
                await capture.prepare(for: model.settings.displayMode, voiceEnabled: model.settings.voiceScrollEnabled)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                capture.keepScreenAwake(false)
                capture.suspend(mode: model.settings.displayMode)
            }
        }
        .onChange(of: capture.state) { _, state in
            if closesAfterDiscard, state == .preparing { dismiss() }
        }
        .onChange(of: capture.isRecording) { _, recording in
            capture.keepScreenAwake(recording)
        }
        .onDisappear {
            review.cancel()
            capture.keepScreenAwake(false)
            capture.close()
        }
        .overlay {
            if let error = capture.error, !capture.isRecording, !capture.isReviewing, !needsPermissions {
                permissionOrCaptureError(error)
            }
        }
        .task(id: requestingPermissions) {
            guard requestingPermissions else { return }
            await capture.prepare(for: model.settings.displayMode, voiceEnabled: model.settings.voiceScrollEnabled)
            guard !Task.isCancelled else { return }
            needsPermissions = capture.error != nil
            requestingPermissions = false
        }
        .sheet(isPresented: $showsSettings) { settingsSheet }
        .interactiveDismissDisabled(capture.isRecording || capture.isReviewing || capture.isTransitioning || review.isSaving || review.isDiscarding)
        .confirmationDialog("take_exit_title", isPresented: $confirmsExit, titleVisibility: .visible) {
            Button(model.settings.displayMode == .textOnly ? "take_stop_reading" : "take_stop_review") {
                capture.stop(mode: model.settings.displayMode)
                if model.settings.displayMode == .textOnly { capture.close(); dismiss() }
            }
            Button("action_cancel", role: .cancel) { }
        } message: { Text(model.settings.displayMode == .textOnly ? "take_exit_reading_message" : "take_exit_message") }
        .confirmationDialog("take_finish_close_title", isPresented: $confirmsFinishingClose, titleVisibility: .visible) {
            Button("take_finish_close_confirm") { capture.close(); dismiss() }
            Button("action_cancel", role: .cancel) { }
        } message: { Text("take_finish_close_message") }
        .confirmationDialog("take_discard_title", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("rec_discard", role: .destructive) { review.discard() }
            Button("action_cancel", role: .cancel) { closesAfterDiscard = false }
        } message: { Text("take_discard_message") }
        .alert("take_saved_title", isPresented: Binding(get: { review.savedKind != nil }, set: { if !$0 { review.acknowledgeSaved() } })) {
            Button("take_view_gallery") { dismiss(); onGallery() }
            Button("action_done") { dismiss() }
        } message: { Text(review.savedKind == .audio ? "rec_audio_saved_success" : "rec_saved_success") }

    }

    private var topControls: some View {
        HStack(spacing: 12) {
            Button { requestClose() } label: { PromptRoundIcon(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("rec_close_cd"))
            Spacer(minLength: 0)
            timer
            Spacer(minLength: 0)
            Button { showsSettings = true } label: { PromptRoundIcon(systemName: "slider.horizontal.3") }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("rec_settings_cd"))
                .accessibilityIdentifier("recording-settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
    }

    private func requestClose() {
        if capture.state == .recording, capture.isTransitioning { confirmsFinishingClose = true }
        else if capture.isRecording { confirmsExit = true }
        else { capture.close(); dismiss() }
    }

    private var timer: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(capture.isRecording ? Color.promptRecordRed : Color.white.opacity(0.7))
                .frame(width: 8, height: 8)
            if capture.isRecording {
                Text(model.settings.displayMode == .textOnly ? "take_reading" : "rec_recording_status")
                Text(durationText).monospacedDigit()
            } else { Text("rec_prep_status") }

        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .background(Color.promptNightSurface.opacity(0.92), in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private var switchCameraButton: some View {
        Button {
            capture.switchCamera()
        } label: {
            PromptRoundIcon(systemName: "arrow.triangle.2.circlepath.camera")
        }
        .buttonStyle(.plain)
        .disabled(capture.isTransitioning || capture.state != .preparing)
        .accessibilityLabel(Text("rec_switch_cam_cd"))
    }

    private func modeTitle(_ mode: DisplayMode) -> LocalizedStringKey {
        switch mode {
        case .video: "mode_video"
        case .audio: "mode_audio"
        case .textOnly: "mode_text"
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 16) {
            Text(capture.isRecording
                 ? (model.settings.voiceScrollEnabled ? (capture.isSpeaking ? "take_voice_detected" : "take_waiting_voice") : "take_continuous")
                 : startTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.8), radius: 3, x: 0, y: 1)
            if !capture.isRecording { modeSelector(isDark: true) }
            HStack {
                Button { updateSettings { $0.voiceScrollEnabled.toggle() } } label: {
                    PromptRoundIcon(systemName: model.settings.voiceScrollEnabled ? "waveform" : "waveform.slash", selected: model.settings.voiceScrollEnabled)
                }
                .buttonStyle(.plain)
                .disabled(capture.isRecording || capture.isTransitioning)
                .accessibilityLabel(Text(model.settings.voiceScrollEnabled ? "studio_voice_on" : "studio_voice_off"))
                Spacer()
                Button {
                    if capture.isRecording { capture.stop(mode: model.settings.displayMode) }
                    else {
                        capture.start(mode: model.settings.displayMode, voiceEnabled: model.settings.voiceScrollEnabled,
                                      pauseSensitivityMilliseconds: model.settings.pauseSensitivityMilliseconds)
                    }
                } label: {
                    Image(systemName: capture.isRecording ? "stop.fill" : "play.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(capture.isRecording ? .white : Color.promptNight)
                        .frame(width: 72, height: 72)
                        .background(capture.isRecording ? Color.promptRecordRed : .white, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(capture.isTransitioning || (model.settings.displayMode == .video && !capture.isVideoReady && !capture.isRecording))
                .accessibilityLabel(Text(capture.isRecording ? stopTitle : startTitle))
                .accessibilityIdentifier("recording-start-stop")
                Spacer()
                if model.settings.displayMode == .video, !capture.isRecording { switchCameraButton }
                else { Color.clear.frame(width: 48, height: 48).allowsHitTesting(false) }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .foregroundStyle(.white)
    }

    private func modeSelector(isDark: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(DisplayMode.allCases, id: \.self) { mode in
                let selected = model.settings.displayMode == mode
                Button { updateSettings { $0.displayMode = mode } } label: {
                    Text(modeTitle(mode))
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(isDark ? (selected ? Color.promptNight : .white) : (selected ? Color.promptOnAccent : Color.promptTextPrimary))
                        .background(isDark ? (selected ? Color.white : Color.promptNightSurface) : (selected ? Color.promptAccent : Color.promptSoft), in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .disabled(capture.isTransitioning || requestingPermissions)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("mode-\(mode.rawValue)")
            }
        }
    }

    private var permissionPreparation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { capture.close(); dismiss() } label: {
                    Label("edit_back_cd", systemImage: "arrow.left")
                        .frame(minWidth: 48, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                StudioEyebrow()
                Text("studio_prepare_title").font(.system(.largeTitle, design: .serif))
                Text(script.title.isEmpty ? String(localized: "script_untitled") : script.title).font(.headline)
                modeSelector(isDark: false)
                Toggle("rec_auto_mode", isOn: Binding(get: { model.settings.voiceScrollEnabled }, set: { enabled in
                    updateSettings { $0.voiceScrollEnabled = enabled }
                }))
                .tint(.promptAccent)
                Text("setup_permissions_explanation").foregroundStyle(Color.promptTextSecondary)
                if let error = capture.error { Text(errorMessage(error)).foregroundStyle(Color.promptTextPrimary) }
                StudioPrimaryButton(title: "rec_grant_permissions_btn") { requestingPermissions = true }
                    .accessibilityIdentifier("grant-recording-permissions")
                if requestingPermissions { ProgressView() }
            }
            .foregroundStyle(Color.promptTextPrimary)
            .disabled(requestingPermissions)
            .padding(24)
        }
        .background(Color.promptBackground.ignoresSafeArea())
    }

    @ViewBuilder
    private var reviewContent: some View {
        if case let .review(url, kind) = capture.state {
            Group {
                if capture.canPlayReview {
                    MediaReviewPlayer(url: url, kind: kind, makePlayback: makePlayback)
                        .id(url)
                } else {
                    ProgressView("media_finishing_camera").tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var reviewHeader: some View {
        HStack(spacing: 12) {
            Text("studio_review_title")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button {
                closesAfterDiscard = true
                confirmsDiscard = true
            } label: { Image(systemName: "xmark").frame(width: 48, height: 48) }
                .accessibilityLabel(Text("action_close"))
                .accessibilityIdentifier("review-close")
                .disabled(review.isSaving || review.isDiscarding)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.promptNight)
    }

    private var reviewFooter: some View {
        VStack(spacing: 8) {
            if capture.isValidatingReview || review.isSaving || review.saveFailed || capture.error != nil {
                ViewThatFits(in: .vertical) {
                    reviewStatus
                    ScrollView { reviewStatus }
                }
                .frame(maxHeight: 112)
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { reviewActions }
                    .disabled(review.isSaving || review.isDiscarding || capture.isTransitioning)
            } else {
                HStack(spacing: 12) { reviewActions }
                    .disabled(review.isSaving || review.isDiscarding || capture.isTransitioning)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .font(.body.weight(.semibold))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.promptNight)
    }

    private var reviewStatus: some View {
        VStack(spacing: 8) {
            if capture.isValidatingReview { ProgressView("media_validating").tint(.white) }
            if review.isSaving { ProgressView("script_saving").tint(.white) }
            if review.saveFailed { Text("rec_save_error") }
            if let error = capture.error { Text(errorMessage(error)) }
        }
        .font(.callout)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var reviewActions: some View {
        if case let .review(_, kind) = capture.state {
            Button { confirmsDiscard = true } label: {
                Text("rec_discard")
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("review-discard")
            Button { review.save() } label: {
                Text(kind == .video ? "rec_save_video" : "rec_save_audio")
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(Color.promptOnAccent)
                    .background(Color.promptAccent, in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!capture.canSaveReview)
            .accessibilityIdentifier("review-save")
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    StudioEyebrow()
                    Text("setup_reading").font(.title3.weight(.semibold))
                        settingControl(
                        title: "rec_setting_text_size",
                        value: model.settings.textSize.formatted(.number.precision(.fractionLength(0))),
                        decreaseLabel: "rec_decrease_size",
                        increaseLabel: "rec_increase_size",
                        decrease: { updateSettings { $0.textSize = max(16, $0.textSize - 2) } },
                        increase: { updateSettings { $0.textSize = min(100, $0.textSize + 2) } }
                    )
                    Text("setup_scrolling").font(.title3.weight(.semibold))
                    settingControl(
                        title: "rec_setting_speed",
                        value: speedText,
                        decreaseLabel: "rec_slower",
                        increaseLabel: "rec_faster",
                        decrease: { updateSettings { $0.scrollSpeed = max(0, $0.scrollSpeed - 0.2) } },
                        increase: { updateSettings { $0.scrollSpeed = min(5, $0.scrollSpeed + 0.2) } }
                    )
                    Toggle("rec_auto_mode", isOn: Binding(
                        get: { model.settings.voiceScrollEnabled },
                        set: { value in updateSettings { $0.voiceScrollEnabled = value } }
                    ))
                    .disabled(capture.isRecording || capture.isTransitioning)
                    .tint(.promptAccent)
                }
            }
            .padding(24)
            .background(Color.promptBackground.ignoresSafeArea())
            .foregroundStyle(Color.promptTextPrimary)
            .navigationTitle("rec_settings_cd")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action_done") { showsSettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func settingControl(
        title: LocalizedStringKey,
        value: String,
        decreaseLabel: LocalizedStringKey,
        increaseLabel: LocalizedStringKey,
        decrease: @escaping () -> Void,
        increase: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            HStack {
                Button(action: decrease) {
                    Image(systemName: "minus")
                        .frame(width: 48, height: 48)
                        .background(Color.promptSoft, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(decreaseLabel))
                Spacer()
                Text(value).font(.headline.monospacedDigit())
                Spacer()
                Button(action: increase) {
                    Image(systemName: "plus")
                        .frame(width: 48, height: 48)
                        .background(Color.promptSoft, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(increaseLabel))
            }
        }
    }

    private struct PreparationIdentity: Equatable {
        let requirements: CaptureRequirements
        let phase: ScenePhase
    }

    private func updateSettings(_ change: (inout TeleprompterSettings) -> Void) {
        model.changeSettings(change)
    }

    private var stopTitle: LocalizedStringKey {
        model.settings.displayMode == .textOnly ? "take_stop_reading" : "rec_stop"
    }

    private var startTitle: LocalizedStringKey {
        switch model.settings.displayMode {
        case .video: "take_start_video"
        case .audio: "take_start_audio"
        case .textOnly: "take_start_reading"
        }
    }

    private var durationText: String {
        let minutes = capture.elapsedSeconds / 60
        let seconds = capture.elapsedSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private var speedText: String {
        let prefix = model.settings.voiceScrollEnabled ? "~" : ""
        return prefix + model.settings.scrollSpeed.formatted(.number.precision(.fractionLength(1))) + "×"
    }

    private func permissionOrCaptureError(_ error: PromptPaceError) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle)
            Text(errorMessage(error)).multilineTextAlignment(.center)
            StudioPrimaryButton(title: "action_close") { dismiss() }
        }
        .padding(24)
        .foregroundStyle(Color.promptTextPrimary)
        .background(Color.promptSurface, in: RoundedRectangle(cornerRadius: 20))
        .padding(24)
    }

    private func errorMessage(_ error: PromptPaceError) -> LocalizedStringKey {
        switch error {
        case .cameraPermissionDenied: "error_camera_permission"
        case .microphonePermissionDenied: "error_microphone_permission"
        case .captureUnavailable: "error_capture_unavailable"
        case .recordingFailed: "error_recording_failed"
        case .recordingInterrupted: "error_recording_interrupted"
        case .invalidRecording: "error_invalid_recording"
        case .persistenceFailed: "error_persistence"
        case .discardFailed: "error_delete_media"
        }
    }
}
