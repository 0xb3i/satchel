import AppKit
import SwiftUI

/// 给没有界面的快捷键操作一个短暂反馈：当前屏幕正中的一枚胶囊，左侧浅蓝圆片图标、右侧一行字，宽度随内容。
/// 跟随系统明暗，与面板的控制磁贴同一写法：毛玻璃上铺一层白片（深色模式是灰片）。
/// 保持扁平：不用系统窗口的大范围投影，只靠一圈半透明细描边和一层极淡的短投影从任意背景上分离出来。
@MainActor
final class HUD {
    static let shared = HUD()

    fileprivate static let height: CGFloat = 52
    /// 胶囊四周给极淡投影留的透明边距；窗口比胶囊大这一圈。
    private static let shadowInset: CGFloat = 6

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, title: String, subtitle: String? = nil) {
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let hosting = NSHostingView(rootView: HUDContent(symbol: symbol, title: title, subtitle: subtitle))
        let size = NSSize(width: ceil(hosting.fittingSize.width), height: Self.height)
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = makeContent(hosting, size: size)
        let outer = NSSize(width: size.width + Self.shadowInset * 2, height: size.height + Self.shadowInset * 2)

        // 跟着鼠标所在的屏幕走，和系统提示出现在“正在用的那块屏幕”上一致。
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let final = NSRect(
            x: (visible.midX - outer.width / 2).rounded(),
            y: (visible.midY - outer.height / 2).rounded(),
            width: outer.width,
            height: outer.height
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
        // 系统窗口投影又大又深，显得立体；投影改由内容自己画。
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    private func makeContent(_ hosting: NSView, size: NSSize) -> NSView {
        let inset = Self.shadowInset
        let radius = size.height / 2
        let frame = NSRect(x: inset, y: inset, width: size.width, height: size.height)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: size.width + inset * 2, height: size.height + inset * 2))
        container.wantsLayer = true
        // 只在胶囊外沿铺一层极淡、短距离的投影，用来在白底上勾出轮廓，不制造悬浮感。
        let shadow = CALayer()
        shadow.frame = frame
        shadow.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: radius, cornerHeight: radius, transform: nil)
        shadow.shadowColor = NSColor.black.cgColor
        shadow.shadowOpacity = 0.06
        shadow.shadowRadius = 3
        shadow.shadowOffset = CGSize(width: 0, height: -1)
        container.layer?.addSublayer(shadow)

        let effect = NSVisualEffectView(frame: frame)
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.maskImage = Self.roundedMask(radius: radius)
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        container.addSubview(effect)
        return container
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

/// 一行：浅蓝圆片图标 + 常规字重标题 + 可选的灰色补充说明。
private struct HUDContent: View {
    let symbol: String
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.accentWash))
            HStack(spacing: 8) {
                Text(title)
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.bodyFont)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, 9)
        .padding(.trailing, 22)
        .frame(height: HUD.height)
        .background(Capsule().fill(Theme.card.opacity(0.85)))
        .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.08), lineWidth: 0.5))
    }
}
