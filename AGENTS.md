# Prompt Pace iOS project instructions

## Mandatory engineering rules

Before planning, writing, modifying, or reviewing application code, read
[`IOS_rules.md`](IOS_rules.md) in full and follow it as this project's
engineering standard. Re-read it when it changes. This reference is an
instruction to load the file, not a substitute for reading its contents.

Keep detailed engineering rules in `IOS_rules.md` as the single source of
truth. Do not duplicate them here or silently weaken them. Follow its priority
order, change protocol, and explicit verification reporting.

Existing prototype or generated Xcode code is not evidence of an exception.
Apply the standard to requested work and identify relevant pre-existing
violations. Do not expand a bounded request into an unrelated rewrite. If a
requirement cannot be satisfied, explain the concrete conflict instead of
silently departing from the standard. Explicit user instructions and
higher-priority system or developer instructions take precedence.

## Project context

This repository is the iOS application for Prompt Pace. It is expected to begin
as a focused native application and may grow into a larger product. Preserve
clean boundaries without implementing speculative product infrastructure.

Use Swift and native Apple frameworks. Prefer SwiftUI for application UI and
Swift concurrency for asynchronous work unless the repository establishes a
different justified convention.

Camera, audio recording, speech or voice activity detection, permissions,
lifecycle behavior, and resource ownership belong behind explicit platform
boundaries. Domain code must not depend directly on those frameworks.

Do not assume a deployment target, supported device list, Xcode version,
entitlements, recording design, or minimum iOS version until it is documented
in the repository and confirmed by the actual project configuration.

Do not present simulator behavior, mocks, a successful build, or unit tests as
proof that camera, microphone, recording, or voice-activated scrolling works on
physical devices.

When `README.md`, product memory, architecture decisions, or field-test
instructions are added, read the relevant files before application changes.
Product context informs scope; `IOS_rules.md` defines engineering conventions.

## Verification

Before running verification, inspect the actual `.xcodeproj`/`.xcworkspace`,
shared schemes, configurations, test plans, and available destinations. Never
invent names or assume a simulator/device.

For relevant application changes, run the narrowest configured checks. These
may include formatting/lint, Swift package tests, an `xcodebuild` build, and
the affected tests. Report the exact commands and actual outcomes as passed,
failed, or not run, as required by `IOS_rules.md`.

Physical-device functionality must be reported separately from local build and
test verification. Record the device model, iOS version, permissions, camera
and microphone state, and test conditions when validating hardware behavior.

Documentation-only changes require checking links and consistency; they do not
require an application build.
