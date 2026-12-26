import Foundation

/// CoreMIDI から届く Universal MIDI Packet を、MIDI 1.0 のチャンネルメッセージに分ける。
public enum UniversalMidi {
    /// メッセージ種別ごとの長さ（32 ビット語の数）。
    static func wordCount(ofType type: UInt32) -> Int {
        switch type {
        case 0x0, 0x1, 0x2, 0x6, 0x7: return 1
        case 0x3, 0x4, 0x8, 0x9, 0xA: return 2
        case 0xB, 0xC: return 3
        default: return 4
        }
    }

    /// 受信スレッドで呼ぶので、メモリを確保しない。
    @inlinable
    public static func forEachChannelMessage<Words: Sequence>(
        in words: Words, _ body: (_ status: UInt8, _ data1: UInt8, _ data2: UInt8) -> Void
    ) where Words.Element == UInt32 {
        var skip = 0
        for word in words {
            if skip > 0 {
                skip -= 1
                continue
            }
            let type = word >> 28
            skip = remainingWords(ofType: type)
            guard type == 0x2 else { continue }
            body(UInt8((word >> 16) & 0xFF), UInt8((word >> 8) & 0x7F), UInt8(word & 0x7F))
        }
    }

    @usableFromInline
    static func remainingWords(ofType type: UInt32) -> Int {
        wordCount(ofType: type) - 1
    }
}

/// MIDI の入力ポート 1 つの素性。
public struct MidiPort: Hashable, Sendable {
    public var id: Int32
    public var name: String
    public var deviceName: String
    public var driver: String
    public var isOffline: Bool
    public var isVirtual: Bool

    public init(id: Int32, name: String, deviceName: String, driver: String, isOffline: Bool, isVirtual: Bool) {
        self.id = id
        self.name = name
        self.deviceName = deviceName
        self.driver = driver
        self.isOffline = isOffline
        self.isVirtual = isVirtual
    }

    /// 画面に出す名前。
    public var displayName: String { deviceName.isEmpty ? name : deviceName }
}

/// どのポートの演奏を鳴らすかを決める。
public enum MidiPortPolicy {
    /// Arturia の鍵盤は、鍵盤のほかに DAW 操作用のポートも持つ。
    /// そちらはボタンやフェーダーをノートとして送ってくるので、鳴らしてはいけない。
    static let controlPortWords: Set<String> = ["DAW", "MCU", "HUI", "ALV", "THRU"]

    /// 鍵盤がなくても常に存在する、macOS 自身のポート。
    static let systemDrivers: Set<String> = [
        "com.apple.AppleMIDIIACDriver",
        "com.apple.AppleMIDIRTPDriver", // ネットワーク MIDI の、以前の macOS での名前
        "com.apple.AppleMIDINetworkDriver",
    ]

    public static func isPlayable(_ port: MidiPort, allowVirtual: Bool = false) -> Bool {
        if port.isOffline || systemDrivers.contains(port.driver) { return false }
        if port.isVirtual && !allowVirtual { return false }
        let words = port.name.uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return controlPortWords.isDisjoint(with: words)
    }
}
