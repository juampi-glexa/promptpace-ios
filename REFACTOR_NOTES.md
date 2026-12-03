# iOS rendering and media persistence refactor

## Changes

- `TeleprompterScrollView` reuses attributed text when only recording, voice,
  speed, or unrelated settings change. Text, font size, line spacing, and Dynamic
  Type changes invalidate the cached presentation. The display link pauses when
  not recording, avoids redundant offset writes, and unregisters trait
  observation during teardown.
- `FileMediaRepository` uses injected UUID generation instead of millisecond
  timestamps for filenames. Existing filenames remain readable; no migration or
  deletion is needed. Saving and renaming preserve the media container extension.
- Metadata and file protection are applied before moving the temporary recording,
  so metadata errors do not report failure after consuming the review file.
  Destination collisions preserve both files. Listing ignores directories and
  translates filesystem errors into the existing domain failure.
- Regression tests cover text reuse, typography, Dynamic Type, repeated teardown,
  MP4 preservation, legacy names, collisions, and failed saves.

These changes remove identifiable unnecessary work. They do not establish a
measured improvement in device frame rate, launch time, memory, or battery use.

## Follow-up corrections — permissions and audio startup

- Permission requirements now depend on mode: video requires camera and
  microphone, audio and voice-driven text require only microphone, and plain
  text requires neither. A view-owned `.task(id:)` refreshes permission preparation
  when these requirements change.
- Permission generations reject responses after close or replacement; cancelled
  requests do not authorize recording or show errors. Starting with different
  requirements from those authorized is rejected.
- Text-only voice mode stays in preparation when audio startup fails. Audio
  setup failure releases the audio session, and cancelled metering exits before
  reading another level. Stopping an absent recorder no longer deactivates an
  audio session it does not own.
- Voice mode cannot be toggled during an active text-only session, since enabling
  it requires a new microphone setup. Stop first to change that setting.
- Concrete repository construction moved from presentation (`AppModel.live()`)
  to `PromptPaceApp`.
- New tests inject permission responses and audio startup failures, including
  denial, cancellation, close, superseded replies, and changed requirements.
  These tests do not validate hardware recording or actual system permission UI.

## Remaining findings from the review

The following pre-existing issues are outside this rendering/persistence change
and must not be interpreted as fixed:

- Resolved on 2026-09-28: capture-session configuration and start/stop now share
  one actor owner, with ordered UI commands and rejection of stale completions.
  See the camera lifecycle correction below.
- `RecordingView` still directly constructs the platform controller. The capture
  boundary needs further separation; repository composition has been moved to
  the app entry point.
- Several UI actions launch unowned tasks; lifecycle cancellation and background
  transitions need dedicated coverage.

## Physical validation

⚪ not run: no physical iPhone was used. Camera, microphone, voice-driven scrolling,
interruptions, background transitions, and recording quality remain unverified.
VoiceOver, large-text UI flows, and Instruments profiling also remain unverified.

Suggested device checks: long scripts with voice scrolling on/off; repeated
start/stop and camera switches; denied permissions by mode; background/foreground
during recording; save/discard/playback; larger accessibility text sizes. Record
the iPhone model, iOS version, permission state, and camera/microphone conditions.

## API references

- [CADisplayLink.isPaused](https://developer.apple.com/documentation/quartzcore/cadisplaylink/ispaused)
- [UIKit trait observation](https://developer.apple.com/documentation/uikit/uitraitchangeobservable-7qoet)

## Local verification — 2026-09-22

✅ passed: application/test compilation and all 12 tests (8 new regression tests,
4 existing tests), iPhone 17 simulator, iOS 27.0, Swift 6 strict concurrency.
Executed from the iOS repository:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project PromptPace.xcodeproj -scheme PromptPace \
  -destination 'platform=iOS Simulator,id=726E7F14-793A-49FE-8DC7-C4C98A39E1BC' \
  -derivedDataPath /tmp/prompt-pace-ios-refactor \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

Result bundle:
`/tmp/prompt-pace-ios-refactor/Logs/Test/Test-PromptPace-2026.09.22_20-43-28-+0200.xcresult`.

✅ passed: `git diff --check`, plus whitespace checks on the changed untracked
files (most of the application was already untracked when work began).

❌ failed: intermediate verification attempts caught an incorrect Foundation
argument label and an incomplete Dynamic Type test hierarchy. Both were corrected
before the final successful run. The final run emitted no Swift source warnings;
Xcode still reports that App Intents metadata extraction is skipped because the
project has no AppIntents dependency.

⚪ not run: a separate Release build/archive, physical-device tests, and measured
performance profiling. Debug compilation above is part of `xcodebuild test`.

## Follow-up verification — 2026-09-22

✅ passed: the same `xcodebuild ... test` command shown above compiled the updated
application and ran all 20 tests in 6 suites on the iPhone 17 / iOS 27.0 simulator.
The 8 additional tests include parameterized audio/text and cancellation cases.
No Swift source warnings were emitted; the existing AppIntents metadata notice
remains.

Result bundle:
`/tmp/prompt-pace-ios-refactor/Logs/Test/Test-PromptPace-2026.09.22_20-48-34-+0200.xcresult`.

✅ passed: `git diff --check`.

⚪ not run: physical camera/microphone recording, actual permission dialogs and
revocation in Settings, background transitions, and device performance profiling.
The broader capture-session serialization issue remains open above.

## Shared Android/iOS app icon — 2026-09-22

Added `PromptPace/Resources/Assets.xcassets/AppIcon.appiconset`, exported from the
Android launcher vector geometry and colors in
`app/src/main/res/drawable/ic_launcher_foreground.xml` and
`ic_launcher_background.xml`. The PNG is 1024 × 1024, sRGB, without alpha.
`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` is configured in Debug and Release.
Android assets were not modified.

✅ passed: visual inspection, PNG dimensions/opacity (`sips`), and simulator build:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project PromptPace.xcodeproj -scheme PromptPace \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/prompt-pace-ios-refactor CODE_SIGNING_ALLOWED=NO build
```

✅ passed: the built app's `CFBundleIcons` identifies AppIcon; `git diff --check`.
⚪ not run: unit tests (asset/configuration-only change), Release archive and
physical-device home-screen inspection.

## Native launch screen — 2026-09-22

Replaced the empty `UILaunchScreen` configuration with `UILaunchStoryboardName`
pointing to `LaunchScreen.storyboard`. It uses the logo's opaque #131316 background
and a centered 180-point `LaunchLogo` image, with Auto Layout constraints for
portrait and landscape. The launch logo is an exact copy of the shared app icon.
No artificial delay, startup task, animation, or data-loading change was added.
This changes the native launch screen; the application's existing light/dark
content theme remains controlled by the system.

✅ passed: `plutil -lint Configuration/Info.plist`, `git diff --check`, compiled
storyboard presence and built `UILaunchStoryboardName` verification, plus:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project PromptPace.xcodeproj -scheme PromptPace \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/prompt-pace-ios-refactor CODE_SIGNING_ALLOWED=NO build
```

⚪ not run: unit tests (static resource/configuration change), runtime cold-launch
visual inspection and physical-device verification.

Reference: [Apple launch screen configuration](https://developer.apple.com/documentation/xcode/specifying-your-apps-launch-screen/).

## Camera lifecycle correction — 2026-09-28

The previous first-time video setup scheduled `startRunning()` before the
`defer` that called `commitConfiguration()`. Camera switching also scheduled
`stopRunning()` independently of reconfiguration. Either could run between
`beginConfiguration()` and `commitConfiguration()`, which AVFoundation documents
as an `NSGenericException`. Permission acceptance exposed the first setup path;
switching cameras exposed the same race again.

- `VideoCaptureSession` owns configuration, inputs/outputs, recording, and
  start/stop on one actor. Configuration commits before startup; operations have
  no suspension points inside a hardware transaction.
- Camera replacement restores the previous inputs and outputs if setup fails.
  The selected lens changes only after successful preparation.
- `CaptureController` chains video commands in intent order, rejects superseded
  completions, and queues idempotent teardown after any in-flight startup.
  Recording and camera/mode controls are gated during transitions.
- AVFoundation delegate callbacks transfer value events through an owned stream
  instead of assuming the main actor. Recording completions are matched by URL;
  completion after close discards the temporary file. Manual video mirroring
  disables automatic adjustment first.
- Preview setup avoids reassigning the same capture session on every update.
- Nine new tests cover permission-triggered preparation, denial, initial setup
  failure, repeated switches, switching during recording, failed replacement,
  closing during preparation, cancellation, and mode replacement. Fakes validate
  ordering and UI state; they do not establish physical camera operation.

Existing direct platform-controller construction in presentation, unrelated
settings/save tasks, background/interruption handling, and audio-recorder
ownership remain outside this bounded correction. Existing local changes to
`Configuration/Info.plist`, the project settings, and Xcode Cloud were preserved.

✅ passed: initial simulator application build:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project PromptPace.xcodeproj -scheme PromptPace \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/prompt-pace-ios-camera CODE_SIGNING_ALLOWED=NO build
```

✅ passed: final application/test compilation and all 29 tests in 7 suites,
iPhone 17 simulator, iOS 27.0, Swift 6 with complete concurrency checking:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project PromptPace.xcodeproj -scheme PromptPace \
  -destination 'platform=iOS Simulator,id=726E7F14-793A-49FE-8DC7-C4C98A39E1BC' \
  -derivedDataPath /tmp/prompt-pace-ios-camera \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

Result: `/tmp/prompt-pace-ios-camera/Logs/Test/Test-PromptPace-2026.09.28_10-40-55-+0200.xcresult`.
No Swift concurrency warnings; the existing missing AppIntents dependency
metadata notice remains.

⚪ not run: physical iPhone validation, actual system permission dialogs,
front/back recording and preview, audio/voice scrolling, interruptions,
background/foreground, and Release archive. On a physical iPhone, record model
and iOS version, start with camera/microphone permissions undetermined, accept
both, switch repeatedly between lenses, record/review/discard a short take on
each lens, and close/reopen the screen. The simulator tests are not proof of
those hardware behaviors.

Reference: [AVCaptureSession configuration and lifecycle](https://developer.apple.com/documentation/avfoundation/avcapturesession).
