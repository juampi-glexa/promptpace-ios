import Foundation

struct Script: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var content: String
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        content: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

enum DisplayMode: Int, Codable, CaseIterable, Sendable {
    case video
    case audio
    case textOnly
}

struct TeleprompterSettings: Codable, Equatable, Sendable {
    var textSize = 32.0
    var scrollSpeed = 1.0
    var lineSpacing = 1.2
    var textWidth = 0.8
    var transparency = 0.5
    var darkMode = true
    var displayMode = DisplayMode.video
    var voiceScrollEnabled = false
    var pauseSensitivityMilliseconds = 700
}

enum MediaKind: String, Codable, Sendable {
    case video
    case audio
}

struct MediaRecording: Equatable, Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let title: String
    let date: Date
    let kind: MediaKind
}

enum PromptPaceError: Error, Equatable, Sendable {
    case cameraPermissionDenied
    case microphonePermissionDenied
    case captureUnavailable
    case recordingFailed
    case recordingInterrupted
    case invalidRecording
    case discardFailed
    case persistenceFailed
}

struct ScrollVelocityModel: Sendable {
    private(set) var currentVelocity = 0.0
    private(set) var accumulatedPoints = 0.0
    let accelerationTimeConstant: Double
    let decelerationTimeConstant: Double

    init(accelerationTimeConstant: Double = 0.250, decelerationTimeConstant: Double = 1.500) {
        self.accelerationTimeConstant = accelerationTimeConstant
        self.decelerationTimeConstant = decelerationTimeConstant
    }

    mutating func update(deltaSeconds: Double, isSpeaking: Bool, baseVelocity: Double) -> Double {
        guard deltaSeconds > 0 else { return 0 }
        let targetVelocity = isSpeaking ? baseVelocity : 0
        let timeConstant = targetVelocity < currentVelocity
            ? decelerationTimeConstant
            : accelerationTimeConstant
        let alpha = 1 - exp(-deltaSeconds / timeConstant)
        currentVelocity += (targetVelocity - currentVelocity) * alpha
        if targetVelocity == 0, currentVelocity < 2 { currentVelocity = 0 }
        accumulatedPoints += currentVelocity * deltaSeconds
        let points = accumulatedPoints.rounded(.towardZero)
        accumulatedPoints -= points
        return points
    }

    mutating func reset() {
        currentVelocity = 0
        accumulatedPoints = 0
    }
}

struct VoiceActivityGate: Sendable {
    private var speakingDuration = 0.0
    private var silenceDuration = 0.0
    private(set) var isSpeaking = false
    let speechThresholdDecibels: Float
    let requiredSpeechDuration: Double
    var requiredSilenceDuration: Double

    init(
        speechThresholdDecibels: Float = -38,
        requiredSpeechDuration: Double = 0.064,
        requiredSilenceDuration: Double = 0.7
    ) {
        self.speechThresholdDecibels = speechThresholdDecibels
        self.requiredSpeechDuration = requiredSpeechDuration
        self.requiredSilenceDuration = requiredSilenceDuration
    }

    mutating func update(powerDecibels: Float, deltaSeconds: Double) -> Bool {
        if powerDecibels > speechThresholdDecibels {
            speakingDuration += deltaSeconds
            silenceDuration = 0
            if speakingDuration >= requiredSpeechDuration { isSpeaking = true }
        } else {
            silenceDuration += deltaSeconds
            speakingDuration = 0
            if silenceDuration >= requiredSilenceDuration { isSpeaking = false }
        }
        return isSpeaking
    }

    mutating func reset() {
        speakingDuration = 0
        silenceDuration = 0
        isSpeaking = false
    }
}

enum CaptureState: Equatable {
    case preparing
    case recording
    case review(url: URL, kind: MediaKind)
}

enum MediaPlaybackState: Equatable, Sendable {
    case loading, ready, failed
}
