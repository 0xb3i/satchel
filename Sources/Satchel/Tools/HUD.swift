import AppKit
import SwiftUI

/// 给没有界面的快捷键操作一个短暂反馈。样式对齐 macOS 26 的系统提示（音量、亮度）：
/// 出现在当前屏幕右上角、菜单栏下方的小卡片，玻璃材质，左侧图标、右侧标题与说明。
@MainActor
final class HUD {
    static let shared = HUD()

    private static let size = NSSize(width: 288, height: 64)
    private static let cornerRadius: CGFloat = 20
    private static let margin: CGFloat = 10

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, title: String, subtitle: String? = nil) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = makeContent(HUDContent(symbol: symbol, title: title, subtitle: subtitle))
        panel.invalidateShadow()

        // 跟着鼠标所在的屏幕走，和系统提示出现在“正在用的那块屏幕”上一致。
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let final = NSRect(
            x: visible.maxX - Self.size.width - Self.margin,
            y: visible.maxY - Self.size.height - Self.margin,
            width: Self.size.width,
            height: Self.size.height
        )

        hideWork?.cancel()
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.setFrame(final.offsetBy(dx: 0, dy: 8), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    /// macOS 26 用系统玻璃材质；更早的系统退回毛玻璃。
    private func makeContent(_ content: HUDContent) -> NSView {
        let frame = NSRect(origin: .zero, size: Self.size)
        let hosting = NSHostingView(rootView: content)
        hosting.frame = frame

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = Self.cornerRadius
            glass.contentView = hosting
            return glass
        }

        let effect = NSVisualEffectView(frame: frame)
        effect.material = .hudWindow
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.maskImage = Self.roundedMask(radius: Self.cornerRadius)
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

private struct HUDContent: View {
    let symbol: String
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.primary.opacity(0.08)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
