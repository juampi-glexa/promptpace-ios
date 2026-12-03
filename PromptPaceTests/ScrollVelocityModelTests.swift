import Testing
@testable import PromptPace

struct ScrollVelocityModelTests {
    @Test
    func acceleratesWhileSpeakingAndDeceleratesAfterSpeechStops() {
        var model = ScrollVelocityModel()

        let moving = model.update(deltaSeconds: 0.5, isSpeaking: true, baseVelocity: 100)
        let slowing = model.update(deltaSeconds: 0.5, isSpeaking: false, baseVelocity: 100)

        #expect(moving > 0)
        #expect(slowing > 0)
        #expect(model.currentVelocity < 100)
    }

    @Test
    func doesNotMoveForNonPositiveElapsedTime() {
        var model = ScrollVelocityModel()
        let movement = model.update(deltaSeconds: 0, isSpeaking: true, baseVelocity: 100)
        #expect(movement == 0)
    }
}
