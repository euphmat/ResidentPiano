import AppKit
import Carbon.HIToolbox
import ResidentPianoCore

/// どのアプリを使っているときでも効くショートカットキー。
///
/// Carbon のホットキーは、アクセシビリティの許可がいらず、押されるまで何も動かない。
final class HotkeyCenter {
    private var registered: [EventHotKeyRef] = []
    private var actions: [UInt32: ShortcutAction] = [:]
    private var handler: EventHandlerRef?
    private let onAction: (ShortcutAction) -> Void

    private static let signature: OSType = 0x5250_4E4F // "RPNO"

    init(onAction: @escaping (ShortcutAction) -> Void) {
        self.onAction = onAction
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let context else { return status }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(context).takeUnretainedValue()
            if let action = center.actions[id.id] { center.onAction(action) }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        unregisterAll()
        if let handler { RemoveEventHandler(handler) }
    }

    /// 登録できなかった（他のアプリが使っているなどの）操作を返す。
    @discardableResult
    func register(_ map: ShortcutMap) -> Set<ShortcutAction> {
        unregisterAll()
        var failed: Set<ShortcutAction> = []
        for (index, pair) in map.pairs.enumerated() {
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(pair.combo.keyCode), pair.combo.modifiers.carbonFlags, id, GetApplicationEventTarget(), 0, &reference)
            if status == noErr, let reference {
                registered.append(reference)
                actions[id.id] = pair.action
            } else {
                failed.insert(pair.action)
            }
        }
        return failed
    }

    func unregisterAll() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        actions = [:]
    }
}

extension KeyModifiers {
    var carbonFlags: UInt32 {
        var flags = 0
        if contains(.command) { flags |= cmdKey }
        if contains(.option) { flags |= optionKey }
        if contains(.control) { flags |= controlKey }
        if contains(.shift) { flags |= shiftKey }
        return UInt32(flags)
    }

    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.shift) { insert(.shift) }
    }
}
