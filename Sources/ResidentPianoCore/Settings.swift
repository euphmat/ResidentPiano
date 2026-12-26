import Foundation

/// 利用者の設定。UserDefaults に保存する。
public final class Settings {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.volume: 0.9,
            Key.idleSeconds: 60.0,
            Key.bufferFrames: 128,
        ])
    }

    private enum Key {
        static let instrument = "instrument"
        static let volume = "volume"
        static let paused = "paused"
        static let shortcuts = "shortcuts"
        static let idleSeconds = "idleSeconds"
        static let bufferFrames = "bufferFrames"
        static let didOfferFirstDownload = "didOfferFirstDownload"
        static let unfinishedDownloads = "unfinishedDownloads"
    }

    public var instrumentID: String? {
        get { defaults.string(forKey: Key.instrument) }
        set { defaults.set(newValue, forKey: Key.instrument) }
    }

    public var volume: Double {
        get { min(1, max(0, defaults.double(forKey: Key.volume))) }
        set { defaults.set(min(1, max(0, newValue)), forKey: Key.volume) }
    }

    public var isPaused: Bool {
        get { defaults.bool(forKey: Key.paused) }
        set { defaults.set(newValue, forKey: Key.paused) }
    }

    /// 無音がこの秒数続いたら、音声出力を止めて電力を使わないようにする。
    public var idleSeconds: Double { max(5, defaults.double(forKey: Key.idleSeconds)) }

    /// 1 回に描画するフレーム数。小さいほど遅延が減り、電力が増える。
    public var bufferFrames: UInt32 { UInt32(min(1024, max(32, defaults.integer(forKey: Key.bufferFrames)))) }

    public var didOfferFirstDownload: Bool {
        get { defaults.bool(forKey: Key.didOfferFirstDownload) }
        set { defaults.set(newValue, forKey: Key.didOfferFirstDownload) }
    }

    /// 頼まれたのに、まだ取り終えていない楽器の id。頼まれた順。
    public var unfinishedDownloads: [String] {
        get { defaults.stringArray(forKey: Key.unfinishedDownloads) ?? [] }
        set { defaults.set(newValue, forKey: Key.unfinishedDownloads) }
    }

    public var shortcuts: ShortcutMap {
        get { defaults.data(forKey: Key.shortcuts).flatMap(ShortcutMap.init(encoded:)) ?? ShortcutMap() }
        set { defaults.set(newValue.encoded(), forKey: Key.shortcuts) }
    }
}
