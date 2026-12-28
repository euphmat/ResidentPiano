import Foundation
@testable import ResidentPianoCore
import XCTest

// Linux の Foundation は、URLProtocol で作った偽サーバーからのダウンロードに対応していない。
#if os(macOS)

/// 手元の偽サーバーを相手に、取得・検査・再試行・再開を確かめる。
final class DownloaderTests: XCTestCase {
    private var directory: URL!
    private var library: InstrumentLibrary!
    private var downloader: InstrumentDownloader!
    private var instrument: Instrument { library.catalog.instruments[0] }

    /// `printf 'blob 5\\0hello' | shasum` と、同じ作り方の world。
    private let files = [
        (path: "piano.sfz", body: "hello", sha1: "b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0"),
        (path: "Samples/C#4 v1.wav", body: "world", sha1: "04fea06420ca60892f73becee3614f6d023a4b7f"),
    ]

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let catalog = directory.appendingPathComponent("Catalog")
        try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
        try """
        {"sources": {"s": {"repo": "a/b", "commit": "c0ffee", "credit": "", "license": ""}},
         "instruments": [{"id": "piano", "name": "", "detail": "", "category": "", "icon": "", "source": "s", "sfz": "piano.sfz",
                          "low": 21, "high": 108, "playLow": 9, "playHigh": 120, "gainDb": 0, "bytes": 10, "files": 2}]}
        """.write(to: catalog.appendingPathComponent("catalog.json"), atomically: true, encoding: .utf8)
        try files.map { "\($0.body.utf8.count)\t\($0.sha1)\t\($0.path)\n" }.joined()
            .write(to: catalog.appendingPathComponent("piano.tsv"), atomically: true, encoding: .utf8)
        library = try InstrumentLibrary(catalogDirectory: catalog, root: directory.appendingPathComponent("Instruments"))

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        downloader = InstrumentDownloader(
            library: library, host: URL(string: "https://fake.test")!, session: URLSession(configuration: configuration))
        FakeServer.reset(Dictionary(uniqueKeysWithValues: files.map { ("/a/b/c0ffee/\($0.path)", Data($0.body.utf8)) }))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testInstallsEveryFileAndReportsProgress() async throws {
        let progress = Recorder()
        try await downloader.install(instrument) { progress.append($0) }
        XCTAssertTrue(library.isInstalled(instrument))
        for file in files {
            let url = library.directory(of: instrument).appendingPathComponent(file.path)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), file.body)
        }
        XCTAssertEqual(progress.values.first, 0)
        XCTAssertEqual(progress.values.last, 1)
    }

    func testWaitsAndRetriesWhenTheServerIsBusy() async throws {
        FakeServer.failures = [429, 503, 429]
        try await downloader.install(instrument) { _ in }
        XCTAssertTrue(library.isInstalled(instrument))
        XCTAssertEqual(FakeServer.requests.count, files.count + 3)
    }

    func testGivesUpOnMissingFileAndResumesLater() async throws {
        let sample = "/a/b/c0ffee/Samples/C#4 v1.wav"
        let body = FakeServer.contents.removeValue(forKey: sample)
        do {
            try await downloader.install(instrument) { _ in }
            XCTFail("ない音源を、取得できたことにしてはいけない")
        } catch DownloadError.badStatus(let code) {
            XCTAssertEqual(code, 404)
        }
        XCTAssertFalse(library.isInstalled(instrument))

        // 先に取れていたファイルは取り直さない。
        try FileManager.default.createDirectory(at: library.directory(of: instrument), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: library.sfzURL(of: instrument))
        FakeServer.reset([sample: body!])
        try await downloader.install(instrument) { _ in }
        XCTAssertTrue(library.isInstalled(instrument))
        XCTAssertEqual(FakeServer.requests, [sample])
    }

    func testDownloadsAgainWhenTheContentIsCorrupted() async throws {
        FakeServer.corruptions = 1
        try await downloader.install(instrument) { _ in }
        for file in files {
            let url = library.directory(of: instrument).appendingPathComponent(file.path)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), file.body)
        }
        XCTAssertEqual(FakeServer.requests.count, files.count + 1)
    }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Double] = []
    var values: [Double] { lock.withLock { recorded } }
    func append(_ value: Double) { lock.withLock { recorded.append(value) } }
}

private final class FakeServer: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) static var contents: [String: Data] = [:]
    /// 先に届いた要求から順に、このステータスで断る。
    nonisolated(unsafe) static var failures: [Int] = []
    /// 先に届いた要求から、この数だけ同じ長さの壊れた中身を返す。
    nonisolated(unsafe) static var corruptions = 0
    nonisolated(unsafe) static var requests: [String] = []

    static func reset(_ contents: [String: Data]) {
        lock.withLock {
            self.contents = contents
            failures = []
            corruptions = 0
            requests = []
        }
    }

    private static func answer(_ path: String) -> (status: Int, body: Data) {
        lock.withLock {
            requests.append(path)
            if !failures.isEmpty { return (failures.removeFirst(), Data()) }
            guard let body = contents[path] else { return (404, Data()) }
            if corruptions > 0 {
                corruptions -= 1
                return (200, Data(repeating: 0, count: body.count))
            }
            return (200, body)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let (status, body) = Self.answer(url.path)
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Retry-After": "0", "Content-Length": "\(body.count)"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

#endif
