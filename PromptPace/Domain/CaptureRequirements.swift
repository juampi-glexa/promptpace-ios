struct CaptureRequirements: Hashable, Sendable {
    let camera: Bool
    let microphone: Bool

    init(mode: DisplayMode, voiceEnabled: Bool) {
        camera = mode == .video
        microphone = mode != .textOnly || voiceEnabled
    }
}
