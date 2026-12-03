import AVKit
import SwiftUI
import UIKit

@main
struct PromptPaceApp: App {
    private let mediaRepository: FileMediaRepository
    @State private var model: AppModel

    init() {
        let media = FileMediaRepository()
        mediaRepository = media
        _model = State(initialValue: AppModel(scriptRepository: FileScriptRepository(),
            mediaRepository: media, settingsRepository: UserDefaultsSettingsRepository(),
            photoLibrary: PhotoKitLibrary()))
    }

    var body: some Scene {
        WindowGroup {
            MainView(model: model, makeCapture: {
                CaptureController(recoverTemporaryRecording: { url, kind in
                    do {
                        try await mediaRepository.saveTemporaryRecording(at: url, title: String(localized: "media_recovered"), kind: kind)
                        await model.refreshRecordings()
                    }
                    catch {
                        // Keep the original file if durable recovery fails.
                        await MainActor.run { model.errorMessage = String(localized: "error_persistence") }
                    }
                })
            },
                     makePlayback: { MediaPlaybackSession(url: $0, kind: $1) })
        }
    }
}

// Platform rendering and device policy are connected only at the composition root.
extension CaptureController: RecordingSession {
    var cameraPreview: AnyView { AnyView(CameraPreview(session: session)) }
    func keepScreenAwake(_ enabled: Bool) {
        UIApplication.shared.isIdleTimerDisabled = enabled
    }
}

// The composition root supplies the AVKit surface to the presentation contract.
extension MediaPlaybackSession: MediaPlayback {
    var videoSurface: AnyView { AnyView(PlaybackVideoSurface(player: player)) }
}

// A passive video layer keeps playback/audio-session ownership in the adapter;
// all play, pause and seek controls use the same feature contract as audio.
private struct PlaybackVideoSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlaybackLayerView {
        let view = PlaybackLayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }
    func updateUIView(_ view: PlaybackLayerView, context: Context) { view.playerLayer.player = player }
    static func dismantleUIView(_ view: PlaybackLayerView, coordinator: ()) { view.playerLayer.player = nil }
}

private final class PlaybackLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
