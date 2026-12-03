import SwiftUI

@MainActor
struct MediaReviewPlayer: View {
    let url: URL
    let kind: MediaKind
    let makePlayback: @MainActor (URL, MediaKind) -> any MediaPlayback
    @State private var playback: (any MediaPlayback)?
    @State private var retry = 0

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let playback {
                    switch playback.state {
                    case .loading:
                        ProgressView("media_loading").tint(kind == .video ? .white : .promptAccent)
                    case .failed:
                        ScrollView {
                            VStack(spacing: 16) {
                                Label("media_playback_failed", systemImage: "exclamationmark.triangle")
                                    .multilineTextAlignment(.center)
                                Button("media_retry") { retry += 1 }
                                    .buttonStyle(.bordered)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(16)
                        }
                    case .ready:
                        if kind == .video {
                            playback.videoSurface
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .accessibilityHidden(true)
                        } else {
                            VStack(spacing: 16) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 48))
                                    .accessibilityHidden(true)
                                Text("media_audio_preview").font(.headline)
                            }
                            .padding(16)
                        }
                    }
                } else { ProgressView("media_loading").tint(kind == .video ? .white : .promptAccent) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(kind == .video ? Color.black : Color.clear)
            if let playback, playback.state == .ready { playbackControls(playback) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(Text("media_preview"))
        .task(id: retry) {
            if playback == nil { playback = makePlayback(url, kind) }
            await playback?.prepare()
        }
        .onDisappear { playback?.stop() }
    }

    private func playbackControls(_ playback: any MediaPlayback) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                Button { playback.togglePlayback() } label: {
                    Label(playback.isPlaying ? "media_pause" : "media_play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill")
                        .labelStyle(.iconOnly)
                        .frame(width: 48, height: 48)
                        .foregroundStyle(Color.promptOnAccent)
                        .background(Color.promptAccent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("media-play-pause")
                Slider(value: Binding(get: { playback.positionSeconds }, set: { playback.seek(to: $0) }),
                       in: 0...max(playback.durationSeconds, 0.001))
                    .frame(minHeight: 48)
                    .accessibilityLabel(Text("media_position"))
                    .accessibilityIdentifier("media-seek")
            }
            HStack {
                Text(Duration.seconds(playback.positionSeconds), format: .time(pattern: .minuteSecond))
                Spacer()
                Text(Duration.seconds(playback.durationSeconds), format: .time(pattern: .minuteSecond))
            }
            .font(.caption.monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("media_elapsed_seconds \(Int(playback.positionSeconds)) \(Int(playback.durationSeconds))"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
