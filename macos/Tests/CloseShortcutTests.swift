import AppKit
import Carbon.HIToolbox

/// Exercise actual hotkey registration plus the handler without generating a keystroke.
/// Run only when no translation is pending or visible.
@main
struct CloseShortcutTests {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        let shortcut = CloseShortcut()
        defer { shortcut.tearDown() }
        var dismissed = 0
        func press(_ generation: UInt32, signature: OSType = 0x5958434C) -> OSStatus {
            shortcut.handle(EventHotKeyID(signature: signature, id: generation))
        }
        func arm() {
            let status = shortcut.enable {
                dismissed += 1
                shortcut.disable()
            }
            precondition(status == noErr, "Dismiss shortcut unavailable (\(status))")
        }
        let skipped = OSStatus(eventNotHandledErr)
        precondition(!shortcut.registered && press(0) == skipped)
        arm()
        precondition(shortcut.registered)
        precondition(press(1, signature: 1) == skipped)
        precondition(press(1) == noErr && dismissed == 1 && !shortcut.registered)
        precondition(press(1) == skipped)
        arm()
        precondition(press(1) == skipped && dismissed == 1)
        precondition(press(2) == noErr && dismissed == 2 && !shortcut.registered)
        arm()
        shortcut.tearDown()
        precondition(press(3) == skipped && !shortcut.registered)
        print("PASS registration, single-use dismissal, stale/foreign events, unregister and teardown")
    }
}
