import AppKit
import Carbon.HIToolbox

/// Only register the one dismissal chord during a translation. The first press
/// belongs to NSServices, which can supply text but cannot run without a selection.
@MainActor
final class CloseShortcut {
    private static let signature: OSType = 0x5958434C // YXCL
    private var handler: EventHandlerRef?
    private var key: EventHotKeyRef?
    private var generation: UInt32 = 0
    private var onPress: (() -> Void)?

    var registered: Bool { key != nil }

    func enable(_ action: @escaping () -> Void) -> OSStatus {
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil,
                                        MemoryLayout<EventHotKeyID>.size, nil, &identifier) == noErr
                else { return OSStatus(eventNotHandledErr) }
                // Carbon dispatches application event handlers on the main event loop.
                return MainActor.assumeIsolated {
                    let listener = Unmanaged<CloseShortcut>.fromOpaque(context).takeUnretainedValue()
                    return listener.handle(identifier)
                }
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return result }
        }
        if key == nil {
            generation &+= 1
            let identifier = EventHotKeyID(signature: Self.signature, id: generation)
            let result = RegisterEventHotKey(UInt32(kVK_ANSI_Z), UInt32(controlKey), identifier,
                                             GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &key)
            guard result == noErr else { return result }
        }
        onPress = action
        return noErr
    }

    func handle(_ identifier: EventHotKeyID) -> OSStatus {
        guard identifier.signature == Self.signature, identifier.id == generation,
              registered, let onPress else { return OSStatus(eventNotHandledErr) }
        onPress()
        return noErr
    }

    func disable() {
        onPress = nil
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }

    func tearDown() {
        disable()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
