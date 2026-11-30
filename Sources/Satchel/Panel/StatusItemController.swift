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
    private let dot = NSView()
    private var subscriptions = Set<AnyCancellable>()
    /// 面板打开期间监听其他应用里的点击：无 Dock 图标的应用里，.transient 弹出框点外面不一定会关。
    private var outsideClickMonitor: Any?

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

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.layer?.borderWidth = 0.5
        dot.layer?.borderColor = NSColor.black.withAlphaComponent(0.25).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(dot)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 7),
            dot.heightAnchor.constraint(equalToConstant: 7),
            dot.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -2),
            dot.topAnchor.constraint(equalTo: button.topAnchor, constant: 3),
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
        // 保持唤醒时换成咖啡杯，和 Amphetamine 一样一眼能看出电脑不会休眠。
        let symbol = keepAwake.isActive ? "cup.and.saucer.fill" : "arrow.triangle.branch"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Satchel")
        image?.isTemplate = true
        button.image = image

        let light = store.overallLight
        dot.isHidden = light.nsColor == nil
        dot.layer?.backgroundColor = light.nsColor?.cgColor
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
        store.refreshIfStale()
        NSApp.activate(ignoringOtherApps: true)
        popover.animates = true
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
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
        MainActor.assumeIsolated { removeOutsideClickMonitor() }
    }
}
