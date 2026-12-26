import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

public enum DownloadError: LocalizedError {
    case badURL(String)
    case badStatus(Int)
    case tooManyRequests
    case corrupted(String)
    case notEnoughSpace(needed: Int64)

    public var errorDescription: String? {
        switch self {
        case .badURL(let path): return "ファイルの場所が正しくありません: \(path)"
        case .badStatus(let code): return "サーバーがエラーを返しました（HTTP \(code)）"
        case .tooManyRequests: return "GitHub が混み合っています。しばらくしてから「再試行」を押すと、続きから取得します"
        case .corrupted(let path): return "ダウンロードしたファイルが壊れています: \(path)"
        case .notEnoughSpace(let needed):
            return "ディスクの空きが足りません。\(ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)) 必要です"
        }
    }
}

/// 楽器の音源を GitHub から取ってくる。途中でやめても、次は残りのファイルから続ける。
public struct InstrumentDownloader: Sendable {
    static let parallelDownloads = 6
    /// 混雑で断られたときも含め、待ち時間を倍にしながら合計 4 分ほど粘る。
    static let attempts = 8
    static let longestDelay = 60.0

    let library: InstrumentLibrary
    let host: URL
    let session: URLSession

    public init(library: InstrumentLibrary, host: URL = ManifestEntry.defaultHost, session: URLSession? = nil) {
        self.library = library
        self.host = host
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpMaximumConnectionsPerHost = Self.parallelDownloads
            configuration.timeoutIntervalForRequest = 60
            configuration.urlCache = nil
            self.session = URLSession(configuration: configuration)
        }
    }

    /// progress には、終わったバイト数の割合（0〜1）が届く。
    public func install(_ instrument: Instrument, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let source = library.catalog.sources[instrument.source] else { throw DownloadError.badURL(instrument.source) }
        let directory = library.directory(of: instrument)
        let entries = try library.manifest(of: instrument)
        let total = max(1, entries.reduce(0) { $0 + $1.bytes })

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let missing = entries.filter { !Self.hasFile($0, in: directory) }
        let needed = missing.reduce(0) { $0 + $1.bytes }
        try Self.checkSpace(at: directory, needed: needed)

        var done = total - needed
        progress(Double(done) / Double(total))
        try await withThrowingTaskGroup(of: Int64.self) { group in
            var waiting = missing.makeIterator()
            for _ in 0..<Self.parallelDownloads {
                guard let entry = waiting.next() else { break }
                group.addTask { try await fetch(entry, from: source, into: directory) }
            }
            while let bytes = try await group.next() {
                done += bytes
                progress(Double(done) / Double(total))
                if let entry = waiting.next() {
                    group.addTask { try await fetch(entry, from: source, into: directory) }
                }
            }
        }
        try library.finishInstall(of: instrument)
    }

    private func fetch(_ entry: ManifestEntry, from source: Catalog.Source, into directory: URL) async throws -> Int64 {
        guard let url = entry.remoteURL(in: source, host: host) else { throw DownloadError.badURL(entry.path) }
        var delay = 1.0
        for _ in 1..<Self.attempts {
            do {
                try await fetchOnce(entry, from: url, into: directory)
                return entry.bytes
            } catch let error as RetryableError {
                try await Task.sleep(nanoseconds: UInt64((error.retryAfter ?? delay) * 1_000_000_000))
                delay = min(delay * 2, Self.longestDelay)
            }
        }
        do {
            try await fetchOnce(entry, from: url, into: directory)
            return entry.bytes
        } catch let error as RetryableError {
            throw error.underlying
        }
    }

    private struct RetryableError: Error {
        let underlying: Error
        var retryAfter: Double?
    }

    private func fetchOnce(_ entry: ManifestEntry, from url: URL, into directory: URL) async throws {
        let temporary: URL
        let response: URLResponse
        if url.isFileURL {
            try save(Data(contentsOf: url), as: entry, into: directory)
            return
        }
        do {
            (temporary, response) = try await session.download(from: url)
        } catch let error as URLError where error.code != .cancelled {
            throw RetryableError(underlying: error)
        }
        defer { try? FileManager.default.removeItem(at: temporary) }

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let error: DownloadError = http.statusCode == 429 ? .tooManyRequests : .badStatus(http.statusCode)
            guard http.statusCode == 429 || http.statusCode >= 500 else { throw error }
            let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            throw RetryableError(underlying: error, retryAfter: seconds.map { min($0, Self.longestDelay) })
        }
        do {
            try save(Data(contentsOf: temporary), as: entry, into: directory)
        } catch DownloadError.corrupted(let path) {
            throw RetryableError(underlying: DownloadError.corrupted(path))
        }
    }

    /// 中身を確かめてから、途中の状態が見えないように書き込む。
    private func save(_ data: Data, as entry: ManifestEntry, into directory: URL) throws {
        guard Int64(data.count) == entry.bytes, Self.blobSHA1(of: data).map({ $0 == entry.sha1 }) ?? true else {
            throw DownloadError.corrupted(entry.path)
        }
        let destination = directory.appendingPathComponent(entry.path)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
    }

    /// 検査済みのファイルだけを移してくるので、大きさが合っていれば取得済みとみなせる。
    static func hasFile(_ entry: ManifestEntry, in directory: URL) -> Bool {
        let path = directory.appendingPathComponent(entry.path).path
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.size] as? NSNumber)?.int64Value == entry.bytes
    }

    static func checkSpace(at directory: URL, needed: Int64) throws {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: directory.path)
        guard let free = (attributes?[.systemFreeSize] as? NSNumber)?.int64Value else { return }
        if free < needed + 500_000_000 { throw DownloadError.notEnoughSpace(needed: needed) }
    }

    /// git と同じ方法で SHA-1 を計算する。計算できない環境では nil。
    static func blobSHA1(of data: Data) -> String? {
        #if canImport(CryptoKit)
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\0".utf8))
        hash.update(data: data)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        return nil
        #endif
    }
}
