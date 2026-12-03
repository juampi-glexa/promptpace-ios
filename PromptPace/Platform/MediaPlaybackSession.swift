@preconcurrency import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class MediaPlaybackSession {
    let player = AVPlayer()
    private(set) var state = MediaPlaybackState.loading
    private(set) var isPlaying = false
    private(set) var positionSeconds = 0.0
    private(set) var durationSeconds = 0.0
    private let url: URL
    private let kind: MediaKind
    private let validate: @Sendable (URL, MediaKind) async -> Bool
    private var generation = 0
    private var ownsActiveAudioSession = false
    private var eventTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    private var notifications: [NSObjectProtocol] = []
    private var eventContinuation: AsyncStream<Event>.Continuation?

    private enum Event: Sendable {
        case ready, failed, playing(Bool), position(Double), ended
    }

    init(url: URL, kind: MediaKind,
         validate: @escaping @Sendable (URL, MediaKind) async -> Bool = { await MediaAssetValidator.isPlayable($0, kind: $1) }) {
        self.url = url
        self.kind = kind
        self.validate = validate
    }

    func prepare() async {
        stop()
        let identity = generation
        state = .loading
        let valid = await validate(url, kind)
        guard !Task.isCancelled, identity == generation else { return }
        guard valid else { state = .failed; return }
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration).seconds
            guard !Task.isCancelled, identity == generation else { return }
            durationSeconds = duration
            // Playback begins only on a user action, after capture finalization.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            let item = AVPlayerItem(asset: asset)
            let readiness = observe(item, generation: identity)
            player.replaceCurrentItem(with: item)
            for await _ in readiness { break }
            if Task.isCancelled, identity == generation { stop() }
        } catch {
            guard !Task.isCancelled, identity == generation else { return }
            state = .failed
        }
    }

    private func observe(_ item: AVPlayerItem, generation identity: Int) -> AsyncStream<Bool> {
        let readiness = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let stream = AsyncStream<Event>.makeStream()
        eventContinuation = stream.continuation
        statusObservation = item.observe(\.status, options: [.initial, .new]) { item, _ in
            switch item.status {
            case .readyToPlay: stream.continuation.yield(.ready)
            case .failed: stream.continuation.yield(.failed)
            default: break
            }
        }
        rateObservation = player.observe(\.rate, options: [.initial, .new]) { player, _ in
            stream.continuation.yield(.playing(player.rate != 0))
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { time in
            stream.continuation.yield(.position(time.seconds))
        }
        notifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: nil) { _ in
            stream.continuation.yield(.ended)
        })
        notifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: nil) { _ in
            stream.continuation.yield(.failed)
        })
        eventTask = Task { [weak self] in
            defer { readiness.continuation.finish() }
            for await event in stream.stream {
                guard let self, !Task.isCancelled, identity == self.generation else { return }
                switch event {
                case .ready:
                    self.state = .ready
                    readiness.continuation.yield(true)
                    readiness.continuation.finish()
                case .failed:
                    self.player.pause(); self.state = .failed; self.isPlaying = false
                    readiness.continuation.yield(false)
                    readiness.continuation.finish()
                case let .playing(value): self.isPlaying = value && self.state == .ready
                case let .position(seconds):
                    if seconds.isFinite { self.positionSeconds = max(0, min(seconds, self.durationSeconds)) }
                case .ended: self.isPlaying = false
                }
            }
        }
        return readiness.stream
    }

    func togglePlayback() {
        guard state == .ready else { return }
        if isPlaying { player.pause(); isPlaying = false }
        else {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                ownsActiveAudioSession = true
            }
            catch { state = .failed; return }
            if positionSeconds >= durationSeconds { seek(to: 0) }
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        guard state == .ready, seconds.isFinite else { return }
        positionSeconds = min(max(seconds, 0), durationSeconds)
        player.seek(to: CMTime(seconds: positionSeconds, preferredTimescale: 600))
    }

    func stop() {
        generation += 1
        player.pause()
        isPlaying = false
        state = .loading
        eventTask?.cancel(); eventTask = nil
        eventContinuation?.finish(); eventContinuation = nil
        statusObservation?.invalidate(); statusObservation = nil
        rateObservation?.invalidate(); rateObservation = nil
        notifications.forEach(NotificationCenter.default.removeObserver)
        notifications.removeAll()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.replaceCurrentItem(with: nil)
        if ownsActiveAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsActiveAudioSession = false
        }
        positionSeconds = 0
        durationSeconds = 0
    }
}
