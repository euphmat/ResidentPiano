import CoreMIDI
import Foundation
import ResidentPianoCore

/// 接続中の MIDI キーボードを見張り、演奏を受け取る。
///
/// 抜き差しは CoreMIDI からの通知で知るので、待っている間の定期的な確認はしない。
/// メインスレッドで作り、メインスレッドから使う。
final class MidiInput {
    /// CoreMIDI の受信スレッドで呼ばれる。
    typealias MessageHandler = @Sendable (_ status: UInt8, _ data1: UInt8, _ data2: UInt8) -> Void

    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var connected: [MIDIEndpointRef: MidiPort] = [:]
    private var pendingScan: DispatchWorkItem?
    private let allowVirtual = ProcessInfo.processInfo.environment["RESIDENTPIANO_ALLOW_VIRTUAL_MIDI"] == "1"
    private let onChange: ([MidiPort]) -> Void

    init(onMessage: @escaping MessageHandler, onChange: @escaping ([MidiPort]) -> Void) {
        self.onChange = onChange
        // 通知は、最初にクライアントを作ったスレッド（ここではメイン）の実行ループに届く。
        var status = MIDIClientCreateWithBlock("ResidentPiano" as CFString, &client) { [weak self] _ in
            self?.scheduleScan()
        }
        if status == noErr {
            status = MIDIInputPortCreateWithProtocol(client, "Keyboard" as CFString, ._1_0, &inputPort) { list, _ in
                for packet in list.unsafeSequence() {
                    UniversalMidi.forEachChannelMessage(in: packet.words(), onMessage)
                }
            }
        }
        if status != noErr { Log.error("CoreMIDI を使えません (\(status))") }
        scan()
    }

    deinit {
        MIDIClientDispose(client)
    }

    /// 電源を入れた直後は通知が続けて届くので、落ち着いてから一度だけ調べる。
    private func scheduleScan() {
        pendingScan?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func scan() {
        var available: [MIDIEndpointRef: MidiPort] = [:]
        for index in 0..<MIDIGetNumberOfSources() {
            let endpoint = MIDIGetSource(index)
            guard endpoint != 0 else { continue }
            let port = Self.describe(endpoint)
            if MidiPortPolicy.isPlayable(port, allowVirtual: allowVirtual) { available[endpoint] = port }
        }

        let before = Set(connected.values)
        for endpoint in connected.keys where available[endpoint] == nil {
            MIDIPortDisconnectSource(inputPort, endpoint)
            connected[endpoint] = nil
        }
        for (endpoint, port) in available {
            if connected[endpoint] != nil || MIDIPortConnectSource(inputPort, endpoint, nil) == noErr {
                connected[endpoint] = port
            }
        }
        if Set(connected.values) != before { onChange(connected.values.sorted { $0.name < $1.name }) }
    }

    private static func describe(_ endpoint: MIDIEndpointRef) -> MidiPort {
        var entity = MIDIEntityRef()
        var device = MIDIDeviceRef()
        let hasDevice = MIDIEndpointGetEntity(endpoint, &entity) == noErr && entity != 0
        if hasDevice { MIDIEntityGetDevice(entity, &device) }
        return MidiPort(
            id: integer(endpoint, kMIDIPropertyUniqueID),
            name: string(endpoint, kMIDIPropertyDisplayName) ?? string(endpoint, kMIDIPropertyName) ?? "MIDI",
            deviceName: hasDevice ? string(device, kMIDIPropertyName) ?? "" : "",
            driver: string(endpoint, kMIDIPropertyDriverOwner) ?? "",
            isOffline: integer(endpoint, kMIDIPropertyOffline) != 0,
            isVirtual: !hasDevice)
    }

    private static func string(_ object: MIDIObjectRef, _ property: CFString) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, property, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func integer(_ object: MIDIObjectRef, _ property: CFString) -> Int32 {
        var value: Int32 = 0
        return MIDIObjectGetIntegerProperty(object, property, &value) == noErr ? value : 0
    }
}
