import Foundation

/// 对单个仓库执行 git 命令。只做读状态、fetch、快进拉取、推送和发布新分支，不碰合并、变基等需要人判断的操作。
enum GitClient {
    /// 优先用 Homebrew 装的 git，没有再用系统自带的。
    static let executable: URL = {
        let candidates = ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"]
        let path = candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/git"
        return URL(fileURLWithPath: path)
    }()

    private static let environment: [String: String] = [
        // 后台运行没有终端，需要输入密码时直接失败，而不是卡住。
        "GIT_TERMINAL_PROMPT": "0",
        "SSH_ASKPASS_REQUIRE": "never",
        // 读状态时不抢 index.lock，避免和用户正在进行的 git 操作冲突。
        "GIT_OPTIONAL_LOCKS": "0",
        "LC_ALL": "C",
    ]

    static func status(of repo: URL) async -> Result<RepoStatus, GitError> {
        let result = await run(
            ["-c", "core.quotepath=false", "status", "--porcelain=v2", "--branch", "--untracked-files=normal"],
            in: repo,
            timeout: 30
        )
        guard result.succeeded else { return .failure(GitError(result.errorSummary)) }
        var status = RepoStatus(porcelainV2: result.stdout)
        await addBranchOverview(to: &status, in: repo)
        return .success(status)
    }

    /// 补上远端列表、当前分支未发布的提交数，以及其他本地分支里还没推到远端的提交。
    /// 有上游的分支直接用 for-each-ref 给出的领先数；没有上游的分支数一下不在任何远端上的提交。
    /// 上游已删除的分支通常是合并后删了远端，不算未推送。
    private static func addBranchOverview(to status: inout RepoStatus, in repo: URL) async {
        let remotes = await run(["remote"], in: repo, timeout: 10)
        guard remotes.succeeded else { return }
        status.remotes = remotes.stdout.split(whereSeparator: \.isNewline).map(String.init)
        guard !status.remotes.isEmpty else { return }

        let refs = await run(
            ["for-each-ref", "--format=\(LocalBranch.format)", "refs/heads"],
            in: repo,
            timeout: 30
        )
        guard refs.succeeded else { return }
        var others: [UnpushedBranch] = []
        for branch in LocalBranch.parse(refs.stdout) where !branch.upstreamGone {
            var commits = branch.ahead
            if !branch.hasUpstream {
                let count = await run(["rev-list", "--count", "refs/heads/\(branch.name)", "--not", "--remotes"], in: repo, timeout: 30)
                commits = count.succeeded ? Int(count.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 : 0
            }
            if branch.name == status.branch {
                if !branch.hasUpstream { status.unpublished = commits }
            } else if commits > 0 {
                others.append(UnpushedBranch(
                    name: branch.name, commits: commits, behind: branch.behind,
                    remote: branch.remote, remoteRef: branch.remoteRef
                ))
            }
        }
        status.otherUnpushed = others
    }

    static func fetch(_ repo: URL) async -> Result<Void, GitError> {
        await performNetwork(["fetch", "--prune", "--quiet"], in: repo)
    }

    /// 只允许快进，本地有分叉或改动冲突时 git 会拒绝，不会产生合并提交。
    static func pull(_ repo: URL) async -> Result<Void, GitError> {
        await performNetwork(["pull", "--ff-only", "--quiet"], in: repo)
    }

    static func push(_ repo: URL) async -> Result<Void, GitError> {
        await performNetwork(["push", "--quiet"], in: repo)
    }

    /// 把当前分支推到远端同名分支并设为上游。
    static func publish(_ repo: URL, to remote: String) async -> Result<Void, GitError> {
        await performNetwork(["push", "--quiet", "--set-upstream", remote, "HEAD"], in: repo)
    }

    /// 推送一个没有检出的本地分支：有上游推到上游（远端有新提交时 git 会拒绝，不会覆盖），没有上游就发布到同名分支并设为上游。
    /// 不切换分支、不碰工作区。
    static func pushBranch(_ repo: URL, _ branch: UnpushedBranch, publishRemote: String?) async -> Result<Void, GitError> {
        let source = "refs/heads/\(branch.name)"
        if let remote = branch.remote, let remoteRef = branch.remoteRef {
            return await performNetwork(["push", "--quiet", remote, "\(source):\(remoteRef)"], in: repo)
        }
        guard let publishRemote else { return .failure(GitError("没有可发布的远端")) }
        return await performNetwork(["push", "--quiet", "--set-upstream", publishRemote, "\(source):\(source)"], in: repo)
    }

    /// 暂存全部改动（遵守 .gitignore）并提交。仓库自带的 hook 照常运行。
    static func commitAll(_ repo: URL, message: String) async -> Result<Void, GitError> {
        let added = await run(["add", "--all"], in: repo, timeout: 60)
        guard added.succeeded else { return .failure(GitError(added.errorSummary)) }
        return await perform(["commit", "--quiet", "--message", message], in: repo)
    }

    /// 最近一次 fetch 的时间：取 FETCH_HEAD 的修改时间（worktree 等 .git 为文件的仓库取不到）。
    static func lastFetchDate(of repo: URL) -> Date? {
        let fetchHead = repo.appendingPathComponent(".git/FETCH_HEAD").path
        return (try? FileManager.default.attributesOfItem(atPath: fetchHead))?[.modificationDate] as? Date
    }

    private static func perform(_ arguments: [String], in repo: URL) async -> Result<Void, GitError> {
        let result = await run(arguments, in: repo, timeout: 120)
        return result.succeeded ? .success(()) : .failure(GitError(result.errorSummary))
    }

    /// 联网操作遇到连接层的偶发失败（TLS 握手被断开、DNS、超时、代理断流）时自动重试，最多 3 次。
    /// 这类失败发生在传输数据之前，fetch、快进 pull、push 都可以安全重来；认证失败、远端不存在、冲突等真实问题不重试，直接报出。
    private static func performNetwork(_ arguments: [String], in repo: URL) async -> Result<Void, GitError> {
        let backoff: [Duration] = [.milliseconds(1500), .seconds(4)]
        var attempt = 0
        while true {
            let result = await perform(arguments, in: repo)
            guard case .failure(let error) = result, attempt < backoff.count, error.isTransientNetworkFailure else { return result }
            try? await Task.sleep(for: backoff[attempt])
            attempt += 1
        }
    }

    private static func run(_ arguments: [String], in repo: URL, timeout: TimeInterval) async -> ProcessResult {
        await ProcessRunner.run(executable, arguments, in: repo, environment: environment, timeout: timeout)
    }
}

struct GitError: Error, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    /// 连接层的偶发网络失败：重试通常就能成功，不是仓库本身的问题。
    var isTransientNetworkFailure: Bool {
        let patterns = [
            "SSL_ERROR_SYSCALL", "SSL_connect", "gnutls_handshake", "Could not resolve host",
            "Failed to connect", "Couldn't connect to server", "Connection timed out", "Operation timed out",
            "Connection reset", "Connection refused", "Recv failure", "HTTP2 framing layer", "HTTP/2 stream",
            "RPC failed", "early EOF", "unexpected disconnect", "The requested URL returned error: 5",
        ]
        return patterns.contains { message.localizedCaseInsensitiveContains($0) }
    }
}
