import Foundation

/// 在给定文件夹下查找 Git 仓库：找到仓库就不再往里走，跳过隐藏目录和常见的依赖/构建目录。
enum RepoScanner {
    static let maxDepth = 3

    private static let skippedNames: Set<String> = [
        "node_modules", "Pods", "Carthage", "DerivedData", "build", "dist", "vendor", "target", "venv",
    ]

    static func scan(roots: [URL], maxDepth: Int = maxDepth) -> [URL] {
        var found: [URL] = []
        var seen = Set<String>()
        for root in roots {
            visit(root.standardizedFileURL, depth: 0, maxDepth: maxDepth, found: &found, seen: &seen)
        }
        return found
    }

    static func isRepository(_ url: URL) -> Bool {
        // 普通仓库是 .git 目录，worktree 与子模块是 .git 文件，两种都算。
        FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path)
    }

    private static func visit(_ url: URL, depth: Int, maxDepth: Int, found: inout [URL], seen: inout Set<String>) {
        guard !seen.contains(url.path) else { return }
        seen.insert(url.path)

        if isRepository(url) {
            found.append(url)
            return
        }
        guard depth < maxDepth else { return }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }

        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard !skippedNames.contains(child.lastPathComponent),
                  let values = try? child.resourceValues(forKeys: Set(keys)),
                  values.isDirectory == true,
                  values.isPackage != true,
                  values.isSymbolicLink != true else { continue }
            visit(child, depth: depth + 1, maxDepth: maxDepth, found: &found, seen: &seen)
        }
    }
}
