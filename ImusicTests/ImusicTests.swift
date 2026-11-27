import XCTest
@testable import Imusic

final class ImusicTests: XCTestCase {
    func testFLACStreamInfoParsing() throws {
        var data = Data("fLaC".utf8)
        data.append(0x00)
        data.append(contentsOf: [0x00, 0x00, 0x22]) // 34 byte STREAMINFO

        var streamInfo = [UInt8](repeating: 0, count: 34)
        let rate = 48_000
        streamInfo[10] = UInt8((rate >> 12) & 0xFF)
        streamInfo[11] = UInt8((rate >> 4) & 0xFF)
        streamInfo[12] = UInt8((rate & 0x0F) << 4) | UInt8((2 - 1) << 1) | 0x01
        streamInfo[13] = UInt8(((24 - 1) & 0x0F) << 4)
        data.append(contentsOf: streamInfo)

        // Final padding block.
        data.append(0x81)
        data.append(contentsOf: [0x00, 0x00, 0x00])

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID()).flac")
        try data.write(to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }

        let info = try XCTUnwrap(FLACMetadata.parse(url: temp))
        XCTAssertEqual(info.sampleRate, 48_000)
        XCTAssertEqual(info.channels, 2)
        XCTAssertEqual(info.bitsPerSample, 24)
    }

    func testLyricsParsingAndLookup() {
        let raw = """
        [ar:Test]
        [00:00.00]First line
        [00:12.50]Second line
        [01:05.25]Third line
        """
        let lines = LyricsParser.parse(raw)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[1].time, 12.5, accuracy: 0.001)
        XCTAssertEqual(LyricsParser.index(at: 13, in: lines), 1)
        XCTAssertEqual(LyricsParser.index(at: 70, in: lines), 2)
    }

    func testEQPresets() {
        XCTAssertEqual(EQProcessor.frequencies.count, 10)
        XCTAssertEqual(EQProcessor.builtInPresets().count, 8)
        XCTAssertEqual(EQProcessor.gain(from: 0), 1, accuracy: 0.0001)
    }

    func testReplayGainTagParsing() {
        XCTAssertEqual(ReplayGain.parseTag("-6.54 dB"), -6.54)
        XCTAssertEqual(ReplayGain.clamp(99), 15)
    }

    func testDSPStateRoundTrip() throws {
        var state = DSPState.default
        state.preamp = 4.5
        state.eqGains[3] = -2
        state.reverbPreset = "hall"
        state.reverbMix = 0.35
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(DSPState.self, from: data)
        XCTAssertEqual(decoded, state)
    }

    func testBuiltInDSPPresets() {
        let presets = DSPState.builtInPresets()
        XCTAssertEqual(presets.count, 9)
        XCTAssertTrue(presets.first { $0.name == "Direct" }?.dsp.direct == true)
        XCTAssertEqual(presets.first { $0.name == "Echo" }?.dsp.echoDelay, 320)
    }

    func testWarningsOnlyForRealHarm() {
        XCTAssertTrue(DSPValidator.warnings(for: .default, replayGainGain: 0).isEmpty)

        var clipping = DSPState.default
        clipping.preamp = 12
        clipping.bass = 8
        let warnings = DSPValidator.warnings(for: clipping, replayGainGain: 0)
        XCTAssertTrue(warnings.contains { $0.id == "clipping" })

        var limited = clipping
        limited.limiterEnabled = true
        limited.limiterThreshold = -12
        XCTAssertFalse(DSPValidator.warnings(for: limited, replayGainGain: 0).contains { $0.id == "clipping" })

        var wash = DSPState.default
        wash.reverbMix = 1
        wash.reverbPreset = "plate"
        XCTAssertTrue(DSPValidator.warnings(for: wash, replayGainGain: 0).contains { $0.id == "washy" })

        var direct = wash
        direct.direct = true
        XCTAssertTrue(DSPValidator.warnings(for: direct, replayGainGain: 0).isEmpty)
    }
}
