import SwiftUI
import UIKit

struct TeleprompterScrollView: UIViewRepresentable {
    let text: String
    let settings: TeleprompterSettings
    let isRecording: Bool
    let isSpeaking: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = false
        scrollView.delegate = context.coordinator

        let label = context.coordinator.label
        label.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 32),
            label.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -400),
            label.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])
        context.coordinator.attach(to: scrollView)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.update(
            text: text,
            settings: settings,
            isRecording: isRecording,
            isSpeaking: isSpeaking
        )
    }

    static func dismantleUIView(_ uiView: UIScrollView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let label: UILabel = {
            let label = UILabel()
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .white
            label.adjustsFontForContentSizeCategory = true
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 0.8
            label.layer.shadowRadius = 4
            label.layer.shadowOffset = CGSize(width: 2, height: 2)
            return label
        }()

        private weak var scrollView: UIScrollView?
        private var displayLink: CADisplayLink?
        private var traitRegistration: (any UITraitChangeRegistration)?
        private var renderedText: TextStyle?
        private var previousTimestamp = 0.0
        private var model = ScrollVelocityModel()
        private var settings = TeleprompterSettings()
        private var isRecording = false
        private var isSpeaking = false
        private var isDragging = false

        func attach(to scrollView: UIScrollView) {
            stop()
            self.scrollView = scrollView
            traitRegistration = scrollView.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
                [weak self] (view: UIScrollView, _: UITraitCollection) in
                guard let self, let renderedText = self.renderedText else { return }
                self.render(text: renderedText.text, settings: self.settings, traits: view.traitCollection)
            }
            let displayLink = CADisplayLink(target: self, selector: #selector(step))
            displayLink.isPaused = true
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
        }

        func update(
            text: String,
            settings: TeleprompterSettings,
            isRecording: Bool,
            isSpeaking: Bool
        ) {
            render(text: text, settings: settings, traits: scrollView?.traitCollection ?? label.traitCollection)
            displayLink?.isPaused = !isRecording
            self.settings = settings
            self.isRecording = isRecording
            self.isSpeaking = isSpeaking
            if !isRecording {
                previousTimestamp = 0
                model.reset()
            }
        }

        private struct TextStyle: Equatable {
            let text: String
            let size: Double
            let spacing: Double
            let category: UIContentSizeCategory
        }

        private func render(text: String, settings: TeleprompterSettings, traits: UITraitCollection) {
            let style = TextStyle(
                text: text, size: settings.textSize, spacing: settings.lineSpacing,
                category: traits.preferredContentSizeCategory
            )
            guard renderedText != style else { return }
            renderedText = style
            let baseFont = UIFont.systemFont(ofSize: settings.textSize, weight: .medium)
            let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: baseFont, compatibleWith: traits)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineSpacing = font.pointSize * max(0, settings.lineSpacing - 1)
            label.attributedText = NSAttributedString(
                string: text,
                attributes: [.font: font, .foregroundColor: UIColor.white, .paragraphStyle: paragraph]
            )
        }

        func stop() {
            if let traitRegistration { scrollView?.unregisterForTraitChanges(traitRegistration) }
            traitRegistration = nil
            scrollView = nil
            displayLink?.invalidate()
            displayLink = nil
            previousTimestamp = 0
            model.reset()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { isDragging = true }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            isDragging = decelerate
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { isDragging = false }

        @objc private func step(_ displayLink: CADisplayLink) {
            guard isRecording, !isDragging, let scrollView else {
                previousTimestamp = displayLink.timestamp
                return
            }
            let delta = previousTimestamp == 0 ? 0 : displayLink.timestamp - previousTimestamp
            previousTimestamp = displayLink.timestamp
            let lineHeight = settings.textSize * settings.lineSpacing
            let baseVelocity = settings.scrollSpeed * 2.5 * lineHeight
            let speaking = settings.voiceScrollEnabled ? isSpeaking : true
            let points = model.update(
                deltaSeconds: delta,
                isSpeaking: speaking,
                baseVelocity: baseVelocity
            )
            let maximumOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
            let nextOffset = min(maximumOffset, scrollView.contentOffset.y + points)
            guard nextOffset != scrollView.contentOffset.y else { return }
            scrollView.setContentOffset(CGPoint(x: 0, y: nextOffset), animated: false)
        }
    }
}
