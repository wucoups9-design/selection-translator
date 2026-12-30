import AppKit

/// A global mouse monitor can miss clicks consumed by another app's tracking loop.
/// Compare left-down counts only while translating or showing a result. Never
/// treat a mouse-up from the original text selection as a new click.
struct OutsideClick {
    private(set) var lastDown: UInt32
    private var insidePress = false

    init(count: UInt32) { lastDown = count }

    mutating func shouldDismiss(count: UInt32, directDown: Bool, inside: Bool,
                                inMenuBar: Bool, buttonIsDown: Bool) -> Bool {
        let changed = count != lastDown
        lastDown = count
        guard directDown || changed else {
            if !buttonIsDown { insidePress = false }
            return false
        }
        if inside || inMenuBar {
            insidePress = buttonIsDown
            return false
        }
        if !directDown && insidePress && buttonIsDown { return false }
        insidePress = false
        return true
    }

    static func screenPoint(_ quartzPoint: CGPoint, mainScreenTop: CGFloat) -> CGPoint {
        CGPoint(x: quartzPoint.x, y: mainScreenTop - quartzPoint.y)
    }
}

@MainActor
final class OutsideClickMonitor {
    private var global: Any?
    private var local: Any?
    private var check: Timer?
    private var state = OutsideClick(count: 0)
    private var began: TimeInterval = 0
    private var panelFrame: (() -> CGRect?)?
    private var onDismiss: ((String) -> Void)?

    private var count: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
    }

    func start(frame: @escaping () -> CGRect?, dismiss: @escaping (String) -> Void) {
        stop()
        began = ProcessInfo.processInfo.systemUptime
        state = OutsideClick(count: count)
        panelFrame = frame
        onDismiss = dismiss
        global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.inspect(event)
        }
        local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.inspect(event)
            return event
        }
        // A tap can begin and end between samples, so don't rely on pressedMouseButtons.
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.inspect(nil) }
        }
        timer.tolerance = 0.015
        check = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func inspect(_ event: NSEvent?) {
        guard let onDismiss else { return }
        if let event, event.timestamp > 0, event.timestamp < began { return }
        let value = count
        let down = CGEventSource.buttonState(.combinedSessionState, button: .left)
        if event == nil, value == state.lastDown {
            _ = state.shouldDismiss(count: value, directDown: false, inside: false,
                                    inMenuBar: false, buttonIsDown: down)
            return
        }
        let point: CGPoint
        if let location = event?.cgEvent?.location, let screen = NSScreen.screens.first {
            point = OutsideClick.screenPoint(location, mainScreenTop: screen.frame.maxY)
        } else {
            point = NSEvent.mouseLocation
        }
        let inside = panelFrame?()?.contains(point) == true
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
        let menuBar = screen.map { point.y >= $0.visibleFrame.maxY } ?? false
        if state.shouldDismiss(count: value, directDown: event != nil, inside: inside,
                               inMenuBar: menuBar, buttonIsDown: down) {
            onDismiss(event == nil ? "outside press" : "outside click")
        }
    }

    func stop() {
        check?.invalidate()
        check = nil
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        global = nil
        local = nil
        onDismiss = nil
        panelFrame = nil
    }
}
