import Foundation

/// 对单个仓库执行 git 命令。只做读状态、fetch、快进拉取和推送，不碰合并、变基等需要人判断的操作。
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
        return .success(RepoStatus(porcelainV2: result.stdout))
    }

    static func fetch(_ repo: URL) async -> Result<Void, GitError> {
        await perform(["fetch", "--prune", "--quiet"], in: repo)
    }

    /// 只允许快进，本地有分叉或改动冲突时 git 会拒绝，不会产生合并提交。
    static func pull(_ repo: URL) async -> Result<Void, GitError> {
        await perform(["pull", "--ff-only", "--quiet"], in: repo)
    }

    static func push(_ repo: URL) async -> Result<Void, GitError> {
        await perform(["push", "--quiet"], in: repo)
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

    private static func run(_ arguments: [String], in repo: URL, timeout: TimeInterval) async -> ProcessResult {
        await ProcessRunner.run(executable, arguments, in: repo, environment: environment, timeout: timeout)
    }
}

struct GitError: Error, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}
