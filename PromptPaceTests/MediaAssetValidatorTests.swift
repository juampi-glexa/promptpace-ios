import Foundation
import Testing
@testable import PromptPace

struct MediaAssetValidatorTests {
    @Test func realPCMFileIsPlayableAudioButCannotMasqueradeAsVideo() async throws {
        let url = try TestAudioFixture.make()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(await MediaAssetValidator.isPlayable(url, kind: .audio))
        #expect(await !MediaAssetValidator.isPlayable(url, kind: .video))
    }

    @Test(arguments: [Data(), Data("corrupt media".utf8)])
    func emptyAndCorruptFilesAreRejectedWithoutDeletingThem(contents: Data) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try contents.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(await !MediaAssetValidator.isPlayable(url, kind: .audio))
        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}

enum TestAudioFixture {
    static func make() throws -> URL {
        let frames = 800
        var data = Data("RIFF".utf8)
        append(UInt32(36 + frames * 2), to: &data)
        data.append(Data("WAVEfmt ".utf8))
        append(UInt32(16), to: &data)
        append(UInt16(1), to: &data); append(UInt16(1), to: &data)
        append(UInt32(8_000), to: &data); append(UInt32(16_000), to: &data)
        append(UInt16(2), to: &data); append(UInt16(16), to: &data)
        data.append(Data("data".utf8)); append(UInt32(frames * 2), to: &data)
        for frame in 0..<frames {
            let value = Int16(sin(Double(frame) * 2 * .pi * 440 / 8_000) * 4_000)
            append(UInt16(bitPattern: value), to: &data)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try data.write(to: url)
        return url
    }
    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}
