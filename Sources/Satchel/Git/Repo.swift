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

    init(
        branch: String? = nil,
        upstream: String? = nil,
        ahead: Int = 0,
        behind: Int = 0,
        changes: Int = 0,
        upstreamGone: Bool = false,
        changedPaths: [String] = []
    ) {
        self.branch = branch
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
        self.changes = changes
        self.upstreamGone = upstreamGone
        self.changedPaths = changedPaths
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
        guard let status else { return .gray }
        if status.branch == nil || status.upstream == nil {
            return status.changes > 0 ? .dirty : .gray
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
