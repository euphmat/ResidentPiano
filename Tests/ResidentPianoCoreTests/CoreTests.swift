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

    func testRoundTripKeepsRemovedShortcutsRemoved() throws {
        var map = ShortcutMap()
        map[.togglePause] = nil
        map[.selectInstrument(3)] = KeyCombo(keyCode: 99, modifiers: [.command, .shift])
        let restored = try XCTUnwrap(ShortcutMap(encoded: map.encoded()))
        XCTAssertEqual(restored, map)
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
        XCTAssertGreaterThanOrEqual(library.catalog.instruments.count, 25)
        XCTAssertEqual(Set(library.catalog.instruments.map(\.id)).count, library.catalog.instruments.count)
        for instrument in library.catalog.instruments {
            let source = try XCTUnwrap(library.catalog.sources[instrument.source], instrument.id)
            XCTAssertEqual(source.commit.count, 40)
            let entries = try library.manifest(of: instrument)
            XCTAssertEqual(entries.count, instrument.files, instrument.id)
            XCTAssertEqual(entries.reduce(0) { $0 + $1.bytes }, instrument.bytes, instrument.id)
            XCTAssertTrue(entries.allSatisfy { $0.remoteURL(in: source) != nil }, instrument.id)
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

    func testCyclesThroughInstalledInstruments() {
        let installed = Array(library.catalog.instruments.prefix(3))
        XCTAssertEqual(library.neighbor(of: installed[2].id, direction: .next, in: installed), installed[0])
        XCTAssertEqual(library.neighbor(of: installed[0].id, direction: .previous, in: installed), installed[2])
        XCTAssertEqual(library.neighbor(of: "消えた楽器", direction: .next, in: installed), installed[0])
        XCTAssertNil(library.neighbor(of: nil, direction: .next, in: []))
    }

    /// 本物のサーバーから小さな楽器を取り、途中のファイルからの再開も確かめる。
    func testDownloadsAndResumes() async throws {
        guard ProcessInfo.processInfo.environment["RESIDENTPIANO_NETWORK_TESTS"] == "1" else {
            throw XCTSkip("RESIDENTPIANO_NETWORK_TESTS=1 のときだけ実行する")
        }
        let guitar = try XCTUnwrap(library.instrument(id: "classical-guitar"))
        let downloader = InstrumentDownloader(library: library)
        try await downloader.install(guitar) { _ in }
        XCTAssertTrue(library.isInstalled(guitar))

        let entries = try library.manifest(of: guitar)
        let lost = library.directory(of: guitar).appendingPathComponent(entries[3].path)
        try FileManager.default.removeItem(at: lost)
        try await downloader.install(guitar) { _ in }
        XCTAssertTrue(FileManager.default.fileExists(atPath: lost.path))
    }
}
