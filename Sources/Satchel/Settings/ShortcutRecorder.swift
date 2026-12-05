import AppKit
import SwiftUI

/// 点击后录制新的全局快捷键：按下组合键即保存，按 Esc、再次点击或关闭窗口取消。
struct ShortcutRecorder: View {
    @ObservedObject var hotKey: GlobalHotKey

    private var shortcut: Shortcut { hotKey.shortcut }

    @State private var isRecording = false
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                if shortcut != hotKey.defaultShortcut && !isRecording {
                    Button {
                        finish(with: hotKey.defaultShortcut)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .buttonStyle(.pressable)
                    .help("恢复为 \(hotKey.defaultShortcut.displayString)")
                    .accessibilityLabel("恢复默认快捷键")
                }
                Button(action: toggleRecording) {
                    Text(isRecording ? "按下新的快捷键" : shortcut.displayString)
                        .monospacedDigit()
                        .frame(minWidth: 108)
                }
                .buttonStyle(ShortcutChipStyle(isRecording: isRecording))
                .fixedSize()
                .help(isRecording ? "按 Esc 或再次点击取消" : "点击后按下新的组合键")
            }
            if let message {
                Text(message)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.alert)
            } else if hotKey.isEnabled && !hotKey.isRegistered && !isRecording {
                Text("当前快捷键已被其他应用占用，请换一个")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.alert)
            }
        }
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

/// 快捷键胶囊：白底细描边，对应 Apple 配置页的选项胶囊；录制中换成 2pt Focus Blue 描边和蓝字，表示正在等待按键。
private struct ShortcutChipStyle: ButtonStyle {
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        ChipLabel(configuration: configuration, isRecording: isRecording)
    }

    private struct ChipLabel: View {
        let configuration: ButtonStyleConfiguration
        let isRecording: Bool

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(Theme.calloutFont)
                .foregroundStyle(isRecording ? Theme.accent : Theme.ink)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(Capsule().fill(Theme.card))
                .overlay(
                    Capsule().strokeBorder(
                        isRecording ? Theme.accentFill : Theme.hairline,
                        lineWidth: isRecording ? 2 : 1
                    )
                )
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? Theme.pressedScale : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}
