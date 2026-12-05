#!/usr/bin/env swift
// 绘制 Satchel 的应用图标，输出 assets/app-icon.png（1024px）和 Resources/AppIcon.icns。
// 用法：swift scripts/render-icon.swift
//
// 标记是一枚右上角留出缺口的圆环，缺口里嵌一颗 Action Blue 圆点：圆环代表收拢在一处的零碎工具，
// 圆点就是菜单栏上的状态灯（菜单栏模板图 Sources/Satchel/Panel/SatchelGlyph.swift 用同一造型，圆点按状态着色）。
// 近黑底板只有极轻的上下渐变，不加描边、高光和投影。各尺寸直接按矢量重绘，不从大图缩小。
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

/// 底板上下两端（近黑）、圆环（近白）、圆点（深色表面上的 Action Blue）。
let colors = (baseTop: 0x2E2E30, baseBottom: 0x0F0F11, ring: 0xF5F5F7, dot: 0x2997FF)

/// macOS 图标网格：1024 画布里 824 见方的连续圆角底板，用 n=4 的超椭圆近似。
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

/// 圆周上的点（坐标系 y 向下，角度 0 指向右，-90 指向上）。
func point(on center: CGPoint, radius: CGFloat, degrees: Double) -> CGPoint {
    CGPoint(
        x: center.x + radius * CGFloat(cos(degrees * .pi / 180)),
        y: center.y + radius * CGFloat(sin(degrees * .pi / 180))
    )
}

func drawIcon(in ctx: CGContext) {
    // 底板
    ctx.saveGState()
    ctx.addPath(squircle(in: CGRect(x: 100, y: 100, width: 824, height: 824)))
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(colors.baseTop), color(colors.baseBottom)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    // 圆环：右上角留 64° 缺口，两端圆头。
    let center = CGPoint(x: 512, y: 512)
    let radius: CGFloat = 228
    let gapStart = -77.0, gapEnd = -13.0
    let ring = CGMutablePath()
    ring.move(to: point(on: center, radius: radius, degrees: gapEnd))
    for degrees in stride(from: gapEnd, through: gapStart + 360, by: 0.5) {
        ring.addLine(to: point(on: center, radius: radius, degrees: degrees))
    }
    ctx.setStrokeColor(color(colors.ring))
    ctx.setLineWidth(84)
    ctx.setLineCap(.round)
    ctx.addPath(ring)
    ctx.strokePath()

    // 状态点：嵌在缺口正中。
    let dot = point(on: center, radius: radius, degrees: (gapStart + gapEnd) / 2)
    ctx.setFillColor(color(colors.dot))
    ctx.fillEllipse(in: CGRect(x: dot.x - 54, y: dot.y - 54, width: 108, height: 108))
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
