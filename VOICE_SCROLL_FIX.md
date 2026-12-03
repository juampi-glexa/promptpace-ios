# Video voice scrolling correction — 2026-10-02

The reported physical-device failure has not been reproduced locally. This
bounded correction replaces the video path's dependence on connection-level
`averagePowerLevel` with RMS measurements of the captured PCM sample buffers.
It retains the existing voice threshold and scrolling model. Audio recording
and text-only metering are unchanged.

`AudioSampleMeter` reads native Float32, Int16, and Int32 PCM, including
interleaved channels. The loudest channel determines the level; empty or
non-finite samples do not produce a measurement. Buffer frame count and sample
rate supply the actual duration instead of an assumed 30 ms callback interval.
Only level, duration, and timestamp values leave the platform callback; audio
samples are not persisted or uploaded by the meter.

`CaptureController` accepts video levels only during an active take, rejects
sample timestamps preceding that take, and clears its acceptance timestamp on
stop, completion, and close. The host-clock timestamp provider is injected for
deterministic tests. Regression coverage includes PCM format/channel layouts,
silence, voice activation, measured pause duration, stale samples, stop, and close.

Existing presentation construction of the concrete platform controller,
unowned settings/save tasks, and broader interruption/background handling remain
pre-existing rule violations outside this bounded correction. Previous local
changes were preserved. No dependencies, permissions, or storage schemas changed.

## Verification

✅ passed: final application/test compilation and 34 tests in 8 suites, iPhone
18 Pro simulator, iOS 27.0, Swift 6 with complete concurrency checking:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project PromptPace.xcodeproj -scheme PromptPace \
  -destination 'platform=iOS Simulator,id=3A1D6D9E-BEDB-4ABE-941E-0FA67401DBC7' \
  -derivedDataPath /tmp/prompt-pace-ios-voice \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

Result: `/tmp/prompt-pace-ios-voice/Logs/Test/Test-PromptPace-2026.10.02_21-09-22-+0200.xcresult`.
No Swift source/concurrency warnings remain. Xcode emits the existing skipped
App Intents metadata extraction notice.

✅ passed: `git diff --check`.

❌ failed: initial test-command attempts caught a non-optional API incorrectly
used in optional binding and mutating gate calls inside Swift Testing macros.
Both were corrected before the final successful run. The initial sandboxed
simulator inventory failed; the inventory succeeded with approved access.

⚪ not run: separate device build/archive, physical microphone/camera/voice
scrolling validation, VoiceOver and large-text flows. Unit tests and simulator
results do not prove that the reported iPhone failure is resolved.

On an iPhone, record model, iOS version, camera/microphone permission state,
selected lens, microphone route, voice toggle, scroll speed, and room conditions.
With a long script and positive speed, start video with voice enabled, speak,
pause, resume, stop, and start a second take. Check that the voice indicator and
scroll respond to speech and pause after silence. Repeat in audio and text-only
modes to establish the scope of the original report.

API reference: [CMSampleBufferCopyPCMDataIntoAudioBufferList](https://developer.apple.com/documentation/coremedia/cmsamplebuffercopypcmdataintoaudiobufferlist(_:at:framecount:into:)).
