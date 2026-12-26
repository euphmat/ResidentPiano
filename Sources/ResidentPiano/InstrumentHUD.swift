import AppKit
import ResidentPianoCore

/// 楽器を切り替えたときなどに、画面の中央下へ少しの間だけ出す表示。
///
/// 操作の邪魔をしないよう、クリックは素通しし、今のアプリの入力も奪わない。
/// 消えたらウインドウごと捨てるので、普段はメモリを使わない。
final class InstrumentHUD {
    struct Content {
        var icon: String
        var title: String
        var detail: String
        /// 前後の楽器名。切り替えのときだけ出す。
        var previous: String?
        var next: String?
        /// 0〜1 の棒。音量のときだけ出す。
        var level: Double?
    }

    enum Motion {
        case none
        case forward
        case backward
    }

    private static let size = NSSize(width: 340, height: 292)
    private static let visibleSeconds = 1.8

    private var panel: NSPanel?
    private var contentView: NSView?
    private var pendingHide: DispatchWorkItem?

    func show(_ content: Content, motion: Motion = .none) {
        pendingHide?.cancel()
        let isNew = panel == nil
        let panel = panel ?? makePanel()
        self.panel = panel
        replaceContent(with: content, motion: isNew ? .none : motion)

        if isNew { panel.alphaValue = 0 }
        place(panel)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }

        let hide = DispatchWorkItem { [weak self] in self?.hide() }
        pendingHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleSeconds, execute: hide)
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

    // MARK: 組み立て

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.size))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 30)
        panel.contentView = background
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

    /// 今使っている画面の、下から 1/5 あたりに置く。
    private func place(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: area.midX - Self.size.width / 2, y: area.minY + area.height * 0.18))
    }

    private func replaceContent(with content: Content, motion: Motion) {
        guard let background = panel?.contentView else { return }
        background.wantsLayer = true

        let view = NSView(frame: background.bounds)
        layOut(content, in: view)
        if motion != .none, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let transition = CATransition()
            transition.type = .push
            transition.subtype = motion == .forward ? .fromRight : .fromLeft
            transition.duration = 0.22
            transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
            background.layer?.add(transition, forKey: "switch")
        }
        contentView?.removeFromSuperview()
        background.addSubview(view)
        contentView = view
    }

    private func layOut(_ content: Content, in view: NSView) {
        let width = view.bounds.width
        let icon = NSImageView(frame: NSRect(x: (width - 132) / 2, y: 132, width: 132, height: 132))
        icon.image = Resources.icon(content.icon)
        icon.imageScaling = .scaleProportionallyUpOrDown
        view.addSubview(icon)

        addLabel(content.title, font: .systemFont(ofSize: 25, weight: .semibold), color: .labelColor,
                 frame: NSRect(x: 16, y: 86, width: width - 32, height: 34), to: view)
        addLabel(content.detail, font: .systemFont(ofSize: 13), color: .secondaryLabelColor,
                 frame: NSRect(x: 16, y: 64, width: width - 32, height: 18), to: view)

        if let level = content.level {
            let track = NSView(frame: NSRect(x: 60, y: 36, width: width - 120, height: 6))
            let bar = NSView(frame: NSRect(x: 0, y: 0, width: track.bounds.width * level, height: 6))
            for (part, color) in [(track, NSColor.tertiaryLabelColor), (bar, NSColor.white)] {
                part.wantsLayer = true
                part.layer?.cornerRadius = 3
                part.layer?.backgroundColor = color.cgColor
            }
            track.addSubview(bar)
            view.addSubview(track)
        } else if let previous = content.previous, let next = content.next {
            let small = NSFont.systemFont(ofSize: 11.5, weight: .medium)
            addLabel("‹  \(previous)", font: small, color: .tertiaryLabelColor,
                     frame: NSRect(x: 20, y: 24, width: width / 2 - 26, height: 16), alignment: .left, to: view)
            addLabel("\(next)  ›", font: small, color: .tertiaryLabelColor,
                     frame: NSRect(x: width / 2 + 6, y: 24, width: width / 2 - 26, height: 16), alignment: .right, to: view)
        }
    }

    private func addLabel(_ text: String, font: NSFont, color: NSColor, frame: NSRect, alignment: NSTextAlignment = .center, to view: NSView) {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.alignment = alignment
        label.lineBreakMode = .byTruncatingTail
        label.frame = frame
        view.addSubview(label)
    }
}
