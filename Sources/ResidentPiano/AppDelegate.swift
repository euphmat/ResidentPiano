import AppKit
import ResidentPianoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private var library: InstrumentLibrary!
    private var player: PlayerController!
    private var midi: MidiInput!
    private var hotkeys: HotkeyCenter!
    private var downloads: DownloadCenter!
    private var statusMenu: StatusMenu!
    private let hud = InstrumentHUD()
    private var settingsWindow: SettingsWindowController?

    private var keyboards: [MidiPort] = []
    private var installed: [Instrument] = []
    private var isQuitting = false

    private var current: Instrument? {
        installed.first { $0.id == settings.instrumentID }
    }

    // MARK: 起動と終了

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            library = try InstrumentLibrary(catalogDirectory: Resources.catalog, root: InstrumentLibrary.defaultRoot)
        } catch {
            fatalError("同梱のカタログを読めません: \(error)")
        }
        installed = library.installed

        player = PlayerController(library: library, idleSeconds: settings.idleSeconds, bufferFrames: settings.bufferFrames)
        player.onStateChange = { [weak self] state in self?.playerChanged(state) }
        player.setVolume(settings.volume)

        downloads = DownloadCenter(library: library, settings: settings)
        downloads.onChange = { [weak self] instrument in self?.settingsWindow?.refresh(instrument) }
        downloads.onInstalled = { [weak self] instrument in self?.instrumentInstalled(instrument) }

        statusMenu = StatusMenu(owner: self)
        hotkeys = HotkeyCenter { [weak self] action in self?.perform(action) }
        hotkeys.register(settings.shortcuts)

        if current == nil { settings.instrumentID = installed.first?.id }
        player.select(current)

        let player = self.player!
        midi = MidiInput(
            onMessage: { [weak self] status, data1, data2 in
                if status & 0xF0 == 0xC0 {
                    DispatchQueue.main.async { self?.programChanged(to: Int(data1)) }
                } else {
                    player.receive(status, data1, data2)
                }
            },
            onChange: { [weak self] ports in self?.keyboardsChanged(ports) })

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(reopened), name: LaunchAgent.reopenNotification, object: nil)
        statusMenu.refresh()
        downloads.resumeUnfinished()
        offerFirstDownload()
    }

    /// 他のアプリ（Alfred の Quit など）からの終了要求は断る。
    /// 自分のメニューから終了したときと、macOS がログアウトや再起動をするときだけ従う。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isQuitting || Self.isSystemShuttingDown { return .terminateNow }
        Log.notice("外部からの終了要求を断りました")
        return .terminateCancel
    }

    /// ログアウトが途中で取りやめになっても戻ってこられるよう、
    /// 自分で終了したのでなければ 0 以外で終わり、launchd に起動し直してもらう。
    func applicationWillTerminate(_ notification: Notification) {
        if !isQuitting { exit(EXIT_FAILURE) }
    }

    private static var isSystemShuttingDown: Bool {
        let quitReason = AEKeyword(0x7768_793F) // 'why?'（kAEQuitReason）。ログアウト・再起動・電源オフのときに付く。
        return NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: quitReason) != nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func reopened() {
        showSettings()
    }

    func quit() {
        isQuitting = true
        NSApp.terminate(nil)
    }

    // MARK: キーボード

    private func keyboardsChanged(_ ports: [MidiPort]) {
        let added = Set(ports.map(\.displayName)).subtracting(keyboards.map(\.displayName))
        keyboards = ports
        Log.notice("キーボード: \(ports.isEmpty ? "なし" : ports.map(\.name).joined(separator: ", "))")
        updateActivity()
        if let name = added.sorted().first, !settings.isPaused, let current {
            show(current, detail: "\(name) を接続しました")
        }
    }

    private func updateActivity() {
        player.setActive(!keyboards.isEmpty && !settings.isPaused)
        statusMenu.refresh()
    }

    /// キーボード側のプログラムチェンジでも楽器を選べる。
    private func programChanged(to number: Int) {
        guard !settings.isPaused, installed.indices.contains(number) else { return }
        select(installed[number])
    }

    private func playerChanged(_ state: PlayerController.LoadState) {
        if state == .failed, let current {
            show(current, detail: "音源を読み込めませんでした")
        }
    }

    // MARK: 楽器

    private func perform(_ action: ShortcutAction) {
        switch action {
        case .nextInstrument: step(.next)
        case .previousInstrument: step(.previous)
        case .showInstrument: showCurrent()
        case .togglePause: togglePause()
        case .volumeUp: changeVolume(by: 0.05)
        case .volumeDown: changeVolume(by: -0.05)
        case .selectInstrument(let number):
            if installed.indices.contains(number - 1) { select(installed[number - 1]) }
        }
    }

    private func step(_ direction: InstrumentLibrary.Direction) {
        guard let instrument = library.neighbor(of: settings.instrumentID, direction: direction, in: installed) else {
            showSettings()
            return
        }
        select(instrument, motion: direction == .next ? .forward : .backward)
    }

    func select(_ instrument: Instrument, motion: InstrumentHUD.Motion = .none) {
        settings.instrumentID = instrument.id
        player.select(instrument)
        statusMenu.refresh()
        show(instrument, motion: motion)
    }

    private func showCurrent() {
        guard let current else { return showSettings() }
        show(current)
    }

    private func show(_ instrument: Instrument, detail: String? = nil, motion: InstrumentHUD.Motion = .none) {
        var content = InstrumentHUD.Content(icon: instrument.icon, title: instrument.name, detail: detail ?? statusText(of: instrument))
        if installed.count > 1 {
            content.previous = library.neighbor(of: instrument.id, direction: .previous, in: installed)?.name
            content.next = library.neighbor(of: instrument.id, direction: .next, in: installed)?.name
        }
        hud.show(content, motion: motion)
    }

    private func statusText(of instrument: Instrument) -> String {
        if settings.isPaused { return "一時停止中" }
        if keyboards.isEmpty { return "\(instrument.detail)（キーボード未接続）" }
        return instrument.detail
    }

    func togglePause() {
        settings.isPaused.toggle()
        updateActivity()
        if let current { show(current, detail: settings.isPaused ? "一時停止中" : "再開しました") }
    }

    func setVolume(_ volume: Double) {
        settings.volume = volume
        player.setVolume(settings.volume)
    }

    private func changeVolume(by amount: Double) {
        setVolume(settings.volume + amount)
        guard let current else { return }
        let percent = Int((settings.volume * 100).rounded())
        hud.show(.init(icon: current.icon, title: current.name, detail: "音量 \(percent)%", level: settings.volume))
    }

    // MARK: 音源の追加と削除

    /// 何も入っていない最初の起動では、すぐ弾ける小さなピアノと、標準のグランドピアノを取り始める。
    private func offerFirstDownload() {
        guard installed.isEmpty, !settings.didOfferFirstDownload else { return }
        settings.didOfferFirstDownload = true
        showSettings()
        for id in ["warm-grand", "grand-piano"] {
            if let instrument = library.instrument(id: id) { downloads.start(instrument) }
        }
    }

    private func instrumentInstalled(_ instrument: Instrument) {
        installed = library.installed
        Log.notice("音源を追加しました: \(instrument.id)")
        settingsWindow?.refresh(instrument)
        // 初めての 1 台と、最初の起動で続けて届く標準のグランドピアノは、そのまま選ぶ。
        let isUpgrade = instrument.id == "grand-piano" && installed.count == 2 && current?.id == "warm-grand"
        if current == nil || isUpgrade {
            select(instrument)
        } else {
            statusMenu.refresh()
        }
    }

    func removeInstrument(_ instrument: Instrument) {
        player.forget(instrument)
        do {
            try library.remove(instrument)
        } catch {
            NSAlert(error: error).runModal()
        }
        installed = library.installed
        if settings.instrumentID == instrument.id {
            settings.instrumentID = installed.first?.id
            player.select(current)
        }
        statusMenu.refresh()
        settingsWindow?.refresh(instrument)
    }

    // MARK: 設定

    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(owner: self) { [weak self] in self?.settingsWindow = nil }
        }
        settingsWindow?.present()
    }

    func updateShortcuts(_ map: ShortcutMap) -> Set<ShortcutAction> {
        settings.shortcuts = map
        return hotkeys.register(map)
    }

    /// 新しいキーを記録している間は、今のショートカットが反応しないようにする。
    func setShortcutsSuspended(_ suspended: Bool) {
        if suspended { hotkeys.unregisterAll() } else { hotkeys.register(settings.shortcuts) }
    }
}

// MARK: メニューと設定画面に見せる状態

extension AppDelegate {
    var allInstruments: [Instrument] { library.catalog.instruments }
    var installedInstruments: [Instrument] { installed }
    var currentInstrument: Instrument? { current }
    var keyboardNames: [String] { Array(Set(keyboards.map(\.displayName))).sorted() }
    var isPaused: Bool { settings.isPaused }
    var volume: Double { settings.volume }
    var shortcuts: ShortcutMap { settings.shortcuts }
    var downloadCenter: DownloadCenter { downloads }

    func credit(for instrument: Instrument) -> String {
        guard let source = library.catalog.sources[instrument.source] else { return "" }
        return "\(source.credit)（\(source.license)）"
    }
}
