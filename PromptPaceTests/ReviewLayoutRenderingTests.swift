import Observation
import SwiftUI
import UIKit
import XCTest
@testable import PromptPace

@MainActor
final class ReviewLayoutRenderingTests: XCTestCase {
    func testReviewLayoutsKeepVideoAndControlsAvailable() async throws {
        let cases: [(String, CGSize, DynamicTypeSize, MediaPlaybackState, Bool)] = [
            ("portrait-small", .init(width: 375, height: 667), .large, .ready, true),
            ("portrait-large", .init(width: 430, height: 932), .large, .ready, true),
            ("landscape", .init(width: 844, height: 390), .large, .ready, false),
            ("portrait-accessibility", .init(width: 375, height: 667), .accessibility3, .ready, true),
            ("gallery-portrait", .init(width: 430, height: 932), .large, .ready, true),
            ("preview-loading", .init(width: 375, height: 667), .large, .loading, true),
            ("preview-error", .init(width: 375, height: 667), .large, .failed, true)
        ]
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previousKey = scene.windows.first(where: \.isKeyWindow)
        defer { previousKey?.makeKeyAndVisible() }
        for (name, size, dynamicType, playbackState, verticalVideo) in cases {
            let playback = RenderPlayback(state: playbackState, verticalVideo: verticalVideo)
            let capture = RenderCapture()
            let app = AppModel(scriptRepository: RenderScripts(), mediaRepository: RenderMedia(), settingsRepository: RenderSettings(),
                photoLibrary: FakePhotoLibrary())
            let review = RecordingView(model: app, script: Script(title: "Layout", content: ""), capture: capture,
                makePlayback: { _, _ in playback }, onGallery: {})
            let content: AnyView
            if name == "gallery-portrait" {
                content = AnyView(GalleryPlaybackView(recording: MediaRecording(url: URL(fileURLWithPath: "/layout-fixture.mov"),
                    title: "Toma de prueba", date: .distantPast, kind: .video), makePlayback: { _, _ in playback }, onClose: {}))
            } else { content = AnyView(review) }
            // The render window keeps its device orientation. Apply explicit test
            // insets to exercise compact landscape and different portrait bounds.
            let landscape = size.width > size.height
            let insets = EdgeInsets(top: landscape ? 0 : 59, leading: landscape ? 59 : 0,
                bottom: landscape ? 21 : 34, trailing: landscape ? 59 : 0)
            let root = ZStack {
                Color.promptNight
                content.padding(insets)
            }
                .ignoresSafeArea()
                .tint(.promptAccent)
                .environment(\.dynamicTypeSize, dynamicType)
                .environment(\.locale, Locale(identifier: "es"))
                .environment(\.verticalSizeClass, size.width > size.height ? .compact : .regular)
            let host = UIHostingController(rootView: root)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = host
            window.makeKeyAndVisible()
            XCTAssertEqual(window.bounds.size, size)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            for await _ in playback.prepared.stream { break }
            if playbackState == .ready {
                var surface = CGRect.zero
                for await bounds in playback.laidOut.stream where bounds.height > 0 && bounds.width > 0 {
                    surface = bounds; break
                }
                XCTAssertGreaterThan(surface.height, 0, name)
                if name == "portrait-small" || name == "portrait-large" {
                    XCTAssertGreaterThan(surface.height, size.height * 0.4, "Video should dominate portrait review")
                }
            }
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(size: size).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertEqual(playback.prepareCount, 1, "Rendering must keep the same player")
            window.isHidden = true
            window.rootViewController = nil
            playback.stop()
        }
    }
}

@MainActor
@Observable
private final class RenderPlayback: MediaPlayback {
    var state: MediaPlaybackState
    var isPlaying = false
    var positionSeconds = 12.0
    var durationSeconds = 90.0
    let verticalVideo: Bool
    let prepared = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let laidOut = AsyncStream<CGRect>.makeStream(bufferingPolicy: .bufferingNewest(1))
    var prepareCount = 0
    init(state: MediaPlaybackState, verticalVideo: Bool) { self.state = state; self.verticalVideo = verticalVideo }
    var videoSurface: AnyView {
        AnyView(RenderVideoSurface(vertical: verticalVideo, report: { self.laidOut.continuation.yield($0) }))
    }
    func prepare() async { prepareCount += 1; prepared.continuation.yield(()) }
    func togglePlayback() { isPlaying.toggle() }
    func seek(to seconds: Double) { positionSeconds = seconds }
    func stop() { isPlaying = false; prepared.continuation.finish(); laidOut.continuation.finish() }
}

private struct RenderVideoSurface: UIViewRepresentable {
    let vertical: Bool
    let report: @MainActor (CGRect) -> Void
    func makeUIView(context: Context) -> RenderVideoView { RenderVideoView(vertical: vertical, report: report) }
    func updateUIView(_ view: RenderVideoView, context: Context) {}
}

private final class RenderVideoView: UIView {
    let vertical: Bool
    let report: @MainActor (CGRect) -> Void
    init(vertical: Bool, report: @escaping @MainActor (CGRect) -> Void) {
        self.vertical = vertical; self.report = report
        super.init(frame: .zero)
        backgroundColor = .black
    }
    required init?(coder: NSCoder) { fatalError("Test fixture is programmatic") }
    override func layoutSubviews() { super.layoutSubviews(); report(bounds); setNeedsDisplay() }
    override func draw(_ rect: CGRect) {
        let source = vertical ? CGSize(width: 900, height: 1600) : CGSize(width: 1600, height: 900)
        let scale = min(bounds.width / source.width, bounds.height / source.height)
        let fit = CGRect(x: (bounds.width - source.width * scale) / 2,
            y: (bounds.height - source.height * scale) / 2, width: source.width * scale, height: source.height * scale)
        UIColor(red: 0.09, green: 0.46, blue: 0.5, alpha: 1).setFill()
        UIRectFill(fit)
        UIColor.systemYellow.setFill()
        UIRectFill(CGRect(x: fit.minX, y: fit.minY, width: fit.width, height: 12))
        UIRectFill(CGRect(x: fit.minX, y: fit.maxY - 12, width: fit.width, height: 12))
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 22, weight: .bold), .foregroundColor: UIColor.white]
        (vertical ? "9:16" : "16:9").draw(at: CGPoint(x: fit.minX + 12, y: fit.midY), withAttributes: attributes)
    }
}

@MainActor
@Observable
private final class RenderCapture: RecordingSession {
    var cameraPreview: AnyView { AnyView(EmptyView()) }
    var state = CaptureState.review(url: URL(fileURLWithPath: "/layout-fixture.mov"), kind: .video)
    var isRecording = false
    var isReviewing = true
    var isSpeaking = false
    var elapsedSeconds = 0
    var isTransitioning = false
    var isVideoReady = false
    var isValidatingReview = false
    var canSaveReview = true
    var canPlayReview = true
    var error: PromptPaceError?
    func hasPermissions(for requirements: CaptureRequirements) -> Bool { true }
    func prepare(for mode: DisplayMode, voiceEnabled: Bool) async {}
    func start(mode: DisplayMode, voiceEnabled: Bool, pauseSensitivityMilliseconds: Int) {}
    func stop(mode: DisplayMode) {}
    func switchCamera() {}
    func discardReview() async {}
    func markReviewSaved() {}
    func suspend(mode: DisplayMode) {}
    func resume() {}
    func close() {}
    func keepScreenAwake(_ enabled: Bool) {}
}

private actor RenderScripts: ScriptRepository {
    func list() -> [Script] { [] }
    func script(id: UUID) -> Script? { nil }
    func upsert(_ script: Script) {}
    func delete(id: UUID) {}
}
private actor RenderMedia: MediaRepository {
    func list() -> [MediaRecording] { [] }
    func saveTemporaryRecording(at source: URL, title: String?, kind: MediaKind) {}
    func rename(_ recording: MediaRecording, to title: String) {}
    func delete(_ recording: MediaRecording) {}
}
private actor RenderSettings: SettingsRepository {
    func load() -> TeleprompterSettings { .init() }
    func save(_ settings: TeleprompterSettings) {}
    func markEarlyAdopterIfNeeded() {}
    func recordSavedRecording() -> Bool { false }
    func snoozeRatePrompt() {}
    func disableRatePrompt() {}
}
