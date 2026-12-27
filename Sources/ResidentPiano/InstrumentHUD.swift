import AppKit
import ResidentPianoCore

/// 楽器を切り替えたときなどに、画面の中央下へ少しの間だけ出す表示。
///
/// 操作の邪魔をしないよう、クリックは素通しし、今のアプリの入力も奪わない。
/// 消えたらウインドウと絵を捨てるので、普段はメモリを使わない。
final class InstrumentHUD {
    struct Content {
        var icon: String
        var title: String
        var detail: String
        /// 選べる楽器の一覧。楽器を選んでいるときだけ、見出しの下に出す。
        var grid: InstrumentGrid?
        var selected: InstrumentGrid.Position?
    }

    private static let visibleSeconds = 1.8
    /// 一覧から選んでいる間は、次の楽器を探す時間を見込んで長めに出す。
    private static let gridVisibleSeconds = 2.6

    private var panel: NSPanel?
    private var contentView: HUDView?
    private var pendingHide: DispatchWorkItem?

    func show(_ content: Content) {
        pendingHide?.cancel()
        let isNew = panel == nil
        let panel = panel ?? makePanel()
        self.panel = panel
        contentView?.content = content

        if isNew { panel.alphaValue = 0 }
        place(panel, size: HUDView.size(of: content))
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }

        let hide = DispatchWorkItem { [weak self] in self?.hide() }
        pendingHide = hide
        let seconds = content.grid == nil ? Self.visibleSeconds : Self.gridVisibleSeconds
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: hide)
    }

    private func hide() {
        guard let panel else { return }
        let token = pendingHide
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.35
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // 消えていく途中で次の表示が来ていたら、そのまま使い続ける。
            guard let self, self.pendingHide === token else { return }
            panel.orderOut(nil)
            self.panel = nil
            self.contentView = nil
            self.pendingHide = nil
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 28)
        let view = HUDView(frame: background.bounds)
        view.autoresizingMask = [.width, .height]
        background.addSubview(view)
        panel.contentView = background
        contentView = view
        return panel
    }

    /// 角丸の外側にぼかしが残らないよう、レイヤーの角丸ではなくマスク画像で切り抜く。
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// 今使っている画面の下寄りに置く。一覧の行数が変わっても、見出しではなく下端の位置を保つ。
    private func place(_ panel: NSPanel, size: NSSize) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let origin = NSPoint(x: (area.midX - size.width / 2).rounded(), y: (area.minY + area.height * 0.12).rounded())
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.invalidateShadow()
    }
}

/// 見出し（絵・名前・説明）と、楽器の一覧を描く。
///
/// キーを押し続けると続けて描き直すので、楽器ごとの部品は作らずに直接描く。
private final class HUDView: NSView {
    var content: InstrumentHUD.Content? {
        didSet { needsDisplay = true }
    }

    private var icons: [String: NSImage] = [:]

    private static let margin: CGFloat = 22
    private static let headerIcon: CGFloat = 76
    private static let headerWidth: CGFloat = 340
    private static let cell = NSSize(width: 100, height: 84)
    private static let categoryWidth: CGFloat = 96
    private static let headerGap: CGFloat = 16
    private static let moreHeight: CGFloat = 14
    private static let visibleRows = 5

    override var isFlipped: Bool { true }

    static func size(of content: InstrumentHUD.Content) -> NSSize {
        var size = NSSize(width: headerWidth + margin * 2, height: headerIcon + margin * 2)
        guard let grid = content.grid else { return size }
        let columns = grid.rows.map(\.count).max() ?? 0
        size.width = max(size.width, categoryWidth + CGFloat(columns) * cell.width + margin * 2)
        size.height += headerGap + CGFloat(min(grid.rows.count, visibleRows)) * cell.height
        if grid.rows.count > visibleRows { size.height += moreHeight * 2 }
        return size
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let content else { return }
        drawHeader(content)
        if let grid = content.grid, let selected = content.selected { draw(grid, selected: selected) }
    }

    private func drawHeader(_ content: InstrumentHUD.Content) {
        let side = Self.headerIcon
        drawIcon(content.icon, in: NSRect(x: Self.margin, y: Self.margin, width: side, height: side))
        let x = Self.margin + side + 18
        let width = bounds.width - x - Self.margin
        drawText(content.title, font: .systemFont(ofSize: 25, weight: .semibold), color: .labelColor,
                 in: NSRect(x: x, y: Self.margin + 10, width: width, height: 32))
        drawText(content.detail, font: .systemFont(ofSize: 13), color: .secondaryLabelColor,
                 in: NSRect(x: x, y: Self.margin + 46, width: width, height: 18))
    }

    private func draw(_ grid: InstrumentGrid, selected: InstrumentGrid.Position) {
        let range = grid.visibleRows(around: selected.row, limit: Self.visibleRows)
        var y = Self.margin + Self.headerIcon + Self.headerGap
        if grid.rows.count > Self.visibleRows {
            if range.lowerBound > 0 { drawMore("⌃", y: y) }
            y += Self.moreHeight
        }
        for row in range {
            let instruments = grid.rows[row]
            // 折り返した分類の 2 行目以降には、分類の名前を繰り返さない。
            if row == range.lowerBound || grid.rows[row - 1][0].category != instruments[0].category {
                drawText(instruments[0].category, font: .systemFont(ofSize: 12, weight: .medium),
                         color: row == selected.row ? .labelColor : .secondaryLabelColor,
                         in: NSRect(x: Self.margin, y: y + 22, width: Self.categoryWidth - 10, height: 32), lines: 2)
            }
            for (column, instrument) in instruments.enumerated() {
                let origin = NSPoint(x: Self.margin + Self.categoryWidth + CGFloat(column) * Self.cell.width, y: y)
                draw(instrument, in: NSRect(origin: origin, size: Self.cell), isSelected: selected == .init(row: row, column: column))
            }
            y += Self.cell.height
        }
        if range.upperBound < grid.rows.count { drawMore("⌄", y: y) }
    }

    private func draw(_ instrument: Instrument, in cell: NSRect, isSelected: Bool) {
        if isSelected {
            let highlight = NSBezierPath(roundedRect: cell.insetBy(dx: 2, dy: 2), xRadius: 12, yRadius: 12)
            NSColor.white.withAlphaComponent(0.2).setFill()
            highlight.fill()
            NSColor.white.withAlphaComponent(0.85).setStroke()
            highlight.lineWidth = 2
            highlight.stroke()
        }
        drawIcon(instrument.icon, in: NSRect(x: cell.midX - 21, y: cell.minY + 8, width: 42, height: 42), opacity: isSelected ? 1 : 0.8)
        drawText(instrument.name, font: .systemFont(ofSize: 10, weight: isSelected ? .semibold : .regular),
                 color: isSelected ? .labelColor : .secondaryLabelColor,
                 in: NSRect(x: cell.minX + 4, y: cell.minY + 53, width: cell.width - 8, height: 26), alignment: .center, lines: 2)
    }

    /// 見えている範囲の上や下に、まだ行があることを知らせる。
    private func drawMore(_ mark: String, y: CGFloat) {
        drawText(mark, font: .systemFont(ofSize: 11, weight: .bold), color: .secondaryLabelColor,
                 in: NSRect(x: 0, y: y, width: bounds.width, height: Self.moreHeight), alignment: .center)
    }

    private func drawIcon(_ name: String, in rect: NSRect, opacity: CGFloat = 1) {
        if icons[name] == nil { icons[name] = Resources.icon(name) }
        icons[name]?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: opacity, respectFlipped: true,
                          hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    private func drawText(
        _ text: String, font: NSFont, color: NSColor, in rect: NSRect, alignment: NSTextAlignment = .left, lines: Int = 1
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        (text as NSString).draw(
            with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
