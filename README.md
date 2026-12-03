# Prompt Pace for iOS

Native SwiftUI port of the Prompt Pace Android application. It keeps the same
core workflow while using Apple frameworks and platform conventions.

## Features

- Create, edit, persist, and delete teleprompter scripts.
- Record video, audio, or run the teleprompter without saving media.
- Adjust text size and scroll speed while preparing or recording.
- Use continuous scrolling or voice-activated scrolling with local audio-level
  detection; no speech or recordings are uploaded.
- Preview a take before saving or discarding it.
- Browse, play, share, rename, and delete recordings stored in the app's
  Documents directory.
- Localized UI for English, Spanish, Brazilian Portuguese, Hindi, Indonesian,
  German, French, Japanese, and Korean.
- Ask for an App Store rating after the third recording the user keeps.

## Requirements

- Xcode 27 or newer.
- iOS 18.4 or newer.
- A physical iPhone for camera, microphone, orientation, and recording-quality
  validation. A simulator build does not prove those capabilities.

## Workflow

Use **Prepare take** in the editor to save the latest script and open take
preparation directly. The Record tab selects a script and keeps its preparation
button above the bottom navigation. Choose Video, Audio, or Text in take
preparation; if permissions are missing, choose the mode and voice scrolling
before requesting them. Reading and Scrolling controls are in the settings sheet. Stopping a recording opens review; closing an active
recording offers to stop and review, and discarding an unsaved take requires
confirmation. A saved take can be opened directly in Gallery.

## Open and run

Open `PromptPace.xcodeproj`, select the `PromptPace` scheme, choose an iPhone,
and run. Permission requests follow the selected recording mode: video needs camera and
microphone, audio and voice-driven text need microphone, and plain text needs
neither. Stop the active session before toggling voice scrolling; text size and speed remain adjustable. Entering the background stops capture or reading and retains a completed take for review. Returning never resumes a take automatically.

## Verification

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project PromptPace.xcodeproj \
  -scheme PromptPace \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

Use an installed simulator destination for tests. Physical-device behavior must
be verified separately from builds and unit tests.
