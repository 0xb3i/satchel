import AppKit
import SwiftUI

// 界面设计 tokens，以 Apple 官网的设计语言（VoltAgent/awesome-design-md 收录的 apple/DESIGN.md）为底，整体往“轻、柔”收：
// - 只有一种交互色 Action Blue，主操作用浅蓝底蓝字而不是实心色块，状态色只落在小点和行尾符号上；
// - 不铺大面积深色块，不描边：层级靠字号、留白、底色深浅，浮起的白片只加一层极淡投影；
// - 图标默认次要灰或放在浅蓝圆片里，不用纯黑；
// - 圆角只有 8（紧凑工具）、16（磁贴与分组卡片）和胶囊三级，按钮按下统一缩到 0.95；
// - 字重阶梯是常规 / 中等 / 半粗；字距交给系统 SF Pro 的光学字距，不再额外收紧。

/// AppKit 层用的颜色（窗口底色、图层颜色）；SwiftUI 通过 `Theme` 取同一份。
enum Palette {
    /// Action Blue；深色界面里换成更亮的 Sky Link Blue，否则沉进底色。
    static let accent = NSColor.dynamic(light: 0x0066CC, dark: 0x2997FF)
    /// 浅蓝底：主操作胶囊、开启中的控制磁贴、HUD 的图标圆片、录制中的快捷键。
    static let accentWash = NSColor.dynamic(light: 0x0066CC, lightAlpha: 0.11, dark: 0x2997FF, darkAlpha: 0.2)
    /// 正文与标题共用的近黑墨色，深色模式反转为近白。
    static let ink = NSColor.dynamic(light: 0x1D1D1F, dark: 0xF5F5F7)
    /// 次要文字。规范里的 #7A7A7A 用于法律小字，在羊皮纸底上对比不足 4.5:1，这里加深一级。
    static let inkSecondary = NSColor.dynamic(light: 0x6E6E73, dark: 0xA1A1A6)
    /// 三级：披露箭头、无远端等不需要细读的符号。
    static let inkTertiary = NSColor.dynamic(light: 0x86868B, dark: 0x6E6E73)
    /// 面板底：浅色纯白；深色用深灰而不是纯黑，避免面板像一块黑洞。
    static let canvas = NSColor.dynamic(light: 0xFFFFFF, dark: 0x1C1C1E)
    /// 羊皮纸灰：设置窗口底色。
    static let parchment = NSColor.dynamic(light: 0xF5F5F7, dark: 0x161617)
    /// 浮起的白片：设置窗口的分组卡片、HUD。
    static let card = NSColor.dynamic(light: 0xFFFFFF, dark: 0x2A2A2E)
    /// 平铺的浅灰片：面板的控制磁贴，深色模式比面板底亮一级。
    static let plate = NSColor.dynamic(light: 0xF2F2F4, dark: 0x2C2C2F)
    /// 凹下去的浅灰底：提交说明输入框、快捷键按钮。深色模式比卡片亮一级，放在卡片里也看得出来。
    static let well = NSColor.dynamic(light: 0xF2F3F6, dark: 0x3A3A3E)
    /// 分页胶囊里选中的一格：浅色是白片，深色是比槽更亮的灰片。
    static let segment = NSColor.dynamic(light: 0xFFFFFF, dark: 0x636366)
    /// 卡片内行与行之间的细线。
    static let hairline = NSColor.dynamic(light: 0xE0E0E0, dark: 0x38383A)
    /// 行悬停底：极淡的墨色。
    static let hover = NSColor.dynamic(light: 0x1D1D1F, lightAlpha: 0.05, dark: 0xFFFFFF, darkAlpha: 0.08)
    /// 半透明灰片：次操作胶囊、圆形图标按钮的悬停底、首字母方块、分页胶囊的槽。
    static let chip = NSColor.dynamic(light: 0xD2D2D7, lightAlpha: 0.64, dark: 0xFFFFFF, darkAlpha: 0.14)

    // 状态色：Apple 系统色的高对比版本，浅色底上的小号符号也能看清。
    // 待推送用黄色系而不是橙色：橙色在浅色底上和落后的红色几乎分不开。
    static let positive = NSColor.dynamic(light: 0x248A3D, dark: 0x30D158)
    static let caution = NSColor.dynamic(light: 0xB25000, dark: 0xFFD60A)
    static let alert = NSColor.dynamic(light: 0xD70015, dark: 0xFF453A)
    static let neutral = NSColor.dynamic(light: 0x8E8E93, dark: 0x98989D)
}

enum Theme {
    static let accent = Color(nsColor: Palette.accent)
    static let accentWash = Color(nsColor: Palette.accentWash)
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
    static let hover = Color(nsColor: Palette.hover)
    static let chip = Color(nsColor: Palette.chip)
    /// 错误提示文字。
    static let alert = Color(nsColor: Palette.alert)

    /// 面板头部与设置窗口的大标题：20pt 半粗。比规范的展示级标题小一号，避免在小面板里压得太重。
    static let displayFont = Font.system(size: 20, weight: .semibold)
    /// 设置窗口标题、分组标题：17pt 半粗，对应规范的 body-strong。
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
        /// 控制磁贴、分组卡片。
        static let card: CGFloat = 16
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

/// 胶囊按钮，一律不描边：tinted 是浅蓝底蓝字的主操作，neutral 是灰片底墨色字的次操作。
struct PillButtonStyle: ButtonStyle {
    enum Kind {
        case tinted
        case neutral
    }

    var kind: Kind = .tinted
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
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: height)
                .foregroundStyle(kind == .tinted ? Theme.accent : Theme.ink)
                .background(Capsule().fill(kind == .tinted ? Theme.accentWash : Theme.chip))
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
    /// 浮起的白片（设置卡片）的投影，只表示层级、不描边：
    /// 一层贴边的细影勾出白底上的轮廓，一层散开的淡影把它托起来。
    /// 深色模式里投影几乎看不见，靠白片与底色的深浅区分。
    func raisedShadow() -> some View {
        shadow(color: .black.opacity(0.05), radius: 1, x: 0, y: 0.5)
            .shadow(color: .black.opacity(0.06), radius: 10, x: 0, y: 3)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
