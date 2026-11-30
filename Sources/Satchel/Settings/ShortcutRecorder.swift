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
                    }
                    .buttonStyle(.borderless)
                    .help("恢复为 \(hotKey.defaultShortcut.displayString)")
                }
                Button(action: toggleRecording) {
                    Text(isRecording ? "按下新的快捷键" : shortcut.displayString)
                        .monospacedDigit()
                        .frame(minWidth: 108)
                }
                .fixedSize()
                .help(isRecording ? "按 Esc 或再次点击取消" : "点击后按下新的组合键")
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if hotKey.isEnabled && !hotKey.isRegistered && !isRecording {
                Text("当前快捷键已被其他应用占用，请换一个")
                    .font(.caption)
                    .foregroundStyle(.red)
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
