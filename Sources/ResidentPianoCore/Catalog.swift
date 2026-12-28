import Foundation

/// 選べる楽器の一覧。アプリに同梱した catalog.json を読む。
public struct Catalog: Decodable, Sendable {
    public struct Source: Decodable, Sendable {
        public let repo: String
        public let commit: String
        public let credit: String
        public let license: String
    }

    public let sources: [String: Source]
    public let instruments: [Instrument]

    public static func load(from directory: URL) throws -> Catalog {
        let data = try Data(contentsOf: directory.appendingPathComponent("catalog.json"))
        return try JSONDecoder().decode(Catalog.self, from: data)
    }
}

public struct Instrument: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let category: String
    public let icon: String
    public let source: String
    /// 楽器のフォルダから見た SFZ の場所。
    public let sfz: String
    /// SFZ をアプリに同梱しているか。true なら、ダウンロードしたファイルの隣へ書き出す。
    public let overlay: Bool?
    /// 元の音源に音がある鍵盤の範囲（MIDI ノート番号）。
    public let low: Int
    public let high: Int
    /// 音がない鍵盤を補った SFZ（<id>.wide.sfz）を、元の SFZ の代わりに読むか。
    public let wide: Bool?
    /// エンジンが鳴らせる鍵盤の範囲。外の鍵盤は、オクターブ単位でずらして鳴らす。
    public let playLow: Int
    public let playHigh: Int
    public let gainDb: Float
    public let bytes: Int64
    public let files: Int
}

/// ダウンロードするファイル 1 つ。`<大きさ>\t<git の blob SHA-1>\t<パス>` の行から作る。
public struct ManifestEntry: Hashable, Sendable {
    public let bytes: Int64
    public let sha1: String
    public let path: String

    public init?(line: Substring) {
        let fields = line.split(separator: "\t", maxSplits: 2)
        guard fields.count == 3, let bytes = Int64(fields[0]), fields[1].count == 40 else { return nil }
        let path = String(fields[2])
        // 楽器のフォルダの外へは書き込ませない。
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { return nil }
        self.bytes = bytes
        self.sha1 = String(fields[1])
        self.path = path
    }

    public static func parse(_ text: String) -> [ManifestEntry] {
        text.split(separator: "\n").compactMap(ManifestEntry.init(line:))
    }

    /// 音源の取得元。テストでは RESIDENTPIANO_SOURCE_HOST に file:// の URL を渡し、
    /// GitHub の代わりに、その下の <リポジトリ>/<コミット>/ に置いたファイルを使う。
    public static let defaultHost = ProcessInfo.processInfo.environment["RESIDENTPIANO_SOURCE_HOST"].flatMap(URL.init(string:))
        ?? URL(string: "https://raw.githubusercontent.com")!

    public func remoteURL(in source: Catalog.Source, host: URL = defaultHost) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "+;")
        guard let escaped = path.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let base = host.absoluteString.hasSuffix("/") ? String(host.absoluteString.dropLast()) : host.absoluteString
        return URL(string: "\(base)/\(source.repo)/\(source.commit)/\(escaped)")
    }
}
