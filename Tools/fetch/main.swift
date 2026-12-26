// 音源をコマンドラインから取る。テストや、先に音源を用意しておきたいときに使う。
//
// 使い方: rp-fetch <保存先> <楽器の id>...

import Foundation
import ResidentPianoCore

let arguments = Array(CommandLine.arguments.dropFirst())
let catalog = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Sources/ResidentPiano/Resources/Catalog").standardizedFileURL
guard arguments.count >= 2 else {
    print("使い方: rp-fetch <保存先> <楽器の id>...")
    exit(2)
}

let library = try InstrumentLibrary(catalogDirectory: catalog, root: URL(fileURLWithPath: arguments[0]))
let downloader = InstrumentDownloader(library: library)
for id in arguments.dropFirst() {
    guard let instrument = library.instrument(id: id) else {
        print("楽器 \(id) はカタログにありません")
        exit(1)
    }
    try await downloader.install(instrument) { _ in }
    print("\(instrument.name): \(library.sfzURL(of: instrument).path)")
}
