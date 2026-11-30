import Carbon.HIToolbox

/// 基于 Carbon RegisterEventHotKey 的全局快捷键：无需辅助功能或输入监控权限。
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    struct Token: Hashable {
        fileprivate let id: UInt32
    }

    private static let signature: OSType = 0x5341_5443 // "SATC"

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotKeyCenter.signature else { return OSStatus(eventNotHandledErr) }
            let id = hotKeyID.id
            MainActor.assumeIsolated {
                HotKeyCenter.shared.fire(id)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// 注册失败（通常是组合键已被其他应用占用）时返回 nil。
    func register(keyCode: Int, modifiers: Int, handler: @escaping () -> Void) -> Token? {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode),
            UInt32(modifiers),
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &ref
        )
        guard status == noErr, let ref else { return nil }
        refs[id] = ref
        handlers[id] = handler
        return Token(id: id)
    }

    func unregister(_ token: Token) {
        if let ref = refs.removeValue(forKey: token.id) {
            UnregisterEventHotKey(ref)
        }
        handlers[token.id] = nil
    }

    private func fire(_ id: UInt32) {
        handlers[id]?()
    }
}
