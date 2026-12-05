import AppKit
import SwiftUI

// 界面设计 tokens，转译自 Apple 官网的设计语言（VoltAgent/awesome-design-md 收录的 apple/DESIGN.md）：
// - 只有一种交互色 Action Blue：可点的文字链接、主按钮、开关都用它，状态色只落在小点和行尾符号上；
// - 近黑墨色配白底与羊皮纸灰底，用底色变化代替分割线；
// - 圆角只有 8（紧凑工具）、18（分组卡片）和胶囊三级；
// - 界面元素不加阴影、不用装饰渐变，按钮按下统一缩到 0.95；
// - 字重阶梯是常规 / 半粗，不用中等字重；字距交给系统 SF Pro 的光学字距，不再额外收紧。

/// AppKit 层用的颜色（窗口底色、图层颜色）；SwiftUI 通过 `Theme` 取同一份。
enum Palette {
    /// Action Blue；深色界面里换成更亮的 Sky Link Blue，否则沉进底色。
    static let accent = NSColor.dynamic(light: 0x0066CC, dark: 0x2997FF)
    /// 实心按钮的底色：深色模式用 Focus Blue，白字仍有足够对比。
    static let accentFill = NSColor.dynamic(light: 0x0066CC, dark: 0x0071E3)
    /// 正文与标题共用的近黑墨色，深色模式反转为近白。
    static let ink = NSColor.dynamic(light: 0x1D1D1F, dark: 0xF5F5F7)
    /// 次要文字。规范里的 #7A7A7A 用于法律小字，在羊皮纸底上对比不足 4.5:1，这里加深一级。
    static let inkSecondary = NSColor.dynamic(light: 0x6E6E73, dark: 0xA1A1A6)
    /// 三级：披露箭头、无远端等不需要细读的符号。
    static let inkTertiary = NSColor.dynamic(light: 0x86868B, dark: 0x6E6E73)
    /// 主内容底。
    static let canvas = NSColor.dynamic(light: 0xFFFFFF, dark: 0x1D1D1F)
    /// 羊皮纸灰：面板底部的工具区、设置窗口底色。
    static let parchment = NSColor.dynamic(light: 0xF5F5F7, dark: 0x161617)
    /// 设置窗口里的分组卡片。
    static let card = NSColor.dynamic(light: 0xFFFFFF, dark: 0x272729)
    static let hairline = NSColor.dynamic(light: 0xE0E0E0, dark: 0x38383A)
    /// 行悬停底：极淡的墨色。
    static let hover = NSColor.dynamic(light: 0x1D1D1F, lightAlpha: 0.05, dark: 0xFFFFFF, darkAlpha: 0.08)
    /// 半透明灰片：圆形图标按钮的悬停底、首字母方块。
    static let chip = NSColor.dynamic(light: 0xD2D2D7, lightAlpha: 0.64, dark: 0xFFFFFF, darkAlpha: 0.14)

    // 状态色：Apple 系统色的高对比版本，浅色底上的小号符号也能看清。
    static let positive = NSColor.dynamic(light: 0x248A3D, dark: 0x30D158)
    static let caution = NSColor.dynamic(light: 0xC93400, dark: 0xFF9F0A)
    static let alert = NSColor.dynamic(light: 0xD70015, dark: 0xFF453A)
    static let neutral = NSColor.dynamic(light: 0x8E8E93, dark: 0x98989D)
}

enum Theme {
    static let accent = Color(nsColor: Palette.accent)
    static let accentFill = Color(nsColor: Palette.accentFill)
    static let ink = Color(nsColor: Palette.ink)
    static let inkSecondary = Color(nsColor: Palette.inkSecondary)
    static let inkTertiary = Color(nsColor: Palette.inkTertiary)
    static let canvas = Color(nsColor: Palette.canvas)
    static let parchment = Color(nsColor: Palette.parchment)
    static let card = Color(nsColor: Palette.card)
    static let hairline = Color(nsColor: Palette.hairline)
    static let hover = Color(nsColor: Palette.hover)
    static let chip = Color(nsColor: Palette.chip)
    /// 错误提示文字。
    static let alert = Color(nsColor: Palette.alert)

    /// 面板与分组标题：17pt 半粗，对应规范的 body-strong。
    static let titleFont = Font.system(size: 17, weight: .semibold)
    /// 列表行、菜单行、设置项正文：14pt 常规。规范的正文比常规界面大一号，这里同样比 macOS 默认的 13pt 大一号。
    static let bodyFont = Font.system(size: 14)
    /// 行尾数字、文字链接、按钮文字。
    static let calloutFont = Font.system(size: 13)
    /// 分组小标题、页脚、补充说明。
    static let captionFont = Font.system(size: 12)
    static let captionStrongFont = Font.system(size: 12, weight: .semibold)

    enum Radius {
        /// 紧凑工具：行悬停底、首字母方块。
        static let small: CGFloat = 8
        /// 分组卡片。
        static let card: CGFloat = 18
    }

    /// 按下时的缩放比例，所有按钮共用。
    static let pressedScale: CGFloat = 0.95
}

extension NSColor {
    /// 跟随系统明暗切换的颜色，十六进制 RGB。
    static func dynamic(light: Int, lightAlpha: CGFloat = 1, dark: Int, darkAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        }
    }

    convenience init(hex: Int, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

// MARK: - 按钮样式

/// 无边框按钮的统一按下反馈：缩到 0.95，不改颜色。
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 文字链接：纯文字，悬停加下划线。默认是 Action Blue；页脚这类低频入口可以换成次要灰。
struct LinkButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    var font: Font = Theme.calloutFont

    func makeBody(configuration: Configuration) -> some View {
        LinkLabel(configuration: configuration, tint: tint, font: font)
    }

    private struct LinkLabel: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let font: Font

        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(font)
                .underline(isHovered && isEnabled)
                .foregroundStyle(isEnabled ? tint : Theme.inkTertiary)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
                .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// 胶囊按钮：filled 是实心 Action Blue 的主操作，outlined 是蓝色描边的次操作。一屏最多一个实心的。
struct PillButtonStyle: ButtonStyle {
    enum Kind {
        case filled
        case outlined
    }

    var kind: Kind = .filled
    var height: CGFloat = 26

    func makeBody(configuration: Configuration) -> some View {
        PillLabel(configuration: configuration, kind: kind, height: height)
    }

    private struct PillLabel: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        let height: CGFloat

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(Theme.calloutFont)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: height)
                .foregroundStyle(kind == .filled ? Color.white : Theme.accent)
                .background(Capsule().fill(kind == .filled ? Theme.accentFill : Color.clear))
                .overlay(Capsule().strokeBorder(kind == .outlined ? Theme.accent : Color.clear, lineWidth: 1))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
