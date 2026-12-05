import AppKit

/// 菜单栏的挎包图标，和应用图标同一造型：包身、翻盖接缝、提手、居中的搭扣。
/// 画成 1.5pt 线宽的模板图，由系统按菜单栏明暗着色；右上角留给状态小点。
enum SatchelGlyph {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let line: CGFloat = 1.5

            // 包身
            let body = NSBezierPath(roundedRect: NSRect(x: 2.25, y: 2.25, width: 13.5, height: 10.25), xRadius: 2.75, yRadius: 2.75)
            body.lineWidth = line
            body.stroke()

            // 提手：包身上方的半个圆角矩形，两脚插进包身上沿。
            let handle = NSBezierPath()
            handle.move(to: NSPoint(x: 6.5, y: 12.5))
            handle.line(to: NSPoint(x: 6.5, y: 13.75))
            handle.appendArc(withCenter: NSPoint(x: 8.25, y: 13.75), radius: 1.75, startAngle: 180, endAngle: 90, clockwise: true)
            handle.line(to: NSPoint(x: 9.75, y: 15.5))
            handle.appendArc(withCenter: NSPoint(x: 9.75, y: 13.75), radius: 1.75, startAngle: 90, endAngle: 0, clockwise: true)
            handle.line(to: NSPoint(x: 11.5, y: 12.5))
            handle.lineWidth = line
            handle.stroke()

            // 翻盖接缝：从两侧弯到中间的圆弧舌形。
            let seam = NSBezierPath()
            seam.move(to: NSPoint(x: 3, y: 10.5))
            seam.curve(to: NSPoint(x: 9, y: 6.75), controlPoint1: NSPoint(x: 3.75, y: 8), controlPoint2: NSPoint(x: 6.25, y: 6.75))
            seam.curve(to: NSPoint(x: 15, y: 10.5), controlPoint1: NSPoint(x: 11.75, y: 6.75), controlPoint2: NSPoint(x: 14.25, y: 8))
            seam.lineWidth = line
            seam.stroke()

            // 搭扣：压在翻盖下沿正中。
            NSBezierPath(roundedRect: NSRect(x: 7.25, y: 5, width: 3.5, height: 3.5), xRadius: 1, yRadius: 1).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Satchel"
        return image
    }()
}
