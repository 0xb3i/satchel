import Foundation

/// `git status --porcelain=v2 --branch` 的解析结果。
struct RepoStatus: Equatable, Sendable {
    /// 当前分支；游离 HEAD 时为 nil。
    var branch: String?
    var upstream: String?
    var ahead = 0
    var behind = 0
    /// 未提交的改动数（含未跟踪文件）。
    var changes = 0
    /// 配置了上游，但远端分支已经不存在（没有 branch.ab 行）。
    var upstreamGone = false
    /// 有改动的文件路径（相对仓库根目录），用来生成默认提交说明。
    var changedPaths: [String] = []
    /// 仓库配置的远端名（`git remote`）。
    var remotes: [String] = []
    /// 当前分支没有上游时，还不在任何远端上的提交数；有上游时看 ahead。
    var unpublished = 0
    /// 当前分支以外、有提交还没推到远端的本地分支。
    var otherUnpushed: [UnpushedBranch] = []

    init(
        branch: String? = nil,
        upstream: String? = nil,
        ahead: Int = 0,
        behind: Int = 0,
        changes: Int = 0,
        upstreamGone: Bool = false,
        changedPaths: [String] = [],
        remotes: [String] = [],
        unpublished: Int = 0,
        otherUnpushed: [UnpushedBranch] = []
    ) {
        self.branch = branch
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
        self.changes = changes
        self.upstreamGone = upstreamGone
        self.changedPaths = changedPaths
        self.remotes = remotes
        self.unpublished = unpublished
        self.otherUnpushed = otherUnpushed
    }

    init(porcelainV2 output: String) {
        var sawAheadBehind = false
        for line in output.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("# branch.head ") {
                let head = String(line.dropFirst("# branch.head ".count))
                branch = head == "(detached)" ? nil : head
            } else if line.hasPrefix("# branch.upstream ") {
                upstream = String(line.dropFirst("# branch.upstream ".count))
            } else if line.hasPrefix("# branch.ab ") {
                sawAheadBehind = true
                let parts = line.dropFirst("# branch.ab ".count).split(separator: " ")
                if parts.count == 2 {
                    ahead = Int(parts[0].dropFirst()) ?? 0
                    behind = Int(parts[1].dropFirst()) ?? 0
                }
            } else if !line.hasPrefix("#") {
                changes += 1
                if let path = Self.path(fromEntry: line), !path.isEmpty {
                    changedPaths.append(path)
                }
            }
        }
        upstreamGone = upstream != nil && !sawAheadBehind
    }

    var isDefaultBranch: Bool {
        guard let branch else { return true }
        return branch == "main" || branch == "master"
    }

    /// 配了上游一定有远端；没有上游时看 `git remote`。
    var hasRemote: Bool {
        upstream != nil || !remotes.isEmpty
    }

    /// 新分支发布到哪个远端：有 origin 用 origin，只有一个远端就用它；多个且没有 origin 时不替用户选。
    var publishRemote: String? {
        if remotes.contains("origin") { return "origin" }
        return remotes.count == 1 ? remotes[0] : nil
    }

    /// 当前分支还没有上游、但有提交可以发布到远端。
    var canPublish: Bool {
        branch != nil && upstream == nil && publishRemote != nil && unpublished > 0
    }

    var isDiverged: Bool {
        upstream != nil && !upstreamGone && ahead > 0 && behind > 0
    }

    /// 默认提交说明：1 个文件“更新 a”，2 个“更新 a 和 b”，更多“更新 a 等 N 个文件”；只取文件名。
    var defaultCommitMessage: String {
        let names = changedPaths.map { ($0 as NSString).lastPathComponent }
        switch names.count {
        case 0: return "更新"
        case 1: return changes > 1 ? "更新 \(names[0]) 等 \(changes) 个文件" : "更新 \(names[0])"
        case 2: return changes > 2 ? "更新 \(names[0]) 等 \(changes) 个文件" : "更新 \(names[0]) 和 \(names[1])"
        default: return "更新 \(names[0]) 等 \(max(changes, names.count)) 个文件"
        }
    }

    /// 从一条改动记录里取出路径：普通改动前有 8 个字段，重命名 9 个（路径后跟制表符和原路径），冲突 10 个，未跟踪是 “? 路径”。
    private static func path(fromEntry line: Substring) -> String? {
        let fieldsBeforePath: Int
        switch line.first {
        case "1": fieldsBeforePath = 8
        case "2": fieldsBeforePath = 9
        case "u": fieldsBeforePath = 10
        case "?", "!": fieldsBeforePath = 1
        default: return nil
        }
        let parts = line.split(separator: " ", maxSplits: fieldsBeforePath, omittingEmptySubsequences: false)
        guard parts.count == fieldsBeforePath + 1 else { return nil }
        return String(parts[fieldsBeforePath].split(separator: "\t").first ?? "")
    }
}

/// 一个有未推送提交的本地分支。
struct UnpushedBranch: Equatable, Sendable {
    var name: String
    var commits: Int
    /// 落后上游的提交数；落后时推送会被拒绝，需要先切过去处理。
    var behind = 0
    /// 上游所在的远端与远端分支（refs/heads/…）；没有上游时为 nil，推送即发布。
    var remote: String?
    var remoteRef: String?

    /// 不切换分支就能直接推上去：有上游且不落后，或者没有上游、可以发布到默认远端。
    func isPushable(publishRemote: String?) -> Bool {
        behind == 0 && (remote != nil && remoteRef != nil || remote == nil && publishRemote != nil)
    }
}

/// `git for-each-ref refs/heads` 的一行：分支名、是否有上游、上游是否已删、领先上游几个提交。
struct LocalBranch: Equatable, Sendable {
    var name: String
    var hasUpstream: Bool
    var upstreamGone: Bool
    var ahead: Int
    var behind = 0
    var remote: String?
    var remoteRef: String?

    static let format = "%(refname)%09%(upstream)%09%(upstream:track,nobracket)%09%(upstream:remotename)%09%(upstream:remoteref)"

    /// 解析 `for-each-ref --format=<format>` 的输出。
    static func parse(_ output: String) -> [LocalBranch] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard let ref = fields.first, ref.hasPrefix("refs/heads/") else { return nil }
            let upstream = fields.count > 1 ? fields[1] : ""
            let track = fields.count > 2 ? fields[2] : ""
            var ahead = 0
            var behind = 0
            for part in track.split(separator: ",") {
                let words = part.split(separator: " ")
                guard words.count == 2 else { continue }
                if words[0] == "ahead" { ahead = Int(words[1]) ?? 0 }
                if words[0] == "behind" { behind = Int(words[1]) ?? 0 }
            }
            let remote = fields.count > 3 && !fields[3].isEmpty ? fields[3] : nil
            let remoteRef = fields.count > 4 && !fields[4].isEmpty ? fields[4] : nil
            return LocalBranch(
                name: String(ref.dropFirst("refs/heads/".count)),
                hasUpstream: !upstream.isEmpty,
                upstreamGone: track == "gone",
                ahead: ahead,
                behind: behind,
                remote: remote,
                remoteRef: remoteRef
            )
        }
    }
}

/// 状态灯：红 = 远端有新提交或出错，黄 = 有未推送的提交或远端分支已删，灰(dirty) = 仅本地有未提交改动，绿 = 完全同步，无(gray) = 无可比较远端。
enum StatusLight: Int, Comparable {
    case gray
    case green
    case dirty
    case yellow
    case red

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum RepoActivity: Equatable {
    case refreshing
    case fetching
    case pulling
    case pushing
    case committing

    var title: String {
        switch self {
        case .refreshing: return "读取中"
        case .fetching: return "获取中"
        case .pulling: return "拉取中"
        case .pushing: return "推送中"
        case .committing: return "提交中"
        }
    }
}

/// 一键同步时要做的事；分叉、游离等情况不自动处理，避免误操作。
enum SyncAction: Equatable {
    case pull
    case push
    /// 当前分支还没有上游：推送到远端同名分支并设为上游（push -u）。
    case publish

    var title: String {
        switch self {
        case .pull: return "拉取"
        case .push: return "推送"
        case .publish: return "发布分支"
        }
    }
}

struct Repo: Identifiable, Equatable {
    let url: URL
    var status: RepoStatus?
    var error: String?
    var activity: RepoActivity?
    var lastFetch: Date?

    var id: String { url.path }
    var name: String { url.lastPathComponent }

    /// 其他分支有未推送提交时至少亮黄：它们同样只存在本机。
    var light: StatusLight {
        if error != nil { return .red }
        guard let status else { return .gray }
        let current = currentBranchLight(status)
        return status.otherUnpushed.isEmpty ? current : max(current, .yellow)
    }

    private func currentBranchLight(_ status: RepoStatus) -> StatusLight {
        if status.branch == nil || !status.hasRemote {
            return status.changes > 0 ? .dirty : .gray
        }
        if status.upstream == nil {
            // 有远端但没发布：有新提交待发布算领先；只是刚从别的分支切出来、没有新提交时等同已同步。
            if status.canPublish { return .yellow }
            return status.changes > 0 ? .dirty : .green
        }
        if status.behind > 0 { return .red }
        if status.ahead > 0 || status.upstreamGone { return .yellow }
        if status.changes > 0 { return .dirty }
        return .green
    }

    var canCommit: Bool {
        (status?.changes ?? 0) > 0
    }

    /// 干净的已同步仓库与干净的无远端仓库都收进底部折叠行，不占用待处理区。
    var isArchived: Bool {
        error == nil && light <= .green
    }

    var hasRemoteException: Bool {
        error != nil || light == .red || light == .yellow
    }

    /// 不用切换分支就能顺带推上去的其他分支。
    var pushableOthers: [UnpushedBranch] {
        guard let status else { return [] }
        return status.otherUnpushed.filter { $0.isPushable(publishRemote: status.publishRemote) }
    }

    /// 一键同步有事可做：当前分支要拉取/推送/发布，或者有其他分支可以直接推送。
    var canSync: Bool {
        syncAction != nil || !pushableOthers.isEmpty
    }

    var syncAction: SyncAction? {
        guard let status else { return nil }
        if status.canPublish { return .publish }
        guard status.branch != nil, status.upstream != nil, !status.upstreamGone else { return nil }
        if status.behind > 0 && status.ahead == 0 { return .pull }
        if status.ahead > 0 && status.behind == 0 { return .push }
        return nil
    }

    /// 行内第二行文字：同步情况，改动；不是 main/master 时在前面带上分支名。
    var detail: String {
        if let error { return error }
        guard let status else { return "读取中…" }
        guard let branch = status.branch else {
            return joined(["游离 HEAD", changesText(status)])
        }
        let sync: String
        if !status.hasRemote {
            sync = "无远端仓库"
        } else if status.upstream == nil {
            sync = status.unpublished > 0 ? "未发布，\(status.unpublished) 个提交待推送" : "未发布"
        } else if status.upstreamGone {
            sync = "远端分支已删除"
        } else if status.ahead > 0 && status.behind > 0 {
            sync = "已分叉 ↑\(status.ahead) ↓\(status.behind)"
        } else if status.behind > 0 {
            sync = "落后 \(status.behind) 个提交"
        } else if status.ahead > 0 {
            sync = "领先 \(status.ahead) 个提交"
        } else {
            sync = status.changes > 0 ? "" : "已同步"
        }
        let branchText = Self.defaultBranches.contains(branch) ? "" : "分支 \(branch)"
        let others = status.otherUnpushed.isEmpty ? "" : "另有 \(status.otherUnpushed.count) 个分支未推送"
        return joined([branchText, sync, changesText(status), others])
    }

    /// 提交落在哪个分支、之后会不会推送，用在按钮提示里。
    var commitTarget: String {
        guard let status, let branch = status.branch else { return "提交到游离 HEAD（不推送）" }
        if let upstream = status.upstream, !status.upstreamGone {
            return status.behind > 0 ? "提交到 \(branch)（落后远端，暂不推送）" : "提交到 \(branch)，随后推送到 \(upstream)"
        }
        if status.upstream == nil, let remote = status.publishRemote { return "提交到 \(branch)，随后发布到 \(remote)/\(branch)" }
        return "提交到 \(branch)（仅本地）"
    }

    private func changesText(_ status: RepoStatus) -> String {
        status.changes > 0 ? "\(status.changes) 处未提交改动" : ""
    }

    private func joined(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: "，")
    }

    private static let defaultBranches: Set<String> = ["main", "master"]
}
