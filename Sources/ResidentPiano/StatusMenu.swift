import AppKit
import ResidentPianoCore

/// メニューバーのアイコンとメニュー。中身は開くたびに作り、閉じている間は持たない。
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private unowned let owner: AppDelegate
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(owner: AppDelegate) {
        self.owner = owner
        super.init()
        item.button?.image = NSImage(systemSymbolName: "pianokeys", accessibilityDescription: "ResidentPiano")
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
    }

    /// 演奏できるときは濃く、待っているときは薄く出す。
    func refresh() {
        item.button?.appearsDisabled = owner.keyboardNames.isEmpty || owner.isPaused
        item.button?.toolTip = owner.currentInstrument.map { "ResidentPiano — \($0.name)" } ?? "ResidentPiano"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let names = owner.keyboardNames
        addNote(names.isEmpty ? "キーボードの接続を待っています" : names.joined(separator: "、") + " を接続中", to: menu)
        menu.addItem(.separator())
        addInstruments(to: menu)
        add("音源を追加…", #selector(openSettings), to: menu)
        menu.addItem(.separator())
        addVolume(to: menu)
        let pause = add("一時停止", #selector(togglePause), to: menu)
        pause.state = owner.isPaused ? .on : .off
        pause.toolTip = "他の音楽アプリでキーボードを使うときに、音を止めてメモリを空けます"
        menu.addItem(.separator())
        add("ログイン時に起動", #selector(toggleLogin), to: menu).state = LaunchAgent.launchesAtLogin ? .on : .off
        add("設定…", #selector(openSettings), to: menu)
        add("ResidentPiano を終了", #selector(quit), to: menu)
    }

    private func addInstruments(to menu: NSMenu) {
        let installed = owner.installedInstruments
        if installed.isEmpty { return addNote("音源がまだありません", to: menu) }
        let current = owner.currentInstrument?.id
        var category = ""
        for (index, instrument) in installed.enumerated() {
            if instrument.category != category {
                category = instrument.category
                addNote(category, to: menu)
            }
            let entry = add(instrument.name, #selector(selectInstrument(_:)), to: menu)
            entry.representedObject = instrument.id
            entry.state = instrument.id == current ? .on : .off
            entry.indentationLevel = 1
            if index < 9, let combo = owner.shortcuts[.selectInstrument(index + 1)] { entry.toolTip = combo.label }
        }
    }

    private func addVolume(to menu: NSMenu) {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 28))
        let symbol = NSImageView(frame: NSRect(x: 14, y: 5, width: 18, height: 18))
        symbol.image = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: "音量")
        symbol.contentTintColor = .secondaryLabelColor
        let slider = NSSlider(value: owner.volume, minValue: 0, maxValue: 1, target: self, action: #selector(volumeMoved(_:)))
        slider.frame = NSRect(x: 38, y: 4, width: 168, height: 20)
        slider.isContinuous = true
        slider.setAccessibilityLabel("音量")
        view.addSubview(symbol)
        view.addSubview(slider)
        let item = NSMenuItem()
        item.view = view
        menu.addItem(item)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func addNote(_ title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @objc private func selectInstrument(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let instrument = owner.installedInstruments.first(where: { $0.id == id }) else { return }
        owner.select(instrument)
    }

    @objc private func volumeMoved(_ sender: NSSlider) { owner.setVolume(sender.doubleValue) }
    @objc private func togglePause() { owner.togglePause() }
    @objc private func toggleLogin() { LaunchAgent.launchesAtLogin.toggle() }
    @objc private func openSettings() { owner.showSettings() }
    @objc private func quit() { owner.quit() }
}
