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

    init(branch: String? = nil, upstream: String? = nil, ahead: Int = 0, behind: Int = 0, changes: Int = 0, upstreamGone: Bool = false) {
        self.branch = branch
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
        self.changes = changes
        self.upstreamGone = upstreamGone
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
            }
        }
        upstreamGone = upstream != nil && !sawAheadBehind
    }
}

/// 状态灯：红 = 远端有新提交或出错，黄 = 本地有没推上去的东西，绿 = 完全同步，灰 = 没有可比较的远端。
enum StatusLight: Int, Comparable {
    case gray
    case green
    case yellow
    case red

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum RepoActivity: Equatable {
    case refreshing
    case fetching
    case pulling
    case pushing

    var title: String {
        switch self {
        case .refreshing: return "读取中"
        case .fetching: return "获取中"
        case .pulling: return "拉取中"
        case .pushing: return "推送中"
        }
    }
}

/// 一键同步时要做的事；分叉、游离等情况不自动处理，避免误操作。
enum SyncAction: Equatable {
    case pull
    case push

    var title: String {
        switch self {
        case .pull: return "拉取"
        case .push: return "推送"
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

    var light: StatusLight {
        if error != nil { return .red }
        guard let status, status.branch != nil, status.upstream != nil else { return .gray }
        if status.behind > 0 { return .red }
        if status.ahead > 0 || status.changes > 0 || status.upstreamGone { return .yellow }
        return .green
    }

    var syncAction: SyncAction? {
        guard let status, status.branch != nil, status.upstream != nil, !status.upstreamGone else { return nil }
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
        if status.upstream == nil {
            sync = "未关联远端分支"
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
        return joined([branchText, sync, changesText(status)])
    }

    private func changesText(_ status: RepoStatus) -> String {
        status.changes > 0 ? "\(status.changes) 处未提交改动" : ""
    }

    private func joined(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: "，")
    }

    private static let defaultBranches: Set<String> = ["main", "master"]
}
