import Foundation
import RPEngine
import XCTest

/// 音源ファイルなしで鳴る、正弦波だけの SFZ を使ってエンジンの振る舞いを確かめる。
final class EngineTests: XCTestCase {
    private var engine: OpaquePointer!
    private var directory: URL!
    private let blockFrames = 128

    override func setUpWithError() throws {
        engine = rp_engine_create()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        rp_engine_destroy(engine)
        try FileManager.default.removeItem(at: directory)
    }

    private func writeInstrument(_ name: String, _ body: String) throws -> String {
        let url = directory.appendingPathComponent(name)
        try body.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    private func load(_ path: String, wide: String? = nil, keys: ClosedRange<Int32> = 0...127, gainDb: Float = 0) -> Bool {
        rp_engine_load(engine, path, wide, keys.lowerBound, keys.upperBound, gainDb)
    }

    private func loadSine(gainDb: Float = 0) throws {
        let path = try writeInstrument("sine.sfz", "<region> sample=*sine ampeg_release=0.05")
        XCTAssertTrue(load(path, gainDb: gainDb))
    }

    /// ド（60）からシ（71）までの 1 オクターブにだけ音がある楽器。
    private func loadOneOctave() throws {
        let path = try writeInstrument("octave.sfz", "<region> sample=*sine lokey=60 hikey=71 ampeg_release=0.05")
        XCTAssertTrue(load(path, keys: 60...71))
    }

    /// 指定した秒数だけ描画し、左チャンネルの山を返す。
    @discardableResult
    private func render(seconds: Double) -> Float {
        var left = [Float](repeating: 0, count: blockFrames)
        var right = left
        var peak: Float = 0
        for _ in 0..<Int(seconds * 48000 / Double(blockFrames)) {
            rp_engine_render(engine, &left, &right, Int32(blockFrames))
            peak = max(peak, left.map(abs).max() ?? 0)
        }
        return peak
    }

    func testPlaysAndReleasesANote() throws {
        try loadSine()
        _ = rp_engine_set_awake(engine, true)
        XCTAssertFalse(rp_engine_midi(engine, 0x90, 69, 100))
        XCTAssertGreaterThan(render(seconds: 0.2), 0.05)
        XCTAssertFalse(rp_engine_midi(engine, 0x80, 69, 0))
        render(seconds: 0.3)
        XCTAssertLessThan(render(seconds: 0.1), 1e-4)
    }

    /// 0.2 秒描画し、左チャンネルが負から正へ変わった回数から音の高さ（Hz）を求める。
    private func pitch() -> Double {
        var left = [Float](repeating: 0, count: blockFrames)
        var right = left
        var previous: Float = 0
        var crossings = 0
        for _ in 0..<75 {
            rp_engine_render(engine, &left, &right, Int32(blockFrames))
            for sample in left {
                if previous < 0 && sample >= 0 { crossings += 1 }
                previous = sample
            }
        }
        return Double(crossings) / 0.2
    }

    func testEveryKeySoundsInAnInstrumentWithANarrowRange() throws {
        try loadOneOctave()
        _ = rp_engine_set_awake(engine, true)
        for key in UInt8(0)...127 {
            _ = rp_engine_midi(engine, 0x90, key, 100)
            XCTAssertGreaterThan(render(seconds: 0.05), 0.05, "鍵盤 \(key)")
            _ = rp_engine_midi(engine, 0x80, key, 0)
            render(seconds: 0.15)
            XCTAssertLessThan(render(seconds: 0.02), 1e-4, "鍵盤 \(key) を離すと止まる")
        }
    }

    func testKeysOutsideTheRangeKeepTheirNoteName() throws {
        try loadOneOctave()
        _ = rp_engine_set_awake(engine, true)
        for key: UInt8 in [33, 57, 69, 81, 117] { // どれもラ
            _ = rp_engine_midi(engine, 0x90, key, 100)
            render(seconds: 0.05)
            XCTAssertEqual(pitch(), 440, accuracy: 10, "鍵盤 \(key)")
            _ = rp_engine_midi(engine, 0x80, key, 0)
            render(seconds: 0.2)
        }
    }

    func testSharedNoteRingsUntilBothKeysAreReleased() throws {
        try loadOneOctave()
        _ = rp_engine_set_awake(engine, true)
        _ = rp_engine_midi(engine, 0x90, 48, 100)
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        render(seconds: 0.1)
        _ = rp_engine_midi(engine, 0x80, 48, 0)
        render(seconds: 0.3)
        XCTAssertGreaterThan(render(seconds: 0.1), 0.05, "もう一方の鍵盤がまだ押されている")
        _ = rp_engine_midi(engine, 0x80, 60, 0)
        render(seconds: 0.3)
        XCTAssertLessThan(render(seconds: 0.1), 1e-4)
    }

    func testKeyHeldAcrossInstrumentChangeStopsWhenReleased() throws {
        try loadOneOctave()
        _ = rp_engine_set_awake(engine, true)
        _ = rp_engine_midi(engine, 0x90, 48, 100)
        render(seconds: 0.1)
        try loadSine() // 全部の鍵盤に音がある楽器。48 はもう折り返されない。
        XCTAssertGreaterThan(render(seconds: 0.1), 0.05)
        _ = rp_engine_midi(engine, 0x80, 48, 0)
        render(seconds: 0.3)
        XCTAssertLessThan(render(seconds: 0.1), 1e-4)
    }

    func testAllNotesOffForgetsHeldKeys() throws {
        try loadOneOctave()
        _ = rp_engine_set_awake(engine, true)
        _ = rp_engine_midi(engine, 0x90, 48, 100)
        render(seconds: 0.1)
        _ = rp_engine_midi(engine, 0xB0, 123, 0) // 48 を離した知らせは、この後もう来ない。
        render(seconds: 0.3)
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        render(seconds: 0.1)
        _ = rp_engine_midi(engine, 0x80, 60, 0)
        render(seconds: 0.3)
        XCTAssertLessThan(render(seconds: 0.1), 1e-4)
    }

    func testWideInstrumentAddsKeysAtTheirOwnPitch() throws {
        let path = try writeInstrument("narrow.sfz", "<region> sample=*sine lokey=60 hikey=71 ampeg_release=0.05")
        let wide = try writeInstrument("wide.txt", """
        #include "narrow.sfz"
        <control>
        <global>
        <region> sample=*sine lokey=48 hikey=59 ampeg_release=0.05
        """)
        XCTAssertTrue(load(path, wide: wide, keys: 48...71))
        _ = rp_engine_set_awake(engine, true)
        for (key, frequency) in [(UInt8(57), 220.0), (69, 440.0), (45, 220.0)] {
            _ = rp_engine_midi(engine, 0x90, key, 100)
            render(seconds: 0.05)
            XCTAssertEqual(pitch(), frequency, accuracy: 10, "鍵盤 \(key)")
            _ = rp_engine_midi(engine, 0x80, key, 0)
            render(seconds: 0.2)
        }
        XCTAssertFalse(load(path, wide: directory.appendingPathComponent("none.txt").path), "補った SFZ がなければ失敗とする")
    }

    func testNoteWakesSleepingOutputAndIsNotLost() throws {
        try loadSine()
        XCTAssertTrue(rp_engine_midi(engine, 0x90, 60, 100), "眠っているときの打鍵は、起こすよう求める")
        XCTAssertTrue(rp_engine_set_awake(engine, false), "届いた演奏が残っていることを知らせる")
        _ = rp_engine_set_awake(engine, true)
        XCTAssertGreaterThan(render(seconds: 0.1), 0.05, "起こした最初の音が鳴る")
    }

    /// 音声出力は、動かす直前に 1 フレームだけ空回しする。そこで届いた打鍵も、続けて鳴り出すこと。
    func testNoteStartedInOneFrameWarmupKeepsPlaying() throws {
        try loadSine()
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        _ = rp_engine_set_awake(engine, true)
        var left: Float = 0, right: Float = 0
        rp_engine_render(engine, &left, &right, 1)
        XCTAssertGreaterThan(render(seconds: 0.1), 0.05)
    }

    func testKnobsDoNotWakeSleepingOutput() throws {
        try loadSine()
        XCTAssertFalse(rp_engine_midi(engine, 0xB0, 74, 10))
        XCTAssertFalse(rp_engine_midi(engine, 0xE0, 0, 80))
        XCTAssertFalse(rp_engine_midi(engine, 0xD0, 5, 0))
        XCTAssertFalse(rp_engine_set_awake(engine, false))
    }

    func testKnobMovedWhileSleepingAppliesAfterWaking() throws {
        let path = try writeInstrument("volume.sfz", "<control> set_cc20=127\n<region> sample=*sine amplitude=0 amplitude_oncc20=100")
        XCTAssertTrue(load(path))
        XCTAssertFalse(rp_engine_midi(engine, 0xB0, 20, 0))
        _ = rp_engine_set_awake(engine, true)
        render(seconds: 0.1)
        _ = rp_engine_midi(engine, 0x90, 69, 100)
        XCTAssertLessThan(render(seconds: 0.2), 0.01)
    }

    func testIgnoresNotesWithoutAnInstrument() {
        XCTAssertFalse(rp_engine_midi(engine, 0x90, 60, 100))
        XCTAssertEqual(render(seconds: 0.05), 0)
    }

    func testPanicSilencesHeldNotesAndPedal() throws {
        try loadSine()
        _ = rp_engine_set_awake(engine, true)
        _ = rp_engine_midi(engine, 0xB0, 64, 127)
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        render(seconds: 0.1)
        rp_engine_panic(engine)
        render(seconds: 0.1)
        XCTAssertLessThan(render(seconds: 0.1), 1e-4)
        // ペダルも上がっているので、次の音は離せば止まる。
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        render(seconds: 0.1)
        _ = rp_engine_midi(engine, 0x80, 60, 0)
        render(seconds: 0.3)
        XCTAssertLessThan(render(seconds: 0.1), 1e-4)
    }

    func testPanicWhileSleepingDropsOldNotesButKeepsNewOnes() throws {
        try loadSine()
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        rp_engine_panic(engine)
        XCTAssertFalse(rp_engine_set_awake(engine, false), "たまっていた演奏は捨てられている")
        _ = rp_engine_midi(engine, 0x90, 69, 100)
        _ = rp_engine_set_awake(engine, true)
        XCTAssertGreaterThan(render(seconds: 0.1), 0.05, "その後の打鍵は鳴る")
    }

    func testIgnoresNotesWhilePaused() throws {
        try loadSine()
        rp_engine_set_accepting(engine, false)
        XCTAssertFalse(rp_engine_midi(engine, 0x90, 60, 100))
        rp_engine_set_accepting(engine, true)
        XCTAssertFalse(rp_engine_set_awake(engine, false))
        XCTAssertTrue(rp_engine_midi(engine, 0x90, 60, 100))
    }

    func testPedalSurvivesInstrumentChange() throws {
        try loadSine()
        _ = rp_engine_set_awake(engine, true)
        _ = rp_engine_midi(engine, 0xB0, 64, 127)
        render(seconds: 0.05)
        let other = try writeInstrument("saw.sfz", "<region> sample=*saw ampeg_release=0.05")
        XCTAssertTrue(load(other))
        render(seconds: 0.05)
        _ = rp_engine_midi(engine, 0x90, 60, 100)
        render(seconds: 0.1)
        _ = rp_engine_midi(engine, 0x80, 60, 0)
        render(seconds: 0.3)
        XCTAssertGreaterThan(render(seconds: 0.1), 0.05, "踏んだままのペダルが、替えた後の楽器にも効く")
    }

    func testHeldNoteKeepsRingingAcrossInstrumentChange() throws {
        try loadSine()
        _ = rp_engine_set_awake(engine, true)
        _ = rp_engine_midi(engine, 0x90, 69, 100)
        render(seconds: 0.1)
        let other = try writeInstrument("silent.sfz", "<region> sample=*silence")
        XCTAssertTrue(load(other))
        XCTAssertGreaterThan(render(seconds: 0.2), 0.05)
    }

    func testOutputNeverClips() throws {
        try loadSine(gainDb: 24)
        _ = rp_engine_set_awake(engine, true)
        for key in stride(from: UInt8(40), to: 80, by: 3) { _ = rp_engine_midi(engine, 0x90, key, 127) }
        XCTAssertLessThanOrEqual(render(seconds: 0.5), 1.0)
    }

    func testSilenceTimerCountsOnlyWhileNothingSounds() throws {
        try loadSine()
        _ = rp_engine_set_awake(engine, true)
        render(seconds: 1)
        XCTAssertEqual(rp_engine_silent_seconds(engine), 1, accuracy: 0.05)
        _ = rp_engine_midi(engine, 0x90, 69, 100)
        render(seconds: 1)
        XCTAssertEqual(rp_engine_silent_seconds(engine), 0, accuracy: 0.05)
    }

    func testMissingFileFailsAndLaterLoadRecovers() throws {
        XCTAssertFalse(load(directory.appendingPathComponent("none.sfz").path))
        XCTAssertFalse(rp_engine_is_loaded(engine))
        try loadSine()
        XCTAssertTrue(rp_engine_is_loaded(engine))
        rp_engine_unload(engine)
        XCTAssertFalse(rp_engine_is_loaded(engine))
        XCTAssertFalse(rp_engine_midi(engine, 0x90, 60, 100))
    }

    func testPlayingFromAnotherThreadWhileSwitching() throws {
        try loadSine()
        let other = try writeInstrument("tri.sfz", "<region> sample=*triangle")
        _ = rp_engine_set_awake(engine, true)
        let engine = UInt(bitPattern: self.engine!)
        let playing = expectation(description: "演奏と描画")
        playing.expectedFulfillmentCount = 2
        Thread.detachNewThread {
            let pointer = OpaquePointer(bitPattern: engine)!
            for step in 0..<4000 {
                _ = rp_engine_midi(pointer, step % 2 == 0 ? 0x90 : 0x80, UInt8(40 + step / 2 % 40), 100)
                usleep(200)
            }
            playing.fulfill()
        }
        Thread.detachNewThread {
            let pointer = OpaquePointer(bitPattern: engine)!
            var left = [Float](repeating: 0, count: 128)
            var right = left
            for _ in 0..<2000 {
                rp_engine_render(pointer, &left, &right, 128)
                XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 1 })
                usleep(300)
            }
            playing.fulfill()
        }
        for step in 0..<40 {
            XCTAssertTrue(load(step % 2 == 0 ? other : directory.appendingPathComponent("sine.sfz").path))
            usleep(10_000)
        }
        wait(for: [playing], timeout: 20)
    }
}
