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

    func testUnpublishedBranchIsPublishedToOrigin() {
        let fresh = repo(RepoStatus(branch: "feature", remotes: ["upstream", "origin"], unpublished: 2))
        XCTAssertEqual(fresh.light, .yellow)
        XCTAssertEqual(fresh.syncAction, .publish)
        XCTAssertEqual(fresh.detail, "分支 feature，未发布，2 个提交待推送")
        XCTAssertEqual(fresh.commitTarget, "提交到 feature，随后发布到 origin/feature")

        // 刚切出来还没有新提交：不需要发布，等同已同步。
        let empty = repo(RepoStatus(branch: "feature", remotes: ["origin"]))
        XCTAssertEqual(empty.light, .green)
        XCTAssertNil(empty.syncAction)

        // 多个远端且没有 origin：不替用户选远端。
        let ambiguous = repo(RepoStatus(branch: "feature", remotes: ["a", "b"], unpublished: 1))
        XCTAssertNil(ambiguous.syncAction)

        let noRemote = repo(RepoStatus(branch: "main", changes: 1))
        XCTAssertEqual(noRemote.detail, "无远端仓库，1 处未提交改动")
        XCTAssertEqual(noRemote.commitTarget, "提交到 main（仅本地）")
    }

    func testOtherUnpushedBranchesKeepRepoInAttention() {
        let status = RepoStatus(
            branch: "main", upstream: "origin/main", remotes: ["origin"],
            otherUnpushed: [UnpushedBranch(name: "wip", commits: 3)]
        )
        let r = repo(status)
        XCTAssertEqual(r.light, .yellow)
        XCTAssertFalse(r.isArchived)
        XCTAssertNil(r.syncAction)
        XCTAssertEqual(r.detail, "已同步，另有 1 个分支未推送")
        // 没有上游的分支可以发布到 origin，同步有事可做。
        XCTAssertTrue(r.canSync)

        let behind = UnpushedBranch(name: "main", commits: 1, behind: 2, remote: "origin", remoteRef: "refs/heads/main")
        let blocked = repo(RepoStatus(branch: "feature", upstream: "origin/feature", remotes: ["origin"], otherUnpushed: [behind]))
        XCTAssertEqual(blocked.light, .yellow)
        XCTAssertFalse(blocked.canSync)
    }

    func testErrorTurnsLightRedButKeepsSyncAction() {
        let failed = repo(RepoStatus(branch: "main", upstream: "origin/main", ahead: 1), error: "推送失败：denied")
        XCTAssertEqual(failed.light, .red)
        XCTAssertEqual(failed.detail, "推送失败：denied")
        XCTAssertEqual(failed.syncAction, .push)
    }
}

final class LocalBranchTests: XCTestCase {
    func testParsesForEachRefTracking() {
        let output = "refs/heads/main\trefs/remotes/origin/main\t\torigin\trefs/heads/main\n"
            + "refs/heads/feature/x\trefs/remotes/origin/feature/x\tahead 2, behind 1\torigin\trefs/heads/feature/x\n"
            + "refs/heads/old\trefs/remotes/origin/old\tgone\torigin\trefs/heads/old\n"
            + "refs/heads/local\t\t\t\t\n"
        XCTAssertEqual(LocalBranch.parse(output), [
            LocalBranch(name: "main", hasUpstream: true, upstreamGone: false, ahead: 0, remote: "origin", remoteRef: "refs/heads/main"),
            LocalBranch(name: "feature/x", hasUpstream: true, upstreamGone: false, ahead: 2, behind: 1, remote: "origin", remoteRef: "refs/heads/feature/x"),
            LocalBranch(name: "old", hasUpstream: true, upstreamGone: true, ahead: 0, remote: "origin", remoteRef: "refs/heads/old"),
            LocalBranch(name: "local", hasUpstream: false, upstreamGone: false, ahead: 0),
        ])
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

final class RepoOwnershipTests: XCTestCase {
    func testExtractsOwnerFromCommonRemoteURLs() {
        XCTAssertEqual(RepoOwnership.extractOwner(fromRemoteURL: "https://github.com/alice/demo.git"), "alice")
        XCTAssertEqual(RepoOwnership.extractOwner(fromRemoteURL: "https://github.com/Alice/demo"), "Alice")
        XCTAssertEqual(RepoOwnership.extractOwner(fromRemoteURL: "git@github.com:alice/demo.git"), "alice")
        XCTAssertEqual(RepoOwnership.extractOwner(fromRemoteURL: "ssh://git@gitlab.example.com:2222/team-a/sub/repo.git"), "team-a")
        XCTAssertNil(RepoOwnership.extractOwner(fromRemoteURL: "/tmp/bare/demo.git"))
        XCTAssertNil(RepoOwnership.extractOwner(fromRemoteURL: "file:///tmp/bare/demo.git"))
    }

    func testExtractsGitHubNoreplyUsername() {
        XCTAssertEqual(
            RepoOwnership.extractGitHubUsername(fromNoreplyEmail: "123456+alice@users.noreply.github.com"),
            "alice"
        )
        XCTAssertEqual(
            RepoOwnership.extractGitHubUsername(fromNoreplyEmail: "bob@users.noreply.github.com"),
            "bob"
        )
        XCTAssertNil(RepoOwnership.extractGitHubUsername(fromNoreplyEmail: "alice@example.com"))
    }

    func testDetectsLocalOwnersFromGitConfigAndGHHosts() throws {
        let fakeHome = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fakeHome) }
        try FileManager.default.createDirectory(at: fakeHome.appendingPathComponent(".config/gh"), withIntermediateDirectories: true)

        try """
        [user]
            name = Display Name
            email = 9999+myhandle@users.noreply.github.com
        """.write(to: fakeHome.appendingPathComponent(".gitconfig"), atomically: true, encoding: .utf8)

        try """
        github.com:
            user: gh-extra
            git_protocol: https
        """.write(to: fakeHome.appendingPathComponent(".config/gh/hosts.yml"), atomically: true, encoding: .utf8)

        let detected = RepoOwnership.detectLocalOwners(homeDirectory: fakeHome)
        XCTAssertEqual(detected, ["myhandle", "gh-extra"])
    }

    func testFiltersExternalReposWhileKeepingOwnForksLocalAndNoRemote() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }

        func makeRepo(_ name: String, config: String) throws -> URL {
            let dir = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir.appendingPathComponent(".git"), withIntermediateDirectories: true)
            try config.write(to: dir.appendingPathComponent(".git/config"), atomically: true, encoding: .utf8)
            return dir
        }

        let own = try makeRepo("own", config: """
        [remote "origin"]
            url = https://github.com/Alice/own.git
        """)
        let external = try makeRepo("external", config: """
        [remote "origin"]
            url = https://github.com/other/project.git
        """)
        let fork = try makeRepo("fork", config: """
        [remote "upstream"]
            url = https://github.com/other/upstream.git
        [remote "origin"]
            url = git@github.com:alice/fork.git
        """)
        let noRemote = try makeRepo("no-remote", config: "[core]\n\trepositoryformatversion = 0\n")
        let localBare = try makeRepo("local-bare", config: """
        [remote "origin"]
            url = /tmp/local-bare.git
        """)

        let owners: Set<String> = ["alice"]
        XCTAssertTrue(RepoOwnership.isOwnedRepository(own, owners: owners))
        XCTAssertFalse(RepoOwnership.isOwnedRepository(external, owners: owners))
        XCTAssertTrue(RepoOwnership.isOwnedRepository(fork, owners: owners))
        XCTAssertTrue(RepoOwnership.isOwnedRepository(noRemote, owners: owners))
        XCTAssertTrue(RepoOwnership.isOwnedRepository(localBare, owners: owners))
    }
}
