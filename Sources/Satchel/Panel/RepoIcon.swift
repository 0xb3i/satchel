import AppKit
import SwiftUI

/// 仓库行左侧的项目图标：优先用仓库自带的图标（扩展 manifest 声明的图标、.icns、AppIcon 图集、icon / logo / favicon），
/// 找不到就用首字母方块。每个仓库不同，能帮助辨认，也让仓库行和下方菜单行共用同一条图标列。
struct RepoIconView: View {
    let url: URL
    let name: String
    var isDimmed = false

    @Environment(\.colorScheme) private var colorScheme
    private static let side: CGFloat = 20

    var body: some View {
        Group {
            switch RepoIconCache.shared.icon(for: url) {
            case .appIcon(let image):
                // .icns 自带圆角外形和留白，原样显示。
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: Self.side, height: Self.side)
            case .artwork(let image, let isDarkInk):
                if isDarkInk && colorScheme == .dark {
                    // 深色笔画的透明图标（如黑色字母 favicon）在深色面板上会消失，垫一块浅色圆角底。
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 12, height: 12)
                        .frame(width: 17, height: 17)
                        .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Color.white.opacity(0.88)))
                        .frame(width: Self.side, height: Self.side)
                } else {
                    // 网页 favicon、扩展图标多是满版方图，缩小一圈并裁成圆角，和 .icns 的视觉大小对齐。
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .frame(width: Self.side, height: Self.side)
                }
            case .none:
                // 首字母方块：半透明灰片底 + 次要灰字，和圆形图标按钮的悬停底同一种灰。
                Text(Self.monogram(for: name))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 17, height: 17)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Theme.chip)
                    )
                    .frame(width: Self.side, height: Self.side)
            }
        }
        .opacity(isDimmed ? 0.7 : 1)
        .accessibilityHidden(true)
    }

    private static func monogram(for name: String) -> String {
        guard let first = name.first(where: { $0.isLetter || $0.isNumber }) else { return "#" }
        return String(first).uppercased()
    }
}

enum RepoIcon {
    case appIcon(NSImage)
    /// isDarkInk：带透明底、可见笔画整体偏暗，深色模式下需要垫底才看得见。
    case artwork(NSImage, isDarkInk: Bool)
}

/// 按仓库路径缓存查找结果（包括“没找到”），只在首次显示时扫一遍浅层目录。
@MainActor
final class RepoIconCache {
    static let shared = RepoIconCache()

    private var cache: [URL: RepoIcon?] = [:]

    func icon(for repo: URL) -> RepoIcon? {
        if let cached = cache[repo] { return cached }
        let found = Self.find(in: repo)
        cache[repo] = found
        return found
    }

    private static let skippedDirectories: Set<String> = [
        "node_modules", ".build", "build", "dist", "out", ".next", "target", "Pods",
        "DerivedData", "vendor", "venv", ".venv", "__pycache__", "coverage", "Tests", "test", "tests",
    ]
    private static let maxDepth = 4
    private static let maxEntries = 4000

    private static func find(in repo: URL) -> RepoIcon? {
        if let declared = extensionManifestIcon(in: repo), let image = NSImage(contentsOf: declared), image.isValid {
            return classify(image)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: repo,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return nil }

        var best: (score: Int, url: URL, isAppIcon: Bool)?
        var visited = 0
        for case let file as URL in enumerator {
            visited += 1
            if visited > maxEntries { break }
            let isDirectory = (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                if skippedDirectories.contains(file.lastPathComponent) || enumerator.level >= maxDepth {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard let candidate = score(file, depth: enumerator.level) else { continue }
            if best == nil || candidate.score > best!.score {
                best = (candidate.score, file, candidate.isAppIcon)
            }
        }
        guard let best, let image = NSImage(contentsOf: best.url), image.isValid else { return nil }
        return best.isAppIcon ? .appIcon(image) : classify(image)
    }

    /// 缩到 64×64 采样。四周都留出 macOS 图标网格那样的透明边（≥ 8%），说明图里已经画好了圆角底板和留白，
    /// 按应用图标原样显示；否则当作满版图标缩小裁圆角。同时判断是否“透明底上的深色笔画”。
    private static func classify(_ image: NSImage) -> RepoIcon {
        let side = 64
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return .artwork(image, isDarkInk: false) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var transparent = 0
        var opaque = 0
        var luminance = 0.0
        var minX = side, minY = side, maxX = -1, maxY = -1
        for x in 0..<side {
            for y in 0..<side {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                if color.alphaComponent < 0.5 {
                    transparent += 1
                } else {
                    opaque += 1
                    luminance += 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard opaque > 0 else { return .artwork(image, isDarkInk: false) }
        let margin = min(minX, minY, side - 1 - maxX, side - 1 - maxY)
        if margin >= side * 8 / 100 { return .appIcon(image) }
        let isDarkInk = transparent > side * side / 4 && luminance / Double(opaque) < 0.3
        return .artwork(image, isDarkInk: isDarkInk)
    }

    /// 浏览器扩展在根目录 manifest.json 的 "icons" 里声明了图标（如 icons/cat-128.png），这是最权威的来源，取最大的一张。
    private static func extensionManifestIcon(in repo: URL) -> URL? {
        let manifest = repo.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifest),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let icons = json["icons"] as? [String: String] else { return nil }
        guard let largest = icons.max(by: { (Int($0.key) ?? 0) < (Int($1.key) ?? 0) }) else { return nil }
        let url = repo.appendingPathComponent(largest.value)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// 只认明确的图标文件名，避免把 icon-candidates.png 这类拼图或截图当成图标。
    private static func score(_ file: URL, depth: Int) -> (score: Int, isAppIcon: Bool)? {
        let name = file.lastPathComponent.lowercased()
        let ext = file.pathExtension.lowercased()
        let stem = (name as NSString).deletingPathExtension
        let penalty = depth * 10

        if ext == "icns" {
            return (1000 + (stem == "appicon" ? 50 : 0) - penalty, true)
        }
        if file.deletingLastPathComponent().lastPathComponent.lowercased().hasSuffix(".appiconset"), ext == "png" {
            return (900 + min(pixelSize(in: stem) ?? 256, 1024) / 4 - penalty, true)
        }
        if stem.range(of: #"^(app[-_]?)?icon([-_@]?\d+(x\d+)?)?$"#, options: .regularExpression) != nil {
            switch ext {
            case "svg": return (700 - penalty, false)
            case "png": return (500 + min(pixelSize(in: stem) ?? 256, 1024) / 4 - penalty, false)
            default: return nil
            }
        }
        if stem.range(of: #"^favicon([-_]\d+(x\d+)?)?$"#, options: .regularExpression) != nil {
            switch ext {
            case "svg": return (600 - penalty, false)
            case "png": return (400 + min(pixelSize(in: stem) ?? 32, 1024) / 4 - penalty, false)
            case "ico": return (200 - penalty, false)
            default: return nil
            }
        }
        if stem == "logo", ext == "svg" || ext == "png" {
            return (450 - penalty, false)
        }
        return nil
    }

    private static func pixelSize(in stem: String) -> Int? {
        guard let range = stem.range(of: #"\d+"#, options: .regularExpression) else { return nil }
        return Int(stem[range])
    }
}
