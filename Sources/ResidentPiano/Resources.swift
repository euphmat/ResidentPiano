import AppKit

/// 同梱ファイルの場所。アプリでは Contents/Resources、`swift run` では SwiftPM のバンドルを使う。
enum Resources {
    static let root: URL = {
        if let bundled = Bundle.main.resourceURL,
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("Catalog/catalog.json").path) {
            return bundled
        }
        return Bundle.module.resourceURL ?? Bundle.module.bundleURL
    }()

    static var catalog: URL { root.appendingPathComponent("Catalog", isDirectory: true) }

    static func icon(_ name: String) -> NSImage? {
        NSImage(contentsOf: root.appendingPathComponent("Icons/\(name).png"))
    }
}
