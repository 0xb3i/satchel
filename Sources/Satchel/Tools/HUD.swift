import AppKit
import SwiftUI

/// 给没有界面的快捷键操作一个短暂反馈：当前屏幕正中的一枚轻量胶囊，
/// 一个灰色小图标加一行字，宽度随内容。按 Apple 悬浮条的做法：毛玻璃上铺一层 72% 的羊皮纸灰，
/// 无描边、无阴影（系统玻璃材质自带高光描边，显得太重）。
@MainActor
final class HUD {
    static let shared = HUD()

    fileprivate static let height: CGFloat = 44

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, title: String, subtitle: String? = nil) {
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let hosting = NSHostingView(rootView: HUDContent(symbol: symbol, title: title, subtitle: subtitle))
        let size = NSSize(width: ceil(hosting.fittingSize.width), height: Self.height)
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = makeContent(hosting, size: size)

        // 跟着鼠标所在的屏幕走，和系统提示出现在“正在用的那块屏幕”上一致。
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let final = NSRect(
            x: (visible.midX - size.width / 2).rounded(),
            y: (visible.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )

        hideWork?.cancel()
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.setFrame(final.offsetBy(dx: 0, dy: -6), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(final, display: true)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.setFrame(final, display: true)
        }

        let work = DispatchWorkItem { [weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    if panel.alphaValue == 0 { panel.orderOut(nil) }
                }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: Self.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    private func makeContent(_ hosting: NSView, size: NSSize) -> NSView {
        let frame = NSRect(origin: .zero, size: size)
        let radius = size.height / 2
        let effect = NSVisualEffectView(frame: frame)
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.maskImage = Self.roundedMask(radius: radius)
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        return effect
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// 一行：灰色小图标 + 常规字重标题 + 可选的灰色补充说明。
private struct HUDContent: View {
    let symbol: String
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(Theme.inkSecondary)
            Text(title)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.ink)
            if let subtitle {
                Text(subtitle)
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 20)
        .frame(height: HUD.height)
        .background(Capsule().fill(Theme.parchment.opacity(0.72)))
    }
}
