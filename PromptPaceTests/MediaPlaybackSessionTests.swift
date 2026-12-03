import Foundation
import Testing
@testable import PromptPace

@MainActor
struct MediaPlaybackSessionTests {
    @Test func realAudioBecomesReadyWithoutAutoplayAndSeekIsBounded() async throws {
        let url = try TestAudioFixture.make()
        defer { try? FileManager.default.removeItem(at: url) }
        let playback = MediaPlaybackSession(url: url, kind: .audio)
        #expect(playback.state == .loading)
        await playback.prepare()
        #expect(playback.state == .ready)
        #expect(!playback.isPlaying)
        #expect(playback.durationSeconds > 0)
        playback.seek(to: -100)
        #expect(playback.positionSeconds == 0)
        playback.seek(to: 100)
        #expect(playback.positionSeconds == playback.durationSeconds)
        playback.stop()
        #expect(playback.player.currentItem == nil)
        #expect(playback.state == .loading)
    }

    @Test func invalidAssetProducesVisibleErrorWithoutStartingPlayback() async {
        let playback = MediaPlaybackSession(url: URL(fileURLWithPath: "/missing.m4a"), kind: .audio)
        await playback.prepare()
        #expect(playback.state == .failed)
        #expect(!playback.isPlaying)
        #expect(playback.player.currentItem == nil)
        playback.togglePlayback()
        #expect(!playback.isPlaying)
        playback.stop()
    }

    @Test func closingDuringValidationRejectsLatePreparation() async {
        let response = SuspendedValidation()
        let playback = MediaPlaybackSession(url: URL(fileURLWithPath: "/unused.m4a"), kind: .audio,
            validate: { _, _ in await response.validate() })
        let task = Task { await playback.prepare() }
        await response.waitUntilStarted()
        playback.stop()
        await response.finish(true)
        await task.value
        #expect(playback.player.currentItem == nil)
        #expect(!playback.isPlaying)
        #expect(playback.state != .failed)
    }
}

actor SuspendedValidation {
    private var response: CheckedContinuation<Bool, Never>?
    private var started: CheckedContinuation<Void, Never>?
    func validate() async -> Bool {
        await withCheckedContinuation {
            response = $0; started?.resume(); started = nil
        }
    }
    func waitUntilStarted() async {
        if response != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func finish(_ value: Bool) { response?.resume(returning: value); response = nil }
}
