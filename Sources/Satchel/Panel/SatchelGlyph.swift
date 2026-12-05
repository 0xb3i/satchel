import AppKit

/// 菜单栏标记，与应用图标同一造型：右上角留缺口的圆环，缺口里一颗圆点。
/// 圆环画成模板图由系统按菜单栏明暗着色；圆点位置由 `dotCenter` 给出，
/// 菜单栏控制器在同一位置叠一颗彩色状态点，没有可报告的状态时露出模板里的圆点，标记依然完整。
enum SatchelGlyph {
    static let size = NSSize(width: 18, height: 18)
    /// 圆点的中心，相对图像中心的偏移（x 向右、y 向上）。
    static let dotOffset = NSPoint(x: dotCenter.x - size.width / 2, y: dotCenter.y - size.height / 2)
    static let dotDiameter: CGFloat = 5

    private static let center = NSPoint(x: 9, y: 9)
    private static let radius: CGFloat = 6
    /// 缺口两端的角度（y 向上的坐标系，0° 指向右）；菜单栏尺寸下缺口比应用图标开得大，
    /// 圆点与圆环端头之间才留得出 1pt 以上的空隙，叠上彩色状态点后也不粘连。
    private static let gapStart: CGFloat = 2
    private static let gapEnd: CGFloat = 88
    private static var dotCenter: NSPoint {
        let angle = (gapStart + gapEnd) / 2 * .pi / 180
        return NSPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    static let image: NSImage = {
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.set()
            let ring = NSBezierPath()
            ring.appendArc(withCenter: center, radius: radius, startAngle: gapEnd, endAngle: gapStart + 360, clockwise: false)
            ring.lineWidth = 1.75
            ring.lineCapStyle = .round
            ring.stroke()

            NSBezierPath(ovalIn: NSRect(
                x: dotCenter.x - dotDiameter / 2,
                y: dotCenter.y - dotDiameter / 2,
                width: dotDiameter,
                height: dotDiameter
            )).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Satchel"
        return image
    }()
}
