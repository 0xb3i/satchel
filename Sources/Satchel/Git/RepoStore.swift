import Combine
import Foundation

/// 管理被跟踪的仓库列表及其状态：定时读本地状态、按设置间隔自动 fetch，并执行一键获取/同步。
@MainActor
final class RepoStore: ObservableObject {
    @Published private(set) var repos: [Repo] = []
    @Published private(set) var hasScanned = false
    @Published private(set) var isFetchingAll = false
    @Published private(set) var isSyncingAll = false
    @Published private(set) var isCommittingAll = false

    /// 本地状态的刷新间隔：只跑 git status，开销很小。
    private static let statusInterval: TimeInterval = 120
    private static let concurrency = 4

    private let preferences: Preferences
    private var statusTimer: Timer?
    private var fetchTimer: Timer?
    private var lastStatusRefresh = Date.distantPast
    private var statusErrorIDs = Set<String>()
    private var subscription: AnyCancellable?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func start() {
        statusTimer = Timer.scheduledTimer(withTimeInterval: Self.statusInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAllInBackground() }
        }
        scheduleAutoFetch()
        // 扫描文件夹、隐藏列表或自动获取间隔变化后重新扫描、重排定时器。
        subscription = preferences.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleAutoFetch()
                    Task { await self?.rescan() }
                }
            }
        Task {
            await rescan()
            if preferences.autoFetchMinutes > 0 { await fetchAll() }
        }
    }

    // MARK: - 汇总

    /// 菜单栏总灯：有红亮红，有黄亮黄，否则绿；没有可比较的仓库时灰。
    var overallLight: StatusLight {
        repos.map(\.light).max() ?? .gray
    }

    /// 需要处理的放前面，同级按名称排序。
    var sortedRepos: [Repo] {
        repos.sorted {
            if $0.light != $1.light { return $0.light > $1.light }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var lastFetch: Date? {
        repos.compactMap(\.lastFetch).max()
    }

    var pendingSyncCount: Int {
        repos.filter(\.canSync).count
    }

    // MARK: - 扫描与刷新

    func rescan() async {
        let roots = preferences.scanFolders.map { URL(fileURLWithPath: $0) }
        let hidden = Set(preferences.hiddenRepos)
        let onlyOwn = preferences.onlyOwnRepos
        let configuredOwners = preferences.ownRepoOwners
        let urls = await Task.detached(priority: .utility) {
            let owners = onlyOwn ? RepoOwnership.effectiveOwners(configured: configuredOwners) : []
            return RepoScanner.scan(roots: roots).filter { url in
                guard !hidden.contains(url.path) else { return false }
                guard !onlyOwn else { return RepoOwnership.isOwnedRepository(url, owners: owners) }
                return true
            }
        }.value

        let existing = Dictionary(uniqueKeysWithValues: repos.map { ($0.id, $0) })
        repos = urls.map { existing[$0.path] ?? Repo(url: $0) }
        hasScanned = true

        let newIDs = urls.map(\.path).filter { existing[$0] == nil }
        await forEach(newIDs) { await $0.refresh($1) }
    }

    /// 打开面板时调用：距上次刷新超过几秒才重新读取。
    func refreshIfStale() {
        guard Date().timeIntervalSince(lastStatusRefresh) > 5 else { return }
        refreshAllInBackground()
    }

    func refreshAllInBackground() {
        Task { await refreshAll() }
    }

    func refreshAll() async {
        lastStatusRefresh = Date()
        await forEach(repos.map(\.id)) { await $0.refresh($1) }
    }

    func refresh(_ id: String) async {
        guard let repo = repo(id) else { return }
        let result = await GitClient.status(of: repo.url)
        update(id) { repo in
            repo.lastFetch = GitClient.lastFetchDate(of: repo.url)
            switch result {
            case .success(let status):
                repo.status = status
                if statusErrorIDs.remove(id) != nil { repo.error = nil }
            case .failure(let error):
                repo.error = "读取失败：\(error.message)"
                statusErrorIDs.insert(id)
            }
        }
    }

    // MARK: - 获取与同步

    func fetch(_ id: String) async {
        await perform(.fetching, on: id, failure: "获取失败") { await GitClient.fetch($0) }
    }

    func fetchAll() async {
        guard !isFetchingAll else { return }
        isFetchingAll = true
        defer { isFetchingAll = false }
        let ids = repos.filter { $0.status?.upstream != nil && $0.activity == nil }.map(\.id)
        await forEach(ids) { await $0.fetch($1) }
    }

    /// 先处理当前分支（拉取、推送或发布），再把其他能直接推送的分支推上去。
    func sync(_ id: String) async {
        switch repo(id)?.syncAction {
        case .pull:
            await perform(.pulling, on: id, failure: "拉取失败") { await GitClient.pull($0) }
        case .push:
            await perform(.pushing, on: id, failure: "推送失败") { await GitClient.push($0) }
        case .publish:
            guard let remote = repo(id)?.status?.publishRemote else { return }
            await perform(.pushing, on: id, failure: "发布失败") { await GitClient.publish($0, to: remote) }
        case nil:
            break
        }
        guard let repo = repo(id), repo.error == nil else { return }
        for branch in repo.pushableOthers {
            await pushBranch(id, branch.name)
            if self.repo(id)?.error != nil { return }
        }
    }

    /// 推送一个没有检出的分支。
    func pushBranch(_ id: String, _ name: String) async {
        guard let status = repo(id)?.status,
              let branch = status.otherUnpushed.first(where: { $0.name == name }) else { return }
        let publishRemote = status.publishRemote
        await perform(.pushing, on: id, failure: "推送 \(name) 失败") {
            await GitClient.pushBranch($0, branch, publishRemote: publishRemote)
        }
    }

    /// 先获取一遍拿到最新状态，再对可快进拉取、可直接推送或待发布的仓库同步；分叉的仓库跳过。
    func syncAll() async {
        guard !isSyncingAll else { return }
        isSyncingAll = true
        defer { isSyncingAll = false }
        await fetchAll()
        let ids = repos.filter { $0.canSync && $0.activity == nil }.map(\.id)
        await forEach(ids) { await $0.sync($1) }
    }

    /// 一键暂存并提交全部改动到当前分支（未传说明时按改动文件名自动生成）。
    /// 仓库自带 post-commit 推送 hook 时会自然执行；提交后仍可推送（未落后远端）或当前分支还没发布时，接着推送或发布。
    func commit(_ id: String, message: String? = nil) async {
        guard let repo = repo(id), let status = repo.status, status.changes > 0 else { return }
        let raw = (message ?? status.defaultCommitMessage).trimmingCharacters(in: .whitespacesAndNewlines)
        let finalMessage = raw.isEmpty ? status.defaultCommitMessage : raw
        await perform(.committing, on: id, failure: "提交失败") { await GitClient.commitAll($0, message: finalMessage) }
        guard let updated = self.repo(id), updated.error == nil else { return }
        switch updated.syncAction {
        case .push:
            await perform(.pushing, on: id, failure: "已提交，推送失败") { await GitClient.push($0) }
        case .publish:
            guard let remote = updated.status?.publishRemote else { return }
            await perform(.pushing, on: id, failure: "已提交，发布失败") { await GitClient.publish($0, to: remote) }
        case .pull, nil:
            break
        }
    }

    /// 依次对所有有本地改动的仓库执行一键提交（各自按改动文件名生成默认说明）。
    func commitAll() async {
        guard !isCommittingAll else { return }
        isCommittingAll = true
        defer { isCommittingAll = false }
        let ids = repos.filter { $0.canCommit && $0.activity == nil }.map(\.id)
        await forEach(ids) { await $0.commit($1) }
    }

    func hide(_ id: String) {
        guard !preferences.hiddenRepos.contains(id) else { return }
        preferences.hiddenRepos.append(id)
    }

    // MARK: - 内部

    private func perform(
        _ activity: RepoActivity,
        on id: String,
        failure: String,
        _ operation: (URL) async -> Result<Void, GitError>
    ) async {
        guard let repo = repo(id), repo.activity == nil else { return }
        update(id) { $0.activity = activity }
        let result = await operation(repo.url)
        update(id) { repo in
            repo.activity = nil
            switch result {
            case .success:
                repo.error = nil
                statusErrorIDs.remove(id)
            case .failure(let error):
                repo.error = "\(failure)：\(error.message)"
            }
        }
        await refresh(id)
    }

    private func scheduleAutoFetch() {
        let minutes = preferences.autoFetchMinutes
        if let fetchTimer, fetchTimer.timeInterval == TimeInterval(minutes * 60) { return }
        fetchTimer?.invalidate()
        fetchTimer = nil
        guard minutes > 0 else { return }
        fetchTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.fetchAll() }
            }
        }
    }

    private func repo(_ id: String) -> Repo? {
        repos.first { $0.id == id }
    }

    private func update(_ id: String, _ mutate: (inout Repo) -> Void) {
        guard let index = repos.firstIndex(where: { $0.id == id }) else { return }
        mutate(&repos[index])
    }

    /// 限制并发数地对每个仓库执行操作，避免一次起几十个 git 进程。
    private func forEach(_ ids: [String], _ body: @escaping @MainActor (RepoStore, String) async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            var iterator = ids.makeIterator()
            for _ in 0..<Self.concurrency {
                guard let id = iterator.next() else { break }
                group.addTask { await body(self, id) }
            }
            while await group.next() != nil {
                if let id = iterator.next() {
                    group.addTask { await body(self, id) }
                }
            }
        }
    }
}
