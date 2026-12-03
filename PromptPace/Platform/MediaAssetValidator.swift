import AVFoundation
import Foundation

enum MediaAssetValidator {
    // Native async asset loading stays off presentation isolation. Partial takes
    // may be retained if AVFoundation can still decode a finite, nonempty asset.
    nonisolated static func isPlayable(_ url: URL, kind: MediaKind) async -> Bool {
        let asset = AVURLAsset(url: url)
        do {
            let playable = try await asset.load(.isPlayable)
            let duration = try await asset.load(.duration).seconds
            let audio = try await asset.loadTracks(withMediaType: .audio)
            let tracks = try await asset.loadTracks(withMediaType: kind == .audio ? .audio : .video)
            return !Task.isCancelled && playable && duration.isFinite && duration > 0 && !audio.isEmpty && !tracks.isEmpty
        } catch {
            return false
        }
    }
}
