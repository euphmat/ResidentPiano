import Foundation

/// ショートカットキーで行える操作。
public enum ShortcutAction: Hashable, Codable, Sendable {
    case nextInstrument
    case previousInstrument
    case showInstrument
    case togglePause
    case volumeUp
    case volumeDown
    /// 使える楽器の n 番目（1〜9）。
    case selectInstrument(Int)

    public static let all: [ShortcutAction] =
        [.nextInstrument, .previousInstrument, .showInstrument, .togglePause, .volumeUp, .volumeDown]
        + (1...9).map(ShortcutAction.selectInstrument)

    public var title: String {
        switch self {
        case .nextInstrument: return "次の楽器"
        case .previousInstrument: return "前の楽器"
        case .showInstrument: return "今の楽器を表示"
        case .togglePause: return "一時停止 / 再開"
        case .volumeUp: return "音量を上げる"
        case .volumeDown: return "音量を下げる"
        case .selectInstrument(let number): return "\(number) 番目の楽器"
        }
    }

    /// 設定に保存するときの名前。
    var key: String {
        switch self {
        case .nextInstrument: return "next"
        case .previousInstrument: return "previous"
        case .showInstrument: return "show"
        case .togglePause: return "pause"
        case .volumeUp: return "volumeUp"
        case .volumeDown: return "volumeDown"
        case .selectInstrument(let number): return "select\(number)"
        }
    }
}

public struct KeyModifiers: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let command = KeyModifiers(rawValue: 1)
    public static let option = KeyModifiers(rawValue: 2)
    public static let control = KeyModifiers(rawValue: 4)
    public static let shift = KeyModifiers(rawValue: 8)
}

public struct KeyCombo: Hashable, Codable, Sendable {
    /// macOS の仮想キーコード。キーの刻印ではなく位置を表す。
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// 他の入力を奪わないよう、⌘・⌥・⌃ のどれかを必ず求める。
    public var isUsable: Bool { !modifiers.isDisjoint(with: [.command, .option, .control]) }

    public var label: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (Self.keyNames[keyCode] ?? "キー\(keyCode)")
    }

    static let keyNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N",
        46: "M", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        43: ",", 47: ".", 44: "/", 41: ";", 27: "-", 36: "↩", 48: "⇥", 49: "スペース", 51: "⌫", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑", 116: "⇞", 121: "⇟", 115: "↖", 119: "↘", 117: "⌦",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]
}

/// 操作とキーの対応。キーが重なったら、後から決めた方だけを残す。
public struct ShortcutMap: Equatable, Sendable {
    private var combos: [ShortcutAction: KeyCombo]

    public init(_ combos: [ShortcutAction: KeyCombo] = ShortcutMap.defaultCombos) {
        self.combos = combos
    }

    public static let defaultCombos: [ShortcutAction: KeyCombo] = {
        let modifiers: KeyModifiers = [.control, .option, .command]
        var result: [ShortcutAction: KeyCombo] = [
            .nextInstrument: KeyCombo(keyCode: 45, modifiers: modifiers), // N
            .previousInstrument: KeyCombo(keyCode: 35, modifiers: modifiers), // P
            .showInstrument: KeyCombo(keyCode: 34, modifiers: modifiers), // I
            .togglePause: KeyCombo(keyCode: 46, modifiers: modifiers), // M
            .volumeUp: KeyCombo(keyCode: 126, modifiers: modifiers), // ↑
            .volumeDown: KeyCombo(keyCode: 125, modifiers: modifiers), // ↓
        ]
        let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        for (index, keyCode) in digits.enumerated() {
            result[.selectInstrument(index + 1)] = KeyCombo(keyCode: keyCode, modifiers: modifiers)
        }
        return result
    }()

    public subscript(action: ShortcutAction) -> KeyCombo? {
        get { combos[action] }
        set {
            if let newValue {
                for (other, combo) in combos where combo == newValue { combos[other] = nil }
            }
            combos[action] = newValue
        }
    }

    public var pairs: [(action: ShortcutAction, combo: KeyCombo)] {
        ShortcutAction.all.compactMap { action in combos[action].map { (action, $0) } }
    }

    // MARK: 保存

    public func encoded() -> Data {
        let table = Dictionary(uniqueKeysWithValues: combos.map { ($0.key.key, $0.value) })
        return (try? JSONEncoder().encode(table)) ?? Data()
    }

    public init?(encoded: Data) {
        guard let table = try? JSONDecoder().decode([String: KeyCombo].self, from: encoded) else { return nil }
        var combos: [ShortcutAction: KeyCombo] = [:]
        for action in ShortcutAction.all { combos[action] = table[action.key] }
        self.combos = combos
    }
}
