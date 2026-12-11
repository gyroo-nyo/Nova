import Carbon.HIToolbox

/// A global hotkey via Carbon's RegisterEventHotKey. Unlike NSEvent global monitors,
/// this needs no Accessibility permission.
@MainActor
final class Hotkey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void
    private let id: UInt32
    private static var nextID: UInt32 = 1

    /// ⌥Space by default.
    init(keyCode: UInt32 = UInt32(kVK_Space), modifiers: UInt32 = UInt32(optionKey), action: @escaping @MainActor () -> Void) {
        self.action = action
        id = Self.nextID
        Self.nextID += 1
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            let hotkey = Unmanaged<Hotkey>.fromOpaque(context).takeUnretainedValue()
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            // Every handler sees every hotkey; pass on the ones that aren't ours.
            guard pressed.id == hotkey.id else { return OSStatus(eventNotHandledErr) }
            // Run it after this handler returns: Esc's action drops its own Hotkey, and freeing it mid-handler corrupted memory (crashes 2–3 Dec).
            let action = hotkey.action
            DispatchQueue.main.async { MainActor.assumeIsolated { action() } }
            return noErr
        }, 1, &spec, context, &handler)
        let id = EventHotKeyID(signature: OSType(0x4E4F5641), id: id) // "NOVA"
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    isolated deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
