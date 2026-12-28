// 仮想の MIDI キーボードを作って弾く。実機がない環境で、接続の検知から発音までを試すためのもの。
//
// 使い方: fake-keyboard <名前> <弾く秒数>

import CoreMIDI
import Foundation

let name = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Minilab3 MIDI"
let seconds = CommandLine.arguments.count > 2 ? Double(CommandLine.arguments[2]) ?? 5 : 5

var client = MIDIClientRef()
var source = MIDIEndpointRef()
guard MIDIClientCreateWithBlock("FakeKeyboard" as CFString, &client, nil) == noErr,
      MIDISourceCreateWithProtocol(client, name as CFString, ._1_0, &source) == noErr
else {
    print("仮想キーボードを作れません")
    exit(1)
}

func send(_ status: UInt32, _ data1: UInt32, _ data2: UInt32) {
    var list = MIDIEventList()
    var word = 0x2000_0000 | status << 16 | data1 << 8 | data2
    let packet = MIDIEventListInit(&list, ._1_0)
    _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
    MIDIReceivedEventList(source, &list)
}

print("接続: \(name)")
Thread.sleep(forTimeInterval: 3) // 検知と音源の読み込みを待つ
let start = Date()
var step: UInt32 = 0
while Date().timeIntervalSince(start) < seconds {
    let key = 48 + step * 7 % 36
    send(0x90, key, 70 + step * 13 % 50)
    Thread.sleep(forTimeInterval: 0.18)
    send(0x80, key, 0)
    Thread.sleep(forTimeInterval: 0.02)
    step += 1
}
print("\(step) 音を弾きました")
MIDIEndpointDispose(source)
MIDIClientDispose(client)
