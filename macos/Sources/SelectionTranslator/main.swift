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
    private var currentTranslation: Task<Void, Never>?
    private var selectionID = UUID()
    private let permissionItem = NSMenuItem(title: "请打开辅助功能权限…", action: #selector(openPermissions), keyEquivalent: "")

    @objc private func openPermissions() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let promptOptions = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        log("trusted startup \(AXIsProcessTrustedWithOptions(promptOptions))")
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "译"
        let menu = NSMenu()
        permissionItem.target = self
        menu.addItem(permissionItem)
        menu.addItem(NSMenuItem(title: LocalTranslation.enabled ? "本机翻译 · 英汉词典与 Ollama" : "选中文字自动翻译；图片拖动框选 OCR", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        status.menu = menu
        updatePermission()
        timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.pollSelection() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            guard self?.panel?.frame.contains(NSEvent.mouseLocation) != true else { return }
            self?.dismissTranslation()
            self?.dragStart = NSEvent.mouseLocation
            self?.dragApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in self?.finishDrag() }
    }

    @discardableResult
    private func updatePermission() -> Bool {
        let trusted = AXIsProcessTrusted()
        if permissionItem.isHidden != trusted || status.button?.title != (trusted ? "译" : "译!") {
            permissionItem.isHidden = trusted
            status.button?.title = trusted ? "译" : "译!"
            log("trusted \(trusted)")
        }
        return trusted
    }

    private func dismissTranslation() {
        selectionID = UUID()
        currentTranslation?.cancel()
        currentTranslation = nil
        panel?.close()
        panel = nil
    }

    private func selectedText() -> String? {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        let focusedStatus = AXUIElementCopyAttributeValue(system, "AXFocusedUIElement" as CFString, &focused)
        guard focusedStatus == .success, let focused else { return nil }
        var value: CFTypeRef?
        let selectedStatus = AXUIElementCopyAttributeValue(focused as! AXUIElement, "AXSelectedText" as CFString, &value)
        guard selectedStatus == .success, let text = value as? String else { return nil }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return clean.isEmpty ? nil : clean
    }

    private func pollSelection() {
        guard updatePermission(), NSEvent.pressedMouseButtons & 1 == 0 else { return }
        guard let text = selectedText() else {
            lastText = ""
            return
        }
        guard text != lastText else { return }
        dismissTranslation()
        guard text.count <= 2000, text.range(of: "[A-Za-z]", options: .regularExpression) != nil else { return }
        log("selection detected")
        lastText = text
        requestTranslation(text)
    }

    private func finishDrag() {
        guard let start = dragStart else { return }
        dragStart = nil
        let end = NSEvent.mouseLocation
        let distance = hypot(end.x - start.x, end.y - start.y)
        if distance > 18 { lastText = "" }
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
        let id = selectionID
        let request = VNRecognizeTextRequest { [weak self] request, _ in
            let lines = (request.results as? [VNRecognizedTextObservation] ?? []).compactMap { $0.topCandidates(1).first?.string }
            let text = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count <= 2000, text.range(of: "[A-Za-z]", options: .regularExpression) != nil else { return }
            DispatchQueue.main.async {
                guard self?.selectionID == id else { return }
                self?.requestTranslation(text)
            }
        }
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        DispatchQueue.global(qos: .userInitiated).async {
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        }
    }

    private func requestTranslation(_ text: String) {
        if LocalTranslation.enabled {
            currentTranslation = Task { @MainActor [weak self] in
                do {
                    let result = try await LocalTranslation.translate(text)
                    guard !Task.isCancelled else { return }
                    self?.log("local translation response")
                    self?.show(result)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.show("暂时无法在本机翻译。请确认 Ollama 已打开并装有 deepseek-r1:8b，然后重新划选。")
                }
            }
            return
        }
        let id = selectionID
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
                    DispatchQueue.main.async { if self?.selectionID == id { self?.show(translation) } }
                    return
                }
            }
            self?.log("google translation unavailable; using fallback")
            DispatchQueue.main.async {
                guard self?.selectionID == id else { return }
                self?.requestMyMemoryTranslation(text, id: id)
            }
        }.resume()
    }

    private func requestMyMemoryTranslation(_ text: String, id: UUID) {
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
                  object["responseStatus"] as? Int == 200,
                  object["quotaFinished"] as? Bool != true,
                  let response = object["responseData"] as? [String: Any],
                  let translation = response["translatedText"] as? String,
                  !translation.isEmpty, !translation.uppercased().contains("MYMEMORY WARNING") else {
                self?.log("fallback translation unavailable")
                DispatchQueue.main.async { if self?.selectionID == id { self?.show("在线翻译暂时不可用，请稍后重试") } }
                return
            }
            self?.log("fallback translation response")
            DispatchQueue.main.async { if self?.selectionID == id { self?.show(translation) } }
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
