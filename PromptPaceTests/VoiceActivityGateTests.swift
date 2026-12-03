import Testing
@testable import PromptPace

struct VoiceActivityGateTests {
    @Test
    func startsAfterSustainedSpeechAndStopsAfterConfiguredSilence() {
        var gate = VoiceActivityGate(requiredSpeechDuration: 0.06, requiredSilenceDuration: 0.2)

        let firstSpeechFrame = gate.update(powerDecibels: -20, deltaSeconds: 0.03)
        let secondSpeechFrame = gate.update(powerDecibels: -20, deltaSeconds: 0.03)
        let firstSilenceFrame = gate.update(powerDecibels: -60, deltaSeconds: 0.1)
        let secondSilenceFrame = gate.update(powerDecibels: -60, deltaSeconds: 0.1)

        #expect(!firstSpeechFrame)
        #expect(secondSpeechFrame)
        #expect(firstSilenceFrame)
        #expect(!secondSilenceFrame)
    }
}
