#!/usr/bin/env swift
// 绘制 Satchel 的应用图标，输出 assets/app-icon.png（1024px）和 Resources/AppIcon.icns。
// 用法：swift scripts/render-icon.swift
//
// 造型与菜单栏模板图（Sources/Satchel/Panel/SatchelGlyph.swift）一致：提手、圆弧舌形翻盖、包身、居中搭扣。
// 配色取自 Apple 设计语言：近黑墨色的包身放在近白底板上，搭扣是唯一的彩色，用 Action Blue 在深色表面上的亮色版本。
// 底板只有极轻的上下渐变，不加描边、高光和投影。各尺寸直接按矢量重绘，不从大图缩小。
import AppKit

let scriptURL = URL(fileURLWithPath: #filePath)
let root = scriptURL.deletingLastPathComponent().deletingLastPathComponent()

func color(_ hex: Int) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

/// 底板上下两端、包身（近黑墨色）、搭扣（深色表面上的 Action Blue）。
let colors = (baseTop: 0xFFFFFF, baseBottom: 0xE8E8ED, bag: 0x1D1D1F, clasp: 0x2997FF)

/// macOS 图标网格：1024 画布里 824 见方的连续圆角底板，用超椭圆近似。
func squircle(in rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let n = 4.0
    let a = rect.width / 2, b = rect.height / 2
    let steps = 720
    for i in 0...steps {
        let t = Double(i) / Double(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = rect.midX + a * CGFloat(copysign(pow(abs(c), 2 / n), c))
        let y = rect.midY + b * CGFloat(copysign(pow(abs(s), 2 / n), s))
        i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
    }
    path.closeSubpath()
    return path
}

/// 四个角半径可以不同的圆角矩形（坐标系 y 向下）。
func roundedRect(_ r: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: r.midX, y: r.minY))
    path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: top)
    path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: bottom)
    path.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: bottom)
    path.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: top)
    path.closeSubpath()
    return path
}

func drawIcon(in ctx: CGContext) {
    // 底板
    let base = squircle(in: CGRect(x: 100, y: 100, width: 824, height: 824))
    ctx.saveGState()
    ctx.addPath(base)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(colors.baseTop), color(colors.baseBottom)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    let bag = CGRect(x: 262, y: 404, width: 500, height: 356)

    // 提手：44px 粗、矮而宽的半个圆角矩形，两脚插进包身上沿。
    ctx.setStrokeColor(color(colors.bag))
    ctx.setLineWidth(44)
    let handle = CGMutablePath()
    handle.move(to: CGPoint(x: 404, y: bag.minY + 12))
    handle.addArc(tangent1End: CGPoint(x: 404, y: 322), tangent2End: CGPoint(x: 620, y: 322), radius: 60)
    handle.addArc(tangent1End: CGPoint(x: 620, y: 322), tangent2End: CGPoint(x: 620, y: bag.minY + 12), radius: 60)
    handle.addLine(to: CGPoint(x: 620, y: bag.minY + 12))
    ctx.addPath(handle)
    ctx.strokePath()

    // 包身
    ctx.setFillColor(color(colors.bag))
    ctx.addPath(roundedRect(bag, top: 84, bottom: 84))
    ctx.fillPath()

    // 翻盖：下沿是圆弧舌形，沿翻盖轮廓用底板渐变“刻”出一道接缝。
    // 翻盖外框向上、向两侧各放出一截，只让下沿弧线的接缝落在包身里，上沿和两侧的描边都被包身裁掉。
    let flapBottom: CGFloat = 628
    let flapFrame = CGRect(x: bag.minX - 11, y: bag.minY - 60, width: bag.width + 22, height: flapBottom - bag.minY + 60)
    let flap = roundedRect(flapFrame, top: 0, bottom: 158)
    ctx.saveGState()
    ctx.addPath(roundedRect(bag, top: 84, bottom: 84))
    ctx.clip()
    ctx.addPath(flap)
    ctx.setLineWidth(22)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    // 搭扣：压在翻盖下沿正中的蓝色圆角块。
    ctx.setFillColor(color(colors.clasp))
    let clasp = CGRect(x: 512 - 62, y: flapBottom - 58, width: 124, height: 112)
    ctx.addPath(CGPath(roundedRect: clasp, cornerWidth: 34, cornerHeight: 34, transform: nil))
    ctx.fillPath()
}

func render(pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    // 统一在 1024 坐标系里作画，y 轴朝下。
    let scale = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: scale, y: -scale)
    drawIcon(in: ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let fileManager = FileManager.default

let iconset = fileManager.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try render(pixels: 1024).write(to: root.appendingPathComponent("assets/app-icon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil 失败\n".data(using: .utf8)!)
    exit(1)
}
print("已生成 assets/app-icon.png 与 Resources/AppIcon.icns")
