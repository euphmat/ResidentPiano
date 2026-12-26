import Foundation
import ResidentPianoCore
import RPEngine

/// 音源の読み込みと音声出力の電源を受け持つ。
///
/// - キーボードがつながっていない間は、音源も音声出力も持たない。
/// - つながったら音源だけを読み、最初の打鍵で音声出力を動かす。
/// - 無音が続いたら音声出力を止める。音源は残すので、次の打鍵ですぐ鳴る。
final class PlayerController: @unchecked Sendable {
    enum LoadState: Equatable {
        case empty
        case loading
        case ready
        case failed
    }

    /// 音源の状態が変わったら、メインスレッドで呼ばれる。
    var onStateChange: ((LoadState) -> Void)?

    private let library: InstrumentLibrary
    private let idleSeconds: Double
    private let bufferFrames: UInt32
    private let queue = DispatchQueue(label: "com.euphmat.ResidentPiano.engine", qos: .userInteractive)
    private let engine: OpaquePointer = rp_engine_create()

    /// 抜けた直後につなぎ直したときのために、音源をすぐには捨てない。
    private static let releaseDelay: DispatchTimeInterval = .seconds(15)

    // ここから下は queue の中だけで触る。
    private var audio: OpaquePointer?
    private var isAudioRunning = false
    private var isActive = false
    private var wanted: Instrument?
    private var loadedID: String?
    private var idleTimer: DispatchSourceTimer?
    private var pendingRelease: DispatchWorkItem?
    private var napBlocker: NSObjectProtocol?

    init(library: InstrumentLibrary, idleSeconds: Double, bufferFrames: UInt32) {
        self.library = library
        self.idleSeconds = idleSeconds
        self.bufferFrames = bufferFrames
        rp_engine_set_accepting(engine, false)
    }

    // MARK: MIDI の受信スレッドから

    func receive(_ status: UInt8, _ data1: UInt8, _ data2: UInt8) {
        if rp_engine_midi(engine, status, data1, data2) {
            queue.async { self.startAudio() }
        }
    }

    // MARK: メインスレッドから

    /// 演奏できる状態にするか。キーボードがつながっていて、一時停止していないときに true。
    func setActive(_ active: Bool) {
        queue.async {
            guard self.isActive != active else { return }
            self.isActive = active
            self.pendingRelease?.cancel()
            self.pendingRelease = nil
            rp_engine_set_accepting(self.engine, active)
            if active {
                self.napBlocker = ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep, reason: "MIDI キーボードの演奏を待っています")
                self.loadWanted()
            } else {
                if let napBlocker = self.napBlocker { ProcessInfo.processInfo.endActivity(napBlocker) }
                self.napBlocker = nil
                self.stopAudio()
                rp_engine_panic(self.engine)
                let release = DispatchWorkItem { self.releaseEverything() }
                self.pendingRelease = release
                self.queue.asyncAfter(deadline: .now() + Self.releaseDelay, execute: release)
            }
        }
    }

    func select(_ instrument: Instrument?) {
        queue.async {
            self.wanted = instrument
            // 続けて切り替えられたら、途中の楽器は読まずに最後の 1 つだけを読む。
            self.queue.async { self.loadWanted() }
        }
    }

    /// 音源のファイルを消す前に呼ぶ。
    func forget(_ instrument: Instrument) {
        queue.async {
            if self.wanted?.id == instrument.id { self.wanted = nil }
            if self.loadedID == instrument.id { self.releaseEverything() }
        }
    }

    func setVolume(_ volume: Double) {
        // 耳の感じ方に近づけるため、つまみの位置を 2 乗して掛ける。
        rp_engine_set_volume(engine, Float(volume * volume))
    }

    // MARK: 音源

    private func loadWanted() {
        guard isActive, let wanted, wanted.id != loadedID else { return }
        report(.loading)
        let start = DispatchTime.now().uptimeNanoseconds
        if rp_engine_load(engine, library.sfzURL(of: wanted).path, wanted.gainDb) {
            loadedID = wanted.id
            let missing = rp_engine_missing_files(engine)
            if missing > 0 { Log.error("\(wanted.id) のファイルが \(missing) 個ありません") }
            Log.notice("音源を読み込みました: \(wanted.id)（\((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) ms）")
            report(.ready)
        } else {
            loadedID = nil
            Log.error("\(wanted.id) を読み込めません")
            report(.failed)
        }
    }

    private func releaseEverything() {
        stopAudio()
        rp_audio_destroy(audio)
        audio = nil
        rp_engine_unload(engine)
        if loadedID != nil { Log.notice("音源を手放しました") }
        loadedID = nil
        report(.empty)
    }

    private func report(_ state: LoadState) {
        DispatchQueue.main.async { self.onStateChange?(state) }
    }

    // MARK: 音声出力

    private func startAudio() {
        guard !isAudioRunning, isActive, loadedID != nil else { return }
        if audio == nil {
            audio = rp_audio_create(engine)
            rp_audio_set_change_handler(audio, { context in
                let player = Unmanaged<PlayerController>.fromOpaque(context!).takeUnretainedValue()
                player.queue.async { player.outputDeviceChanged() }
            }, Unmanaged.passUnretained(self).toOpaque())
        }
        guard let audio else { return }

        _ = rp_engine_set_awake(engine, true)
        guard rp_audio_start(audio, bufferFrames) else {
            // 出力デバイスがない。たまった演奏が後でまとめて鳴らないように捨てる。
            _ = rp_engine_set_awake(engine, false)
            rp_engine_panic(engine)
            Log.error("音声出力を始められません")
            return
        }
        isAudioRunning = true
        Log.notice("音声出力を始めました")
        watchForSilence()
    }

    private func stopAudio() {
        idleTimer?.cancel()
        idleTimer = nil
        guard isAudioRunning, let audio else { return }
        _ = rp_engine_set_awake(engine, false)
        rp_audio_stop(audio)
        isAudioRunning = false
        Log.notice("音声出力を止めました")
        // 止めている間に届いた演奏があれば、取りこぼさずに起こし直す。
        if rp_engine_set_awake(engine, false) { queue.async { self.startAudio() } }
    }

    /// 音声出力が動いている間だけ、ときどき無音の長さを確かめる。
    private func watchForSilence() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(2))
        timer.setEventHandler { [unowned self] in
            if rp_engine_silent_seconds(self.engine) >= self.idleSeconds { self.stopAudio() }
        }
        idleTimer = timer
        timer.resume()
    }

    private func outputDeviceChanged() {
        guard isAudioRunning, let audio, rp_audio_needs_restart(audio) else { return }
        stopAudio()
        startAudio()
    }
}
