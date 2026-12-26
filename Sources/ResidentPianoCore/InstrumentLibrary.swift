import Foundation

/// 楽器の音源をディスクのどこに置くかと、そろっているかどうかを受け持つ。
public struct InstrumentLibrary: Sendable {
    public let catalog: Catalog
    public let catalogDirectory: URL
    public let root: URL

    public init(catalogDirectory: URL, root: URL) throws {
        self.catalog = try Catalog.load(from: catalogDirectory)
        self.catalogDirectory = catalogDirectory
        self.root = root
    }

    public static var defaultRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return support.appendingPathComponent("ResidentPiano/Instruments", isDirectory: true)
    }

    public func directory(of instrument: Instrument) -> URL {
        root.appendingPathComponent(instrument.id, isDirectory: true)
    }

    public func sfzURL(of instrument: Instrument) -> URL {
        directory(of: instrument).appendingPathComponent(instrument.sfz)
    }

    /// ダウンロードがすべて終わったときに置く印。中身は音源のコミットで、カタログが新しくなれば取り直す。
    func markerURL(of instrument: Instrument) -> URL {
        directory(of: instrument).appendingPathComponent(".complete")
    }

    func marker(of instrument: Instrument) -> String {
        catalog.sources[instrument.source]?.commit ?? ""
    }

    public func isInstalled(_ instrument: Instrument) -> Bool {
        guard let saved = try? String(contentsOf: markerURL(of: instrument), encoding: .utf8) else { return false }
        return saved == marker(of: instrument)
    }

    public var installed: [Instrument] {
        catalog.instruments.filter(isInstalled)
    }

    public func instrument(id: String?) -> Instrument? {
        catalog.instruments.first { $0.id == id }
    }

    public func manifest(of instrument: Instrument) throws -> [ManifestEntry] {
        let url = catalogDirectory.appendingPathComponent("\(instrument.id).tsv")
        return ManifestEntry.parse(try String(contentsOf: url, encoding: .utf8))
    }

    /// 同梱の SFZ を書き出し、完了の印を付ける。
    func finishInstall(of instrument: Instrument) throws {
        if instrument.overlay == true {
            let text = try Data(contentsOf: catalogDirectory.appendingPathComponent(instrument.sfz))
            try text.write(to: sfzURL(of: instrument), options: .atomic)
        }
        try Data(marker(of: instrument).utf8).write(to: markerURL(of: instrument), options: .atomic)
    }

    public func remove(_ instrument: Instrument) throws {
        let directory = directory(of: instrument)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}

extension InstrumentLibrary {
    public enum Direction: Sendable {
        case next
        case previous
    }

    /// 使える楽器の中で、今の楽器の次（または前）を返す。端まで行ったら反対側へ回る。
    public func neighbor(of id: String?, direction: Direction, in installed: [Instrument]) -> Instrument? {
        guard !installed.isEmpty else { return nil }
        guard let index = installed.firstIndex(where: { $0.id == id }) else { return installed.first }
        let step = direction == .next ? 1 : installed.count - 1
        return installed[(index + step) % installed.count]
    }
}
