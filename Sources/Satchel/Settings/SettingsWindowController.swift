import AppKit
import SwiftUI

/// 设置窗口：单例复用。标题栏透明、内容铺满整窗，分页导航由 SwiftUI 根视图里的胶囊负责，不用系统工具栏。
/// 打开时把应用切到前台，否则无 Dock 图标的应用的窗口会落在其他窗口后面。
@MainActor
final class SettingsWindowController {
    private let preferences: Preferences
    private let store: RepoStore
    private let trashHotKey: GlobalHotKey
    private let displaySleepHotKey: GlobalHotKey
    private var window: NSWindow?

    init(preferences: Preferences, store: RepoStore, trashHotKey: GlobalHotKey, displaySleepHotKey: GlobalHotKey) {
        self.preferences = preferences
        self.store = store
        self.trashHotKey = trashHotKey
        self.displaySleepHotKey = displaySleepHotKey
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
        let container = SettingsContainerController()
        let hosting = NSHostingController(rootView: SettingsRootView(
            preferences: preferences,
            store: store,
            trashHotKey: trashHotKey,
            displaySleepHotKey: displaySleepHotKey,
            onHeightChange: { [weak container] in container?.contentHeightDidChange($0) }
        ))
        container.setContent(hosting)

        // 按容器的初始尺寸创建，不从 0×0 撑开，首帧里的控件直接按正常尺寸布局。
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: container.view.frame.size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Satchel 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        // 与页面同一种羊皮纸灰，窗口伸缩的瞬间也不会露出系统默认底色。
        window.backgroundColor = Palette.parchment
        window.isReleasedWhenClosed = false
        window.contentViewController = container
        container.fitWindowToContent()
        window.center()
        return window
    }
}

/// 承载设置内容的容器：宽度交给用户横向拖动；高度始终等于内容的自然高度加上透明标题栏，
/// 切换分页、出现错误提示或拖宽拖窄导致换行时，保持窗口顶边不动、按内容伸缩，并锁住纵向拖动。
/// 不做尺寸动画：AppKit 的内容视图贴着窗口底边，动画缩放窗口时旧页面会先上下滑一截，像多了一段动效。
private final class SettingsContainerController: NSViewController {
    private var content: NSHostingController<SettingsRootView>?
    /// SwiftUI 回报的内容自然高度（不含标题栏）。
    private var contentHeight: CGFloat = 0

    /// 先按一个接近常见分页的高度建窗口（不能从 0 撑开，见 makeWindow），SwiftUI 首次回报内容高度后再精确对齐。
    /// 内容铺满整窗，不能用 sizeThatFits 量高度：无限高的提议会得到无限高。
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: SettingsRootView.idealWidth, height: 380))
    }

    func setContent(_ content: NSHostingController<SettingsRootView>) {
        self.content = content
        // 托管视图默认把理想尺寸当成硬约束，窗口一被拖宽就弹回默认宽度；尺寸统一交给本容器管。
        content.sizingOptions = []
        (content.view as? NSHostingView<SettingsRootView>)?.sizingOptions = []
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.view.topAnchor.constraint(equalTo: view.topAnchor),
            content.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// 在下一轮主循环里改窗口尺寸：回报发生在 SwiftUI 更新或布局过程中，当场改会触发 AppKit 的约束更新死循环。
    func contentHeightDidChange(_ height: CGFloat) {
        let height = ceil(height)
        guard height > 0, height != contentHeight else { return }
        contentHeight = height
        DispatchQueue.main.async { [weak self] in self?.fitWindowToContent() }
    }

    func fitWindowToContent() {
        guard let window = view.window, contentHeight > 0 else { return }
        // 透明标题栏压在内容上方，内容的顶部留白从它下面算起，窗口内容区要多出这一截。
        let titlebar = window.frame.height - window.contentLayoutRect.height
        let height = contentHeight + titlebar
        window.contentMinSize = NSSize(width: SettingsRootView.minWidth, height: height)
        window.contentMaxSize = NSSize(width: 4000, height: height)
        guard abs(view.bounds.height - height) > 0.5 else { return }

        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(width: view.bounds.width, height: height)))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true)
    }
}
