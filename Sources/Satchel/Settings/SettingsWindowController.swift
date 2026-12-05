import AppKit
import SwiftUI

/// 设置窗口：单例复用，工具栏图标分页（与系统设置类窗口一致），窗口标题随当前分页变化。
/// 打开时把应用切到前台，否则无 Dock 图标的应用的窗口会落在其他窗口后面。
@MainActor
final class SettingsWindowController {
    private let preferences: Preferences
    private let store: RepoStore
    private let trashHotKey: GlobalHotKey
    private var window: NSWindow?

    init(preferences: Preferences, store: RepoStore, trashHotKey: GlobalHotKey) {
        self.preferences = preferences
        self.store = store
        self.trashHotKey = trashHotKey
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // 窗口真正上屏后再布局、重画一次，保证首帧里的控件按最终尺寸绘制。
        DispatchQueue.main.async {
            window.contentView?.needsLayout = true
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView?.display()
        }
    }

    private func makeWindow() -> NSWindow {
        let tabs = SettingsTabViewController()
        tabs.tabStyle = .toolbar
        // 不用交叉淡入、窗口也不做尺寸动画：AppKit 的内容视图贴着窗口底边，动画缩放窗口时旧页面会先上下滑一截再淡出，像多了一段动效。
        tabs.transitionOptions = [.allowUserInteraction]
        for tab in SettingsTab.allCases {
            let page = makePage(for: tab)
            page.title = tab.title
            let item = NSTabViewItem(viewController: page)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
            tabs.addTabViewItem(item)
        }

        // 直接按第一页的实际尺寸创建：从 0×0 撑开时，macOS 26 的开关滑块（玻璃材质）会停留在零尺寸，打开后只剩一条色块。
        let initialSize = tabs.tabViewItems.first?.viewController?.view.fittingSize ?? NSSize(width: 520, height: 400)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = tabs
        window.toolbarStyle = .preference
        // 与页面同一种羊皮纸灰，切换分页、窗口伸缩的瞬间也不会露出系统默认底色。
        window.backgroundColor = Palette.parchment
        window.isReleasedWhenClosed = false
        tabs.fitWindowToSelectedTab()
        window.center()
        return window
    }

    private func makePage(for tab: SettingsTab) -> NSViewController {
        switch tab {
        case .general:
            return hosting(GeneralSettingsView(preferences: preferences))
        case .git:
            return hosting(GitSettingsView(preferences: preferences, store: store))
        case .shortcuts:
            return hosting(ShortcutSettingsView(preferences: preferences, trashHotKey: trashHotKey))
        }
    }

    /// 只上报 preferredContentSize，不加尺寸约束，窗口大小由分页控制器统一调整。
    private func hosting<Page: View>(_ page: Page) -> NSViewController {
        let controller = NSHostingController(rootView: page)
        controller.sizingOptions = [.preferredContentSize]
        return controller
    }
}

/// 切换分页或页面内容高度变化时，保持窗口顶边不动、按当前页的高度伸缩窗口。
private final class SettingsTabViewController: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fitWindowToSelectedTab()
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        guard viewController === selectedPage else { return }
        fitWindowToSelectedTab()
    }

    func fitWindowToSelectedTab() {
        guard let window = view.window, let page = selectedPage else { return }
        window.title = page.title ?? ""
        var size = page.preferredContentSize
        if size == .zero { size = page.view.fittingSize }
        guard size.width > 0, size.height > 0 else { return }

        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if frame.size == window.frame.size { return }
        window.setFrame(frame, display: true)
    }

    private var selectedPage: NSViewController? {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex) else { return nil }
        return tabViewItems[selectedTabViewItemIndex].viewController
    }
}
