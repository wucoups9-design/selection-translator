import Cocoa
import ApplicationServices
import Vision

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private func log(_ message: String) { let line = "\(Date()): " + message + "\n"; guard let data = line.data(using: .utf8) else { return }; let path = "/tmp/selection-translator.log"; if let handle = FileHandle(forWritingAtPath: path) { handle.seekToEndOfFile(); handle.write(data); try? handle.close() } else { FileManager.default.createFile(atPath: path, contents: data) } }
    private var status: NSStatusItem!
    private var panel: NSPanel?
    private var timer: Timer?
    private var lastText = ""
    private var dragStart: NSPoint?
    private var dragApp: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let promptOptions = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        log("trusted startup \(AXIsProcessTrustedWithOptions(promptOptions))")
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "译"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "选中文字自动翻译；图片拖动框选 OCR", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        status.menu = menu
        timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.pollSelection() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.dragStart = NSEvent.mouseLocation
            self?.dragApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in self?.finishDrag() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            guard let panel = self?.panel, !panel.frame.contains(NSEvent.mouseLocation) else { return }
            panel.close(); self?.panel = nil
        }
    }

    private func selectedText() -> String? {
        log("selectedText")
        let system = AXUIElementCreateSystemWide()
        log("trusted \(AXIsProcessTrusted())")
        var focused: CFTypeRef?
        let focusedStatus = AXUIElementCopyAttributeValue(system, "AXFocusedUIElement" as CFString, &focused)
        log("focused status \(focusedStatus.rawValue)")
        guard focusedStatus == .success, let focused else { return nil }
        var value: CFTypeRef?
        let selectedStatus = AXUIElementCopyAttributeValue(focused as! AXUIElement, "AXSelectedText" as CFString, &value)
        log("selected status \(selectedStatus.rawValue)")
        guard selectedStatus == .success, let text = value as? String else { return nil }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return clean.isEmpty ? nil : clean
    }

    private func pollSelection() {
        log("poll")
        guard let text = selectedText(), text.count <= 2000, text != lastText else { return }
        log("selection detected")
        lastText = text
        requestTranslation(text)
    }

    private func finishDrag() {
        guard let start = dragStart else { return }
        dragStart = nil
        let end = NSEvent.mouseLocation
        let distance = hypot(end.x - start.x, end.y - start.y)
        guard distance > 18, selectedText() == nil, isImageFriendlyApp(dragApp) else { return }
        let rect = NSRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        recognize(rect: rect)
    }

    private func isImageFriendlyApp(_ bundle: String?) -> Bool {
        guard let bundle else { return false }
        return ["com.apple.Preview", "com.apple.finder", "com.apple.Photos", "com.apple.QuickLookUIService", "com.microsoft.Powerpoint"].contains(bundle)
    }

    private func recognize(rect: NSRect) {
        guard let screenHeight = NSScreen.main?.frame.height else { return }
        let cgRect = CGRect(x: rect.minX, y: screenHeight - rect.maxY, width: rect.width, height: rect.height)
        guard let image = CGWindowListCreateImage(cgRect, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution, .boundsIgnoreFraming]) else { return }
        let request = VNRecognizeTextRequest { [weak self] request, _ in
            let lines = (request.results as? [VNRecognizedTextObservation] ?? []).compactMap { $0.topCandidates(1).first?.string }
            let text = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            DispatchQueue.main.async { self?.requestTranslation(text) }
        }
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        DispatchQueue.global(qos: .userInitiated).async {
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        }
    }

    private func requestTranslation(_ text: String) {
        log("translation request")
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"), URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: "zh-CN"), URLQueryItem(name: "dt", value: "t"), URLQueryItem(name: "q", value: text)
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            if let data,
               let array = try? JSONSerialization.jsonObject(with: data) as? [Any],
               let parts = array.first as? [[Any]] {
                let translation = parts.compactMap { $0.first as? String }.joined()
                if !translation.isEmpty {
                    self?.log("translation response")
                    DispatchQueue.main.async { self?.show(translation) }
                    return
                }
            }
            self?.log("google translation unavailable; using fallback")
            self?.requestMyMemoryTranslation(text)
        }.resume()
    }

    private func requestMyMemoryTranslation(_ text: String) {
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "en|zh-CN")
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let response = object["responseData"] as? [String: Any],
                  let translation = response["translatedText"] as? String,
                  !translation.isEmpty else {
                self?.log("fallback translation unavailable")
                DispatchQueue.main.async { self?.show("翻译暂时不可用，请检查网络后重试") }
                return
            }
            self?.log("fallback translation response")
            DispatchQueue.main.async { self?.show(translation) }
        }.resume()
    }

    private func show(_ text: String) {
        log("show panel")
        panel?.close()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main!
        let margin: CGFloat = 20
        let width = min(CGFloat(560), screen.frame.width - margin * 2)
        let font = NSFont.systemFont(ofSize: 15)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let measure = (text as NSString).boundingRect(with: NSSize(width: width - 32, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
        let contentHeight = max(CGFloat(58), ceil(measure.height) + 28)
        log("panel width=\(width) contentHeight=\(contentHeight)")
        let height = min(max(CGFloat(108), contentHeight), min(CGFloat(340), screen.frame.height - margin * 2))
        var x = mouse.x + 12
        if x + width > screen.frame.maxX - margin { x = screen.frame.maxX - width - margin }
        var y = mouse.y - height - 12
        if y < screen.frame.minY + margin { y = min(screen.frame.maxY - height - margin, mouse.y + 12) }
        let p = PopupPanel(contentRect: NSRect(x: max(screen.frame.minX + margin, x), y: y, width: width, height: height), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isFloatingPanel = true
        p.hasShadow = true
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.hasVerticalScroller = contentHeight > height
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let viewHeight = max(contentHeight, height)
        let view = NSTextView(frame: NSRect(x: 12, y: 0, width: width - 36, height: viewHeight))
        view.string = text
        view.font = font
        view.textColor = .labelColor
        view.backgroundColor = .clear
        view.drawsBackground = false
        view.isEditable = false
        view.isSelectable = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.lineBreakMode = .byCharWrapping
        view.textContainer?.containerSize = NSSize(width: width - 36, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.maxSize = NSSize(width: width - 36, height: .greatestFiniteMagnitude)
        scroll.documentView = view
        p.contentView = scroll
        p.orderFrontRegardless()
        panel = p
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
