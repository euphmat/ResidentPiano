import AppKit
import ResidentPianoCore

/// 音源の追加・削除と、ショートカットキーの変更をする画面。閉じたら捨てる。
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let libraryPane: LibraryPane
    private let onClose: () -> Void

    init(owner: AppDelegate, onClose: @escaping () -> Void) {
        self.onClose = onClose
        libraryPane = LibraryPane(owner: owner)

        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for (controller, title, symbol) in [
            (libraryPane, "音源", "pianokeys"),
            (ShortcutPane(owner: owner), "ショートカット", "keyboard"),
        ] as [(NSViewController, String, String)] {
            controller.title = title
            let item = NSTabViewItem(viewController: controller)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("コードからだけ作る") }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh(_ instrument: Instrument) {
        libraryPane.refresh(instrument)
    }

    func windowWillClose(_ notification: Notification) {
        // 閉じる処理の途中で自分が解放されないよう、終わってから手放してもらう。
        DispatchQueue.main.async { self.onClose() }
    }
}

// MARK: 音源

@MainActor
private final class LibraryPane: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    /// 分類の見出しと、その中の楽器。
    private enum Row {
        case category(String)
        case instrument(Instrument)
    }

    private unowned let owner: AppDelegate
    private let table = NSTableView()
    private let rows: [Row]

    init(owner: AppDelegate) {
        self.owner = owner
        var rows: [Row] = []
        var category = ""
        for instrument in owner.allInstruments {
            if instrument.category != category {
                category = instrument.category
                rows.append(.category(category))
            }
            rows.append(.instrument(instrument))
        }
        self.rows = rows
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("コードからだけ作る") }

    override func loadView() {
        table.addTableColumn(NSTableColumn(identifier: .init("instrument")))
        table.headerView = nil
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 520))
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        view = scroll
        preferredContentSize = scroll.frame.size
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        table.sizeLastColumnToFit()
    }

    func refresh(_ instrument: Instrument) {
        guard isViewLoaded, let row = rows.firstIndex(where: {
            if case .instrument(instrument) = $0 { return true }
            return false
        }) else { return }
        // 進み具合だけなら、行を作り直さずに動かす。
        if case .running(let fraction) = owner.downloadCenter.states[instrument.id],
           let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? InstrumentCell,
           let progress = cell.progress {
            progress.doubleValue = fraction
            return
        }
        table.reloadData(forRowIndexes: [row], columnIndexes: [0])
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    /// 分類の見出しは、その分類を見ている間、一覧の上端に残る。
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .category = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .category = rows[row] { return 28 }
        return 56
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .category(let name): return categoryView(name)
        case .instrument(let instrument): return instrumentView(instrument, row: row)
        }
    }

    private func categoryView(_ name: String) -> NSView {
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        let view = NSTableCellView()
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        return view
    }

    private func instrumentView(_ instrument: Instrument, row: Int) -> NSView {
        let icon = NSImageView()
        icon.image = Resources.icon(instrument.icon)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 40).isActive = true

        let name = NSTextField(labelWithString: instrument.name)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        let detail = NSTextField(labelWithString: detailText(of: instrument))
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = isFailed(instrument) ? .systemRed : .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.toolTip = detail.stringValue
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let texts = NSStackView(views: [name, detail])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2

        // 名前や説明が短くても、余った幅はここで受けて、ボタンを右端にそろえる。
        texts.setHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        return InstrumentCell(views: [icon, texts] + controls(for: instrument, row: row))
    }

    private func isFailed(_ instrument: Instrument) -> Bool {
        if case .failed = owner.downloadCenter.states[instrument.id] { return true }
        return false
    }

    private func detailText(of instrument: Instrument) -> String {
        if case .failed(let reason) = owner.downloadCenter.states[instrument.id] { return reason }
        let size = ByteCountFormatter.string(fromByteCount: instrument.bytes, countStyle: .file)
        return "\(size)・\(owner.credit(for: instrument))"
    }

    private func controls(for instrument: Instrument, row: Int) -> [NSView] {
        if owner.installedInstruments.contains(instrument) {
            return [button("削除", #selector(remove(_:)), row: row)]
        }
        switch owner.downloadCenter.states[instrument.id] {
        case .running(let fraction):
            let progress = NSProgressIndicator()
            progress.isIndeterminate = false
            progress.maxValue = 1
            progress.doubleValue = fraction
            progress.widthAnchor.constraint(equalToConstant: 90).isActive = true
            return [progress, button("中止", #selector(cancelDownload(_:)), row: row)]
        case .waiting:
            return [button("待機中", #selector(cancelDownload(_:)), row: row)]
        case .failed:
            return [button("再試行", #selector(startDownload(_:)), row: row)]
        case nil:
            return [button("ダウンロード", #selector(startDownload(_:)), row: row)]
        }
    }

    private func button(_ title: String, _ action: Selector, row: Int) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        button.tag = row
        if let name = instrument(at: row)?.name { button.setAccessibilityLabel("\(name)を\(title)") }
        return button
    }

    private func instrument(at row: Int) -> Instrument? {
        guard rows.indices.contains(row), case .instrument(let instrument) = rows[row] else { return nil }
        return instrument
    }

    @objc private func startDownload(_ sender: NSButton) {
        if let instrument = instrument(at: sender.tag) { owner.downloadCenter.start(instrument) }
    }

    @objc private func cancelDownload(_ sender: NSButton) {
        if let instrument = instrument(at: sender.tag) { owner.downloadCenter.cancel(instrument) }
    }

    @objc private func remove(_ sender: NSButton) {
        guard let instrument = instrument(at: sender.tag) else { return }
        let alert = NSAlert()
        alert.messageText = "「\(instrument.name)」の音源を削除しますか？"
        alert.informativeText = "もう一度使うには、ダウンロードし直す必要があります。"
        alert.addButton(withTitle: "削除")
        alert.addButton(withTitle: "キャンセル")
        guard let window = view.window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.owner.removeInstrument(instrument) }
        }
    }
}

/// 音源の一覧の 1 行。
private final class InstrumentCell: NSTableCellView {
    let progress: NSProgressIndicator?

    init(views: [NSView]) {
        progress = views.lazy.compactMap { $0 as? NSProgressIndicator }.first
        super.init(frame: .zero)
        let line = NSStackView(views: views)
        line.distribution = .fill
        line.spacing = 10
        addSubview(line)
        // 表が幅を決めるまでは幅が 0 なので、右端だけは譲れるようにして、制約どうしをぶつけない。
        let trailing = line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        trailing.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("コードからだけ作る") }
}

// MARK: ショートカット

@MainActor
private final class ShortcutPane: NSViewController {
    private unowned let owner: AppDelegate
    private var buttons: [ShortcutAction: NSButton] = [:]
    private var recording: ShortcutAction?
    private var monitor: Any?
    private let note = NSTextField(wrappingLabelWithString: "")

    private static let help = "キーをクリックして、新しい組み合わせを押します。delete で割り当てを外し、esc でやめます。"

    init(owner: AppDelegate) {
        self.owner = owner
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("コードからだけ作る") }

    override func loadView() {
        let grid = NSGridView()
        grid.rowSpacing = 6
        grid.columnSpacing = 16
        for (index, action) in ShortcutAction.all.enumerated() {
            let button = NSButton(title: "", target: self, action: #selector(record(_:)))
            button.tag = index
            button.widthAnchor.constraint(equalToConstant: 150).isActive = true
            buttons[action] = button
            grid.addRow(with: [NSTextField(labelWithString: action.title), button])
        }
        grid.column(at: 0).xPlacement = .trailing

        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        note.widthAnchor.constraint(equalToConstant: 420).isActive = true
        let reset = NSButton(title: "初期設定に戻す", target: self, action: #selector(resetAll))
        let stack = NSStackView(views: [grid, note, reset])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        view = stack
        preferredContentSize = NSSize(width: 560, height: stack.fittingSize.height)
        updateTitles()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        stopRecording()
    }

    private func updateTitles(failed: Set<ShortcutAction> = []) {
        let map = owner.shortcuts
        for (action, button) in buttons {
            button.title = recording == action ? "キーを押してください" : map[action]?.label ?? "なし"
            button.contentTintColor = failed.contains(action) ? .systemRed : nil
        }
        note.stringValue = failed.isEmpty ? Self.help
            : "赤いキーは、他のアプリか macOS が使っているため登録できませんでした。別の組み合わせにしてください。"
    }

    @objc private func record(_ sender: NSButton) {
        stopRecording()
        recording = ShortcutAction.all[sender.tag]
        owner.setShortcutsSuspended(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.recorded(event)
            return nil
        }
        updateTitles()
    }

    private func recorded(_ event: NSEvent) {
        guard let action = recording else { return }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: KeyModifiers(event.modifierFlags))
        var map = owner.shortcuts
        if combo.modifiers.isEmpty && event.keyCode == 53 { // esc
            return stopRecording()
        } else if combo.modifiers.isEmpty && event.keyCode == 51 { // delete
            map[action] = nil
        } else if combo.isUsable {
            map[action] = combo
        } else {
            NSSound.beep()
            return
        }
        stopRecording()
        updateTitles(failed: owner.updateShortcuts(map))
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard recording != nil else { return }
        recording = nil
        owner.setShortcutsSuspended(false)
        updateTitles()
    }

    @objc private func resetAll() {
        stopRecording()
        updateTitles(failed: owner.updateShortcuts(ShortcutMap()))
    }
}
