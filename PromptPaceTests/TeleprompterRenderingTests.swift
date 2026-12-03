import Testing
import UIKit
@testable import PromptPace

@MainActor
struct TeleprompterRenderingTests {
    @Test func voiceAndSpeedChangesReuseAttributedText() throws {
        let coordinator = TeleprompterScrollView.Coordinator()
        var settings = TeleprompterSettings()
        let text = String(repeating: "A long script. ", count: 1_000)
        coordinator.update(text: text, settings: settings, isRecording: false, isSpeaking: false)
        let original = try #require(coordinator.label.attributedText)
        settings.scrollSpeed = 3
        settings.voiceScrollEnabled = true
        coordinator.update(text: text, settings: settings, isRecording: true, isSpeaking: true)
        #expect(coordinator.label.attributedText === original)
    }

    @Test func dynamicTypeChangesRefreshFontSize() throws {
        let coordinator = TeleprompterScrollView.Coordinator()
        let scrollView = UIScrollView()
        scrollView.addSubview(coordinator.label)
        coordinator.attach(to: scrollView)
        defer { coordinator.stop() }
        scrollView.traitOverrides.preferredContentSizeCategory = .large
        scrollView.updateTraitsIfNeeded()
        coordinator.label.updateTraitsIfNeeded()
        coordinator.update(text: "Script", settings: TeleprompterSettings(), isRecording: false, isSpeaking: false)
        let original = try #require(coordinator.label.attributedText?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        scrollView.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        scrollView.updateTraitsIfNeeded()
        coordinator.label.updateTraitsIfNeeded()
        coordinator.update(text: "Script", settings: TeleprompterSettings(), isRecording: false, isSpeaking: false)
        let updated = try #require(coordinator.label.attributedText?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        #expect(updated.pointSize > original.pointSize)
    }

    @Test func repeatedTeardownReleasesDisplayLinkOwner() {
        let scrollView = UIScrollView()
        var coordinator: TeleprompterScrollView.Coordinator? = .init()
        weak let weakCoordinator = coordinator
        coordinator?.attach(to: scrollView)
        coordinator?.attach(to: scrollView)
        coordinator?.stop()
        coordinator?.stop()
        coordinator = nil
        #expect(weakCoordinator == nil)
    }

    @Test func typographyAndContentChangesRefreshAttributedText() throws {
        let coordinator = TeleprompterScrollView.Coordinator()
        var settings = TeleprompterSettings()
        coordinator.update(text: "First", settings: settings, isRecording: false, isSpeaking: false)
        let original = try #require(coordinator.label.attributedText)
        settings.textSize = 48
        settings.lineSpacing = 1.8
        coordinator.update(text: "Second", settings: settings, isRecording: false, isSpeaking: false)
        let updated = try #require(coordinator.label.attributedText)
        #expect(updated !== original)
        #expect(updated.string == "Second")
        let font = try #require(updated.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        let paragraph = try #require(updated.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(abs(paragraph.lineSpacing - font.pointSize * 0.8) < 0.001)
    }
}
