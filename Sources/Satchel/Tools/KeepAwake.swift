import Foundation
import IOKit.pwr_mgt

/// 保持唤醒：持有一个电源管理断言，阻止空闲休眠；到时或手动停止时释放。
/// 合盖休眠需要管理员权限修改 pmset，不在这里处理。
@MainActor
final class KeepAwake: ObservableObject {
    struct Duration: Identifiable, Hashable {
        let minutes: Int?

        var id: Int { minutes ?? 0 }

        var title: String {
            guard let minutes else { return "无限期" }
            return minutes < 60 ? "\(minutes) 分钟" : "\(minutes / 60) 小时"
        }
    }

    static let durations: [Duration] = [nil, 30, 60, 120, 240, 480].map(Duration.init)

    @Published private(set) var isActive = false
    /// 定时结束的时间；无限期时为 nil。
    @Published private(set) var endDate: Date?

    private let preferences: Preferences
    private var assertionID: IOPMAssertionID = 0
    private var timer: Timer?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func start(_ duration: Duration) {
        stop()
        let type = preferences.awakeAllowsDisplaySleep
            ? kIOPMAssertionTypePreventUserIdleSystemSleep
            : kIOPMAssertionTypePreventUserIdleDisplaySleep
        var id: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Satchel 保持唤醒" as CFString,
            &id
        )
        guard status == kIOReturnSuccess else {
            NSLog("Satchel: 创建电源断言失败 \(status)")
            return
        }
        assertionID = id
        isActive = true

        if let minutes = duration.minutes {
            let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
            endDate = end
            timer = Timer.scheduledTimer(withTimeInterval: end.timeIntervalSinceNow, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isActive = false
        endDate = nil
    }

    func toggle() {
        isActive ? stop() : start(Self.durations[0])
    }

    /// 剩余时间的简短描述，例如“剩余 1 小时 20 分”。
    func remainingText(now: Date = Date()) -> String {
        guard let endDate else { return "无限期" }
        let minutes = max(Int(ceil(endDate.timeIntervalSince(now) / 60)), 0)
        if minutes < 60 { return "剩余 \(minutes) 分钟" }
        let rest = minutes % 60
        return rest == 0 ? "剩余 \(minutes / 60) 小时" : "剩余 \(minutes / 60) 小时 \(rest) 分"
    }
}
