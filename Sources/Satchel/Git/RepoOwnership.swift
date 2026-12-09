import Foundation

/// 判断一个本地 Git 仓库是否属于当前用户自己管理：
/// - 没有任何 remote（本地新建仓库）或仅指向本地路径的仓库，视为自有；
/// - 只要任意一个 remote 的归属账号（owner）匹配当前用户账号列表（大小写不敏感），视为自有；
/// - 全部 remote 都指向他人账号（如外部克隆的开源仓库）时，视为外部仓库。
enum RepoOwnership {
    /// 判断仓库是否属于 `owners`（小写归一化集合）。
    /// `owners` 为空时无法判断归属，默认放行以避免误清空列表。
    static func isOwnedRepository(_ repoURL: URL, owners: Set<String>) -> Bool {
        guard !owners.isEmpty else { return true }
        let remotes = remoteURLs(of: repoURL)
        if remotes.isEmpty { return true }

        var sawExternalHost = false
        for raw in remotes {
            guard let owner = extractOwner(fromRemoteURL: raw) else {
                // 本地路径（/path、file:// 等）不视为外部他人仓库。
                if isLocalRemoteURL(raw) { return true }
                continue
            }
            sawExternalHost = true
            if owners.contains(owner.lowercased()) {
                return true
            }
        }
        return !sawExternalHost
    }

    /// 合并用户手动填写的账号列表与本机自动探测的账号；用户填了内容时以用户填写为准，留空时自动探测。
    static func effectiveOwners(configured: String, detected: [String] = detectLocalOwners()) -> Set<String> {
        let custom = parseOwnerList(configured)
        if !custom.isEmpty { return Set(custom) }
        return Set(detected.map { $0.lowercased() })
    }

    /// 解析逗号、空格或换行分隔的账号列表（小写去重）。
    static func parseOwnerList(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",，;；\n\t ")
        var seen = Set<String>()
        var result: [String] = []
        for token in raw.components(separatedBy: separators) {
            let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                .lowercased()
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    /// 自动从本机 Git 全局配置与 GitHub CLI 配置探测当前用户的仓库归属账号（纯文件读取，不启子进程）。
    static func detectLocalOwners(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        var seen = Set<String>()
        var owners: [String] = []
        func appendOwner(_ raw: String?) {
            guard let raw else { return }
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !clean.contains(where: \.isWhitespace) else { return }
            if seen.insert(clean.lowercased()).inserted {
                owners.append(clean)
            }
        }

        // 1. ~/.gitconfig 中的 github.user 与 user.email（GitHub noreply 格式）
        var fallbackUserName: String?
        let gitconfigURL = homeDirectory.appendingPathComponent(".gitconfig")
        if let content = try? String(contentsOf: gitconfigURL, encoding: .utf8) {
            let parsed = parseGitConfig(content)
            appendOwner(parsed["github.user"])
            if let email = parsed["user.email"] {
                appendOwner(extractGitHubUsername(fromNoreplyEmail: email))
            }
            fallbackUserName = parsed["user.name"]
        }

        // 2. ~/.config/gh/hosts.yml 中的登录用户名
        let ghHostsURL = homeDirectory.appendingPathComponent(".config/gh/hosts.yml")
        if let ghContent = try? String(contentsOf: ghHostsURL, encoding: .utf8) {
            for user in parseGHHostsUsers(ghContent) {
                appendOwner(user)
            }
        }

        // 3. 若以上可靠来源均未命中，再回退到无空格的 user.name
        if owners.isEmpty {
            appendOwner(fallbackUserName)
        }

        return owners
    }

    /// 从仓库的 `.git/config`（兼容 worktree / submodule 的 `.git` 文件）读取所有 remote URL。
    static func remoteURLs(of repoURL: URL) -> [String] {
        guard let configURL = gitConfigURL(for: repoURL),
              let content = try? String(contentsOf: configURL, encoding: .utf8) else {
            return []
        }
        return parseRemoteURLs(fromGitConfig: content)
    }

    /// 解析 Git remote URL 的归属账号（owner / group）。
    /// 支持 HTTPS/HTTP、SCP 风格 SSH (`git@host:owner/repo`) 与 `ssh://git@host[:port]/owner/repo`。
    static func extractOwner(fromRemoteURL raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLocalRemoteURL(trimmed) else { return nil }

        // 1. 标准 URL：https://github.com/owner/repo.git 或 ssh://git@github.com:22/owner/repo.git
        if trimmed.contains("://") {
            guard let url = URL(string: trimmed),
                  let host = url.host, !host.isEmpty else { return nil }
            let segments = url.path
                .split(separator: "/")
                .map(String.init)
                .filter { !$0.isEmpty }
            // 至少包含 owner/repo 两段
            guard segments.count >= 2 else { return nil }
            return segments[0]
        }

        // 2. SCP 风格 SSH：git@github.com:owner/repo.git 或 host-alias:owner/repo
        if let colon = trimmed.firstIndex(of: ":") {
            let left = trimmed[..<colon]
            guard !left.isEmpty, !left.contains("/") else { return nil }
            let pathPart = trimmed[trimmed.index(after: colon)...]
            let segments = pathPart
                .split(separator: "/")
                .map(String.init)
                .filter { !$0.isEmpty }
            guard segments.count >= 2 else { return nil }
            return segments[0]
        }

        return nil
    }

    static func extractGitHubUsername(fromNoreplyEmail email: String) -> String? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = "@users.noreply.github.com"
        guard trimmed.lowercased().hasSuffix(suffix) else { return nil }
        let localPart = String(trimmed.dropLast(suffix.count))
        guard !localPart.isEmpty else { return nil }
        if let plus = localPart.lastIndex(of: "+") {
            let username = String(localPart[localPart.index(after: plus)...])
            return username.isEmpty ? nil : username
        }
        return localPart
    }

    // MARK: - 内部解析

    private static func isLocalRemoteURL(_ raw: String) -> Bool {
        raw.hasPrefix("/") || raw.hasPrefix("~") || raw.hasPrefix("./") || raw.hasPrefix("../") || raw.hasPrefix("file://")
    }

    private static func gitConfigURL(for repoURL: URL) -> URL? {
        let dotGit = repoURL.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDir) else { return nil }
        if isDir.boolValue {
            return dotGit.appendingPathComponent("config")
        }
        // worktree 或 submodule 的 .git 是文本文件："gitdir: <path>"
        guard let text = try? String(contentsOf: dotGit, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.lowercased().hasPrefix("gitdir:") else { continue }
            let rawPath = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
            let gitDir: URL = rawPath.hasPrefix("/")
                ? URL(fileURLWithPath: rawPath)
                : repoURL.appendingPathComponent(rawPath).standardizedFileURL
            let directConfig = gitDir.appendingPathComponent("config")
            if FileManager.default.fileExists(atPath: directConfig.path) {
                return directConfig
            }
            // worktree 的 config 通常位于 commondir 指向的主 .git 目录
            let commondirFile = gitDir.appendingPathComponent("commondir")
            if let commonRel = try? String(contentsOf: commondirFile, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !commonRel.isEmpty {
                let commonDir = commonRel.hasPrefix("/")
                    ? URL(fileURLWithPath: commonRel)
                    : gitDir.appendingPathComponent(commonRel).standardizedFileURL
                return commonDir.appendingPathComponent("config")
            }
            return directConfig
        }
        return nil
    }

    static func parseRemoteURLs(fromGitConfig content: String) -> [String] {
        var inRemoteSection = false
        var urls: [String] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                let inner = line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                inRemoteSection = inner.lowercased().hasPrefix("remote ")
                continue
            }
            guard inRemoteSection, let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            guard key == "url" || key == "pushurl" else { continue }
            let value = line[line.index(after: eq)...]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !value.isEmpty {
                urls.append(value)
            }
        }
        return urls
    }

    private static func parseGitConfig(_ content: String) -> [String: String] {
        var section = ""
        var values: [String: String] = [:]
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                section = line.dropFirst().dropLast()
                    .trimmingCharacters(in: .whitespaces)
                    .split(separator: " ")
                    .first
                    .map { $0.lowercased() } ?? ""
                continue
            }
            guard !section.isEmpty, let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: eq)...]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            values["\(section).\(key)"] = val
        }
        return values
    }

    private static func parseGHHostsUsers(_ content: String) -> [String] {
        var users: [String] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("user:") else { continue }
            let val = line.dropFirst("user:".count)
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !val.isEmpty {
                users.append(val)
            }
        }
        return users
    }
}
