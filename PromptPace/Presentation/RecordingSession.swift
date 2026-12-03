import Foundation
import SwiftUI

@MainActor
protocol RecordingSession: AnyObject {
    var cameraPreview: AnyView { get }
    var state: CaptureState { get }
    var isRecording: Bool { get }
    var isReviewing: Bool { get }
    var isSpeaking: Bool { get }
    var elapsedSeconds: Int { get }
    var isTransitioning: Bool { get }
    var isVideoReady: Bool { get }
    var isValidatingReview: Bool { get }
    var canSaveReview: Bool { get }
    var canPlayReview: Bool { get }
    var error: PromptPaceError? { get }
    func hasPermissions(for requirements: CaptureRequirements) -> Bool
    func prepare(for mode: DisplayMode, voiceEnabled: Bool) async
    func start(mode: DisplayMode, voiceEnabled: Bool, pauseSensitivityMilliseconds: Int)
    func stop(mode: DisplayMode)
    func switchCamera()
    func discardReview() async
    func markReviewSaved()
    func suspend(mode: DisplayMode)
    func resume()
    func close()
    func keepScreenAwake(_ enabled: Bool)
}
