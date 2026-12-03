import AVFoundation
import CoreMedia

struct AudioLevelSample: Sendable {
    let powerDecibels: Float
    let durationSeconds: Double
    let timestampSeconds: Double
}

enum AudioSampleMeter {
    static func measure(_ sampleBuffer: CMSampleBuffer) -> AudioLevelSample? {
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0, frames <= Int(Int32.max),
              let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              stream.pointee.mFormatID == kAudioFormatLinearPCM,
              stream.pointee.mSampleRate.isFinite, stream.pointee.mSampleRate > 0
        else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList
        ) == noErr, let power = powerDecibels(in: buffer) else { return nil }
        return AudioLevelSample(
            powerDecibels: power,
            durationSeconds: Double(frames) / format.sampleRate,
            timestampSeconds: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        )
    }

    // Native capture PCM can be integer or floating point, interleaved or planar.
    // Use the loudest channel so an unused stereo channel cannot mask speech.
    static func powerDecibels(in buffer: AVAudioPCMBuffer) -> Float? {
        let frames = Int(buffer.frameLength)
        guard frames > 0, buffer.format.channelCount > 0 else { return nil }
        var maximumMeanSquare = 0.0
        for channel in 0..<Int(buffer.format.channelCount) {
            var sum = 0.0
            for frame in 0..<frames {
                let index = frame * buffer.stride
                let value: Double
                switch buffer.format.commonFormat {
                case .pcmFormatFloat32:
                    guard let data = buffer.floatChannelData else { return nil }
                    value = Double(data[channel][index])
                case .pcmFormatInt16:
                    guard let data = buffer.int16ChannelData else { return nil }
                    value = Double(data[channel][index]) / 32_768
                case .pcmFormatInt32:
                    guard let data = buffer.int32ChannelData else { return nil }
                    value = Double(data[channel][index]) / 2_147_483_648
                default: return nil
                }
                guard value.isFinite else { return nil }
                sum += value * value
            }
            maximumMeanSquare = max(maximumMeanSquare, sum / Double(frames))
        }
        return Float(max(-160, 10 * log10(max(maximumMeanSquare, 1e-16))))
    }
}
