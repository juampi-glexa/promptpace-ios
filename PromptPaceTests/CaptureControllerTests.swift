import AVFoundation
import Testing
@testable import PromptPace

@MainActor
struct CaptureControllerTests {
    @Test func checkingPermissionStatusDoesNotRequestAccess() {
        var requests = 0
        var checked: [AVMediaType] = []
        let capture = CaptureController(permissionGranted: { checked.append($0); return false }, requestPermission: { _ in
            requests += 1
            return false
        })
        #expect(!capture.hasPermissions(for: .init(mode: .video, voiceEnabled: false)))
        #expect(checked == [.video])
        #expect(requests == 0)
    }

    @Test func plainTextPermissionStatusDoesNotReadCameraOrMicrophone() {
        var checked: [AVMediaType] = []
        let capture = CaptureController(permissionGranted: { checked.append($0); return false })
        #expect(capture.hasPermissions(for: .init(mode: .textOnly, voiceEnabled: false)))
        #expect(checked.isEmpty)
    }

    @Test(arguments: [DisplayMode.audio, .textOnly])
    func audioAndVoiceTextCheckOnlyMicrophone(mode: DisplayMode) {
        var checked: [AVMediaType] = []
        let capture = CaptureController(permissionGranted: { checked.append($0); return true })
        #expect(capture.hasPermissions(for: .init(mode: mode, voiceEnabled: true)))
        #expect(checked == [.audio])
    }

    @Test func plainTextNeedsNoPermissions() async {
        var requests = 0
        let capture = CaptureController(requestPermission: { _ in requests += 1; return false })
        let allowed = await capture.requestPermissions(for: .init(mode: .textOnly, voiceEnabled: false))
        #expect(allowed)
        #expect(requests == 0)
        #expect(capture.error == nil)
    }

    @Test(arguments: [DisplayMode.audio, .textOnly])
    func audioAndVoiceTextOnlyRequestMicrophone(mode: DisplayMode) async {
        var requests: [AVMediaType] = []
        let capture = CaptureController(requestPermission: { requests.append($0); return true })
        let allowed = await capture.requestPermissions(for: .init(mode: mode, voiceEnabled: true))
        #expect(allowed)
        #expect(requests == [.audio])
    }

    @Test func videoRequestsCameraAndMicrophone() async {
        var requests: [AVMediaType] = []
        let capture = CaptureController(requestPermission: { requests.append($0); return true })
        let allowed = await capture.requestPermissions(for: .init(mode: .video, voiceEnabled: false))
        #expect(allowed)
        #expect(requests == [.video, .audio])
    }

    @Test func deniedCameraStopsRequestingAndPlainTextClearsError() async {
        var requests: [AVMediaType] = []
        let capture = CaptureController(requestPermission: { requests.append($0); return false })
        #expect(await !capture.requestPermissions(for: .init(mode: .video, voiceEnabled: false)))
        #expect(requests == [.video])
        #expect(capture.error == .cameraPermissionDenied)
        #expect(await capture.requestPermissions(for: .init(mode: .textOnly, voiceEnabled: false)))
        #expect(capture.error == nil)
    }

    @Test(arguments: [DisplayMode.audio, .textOnly])
    func audioStartupFailureDoesNotEnterRecording(mode: DisplayMode) async {
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { _ in
            throw PromptPaceError.recordingFailed
        })
        #expect(await capture.requestPermissions(for: .init(mode: mode, voiceEnabled: true)))
        capture.start(mode: mode, voiceEnabled: true, pauseSensitivityMilliseconds: 700)
        await capture.waitForAudioOperations()
        #expect(capture.state == .preparing)
        #expect(capture.error == .recordingFailed)
        #expect(capture.elapsedSeconds == 0)
    }

    @Test func changedRequirementsCannotStartUsingEarlierPermission() async {
        var audioAttempts = 0
        let capture = CaptureController(requestPermission: { _ in true }, makeAudioRecorder: { _ in
            audioAttempts += 1
            throw PromptPaceError.recordingFailed
        })
        #expect(await capture.requestPermissions(for: .init(mode: .textOnly, voiceEnabled: false)))
        capture.start(mode: .textOnly, voiceEnabled: true, pauseSensitivityMilliseconds: 700)
        #expect(audioAttempts == 0)
        #expect(capture.state == .preparing)
    }

    @Test(arguments: [false, true])
    func closedOrCancelledPermissionRequestCannotAuthorizeStart(cancel: Bool) async {
        let started = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let response = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let capture = CaptureController(requestPermission: { _ in
            started.continuation.yield(())
            for await allowed in response.stream { return allowed }
            return false
        })
        let task = Task { await capture.requestPermissions(for: .init(mode: .audio, voiceEnabled: false)) }
        for await _ in started.stream { break }
        if cancel { task.cancel() } else { capture.close() }
        response.continuation.yield(true)
        response.continuation.finish()
        started.continuation.finish()
        #expect(await !task.value)
        #expect(capture.error == nil)
        #expect(capture.state == .preparing)
    }

    @Test func supersededDenialCannotOverwriteNewPermissionState() async {
        let started = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let response = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let capture = CaptureController(requestPermission: { _ in
            started.continuation.yield(())
            for await allowed in response.stream { return allowed }
            return false
        })
        let task = Task { await capture.requestPermissions(for: .init(mode: .audio, voiceEnabled: false)) }
        for await _ in started.stream { break }
        #expect(await capture.requestPermissions(for: .init(mode: .textOnly, voiceEnabled: false)))
        response.continuation.yield(false)
        response.continuation.finish()
        started.continuation.finish()
        #expect(await !task.value)
        #expect(capture.error == nil)
    }
}
