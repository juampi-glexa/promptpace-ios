# iOS Engineering Rules

## Purpose

This document defines the engineering standard for an iOS application intended to grow beyond its initial scope. It favors correctness, safety, clear ownership, testability, and simple designs that can evolve.

The rules apply to Swift application code unless a narrower project instruction explicitly overrides them. Existing prototype code is not evidence of an exception.

Normative terms:

- **MUST / MUST NOT**: mandatory. A violation requires correction or an explicit blocker.
- **SHOULD / SHOULD NOT**: expected default. A justified exception is allowed and must be documented when it is not obvious.
- **MAY**: optional; use judgment and existing project conventions.

Do not add abstractions merely to imitate another platform. Use native iOS concepts and APIs.

## 1. Priority order

When rules conflict, use this priority:

1. Correctness, security, privacy, and data safety.
2. Concurrency, lifecycle, and resource safety.
3. Architecture boundaries and ownership.
4. Accessibility and localization.
5. Tests and verification.
6. Project conventions.
7. Performance and maintainability.
8. Style preferences.

Never sacrifice correctness to satisfy a stylistic convention.

## 2. Change protocol

Before modifying application code, output a **PLAN** with no more than six numbered steps. State:

- what will change;
- the features or layers affected;
- the files or targets expected to change;
- whether tests must be added or updated;
- how the change will be verified.

After implementation, report verification using only these statuses:

- `✅ passed`: the command was executed and completed successfully;
- `❌ failed`: the command was executed and failed;
- `⚪ not run`: the command was not executed or could not be completed.

Never describe a conceptual review as a successful build or test run. If a mandatory rule cannot be satisfied, stop and explain the concrete conflict.

## 3. Architecture

Use clear dependency direction:

```text
presentation → domain ← data
                      ← platform
```

- **Presentation** owns SwiftUI views, presentation state, user actions, navigation state, and display mapping.
- **Domain** owns business concepts, policies, use cases, and contracts required by higher-level behavior.
- **Data** implements persistence, network access, caching, DTO mapping, and repositories.
- **Platform** adapts Apple frameworks and device capabilities such as Core Bluetooth, Nearby Interaction, notifications, location, and background execution.
- The app target is the composition root that connects implementations to abstractions.

Data and platform code MAY live in one infrastructure module while the project is small, provided their responsibilities remain distinguishable.

Dependencies MUST point inward. Domain MUST NOT import presentation, data, or platform modules. Presentation MUST NOT depend directly on concrete data or platform implementations.

Avoid circular dependencies and generic “Core” modules that become dumping grounds.

### Scaling policy

Start with boundaries in code; add build targets or Swift packages only when they provide measurable value such as independent compilation, reuse, access control, or ownership.

Do not create one module per layer automatically. Do not postpone clear boundaries merely because the application currently has few screens.

Prefer feature-oriented organization inside each layer when the codebase grows. A feature should expose the smallest API needed by its consumers.

## 4. Domain independence

Domain MUST use Swift language concepts and MAY use stable Foundation value types when they genuinely model the problem, for example `Date`, `UUID`, `URL`, or `Decimal`.

Domain MUST NOT depend on:

- SwiftUI or UIKit;
- Observation or Combine for presentation concerns;
- Core Data or SwiftData models;
- URLSession or transport DTOs;
- Core Bluetooth, Nearby Interaction, Core Location, or other device-framework types;
- notification, navigation, or application lifecycle types;
- localized resources or asset catalogs.

Wrap platform-specific values in domain types when the platform representation would leak infrastructure semantics.

Domain models represent business concepts. They MUST NOT be persistence records, decoded response objects, or mutable UI state containers.

## 5. Ownership and source of truth

Every mutable value MUST have one authoritative owner.

For each feature, distinguish:

- authoritative data;
- cached snapshots;
- derived presentation state;
- transient UI state;
- persisted state;
- external device or server state.

Do not keep independently mutable copies without an explicit synchronization policy.

Prefer immutable value types. Expose mutation through operations that preserve invariants rather than public writable properties.

## 6. Use cases and repositories

Presentation MUST interact with domain behavior through focused use cases or an equivalently explicit feature-facing domain API.

Create a use case when an operation represents a user intention, business rule, authorization decision, transaction, orchestration, or reusable domain operation.

Do not create a separate one-line type for every getter and setter solely to satisfy a naming pattern. Closely related trivial operations MAY be grouped behind a focused feature interface.

Use-case names SHOULD describe intent, for example:

- `StartSearch`
- `StopSearch`
- `ObserveCrew`
- `AcceptInvitation`
- `UpdateEncounterPlan`

Repositories hide data-source selection, mapping, caching, persistence, and synchronization. Repository contracts belong at the boundary that owns the requirement, normally domain. They expose domain models and domain failures, never DTOs or persistence models.

Do not turn repositories into broad service containers.

## 7. Dependency injection

Prefer initializer injection. Dependencies MUST be explicit and immutable unless mutability is intrinsic to their role.

Construct the dependency graph in a composition root near the `App` entry point. Small applications do not require a third-party dependency injection framework.

SwiftUI `Environment` MAY distribute presentation-scoped dependencies, but MUST NOT become an untyped service locator or hide arbitrary global state.

Avoid production singletons. Apple-owned singleton APIs MAY be wrapped when doing so improves isolation, testing, or lifecycle control.

Tests MUST be able to substitute external systems, clocks, randomness, identifiers, and side effects that influence behavior.

## 8. Error modeling

Represent expected, actionable failures with typed domain errors. Use Swift `throws`/`async throws` naturally; a custom `Result` wrapper is not required at every boundary.

Errors SHOULD be scoped to a feature or capability, such as `SearchError`, `TransportError`, or `InvitationError`. Avoid a single ever-growing application error enumeration.

Infrastructure errors MUST be translated before reaching presentation. UI MUST NOT inspect `URLError`, decoding errors, database errors, Bluetooth framework errors, or other implementation details.

Unexpected programmer errors MUST NOT be silently converted into ordinary user-facing failures. Preserve diagnostics without exposing sensitive information.

Never use an empty `catch` block. Catch only errors that the current layer can handle, enrich, translate, or clean up after.

## 9. Swift concurrency

New code SHOULD compile with Swift 6 language mode and complete strict concurrency checking when supported by the project toolchain. Do not silence concurrency diagnostics to make a build green.

Use structured concurrency by default:

- `async`/`await` for one-shot asynchronous work;
- `AsyncSequence` for streams;
- task groups for bounded child concurrency;
- actors for shared mutable state that requires serialization;
- `@MainActor` for presentation state and UI mutations.

Do not use `DispatchQueue` as the default concurrency abstraction when Swift concurrency expresses the operation correctly.

### Isolation and Sendable

Types crossing isolation boundaries MUST satisfy `Sendable` requirements or remain isolated to an actor.

Do not add `@unchecked Sendable` merely to silence the compiler. If unavoidable for an audited wrapper, keep it at the smallest scope and document the synchronization invariant.

Avoid `nonisolated(unsafe)`. Its use requires a concrete, reviewed safety argument.

Do not mark broad domain or service types `@MainActor` simply to avoid isolation design. Only UI-facing state and genuinely main-thread-bound APIs belong on the main actor.

### Task ownership

Every unstructured `Task` MUST have a clear owner and cancellation policy.

Views SHOULD use `.task` or `.task(id:)` for work tied to view lifetime. Long-lived work belongs to an explicitly owned model, actor, service, or supported background mechanism.

Store task handles when work must be cancelled explicitly. Cancel replaced work when only the newest request remains relevant.

Avoid `Task.detached`. Use it only when inherited actor context and task-local values are intentionally unwanted and the inputs are safely transferable.

Never create fire-and-forget work for operations whose failure, completion, or cancellation matters.

### Cancellation

Cancellation is part of the operation contract.

- Propagate `CancellationError`.
- Check cancellation in long-running CPU loops and callback bridges.
- Do not convert cancellation into a user-visible failure.
- Cleanup MUST be idempotent and safe when cancellation races with completion.
- Child tasks SHOULD remain children unless independent lifetime is an explicit requirement.

Do not assume cancellation automatically stops a delegate-based or hardware operation; invoke the underlying cancellation/close API when required.

### Continuations and callback bridges

Prefer native async APIs. When adapting delegates or callbacks:

- use checked continuations during development;
- resume each continuation exactly once;
- cover success, failure, cancellation, and teardown paths;
- handle cancellation that occurs before registration completes;
- unregister callbacks and release resources deterministically;
- do not let a continuation outlive the owner without an explicit design.

For multi-value callbacks, prefer an `AsyncStream` or `AsyncThrowingStream` with a documented buffering and termination policy.

## 10. Time, identifiers, and randomness

Use a monotonic clock for elapsed time, freshness windows, retries, and timeouts. Use wall-clock dates only for calendar meaning, persistence, or user-visible timestamps.

Inject clocks when time affects domain behavior or deterministic tests. Do not base tests on real sleeping.

Session identifiers and request generations MUST be used where callbacks from a previous operation could arrive after a replacement operation starts.

Inject randomness or identifier generation when deterministic behavior matters.

## 11. SwiftUI state and Observation

SwiftUI views render state and forward user intent. They MUST NOT own business orchestration, persistence, networking, or device-session logic.

Use the narrowest appropriate state mechanism:

- `@State` for view-owned transient state and owned observable models;
- `@Binding` for a focused mutation channel supplied by an owner;
- `@Environment` for intentionally shared presentation dependencies;
- Observation (`@Observable`) for reference models on supported deployment targets;
- `ObservableObject` only when deployment constraints, existing code, or framework integration justify it.

Do not duplicate observable state merely to make it accessible to another view.

UI-facing observable models SHOULD be `@MainActor`. Their externally visible state SHOULD be read-only to views; mutations occur through intent methods or action handling.

Do not create observable models repeatedly from `body`. Ownership and identity MUST be stable.

Bindings MUST NOT bypass validation or mutate domain/infrastructure state directly.

## 12. Unidirectional interaction

For nontrivial screens, prefer:

```text
View → user intent → presentation model → state → View
```

Durable screen information belongs in state. Transient effects are limited to actions that cannot reasonably be represented as state, such as opening system UI.

An effect mechanism MUST have defined delivery behavior. Critical information MUST NOT depend on a lossy event stream.

Do not force a single reducer architecture on every screen. A small local view MAY use direct callbacks and `@State` when ownership remains clear.

## 13. View responsibilities

Views MAY contain:

- declarative layout;
- simple display formatting;
- local animation and focus state;
- forwarding actions;
- lightweight derived presentation values.

Views MUST NOT contain:

- repository or platform access;
- business rules;
- DTO or persistence mapping;
- blocking work;
- unmanaged tasks;
- resource/session ownership that must survive view recomputation.

Break large views into meaningful components. Do not extract every few lines into a new type without improving clarity, reuse, testing, or update behavior.

Use stable identity in `ForEach` and lists. Never use array indices as identity when elements can be inserted, removed, or reordered.

## 14. Navigation and presentation

Navigation is presentation state. Use typed routes where practical.

Views intended for reuse expose callbacks and data; they MUST NOT reach into a global router.

Pass stable identifiers between destinations rather than large mutable models. The destination resolves current state from the appropriate owner.

Deep links MUST be parsed and validated at a boundary before they alter navigation or domain state.

Sheets, alerts, and confirmation dialogs SHOULD be driven by identifiable state. Dismissal and cancellation behavior MUST be explicit.

Do not place credentials, secrets, or sensitive personal data in URLs or navigation state that may be logged or restored.

## 15. Lifecycle and resources

Treat app, scene, and view lifecycle events as signals, not guaranteed narratives. Code MUST tolerate repeated, missing, and reordered transitions.

Resources such as sessions, delegates, observers, streams, sockets, radios, files, and background tasks MUST have a clear owner and deterministic teardown.

Start and stop operations MUST be safe under repetition and races. Cleanup SHOULD be idempotent.

For session-based APIs:

- model lifecycle as explicit states;
- prevent overlapping incompatible sessions;
- reject stale callbacks using session identity or generation;
- release delegates, continuations, and resources on every terminal path;
- distinguish suspended, interrupted, invalidated, failed, and user-stopped states when the framework does;
- do not infer hardware success from object construction or a framework callback alone.

Do not depend on `deinit` as the primary cleanup mechanism for scarce or externally visible resources.

## 16. Background execution

Do not assume arbitrary code can continue after the app enters the background.

Use only Apple-supported background modes and scheduling APIs for behavior that genuinely qualifies. Background declarations and entitlements MUST reflect actual functionality.

Begin and end finite background tasks correctly. Handle expiration and cancellation. Persist enough state to recover honestly after termination instead of pretending an interrupted operation continued.

Never add audio, location, Bluetooth, processing, or other background modes merely to keep the process alive.

## 17. Networking

Use typed request and response models. Avoid `[String: Any]` for structured payloads.

Network DTOs belong to the data layer and MUST NOT escape it. Map DTOs to domain models at the boundary.

HTTP status, transport, decoding, authentication, and server-domain failures MUST be distinguished when behavior differs.

Configure timeouts and retry behavior intentionally. Retry only idempotent or explicitly safe operations, with bounded policy and cancellation support.

Do not log request bodies, headers, tokens, or personal data by default.

Use `URLSession` unless another client has a demonstrated requirement. Additional networking dependencies require justification, maintenance review, and privacy review.

## 18. Persistence

SwiftData, Core Data, SQLite records, property-list structures, and cache formats are data-layer concerns. They MUST NOT become domain models or UI state.

Schema changes require an explicit migration and rollback/data-loss assessment. Never rely on deleting a production store to fix migration problems.

Use `UserDefaults` only for small preferences and non-sensitive flags. It is not a general database and not secure storage.

Store secrets and durable credentials in Keychain with an accessibility class appropriate to the feature.

File operations MUST use appropriate data-protection options, atomic writes when needed, and coordinated access where the platform requires it.

## 19. Mapping

Decode and persistence mapping occur at data boundaries. Platform framework types are converted at platform boundaries.

Presentation-specific aggregation, formatting, accessibility metadata, or display state belongs in presentation mapping.

Simple domain values MAY be displayed directly when no UI-specific representation is needed.

Do not perform substantial mapping in SwiftUI `body`.

## 20. Localization

All user-visible static text MUST be localizable.

Prefer String Catalogs for new projects when supported by the toolchain. Keep one authoritative set of supported locales.

Use APIs that preserve localization metadata, interpolation, pluralization, and grammatical agreement. Do not build translated sentences by concatenating fragments.

User-generated, server-provided, protocol, debugging, and genuinely dynamic strings MAY remain runtime values. They MUST NOT be used to bypass localization.

Dates, times, measurements, lists, names, numbers, currencies, and percentages MUST use locale-aware formatting where relevant.

Do not resolve localized strings in domain. Presentation maps domain state and errors to localization keys or localized resources.

Prefer the system language. If the product supports an in-app language choice, centralize it and use supported platform mechanisms. Do not mutate the `AppleLanguages` preference or rebuild ad-hoc locale environments in individual screens.

## 21. Accessibility

Accessibility is part of correctness, not optional polish.

- Support Dynamic Type without clipping essential information.
- Provide meaningful labels, values, hints, traits, and actions.
- Hide decorative elements from accessibility.
- Preserve a logical VoiceOver order.
- Do not communicate state using color alone.
- Respect increased contrast, reduced motion, and other relevant accessibility settings.
- Provide adequate touch targets and alternatives to precision gestures.
- Test important flows with VoiceOver and large accessibility text sizes.

Accessibility text MUST be localized. Custom controls MUST expose equivalent semantics and actions.

## 22. Permissions, privacy, and entitlements

Request permissions at the moment their value is understandable, after explaining the user benefit. Do not request unrelated permissions at launch.

Every usage-description string MUST accurately describe current behavior. Permission denial, restriction, revocation, and limited authorization MUST have explicit behavior.

Collect and retain only data required for the feature. Consent to one capability MUST NOT imply consent to another.

Entitlements, capabilities, background modes, App Store privacy disclosures, and `PrivacyInfo.xcprivacy` MUST match actual code and included SDK behavior.

Required-reason APIs MUST be declared with accurate approved reasons. Never invent a reason to pass validation.

Review third-party SDK privacy manifests, data collection, tracking behavior, signatures, and transitive dependencies before adoption.

Do not use device signals for fingerprinting or undocumented tracking.

## 23. Security and sensitive data

Never commit secrets, signing credentials, private keys, API tokens, production configuration, or exported provisioning material.

Do not rely on source-code obfuscation to protect a client-side secret. Assume shipped application code and resources can be inspected.

Use Keychain for secrets. Use platform cryptographic APIs and established protocols; do not design custom cryptography.

Validate all external input, including universal links, custom URLs, QR codes, push payloads, Bluetooth data, nearby-device messages, files, and server responses.

Use `OSLog` privacy annotations appropriately. Logs MUST NOT contain credentials, stable device identifiers, precise location, private messages, or other sensitive values.

App Transport Security exceptions require a specific, reviewed need and the smallest possible scope.

Certificate pinning SHOULD NOT be introduced without an operational rotation and recovery plan.

## 24. Apple frameworks and availability

Check API availability against the project's deployment target. Prefer supported modern APIs while providing a deliberate fallback or feature unavailability state when required.

Do not scatter `if #available` throughout business code. Isolate compatibility decisions near platform or presentation boundaries.

Do not use private APIs, undocumented behavior, or brittle reflection over Apple frameworks.

Deprecated API use requires a documented platform constraint, smallest-scope suppression, and replacement plan.

Simulator behavior MUST NOT be treated as evidence for physical-device capabilities, performance, sensors, Bluetooth, camera, location accuracy, background execution, or nearby interaction.

## 25. Dependency management

Prefer Apple frameworks and small internal abstractions before adding a dependency.

Use Swift Package Manager unless the project has a documented alternative requirement.

For each dependency, evaluate:

- necessity and alternatives;
- maintenance and release history;
- license;
- binary or source distribution;
- privacy manifest and data behavior;
- concurrency compatibility;
- minimum deployment requirements;
- transitive dependencies;
- removal cost.

Versions MUST be reproducible. Do not accept an unbounded dependency range for production builds.

Do not wrap every dependency preemptively. Wrap it when the external API would otherwise leak across an architectural boundary or when substitution has concrete value.

## 26. Performance

Keep blocking file, database, decoding, image-processing, and cryptographic work off the main actor when it can exceed an imperceptible duration.

Do not move work off the main actor blindly; isolation must remain correct.

Measure with Instruments, signposts, MetricKit, or repeatable benchmarks before adding complex optimizations.

Avoid expensive computation, formatter construction, sorting, and mapping inside frequently recomputed view bodies when it is observably significant.

Optimize launch, memory, energy, network, and rendering behavior according to product needs. Do not trade correctness or accessibility for unmeasured gains.

## 27. Naming, style, and documentation

Follow the Swift API Design Guidelines and the repository's formatter/linter configuration.

Code identifiers, test names, and technical comments MUST be in English. User-facing localized content may use supported languages.

Prefer precise domain names over generic suffixes such as `Manager`, `Helper`, `Utils`, or `Service`. Such names are acceptable only when the responsibility is genuinely precise.

Use access control deliberately. Default to the narrowest practical visibility.

Comments explain intent, invariants, platform behavior, trade-offs, and non-obvious constraints. They MUST NOT narrate obvious syntax.

`TODO` and `FIXME` comments MUST explain why the work remains and what condition resolves it. Include an issue or owner when one exists.

Do not add generated headers or boilerplate comments that provide no value.

## 28. Testing strategy

Testing priority:

1. Domain policies and edge cases.
2. Use-case orchestration.
3. Presentation state transitions.
4. Repository, persistence, and mapping behavior.
5. Platform adapters at controllable boundaries.
6. Critical navigation and end-to-end user flows.

Prefer Swift Testing for new unit and direct integration tests when supported. Use XCTest for UI tests and performance tests, and when required by existing targets or APIs. Do not mix Swift Testing and XCTest APIs inside the same test.

Tests MUST be deterministic and isolated. They MUST NOT depend on real sleeps, wall-clock timing, network access, account state, test order, or shared mutable global state.

Use injected clocks and controllable fakes for time-dependent behavior. Use mocks for focused interaction contracts, not as the default replacement for every dependency.

Test cancellation, stale callbacks, repeated start/stop, permission changes, partial failure, and cleanup for resource-owning features.

Async tests MUST await the behavior they verify. Avoid arbitrary expectations or timeouts when structured async testing can express completion.

Each test SHOULD verify one behavior and use names that state the expected result and condition.

Hardware-dependent behavior requires physical-device tests. Unit tests of an adapter do not prove radio, sensor, camera, background, or cross-device behavior.

## 29. Previews

Previews are development aids, not tests.

Views SHOULD accept deterministic sample state without contacting production services. Important screens SHOULD consider previews for loading, empty, error, large text, dark appearance, and supported locales.

Preview-only data MUST NOT leak into production behavior.

## 30. Build configuration

Keep Debug and Release behavior intentionally aligned. Debug-only diagnostics MUST be excluded or safely disabled in release builds.

Configuration values SHOULD come from checked-in, non-secret configuration plus secure environment or CI inputs for secrets. Do not commit developer-specific paths or signing settings.

Treat warnings as actionable. Do not add broad warning suppressions. Strict concurrency warnings MUST be resolved or narrowly justified.

Do not edit generated project or package artifacts manually unless the project intentionally manages them as source.

## 31. Verification

Inspect the workspace/project, schemes, configurations, and destinations before choosing commands. Do not invent scheme names, simulator identifiers, test plans, or build tasks.

Use the narrowest relevant checks, which may include:

- formatter or linter already configured by the repository;
- `swift test` for an applicable Swift package;
- `xcodebuild build` for the affected scheme;
- `xcodebuild test` for unit or integration tests;
- selected UI tests for critical flows;
- archive validation when distribution configuration changes.

State the exact command and destination actually used. A simulator build is not a device build. A successful build is not a successful test run. A successful test run is not physical-device validation.

When hardware behavior is affected, report physical validation separately by device model, OS version, role, and conditions.

Documentation-only changes require link and consistency checks, not an application rebuild.

## 32. Absolute prohibitions

- No UI frameworks, persistence models, network DTOs, or device-framework types in domain.
- No business logic, repositories, or device orchestration in SwiftUI view bodies.
- No hidden mutable global state or production service-locator singleton.
- No unmanaged fire-and-forget task whose outcome matters.
- No swallowed cancellation or empty `catch`.
- No unchecked continuation that can resume zero or multiple times.
- No `@unchecked Sendable` without a documented and audited invariant.
- No blocking work on the main actor without a demonstrated negligible cost.
- No hardcoded user-visible static text.
- No sensitive data or credentials in logs.
- No secrets committed to the repository.
- No arbitrary background mode used to keep the app alive.
- No destructive persistence migration without an explicit data-loss decision.
- No simulated or mocked result presented as physical-device proof.
- No fabricated build, test, archive, or validation success.
- No speculative abstraction without a concrete responsibility.

## 33. When unsure

Before inventing a pattern:

1. Search the repository for the established convention.
2. Identify the owner and lifecycle of the state or resource.
3. Check current official Apple documentation for platform behavior.
4. Prefer a native API and the simplest compliant design.
5. Add only the abstraction required by a real boundary or test seam.
6. Ask for clarification only when the remaining choice would materially change behavior or scope.

## Golden rule

The implementation should be:

**correct → safe → private → predictable → accessible → testable → maintainable → simple**

Build durable boundaries early. Add operational complexity only when a real requirement justifies it.

## Primary references

- [Swift concurrency](https://developer.apple.com/documentation/swift/concurrency)
- [Adopting strict concurrency in Swift 6 apps](https://developer.apple.com/documentation/swift/adoptingswift6)
- [SwiftUI model data](https://developer.apple.com/documentation/swiftui/model-data)
- [Swift Testing](https://developer.apple.com/documentation/testing)
- [XCTest](https://developer.apple.com/documentation/xctest)
- [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files)
- [Required-reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
- [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
