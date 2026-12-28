import Foundation
@testable import ResidentPianoCore
import XCTest

final class MidiTests: XCTestCase {
    private func messages(_ words: [UInt32]) -> [[UInt8]] {
        var result: [[UInt8]] = []
        UniversalMidi.forEachChannelMessage(in: words) { result.append([$0, $1, $2]) }
        return result
    }

    func testReadsChannelMessages() {
        XCTAssertEqual(messages([0x2090_3C64, 0x2080_3C00, 0x20B0_407F]), [[0x90, 60, 100], [0x80, 60, 0], [0xB0, 64, 127]])
    }

    func testSkipsSysExAndClock() {
        // SysEx（2 語）の後半が 0x2 で始まっていても、演奏として読まない。
        XCTAssertEqual(messages([0x3016_0020, 0x2090_3C64, 0x10F8_0000, 0x2091_3E50]), [[0x91, 62, 80]])
    }

    private func port(_ name: String, driver: String = "com.apple.AppleMIDIUSBDriver", offline: Bool = false, virtual: Bool = false) -> MidiPort {
        MidiPort(id: 1, name: name, deviceName: "", driver: driver, isOffline: offline, isVirtual: virtual)
    }

    func testPlaysOnlyTheKeyboardPortOfArturiaDevices() {
        for name in ["Minilab3 MIDI", "KeyLab Essential mk3 MIDI", "Arturia KeyStep 37", "KeyLab mkII 61 MIDI", "Arturia MiniLab mkII"] {
            XCTAssertTrue(MidiPortPolicy.isPlayable(port(name)), name)
        }
        for name in ["Minilab3 MCU", "Minilab3 ALV", "Minilab3 DIN THRU", "KeyLab Essential mk3 MCU/HUI", "KeyLab mkII 61 DAW"] {
            XCTAssertFalse(MidiPortPolicy.isPlayable(port(name)), name)
        }
    }

    func testIgnoresOfflineSystemAndVirtualPorts() {
        XCTAssertFalse(MidiPortPolicy.isPlayable(port("Minilab3 MIDI", offline: true)))
        XCTAssertFalse(MidiPortPolicy.isPlayable(port("Bus 1", driver: "com.apple.AppleMIDIIACDriver")))
        XCTAssertFalse(MidiPortPolicy.isPlayable(port("Session 1", driver: "com.apple.AppleMIDIRTPDriver")))
        XCTAssertFalse(MidiPortPolicy.isPlayable(port("ネットワーク", driver: "com.apple.AppleMIDINetworkDriver")))
        XCTAssertFalse(MidiPortPolicy.isPlayable(port("Synth Out", driver: "", virtual: true)))
        XCTAssertTrue(MidiPortPolicy.isPlayable(port("Synth Out", driver: "", virtual: true), allowVirtual: true))
    }
}

final class ShortcutTests: XCTestCase {
    func testDefaultsAreUniqueAndUsable() {
        let combos = ShortcutMap().pairs.map(\.combo)
        XCTAssertEqual(combos.count, ShortcutAction.all.count)
        XCTAssertEqual(Set(combos).count, combos.count)
        XCTAssertTrue(combos.allSatisfy(\.isUsable))
        XCTAssertEqual(ShortcutMap()[.nextInstrument]?.label, "⌃⌥⌘N")
    }

    func testReassigningTakesTheKeyFromTheOldAction() {
        var map = ShortcutMap()
        let combo = map[.previousInstrument]
        map[.nextInstrument] = combo
        XCTAssertEqual(map[.nextInstrument], combo)
        XCTAssertNil(map[.previousInstrument])
    }

    func testShortcutsSavedBeforeTheArrowKeysGetThem() throws {
        // 最初の版が保存した形。↑↓ は音量に、← は利用者が「今の楽器を表示」に使っていた。
        let old = """
        {"next": {"keyCode": 45, "modifiers": 7}, "volumeUp": {"keyCode": 126, "modifiers": 7},
         "volumeDown": {"keyCode": 125, "modifiers": 7}, "show": {"keyCode": 123, "modifiers": 7}}
        """
        let map = try XCTUnwrap(ShortcutMap(encoded: Data(old.utf8)))
        XCTAssertEqual(map[.moveUp]?.label, "⌃⌥⌘↑")
        XCTAssertEqual(map[.moveDown]?.label, "⌃⌥⌘↓")
        XCTAssertEqual(map[.moveRight]?.label, "⌃⌥⌘→")
        XCTAssertNil(map[.moveLeft], "利用者が決めたキーは奪わない")
        XCTAssertEqual(map[.showInstrument]?.label, "⌃⌥⌘←")
        XCTAssertEqual(map[.nextInstrument]?.label, "⌃⌥⌘N")
        XCTAssertNil(map[.togglePause], "外してあった割り当ては戻さない")
    }

    func testRoundTripKeepsRemovedShortcutsRemoved() throws {
        var map = ShortcutMap()
        map[.togglePause] = nil
        map[.moveUp] = nil
        map[.selectInstrument(3)] = KeyCombo(keyCode: 99, modifiers: [.command, .shift])
        let restored = try XCTUnwrap(ShortcutMap(encoded: map.encoded()))
        XCTAssertEqual(restored, map)
    }
}

final class InstrumentGridTests: XCTestCase {
    /// 分類ごとの楽器の数から、id が「行-何番目」の楽器を並べた表を作る。
    private func grid(_ counts: Int...) throws -> InstrumentGrid {
        let instruments = try counts.enumerated().flatMap { category, count in
            try (0..<count).map { index in
                try JSONDecoder().decode(Instrument.self, from: Data("""
                {"id": "\(category)-\(index)", "name": "", "detail": "", "category": "\(category)", "icon": "", "source": "",
                 "sfz": "", "low": 0, "high": 127, "playLow": 0, "playHigh": 127, "gainDb": 0, "bytes": 0, "files": 0}
                """.utf8))
            }
        }
        return InstrumentGrid(instruments)
    }

    private func move(_ grid: InstrumentGrid, _ id: String?, _ direction: InstrumentGrid.Direction, column: Int? = nil) -> String? {
        grid.move(from: id, direction, column: column).map { grid[$0].id }
    }

    func testRowsFollowCategoriesAndWrapLongOnes() throws {
        XCTAssertEqual(try grid(2, 10, 1).rows.map(\.count), [2, 8, 2, 1])
        XCTAssertEqual(try grid().rows.count, 0)
    }

    func testLeftAndRightVisitEveryInstrument() throws {
        let grid = try grid(2, 10, 1)
        var id: String? = "0-0"
        var visited: [String?] = []
        for _ in 0..<13 {
            visited.append(id)
            id = move(grid, id, .right)
        }
        XCTAssertEqual(id, "0-0", "最後まで行くと先頭へ戻る")
        XCTAssertEqual(visited, grid.rows.joined().map(\.id))
        XCTAssertEqual(move(grid, "0-0", .left), "2-0")
        XCTAssertEqual(move(grid, "1-0", .left), "0-1")
        XCTAssertEqual(move(try self.grid(3), "0-0", .left), "0-2", "1 行しかなくても回る")
    }

    func testUpAndDownKeepTheColumnWherePossible() throws {
        let grid = try grid(4, 2, 5)
        XCTAssertEqual(move(grid, "0-1", .down), "1-1")
        XCTAssertEqual(move(grid, "0-3", .down), "1-1", "短い行では、いちばん右に止まる")
        XCTAssertEqual(move(grid, "1-1", .down, column: 3), "2-3", "通り過ぎたら、もとの列へ戻る")
        XCTAssertEqual(move(grid, "2-4", .down), "0-3")
        XCTAssertEqual(move(grid, "0-0", .up), "2-0")
    }

    func testStartsFromTheTopWhenTheInstrumentIsGone() throws {
        XCTAssertEqual(move(try grid(2, 2), "消えた楽器", .down), "0-0")
        XCTAssertEqual(move(try grid(2, 2), nil, .right), "0-0")
        XCTAssertNil(move(try grid(), nil, .right))
        XCTAssertEqual(move(try grid(1), "0-0", .up), "0-0")
    }

    func testVisibleRowsStayInsideTheGridAroundTheSelection() throws {
        let grid = try grid(1, 1, 1, 1, 1, 1, 1)
        XCTAssertEqual(grid.visibleRows(around: 0, limit: 5), 0..<5)
        XCTAssertEqual(grid.visibleRows(around: 3, limit: 5), 1..<6)
        XCTAssertEqual(grid.visibleRows(around: 6, limit: 5), 2..<7)
        XCTAssertEqual(grid.visibleRows(around: 2, limit: 9), 0..<7)
    }
}

final class LibraryTests: XCTestCase {
    private var root: URL!
    private var library: InstrumentLibrary!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let catalog = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/ResidentPiano/Resources/Catalog").standardizedFileURL
        library = try InstrumentLibrary(catalogDirectory: catalog, root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testShippedCatalogIsConsistent() throws {
        XCTAssertGreaterThanOrEqual(library.catalog.instruments.count, 80)
        XCTAssertEqual(Set(library.catalog.instruments.map(\.id)).count, library.catalog.instruments.count)
        for instrument in library.catalog.instruments {
            let source = try XCTUnwrap(library.catalog.sources[instrument.source], instrument.id)
            XCTAssertEqual(source.commit.count, 40)
            let entries = try library.manifest(of: instrument)
            XCTAssertEqual(entries.count, instrument.files, instrument.id)
            XCTAssertEqual(entries.reduce(0) { $0 + $1.bytes }, instrument.bytes, instrument.id)
            XCTAssertTrue(entries.allSatisfy { $0.remoteURL(in: source) != nil }, instrument.id)
            // 空のファイルとして記録されていると、取得したものが壊れていると判断して、いつまでもそろわない。
            XCTAssertTrue(entries.allSatisfy { $0.bytes > 0 }, instrument.id)
            // 1 オクターブより広くないと、折り返しても音のない鍵盤が残る。
            XCTAssertGreaterThanOrEqual(instrument.playHigh - instrument.playLow, 11, instrument.id)
            XCTAssertLessThanOrEqual(instrument.playLow, instrument.low, instrument.id)
            XCTAssertGreaterThanOrEqual(instrument.playHigh, instrument.high, instrument.id)
            if let wide = library.wideSFZURL(of: instrument) {
                XCTAssertTrue(FileManager.default.fileExists(atPath: wide.path), instrument.id)
            }
            if instrument.overlay == true {
                XCTAssertTrue(FileManager.default.fileExists(atPath: library.catalogDirectory.appendingPathComponent(instrument.sfz).path))
            } else {
                XCTAssertTrue(entries.contains { $0.path == instrument.sfz }, instrument.id)
            }
            let icon = library.catalogDirectory.appendingPathComponent("../Icons/\(instrument.icon).png")
            XCTAssertTrue(FileManager.default.fileExists(atPath: icon.path), instrument.icon)
        }
    }

    func testSharpsAndSpacesAreEscapedInURLs() throws {
        let entry = try XCTUnwrap(ManifestEntry(line: "1\t\(String(repeating: "a", count: 40))\tGrand Piano, B/A#0 v1+2.wav"))
        let source = try XCTUnwrap(library.catalog.sources["vcsl"])
        let url = try XCTUnwrap(entry.remoteURL(in: source)).absoluteString
        XCTAssertTrue(url.hasSuffix("/Grand%20Piano,%20B/A%230%20v1%2B2.wav"), url)
    }

    func testManifestRejectsPathsOutsideTheInstrument() {
        let sha = String(repeating: "a", count: 40)
        XCTAssertNil(ManifestEntry(line: "1\t\(sha)\t../evil"))
        XCTAssertNil(ManifestEntry(line: "1\t\(sha)\t/etc/passwd"))
        XCTAssertNil(ManifestEntry(line: "x\t\(sha)\ta.wav"))
    }

    func testInstalledOnlyAfterFinishing() throws {
        let strings = try XCTUnwrap(library.instrument(id: "strings"))
        try FileManager.default.createDirectory(at: library.directory(of: strings), withIntermediateDirectories: true)
        XCTAssertFalse(library.isInstalled(strings))
        try library.finishInstall(of: strings)
        XCTAssertTrue(library.isInstalled(strings))
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.sfzURL(of: strings).path))
        XCTAssertEqual(library.installed, [strings])
        try library.remove(strings)
        XCTAssertFalse(library.isInstalled(strings))
    }

    /// 本物のサーバーから小さな楽器を取る。混雑で断られることがあるので、頼んだときだけ行う。
    func testDownloadsFromGitHub() async throws {
        guard ProcessInfo.processInfo.environment["RESIDENTPIANO_NETWORK_TESTS"] == "1" else {
            throw XCTSkip("RESIDENTPIANO_NETWORK_TESTS=1 のときだけ実行する")
        }
        let guitar = try XCTUnwrap(library.instrument(id: "classical-guitar"))
        try await InstrumentDownloader(library: library).install(guitar) { _ in }
        XCTAssertTrue(library.isInstalled(guitar))
    }
}
