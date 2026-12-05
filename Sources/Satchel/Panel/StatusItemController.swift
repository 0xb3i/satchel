import AppKit
import Combine
import SwiftUI

/// 菜单栏图标：图标右上角的小灯显示所有仓库的总体状态；左键弹出面板，右键弹出菜单。
@MainActor
final class StatusItemController: NSObject {
    private let store: RepoStore
    private let keepAwake: KeepAwake
    private let trashHotKey: GlobalHotKey
    private let emptyTrash: () -> Void
    private let openSettings: () -> Void

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let dot = StatusDotView()
    private var subscriptions = Set<AnyCancellable>()
    /// 面板打开期间监听其他应用里的点击：无 Dock 图标的应用里，.transient 弹出框点外面不一定会关。
    private var outsideClickMonitor: Any?
    /// 面板挂在这个透明小窗上，而不是直接挂在菜单栏按钮上。iBar 这类菜单栏管理工具会把收起的图标推到屏幕左侧外，
    /// 从它的浮条点开后按钮随即被推走，直接挂在按钮上的面板会跟着跑到屏幕最左边。
    private lazy var anchorWindow: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return panel
    }()
    /// 点菜单栏按钮时，transient 面板会先因“点在外面”关掉，按钮动作再把它打开；记下关闭时间来识别这次点击是想关掉面板。
    private var lastCloseDate = Date.distantPast

    init(store: RepoStore, keepAwake: KeepAwake, trashHotKey: GlobalHotKey, emptyTrash: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.store = store
        self.keepAwake = keepAwake
        self.trashHotKey = trashHotKey
        self.emptyTrash = emptyTrash
        self.openSettings = openSettings
    }

    func install() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(buttonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // 状态点正好盖在标记缺口里的圆点上：标记本身就是状态灯。略大半点，盖住模板圆点的抗锯齿边。
        let dotSide = SatchelGlyph.dotDiameter + 0.5
        dot.wantsLayer = true
        dot.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(dot)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: dotSide),
            dot.heightAnchor.constraint(equalToConstant: dotSide),
            dot.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: SatchelGlyph.dotOffset.x),
            dot.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: -SatchelGlyph.dotOffset.y),
        ])

        let panel = PanelView(
            store: store,
            keepAwake: keepAwake,
            trashHotKey: trashHotKey,
            actions: PanelActions(
                emptyTrash: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.emptyTrash()
                },
                openSettings: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.openSettings()
                },
                closePopover: { [weak self] in
                    self?.popover.performClose(nil)
                },
                quit: { NSApp.terminate(nil) }
            )
        )
        let hosting = NSHostingController(rootView: panel)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        // 内容（含不透明底色）延伸到箭头里，箭头不再单独透出身后的颜色。
        if #available(macOS 14.0, *) { popover.hasFullSizeContent = true }
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        store.objectWillChange
            .merge(with: keepAwake.objectWillChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &subscriptions)
        updateButton()
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        // 平时是和应用图标同造型的缺口圆环；保持唤醒时换成咖啡杯，和 Amphetamine 一样一眼能看出电脑不会休眠。
        if keepAwake.isActive {
            let image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "Satchel：保持唤醒中")
            image?.isTemplate = true
            button.image = image
        } else {
            button.image = SatchelGlyph.image
        }

        let light = store.overallLight
        dot.isHidden = light.nsColor == nil
        dot.color = light.nsColor
        button.toolTip = tooltip(for: light)
    }

    private func tooltip(for light: StatusLight) -> String {
        switch light {
        case .gray: return "Satchel"
        case .green: return "所有仓库都已同步"
        case .dirty: return "有未提交的本地改动"
        case .yellow: return "有未推送的提交"
        case .red: return "有仓库落后于远端或操作失败"
        }
    }

    @objc private func buttonClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        if Date().timeIntervalSince(lastCloseDate) < 0.3 { return }
        store.refreshIfStale()
        NSApp.activate(ignoringOtherApps: true)
        anchorWindow.setFrame(anchorRect(for: button), display: false)
        anchorWindow.orderFrontRegardless()
        guard let anchorView = anchorWindow.contentView else { return }
        popover.animates = true
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
    }

    /// 按钮在屏幕内就对准按钮；被菜单栏管理工具推到屏幕外时（从它的浮条里点开），改为对准鼠标所在的图标。
    private func anchorRect(for button: NSStatusBarButton) -> NSRect {
        if let window = button.window {
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            if NSScreen.screens.contains(where: { $0.frame.contains(frame) }) { return frame }
        }
        let mouse = NSEvent.mouseLocation
        return NSRect(x: mouse.x - 11, y: mouse.y - 11, width: 22, height: 22)
    }

    private func removeOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "全部获取", action: #selector(fetchAll), keyEquivalent: "").target = self
        menu.addItem(withTitle: "全部同步", action: #selector(syncAll), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "退出 Satchel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func fetchAll() { Task { await store.fetchAll() } }
    @objc private func syncAll() { Task { await store.syncAll() } }
    @objc private func showSettings() { openSettings() }
}

extension StatusItemController: NSPopoverDelegate {
    /// 出现时保留系统的淡入动画；之后关闭尺寸动画，展开/收起已同步时高度一次到位，不会滑动。
    nonisolated func popoverDidShow(_ notification: Notification) {
        MainActor.assumeIsolated { popover.animates = false }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            removeOutsideClickMonitor()
            anchorWindow.orderOut(nil)
            lastCloseDate = Date()
        }
    }
}

/// 菜单栏上的彩色状态点。颜色在视图自己的外观里解析：菜单栏的明暗跟随墙纸，和应用外观不一定相同，
/// 直接取 cgColor 会按应用外观选色；外观切换时 AppKit 会重新调用 updateLayer。
private final class StatusDotView: NSView {
    var color: NSColor? {
        didSet { needsDisplay = true }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = bounds.width / 2
        layer?.backgroundColor = color?.cgColor
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }
}
