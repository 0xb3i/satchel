import AppKit
import SwiftUI

// 界面设计 tokens，以 Apple 官网的设计语言（VoltAgent/awesome-design-md 收录的 apple/DESIGN.md）为底，整体往“轻、柔、平”收：
// - 只有一种交互色 Action Blue，主操作用实感蓝底白字拉开明暗双态主次权重，状态色只落在小点和行尾符号上；
// - 整体扁平：卡片不加外投影，层级靠底色深浅与 0.5pt 发丝边框；
// - 图标默认次要灰或放在浅蓝圆片里，不用纯黑；
// - 圆角分为 8（紧凑控件、行悬停）、12（控制磁贴与分组卡片）和胶囊三级，按钮按下统一缩到 0.95；
// - 字重阶梯是常规 / 中等 / 半粗；字距交给系统 SF Pro 的光学字距，不再额外收紧。

/// AppKit 层用的颜色（窗口底色、图层颜色）；SwiftUI 通过 `Theme` 取同一份。
enum Palette {
    /// Action Blue；深色界面里换成更亮的 Sky Link Blue，否则沉进底色。
    static let accent = NSColor.dynamic(light: 0x0066CC, dark: 0x2997FF)
    /// 主操作胶囊实底：浅色用 Action Blue，深色用高可读系统蓝，保证主操作始终压过次操作。
    static let accentSolid = NSColor.dynamic(light: 0x0066CC, dark: 0x0A84FF)
    /// 浅蓝底：开启中的控制磁贴、HUD 的图标圆片、录制中的快捷键。
    static let accentWash = NSColor.dynamic(light: 0x0066CC, lightAlpha: 0.10, dark: 0x2997FF, darkAlpha: 0.16)
    /// 浅蓝发丝边：开启中的控制磁贴、录制中的快捷键。
    static let accentBorder = NSColor.dynamic(light: 0x0066CC, lightAlpha: 0.22, dark: 0x2997FF, darkAlpha: 0.30)
    /// 正文与标题共用的近黑墨色，深色模式反转为近白。
    static let ink = NSColor.dynamic(light: 0x1D1D1F, dark: 0xF5F5F7)
    /// 次要文字。在浅色羊皮纸底与深色底上保持清晰可读。
    static let inkSecondary = NSColor.dynamic(light: 0x636368, dark: 0xA1A1A6)
    /// 三级：分支名、披露箭头、无远端等辅助信息；深色模式提亮至 0x8E8E93，避免沉进深灰底。
    static let inkTertiary = NSColor.dynamic(light: 0x86868B, dark: 0x8E8E93)
    /// 面板底：浅色纯白；深色用深灰而不是纯黑，避免面板像一块黑洞。
    static let canvas = NSColor.dynamic(light: 0xFFFFFF, dark: 0x1C1C1E)
    /// 羊皮纸灰：设置窗口底色。
    static let parchment = NSColor.dynamic(light: 0xF5F5F7, dark: 0x161618)
    /// 设置窗口的分组卡片、HUD。
    static let card = NSColor.dynamic(light: 0xFFFFFF, dark: 0x242427)
    /// 平铺的浅灰片：面板的控制磁贴，深色模式比面板底亮一级。
    static let plate = NSColor.dynamic(light: 0xF3F3F5, dark: 0x27272A)
    /// 凹下去的浅灰底：提交说明输入框、快捷键按钮、自定义下拉按钮。
    static let well = NSColor.dynamic(light: 0xF2F3F6, dark: 0x2F2F33)
    /// 分页胶囊里选中的一格：浅色是白片，深色是比槽更亮的灰片。
    static let segment = NSColor.dynamic(light: 0xFFFFFF, dark: 0x48484C)
    /// 卡片与控件外沿的 0.5pt 发丝边框。
    static let hairline = NSColor.dynamic(light: 0x000000, lightAlpha: 0.085, dark: 0xFFFFFF, darkAlpha: 0.09)
    /// 卡片内分割线与区块分隔细线。
    static let divider = NSColor.dynamic(light: 0x000000, lightAlpha: 0.07, dark: 0xFFFFFF, darkAlpha: 0.08)
    /// 行悬停底：极淡的墨色。
    static let hover = NSColor.dynamic(light: 0x1D1D1F, lightAlpha: 0.045, dark: 0xFFFFFF, darkAlpha: 0.07)
    /// 半透明灰片：次操作胶囊、圆形图标按钮底托、首字母方块、分页胶囊的槽。
    static let chip = NSColor.dynamic(light: 0x000000, lightAlpha: 0.065, dark: 0xFFFFFF, darkAlpha: 0.10)
    /// 次操作胶囊文字：深色模式下略柔，避免反差压过主操作。
    static let chipInk = NSColor.dynamic(light: 0x1D1D1F, dark: 0xD8D8DC)

    // 状态色：Apple 系统色的高对比版本，浅色底上的小号符号也能看清。
    // 待推送用黄色系而不是橙色：橙色在浅色底上和落后的红色几乎分不开。
    static let positive = NSColor.dynamic(light: 0x248A3D, dark: 0x30D158)
    static let caution = NSColor.dynamic(light: 0xB25000, dark: 0xFF9F0A)
    static let alert = NSColor.dynamic(light: 0xD70015, dark: 0xFF453A)
    /// 表单校验提示用的克制语义红，比警告红略柔和，长句不刺眼。
    static let alertSoft = NSColor.dynamic(light: 0xC9342B, dark: 0xFF6961)
    static let neutral = NSColor.dynamic(light: 0x8E8E93, dark: 0x98989D)
}

enum Theme {
    static let accent = Color(nsColor: Palette.accent)
    static let accentSolid = Color(nsColor: Palette.accentSolid)
    static let accentWash = Color(nsColor: Palette.accentWash)
    static let accentBorder = Color(nsColor: Palette.accentBorder)
    static let ink = Color(nsColor: Palette.ink)
    static let inkSecondary = Color(nsColor: Palette.inkSecondary)
    static let inkTertiary = Color(nsColor: Palette.inkTertiary)
    static let canvas = Color(nsColor: Palette.canvas)
    static let parchment = Color(nsColor: Palette.parchment)
    static let card = Color(nsColor: Palette.card)
    static let well = Color(nsColor: Palette.well)
    static let plate = Color(nsColor: Palette.plate)
    static let segment = Color(nsColor: Palette.segment)
    static let hairline = Color(nsColor: Palette.hairline)
    static let divider = Color(nsColor: Palette.divider)
    static let hover = Color(nsColor: Palette.hover)
    static let chip = Color(nsColor: Palette.chip)
    static let chipInk = Color(nsColor: Palette.chipInk)
    /// 状态警告红。
    static let alert = Color(nsColor: Palette.alert)
    /// 表单校验报错文字。
    static let alertSoft = Color(nsColor: Palette.alertSoft)

    /// 面板头部与设置窗口的大标题：19pt 半粗。
    static let displayFont = Font.system(size: 19, weight: .semibold)
    /// 设置窗口标题、分组标题：17pt 半粗，对应规范的 body-strong。
    static let titleFont = Font.system(size: 17, weight: .semibold)
    /// 列表行、菜单行、设置项正文：13.5pt 常规。
    static let bodyFont = Font.system(size: 13.5)
    /// 行尾数字、文字链接、按钮文字。
    static let calloutFont = Font.system(size: 12.5)
    /// 分组小标题、页脚、补充说明。
    static let captionFont = Font.system(size: 12)
    static let captionStrongFont = Font.system(size: 12, weight: .semibold)

    enum Radius {
        /// 紧凑控件：行悬停底、下拉按钮、快捷键槽、首字母方块。
        static let small: CGFloat = 8
        /// 控制磁贴、分组卡片：收束至原生 12pt，避免单行卡片变成大药丸。
        static let card: CGFloat = 12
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

/// 胶囊按钮，一律不描边：tinted 是高对比实心蓝底白字的主操作，neutral 是柔和灰片底的次操作。
struct PillButtonStyle: ButtonStyle {
    enum Kind {
        case tinted
        case neutral
    }

    var kind: Kind = .tinted
    var height: CGFloat = 28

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
                .font(.system(size: 12.5, weight: kind == .tinted ? .semibold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(height: height)
                .foregroundStyle(kind == .tinted ? Color.white : Theme.chipInk)
                .background(Capsule().fill(kind == .tinted ? Theme.accentSolid : Theme.chip))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// 开关：自绘的胶囊开关，关闭是浅灰槽、打开是 Action Blue，白色圆钮带一层细影。
/// 不用系统开关：macOS 26 的玻璃材质开关在窗口首次布局或伸缩后会丢掉圆钮，打开时只剩一条蓝色色块。
/// 只有开关本身响应点击，标签不绑定切换，也不显示（设置行左侧已有标题）。
struct CapsuleSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SwitchBody(configuration: configuration)
    }

    private struct SwitchBody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        /// 只画开关本身：设置行的标题已经在左侧，这里不重复显示；无障碍仍按带标题的系统开关读出。
        var body: some View {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? Theme.accent : Theme.chip)
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.18), radius: 1, x: 0, y: 0.5)
                    .padding(2)
            }
            .frame(width: 38, height: 22)
            .contentShape(Capsule())
            .onTapGesture { if isEnabled { configuration.isOn.toggle() } }
            .animation(.easeOut(duration: 0.15), value: configuration.isOn)
            .opacity(isEnabled ? 1 : 0.4)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        }
    }
}

extension View {
    /// 扁平分组卡片的 0.5pt 发丝边框：浅色与深色模式同构，不用外投影制造浮起感。
    func flatCardBorder(radius: CGFloat = Theme.Radius.card, color: Color = Theme.hairline) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(color, lineWidth: 0.5)
        )
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
