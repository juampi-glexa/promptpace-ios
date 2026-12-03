import AVFoundation
import CoreMedia
import Testing
@testable import PromptPace

struct AudioSampleMeterTests {
    @Test(arguments: [false, true])
    func speechInOneStereoChannelActivatesGate(interleaved: Bool) throws {
        let buffer = try makeBuffer(format: .pcmFormatFloat32, interleaved: interleaved)
        let data = try #require(buffer.floatChannelData)
        for frame in 0..<Int(buffer.frameLength) {
            data[0][frame * buffer.stride] = 0
            data[1][frame * buffer.stride] = frame.isMultiple(of: 2) ? 0.1 : -0.1
        }
        let sample = try AudioSampleMeter.measure(makeSample(buffer))
        let level = try #require(sample)
        #expect(abs(level.powerDecibels - (-20)) < 0.01)
        #expect(abs(level.durationSeconds - 0.1) < 0.00001)
        #expect(level.timestampSeconds == 42)
        var gate = VoiceActivityGate()
        let speaking = gate.update(powerDecibels: level.powerDecibels, deltaSeconds: level.durationSeconds)
        #expect(speaking)
    }

    @Test(arguments: [AVAudioCommonFormat.pcmFormatInt16, .pcmFormatInt32])
    func integerPCMUsesNormalizedPower(format: AVAudioCommonFormat) throws {
        let buffer = try makeBuffer(format: format)
        for channel in 0..<2 {
            for frame in 0..<Int(buffer.frameLength) {
                if format == .pcmFormatInt16 {
                    buffer.int16ChannelData?[channel][frame] = 16_384
                } else {
                    buffer.int32ChannelData?[channel][frame] = 1_073_741_824
                }
            }
        }
        let level = try #require(AudioSampleMeter.measure(makeSample(buffer)))
        #expect(abs(level.powerDecibels - (-6.0206)) < 0.001)
    }

    @Test func silenceStopsGateAfterActualBufferDuration() throws {
        let buffer = try makeBuffer(format: .pcmFormatFloat32)
        let data = try #require(buffer.floatChannelData)
        for channel in 0..<2 {
            for frame in 0..<Int(buffer.frameLength) { data[channel][frame] = 0 }
        }
        let level = try #require(AudioSampleMeter.measure(makeSample(buffer)))
        #expect(level.powerDecibels == -160)
        var gate = VoiceActivityGate(requiredSilenceDuration: 0.2)
        let speaking = gate.update(powerDecibels: -20, deltaSeconds: 0.1)
        let shortPause = gate.update(powerDecibels: level.powerDecibels, deltaSeconds: level.durationSeconds)
        let stopped = gate.update(powerDecibels: level.powerDecibels, deltaSeconds: level.durationSeconds)
        #expect(speaking)
        #expect(shortPause)
        #expect(!stopped)
    }

    @Test func emptyOrNonFiniteAudioDoesNotProduceLevel() throws {
        let buffer = try makeBuffer(format: .pcmFormatFloat32)
        buffer.frameLength = 0
        #expect(AudioSampleMeter.powerDecibels(in: buffer) == nil)
        buffer.frameLength = 1
        buffer.floatChannelData?[0][0] = .nan
        #expect(AudioSampleMeter.powerDecibels(in: buffer) == nil)
    }

    private func makeBuffer(
        format: AVAudioCommonFormat, interleaved: Bool = false
    ) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(
            commonFormat: format, sampleRate: 48_000, channels: 2, interleaved: interleaved
        ))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        return buffer
    }

    private func makeSample(_ buffer: AVAudioPCMBuffer) throws -> CMSampleBuffer {
        var description: CMAudioFormatDescription?
        #expect(CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: buffer.format.streamDescription,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &description
        ) == noErr)
        var sample: CMSampleBuffer?
        let audioDescription = try #require(description)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 48_000),
            presentationTimeStamp: CMTime(seconds: 42, preferredTimescale: 48_000),
            decodeTimeStamp: .invalid
        )
        #expect(CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: true,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: audioDescription,
            sampleCount: Int(buffer.frameLength), sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sample
        ) == noErr)
        let result = try #require(sample)
        #expect(CMSampleBufferSetDataBufferFromAudioBufferList(
            result, blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0,
            bufferList: buffer.audioBufferList
        ) == noErr)
        return result
    }
}
