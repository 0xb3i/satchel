import XCTest
@testable import Satchel

final class RepoStatusTests: XCTestCase {
    func testParsesBranchUpstreamAndCounts() {
        let output = """
        # branch.oid 1234567890abcdef
        # branch.head main
        # branch.upstream origin/main
        # branch.ab +2 -3
        1 .M N... 100644 100644 100644 abc abc README.md
        ? notes.txt
        """
        let status = RepoStatus(porcelainV2: output)
        XCTAssertEqual(status.branch, "main")
        XCTAssertEqual(status.upstream, "origin/main")
        XCTAssertEqual(status.ahead, 2)
        XCTAssertEqual(status.behind, 3)
        XCTAssertEqual(status.changes, 2)
        XCTAssertEqual(status.changedPaths, ["README.md", "notes.txt"])
        XCTAssertEqual(status.defaultCommitMessage, "更新 README.md 和 notes.txt")
        XCTAssertFalse(status.upstreamGone)
    }

    func testDetachedHeadAndNoUpstream() {
        let status = RepoStatus(porcelainV2: "# branch.oid abc\n# branch.head (detached)\n")
        XCTAssertNil(status.branch)
        XCTAssertNil(status.upstream)
        XCTAssertFalse(status.upstreamGone)
    }

    func testUpstreamGoneWhenAheadBehindMissing() {
        let status = RepoStatus(porcelainV2: "# branch.head feature\n# branch.upstream origin/feature\n")
        XCTAssertTrue(status.upstreamGone)
    }
}

final class RepoLightTests: XCTestCase {
    private func repo(_ status: RepoStatus?, error: String? = nil) -> Repo {
        Repo(url: URL(fileURLWithPath: "/tmp/demo"), status: status, error: error)
    }

    func testLightsAndSyncActions() {
        let synced = repo(RepoStatus(branch: "main", upstream: "origin/main"))
        XCTAssertEqual(synced.light, .green)
        XCTAssertEqual(synced.detail, "已同步")
        XCTAssertNil(synced.syncAction)

        let dirty = repo(RepoStatus(branch: "main", upstream: "origin/main", changes: 3))
        XCTAssertEqual(dirty.light, .dirty)
        XCTAssertEqual(dirty.detail, "3 处未提交改动")
        XCTAssertTrue(dirty.canCommit)
        XCTAssertFalse(dirty.isArchived)

        let ahead = repo(RepoStatus(branch: "main", upstream: "origin/main", ahead: 1))
        XCTAssertEqual(ahead.light, .yellow)
        XCTAssertEqual(ahead.syncAction, .push)

        let behind = repo(RepoStatus(branch: "main", upstream: "origin/main", behind: 4, changes: 1))
        XCTAssertEqual(behind.light, .red)
        XCTAssertEqual(behind.syncAction, .pull)
        XCTAssertEqual(behind.detail, "落后 4 个提交，1 处未提交改动")

        let diverged = repo(RepoStatus(branch: "main", upstream: "origin/main", ahead: 1, behind: 1))
        XCTAssertEqual(diverged.light, .red)
        XCTAssertNil(diverged.syncAction)

        let local = repo(RepoStatus(branch: "main"))
        XCTAssertEqual(local.light, .gray)
        XCTAssertTrue(local.isArchived)
        XCTAssertNil(local.syncAction)

        let dirtyLocal = repo(RepoStatus(branch: "main", changes: 2))
        XCTAssertEqual(dirtyLocal.light, .dirty)
        XCTAssertFalse(dirtyLocal.isArchived)
        XCTAssertTrue(dirtyLocal.canCommit)

        let gone = repo(RepoStatus(branch: "old", upstream: "origin/old", upstreamGone: true))
        XCTAssertEqual(gone.light, .yellow)
        XCTAssertEqual(gone.detail, "分支 old，远端分支已删除")
        XCTAssertNil(gone.syncAction)
    }

    func testErrorTurnsLightRedButKeepsSyncAction() {
        let failed = repo(RepoStatus(branch: "main", upstream: "origin/main", ahead: 1), error: "推送失败：denied")
        XCTAssertEqual(failed.light, .red)
        XCTAssertEqual(failed.detail, "推送失败：denied")
        XCTAssertEqual(failed.syncAction, .push)
    }
}

final class RepoScannerTests: XCTestCase {
    func testFindsReposWithoutDescendingIntoThem() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        for path in ["a/.git", "a/nested/.git", "group/b/.git", "node_modules/c/.git", ".hidden/d/.git", "x/y/z/w/.git"] {
            try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        // worktree：.git 是文件
        try fm.createDirectory(at: root.appendingPathComponent("wt"), withIntermediateDirectories: true)
        try "gitdir: /elsewhere".write(to: root.appendingPathComponent("wt/.git"), atomically: true, encoding: .utf8)

        let names = RepoScanner.scan(roots: [root]).map { $0.resolvingSymlinksInPath().path.replacingOccurrences(of: root.resolvingSymlinksInPath().path + "/", with: "") }
        XCTAssertEqual(Set(names), ["a", "group/b", "wt"])
    }

    func testRootThatIsARepo() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        XCTAssertEqual(RepoScanner.scan(roots: [root]).count, 1)
    }
}

final class GitErrorTests: XCTestCase {
    func testTransientNetworkFailuresAreRetried() {
        let transient = [
            "fatal: unable to access 'https://github.com/a/b.git/': LibreSSL SSL_connect: SSL_ERROR_SYSCALL in connection to github.com:443",
            "fatal: unable to access 'https://github.com/a/b.git/': Could not resolve host: github.com",
            "fatal: unable to access 'https://github.com/a/b.git/': Failed to connect to github.com port 443 after 75000 ms: Couldn't connect to server",
            "error: RPC failed; curl 16 Error in the HTTP2 framing layer",
        ]
        for message in transient {
            XCTAssertTrue(GitError(message).isTransientNetworkFailure, message)
        }
    }

    func testRealProblemsAreNotRetried() {
        let permanent = [
            "fatal: Authentication failed for 'https://github.com/a/b.git/'",
            "fatal: repository 'https://github.com/a/b.git/' not found",
            "fatal: Not possible to fast-forward, aborting.",
            "error: failed to push some refs to 'https://github.com/a/b.git'",
        ]
        for message in permanent {
            XCTAssertFalse(GitError(message).isTransientNetworkFailure, message)
        }
    }
}
