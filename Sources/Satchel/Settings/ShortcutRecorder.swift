import AppKit
import SwiftUI

/// 点击后录制新的全局快捷键：按下组合键即保存，按 Esc、再次点击或关闭窗口取消。
/// 冲突与校验提示通栏左对齐在整行下方，避免在右侧窄列里被截断或压到分割线。
struct ShortcutRecorder: View {
    var title: String = "快捷键"
    @ObservedObject var hotKey: GlobalHotKey

    private var shortcut: Shortcut { hotKey.shortcut }

    @Environment(\.isEnabled) private var isEnabled
    @State private var isRecording = false
    @State private var message: String?
    @State private var monitor: Any?

    private var errorText: String? {
        if let message { return message }
        if hotKey.isEnabled && !hotKey.isRegistered && !isRecording {
            return "已被其他应用占用，请更换"
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.bodyFont)
                    .foregroundStyle(isEnabled ? Theme.ink : Theme.inkTertiary)
                if let errorText {
                    Text(errorText)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.alertSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if shortcut != hotKey.defaultShortcut && !isRecording {
                    Button {
                        finish(with: hotKey.defaultShortcut)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.inkSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.pressable)
                    .help("恢复为 \(hotKey.defaultShortcut.displayString)")
                    .accessibilityLabel("恢复默认快捷键")
                }
                Button(action: toggleRecording) {
                    Text(isRecording ? "按下新快捷键…" : shortcut.displayString)
                        .monospacedDigit()
                        .frame(minWidth: 74)
                }
                .buttonStyle(ShortcutChipStyle(isRecording: isRecording))
                .fixedSize()
                .help(isRecording ? "按 Esc 或再次点击取消" : "点击后按下新的组合键")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .onDisappear(perform: cancel)
    }

    private func toggleRecording() {
        isRecording ? cancel() : start()
    }

    private func start() {
        message = nil
        isRecording = true
        hotKey.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                cancel()
                return nil
            }
            guard let recorded = Shortcut(event: event) else {
                message = "需要包含 ⌘、⌥ 或 ⌃"
                NSSound.beep()
                return nil
            }
            finish(with: recorded)
            return nil
        }
    }

    private func finish(with recorded: Shortcut) {
        stopMonitoring()
        isRecording = false
        message = hotKey.apply(recorded) ? nil : "\(recorded.displayString) 已被其他应用占用"
    }

    private func cancel() {
        guard isRecording else { return }
        stopMonitoring()
        isRecording = false
        hotKey.activate()
    }

    private func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// 快捷键录入按钮：8pt 同心圆角 + 0.5pt 发丝边框，明确可点击重录边界；录制中切换浅蓝底与蓝框。
private struct ShortcutChipStyle: ButtonStyle {
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        ChipLabel(configuration: configuration, isRecording: isRecording)
    }

    private struct ChipLabel: View {
        let configuration: ButtonStyleConfiguration
        let isRecording: Bool

        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false
        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous) }

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isRecording ? Theme.accent : Theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(shape.fill(isRecording ? Theme.accentWash : Theme.well))
                .overlay(
                    shape.strokeBorder(
                        isRecording ? Theme.accentBorder : (isHovered ? Theme.inkTertiary.opacity(0.6) : Theme.hairline),
                        lineWidth: 0.5
                    )
                )
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { isHovered = $0 }
                .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}
