import Cocoa
import Vision

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    // Diagnostic stages only. No selected text, window title or translated content.
    nonisolated private func log(_ message: String) {
        let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/SelectionTranslator.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let f = try? FileHandle(forWritingTo: url) else { return }
        defer { try? f.close() }
        _ = try? f.seekToEnd()
        try? f.write(contentsOf: Data("\(Date()) \(message)\n".utf8))
    }

    private var status: NSStatusItem!
    private var panel: NSPanel?
    private let clicks = OutsideClickMonitor()
    private let closeShortcut = CloseShortcut()
    private var requestActive = false
    private var owner: pid_t?
    private var lastReader: NSRunningApplication?
    private var focusReturnPID: pid_t?
    private var displayedSelection: ServiceSelection?
    private var currentTranslation: Task<Void, Never>?
    private var selectionID = UUID()
    private var busy = false {
        didSet { status?.button?.title = busy ? "译…" : "译" }
    }

    // A service with no return value may activate its provider before or just
    // after calling translateSelection. Keep the last real app for that handoff.
    private var reader: NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, !isProvider(front) { return front }
        guard let lastReader, !lastReader.isTerminated else { return nil }
        return lastReader
    }

    private func isProvider(_ app: NSRunningApplication) -> Bool {
        app.processIdentifier == ProcessInfo.processInfo.processIdentifier
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "译"
        status.button?.toolTip = "选中英文，按 Control + Z"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "选中英文后按快捷键，再按或点浮窗外收起", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Control + Z", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: LocalTranslation.enabled ? "本机翻译 · 英汉词典与 Ollama" : "在线翻译", action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(withTitle: "框选图片翻译…", action: #selector(captureRegion), keyEquivalent: "").target = self
        menu.addItem(withTitle: "关闭译文", action: #selector(closeCard), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出译选", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        lastReader = reader
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontAppChanged), name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(readerResigned), name: NSWorkspace.didDeactivateApplicationNotification,
            object: nil)
        log("service ready " + (LocalTranslation.enabled ? "local" : "online"))
    }

    // The source application supplies a separate pasteboard for this invocation.
    // No Accessibility prompt, general pasteboard or synthetic Cmd+C.
    @objc(translateSelection:userData:error:)
    func translateSelection(_ board: NSPasteboard, userData: String?,
                            error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let raw = ServiceSelection.read(board)
        let pid = reader?.processIdentifier
        log("service received")
        let selection = ServiceSelection.parse(raw)
        if selection.shouldClose(previous: displayedSelection, active: requestActive) {
            let readerPID = pid ?? owner
            dismiss("repeat service")
            preserveReaderFocus(readerPID)
            return
        }
        let token = beginRequest(owner: pid)
        displayedSelection = selection
        DispatchQueue.main.async { [weak self] in
            guard let self, self.selectionID == token else { return }
            self.translateInput(selection)
        }
    }

    private func translateInput(_ selection: ServiceSelection) {
        switch selection {
        case .english(let text): requestTranslation(text)
        case .tooLong: show("选中的文字超过 2,000 字，请分段翻译。")
        case .missing: show("没有读到英文。请重新选中文字，或从菜单栏的「译」选择「框选图片翻译」。")
        }
    }

    private func beginRequest(owner: pid_t?) -> UUID {
        invalidateRequest()
        panel?.orderOut(nil)
        self.owner = owner
        requestActive = true
        busy = true
        let token = selectionID
        clicks.start(frame: { [weak self] in
            guard let panel = self?.panel, panel.isVisible else { return nil }
            return panel.frame
        }, dismiss: { [weak self] reason in
            guard let self, self.selectionID == token else { return }
            self.dismiss(reason)
        })
        updateCloseShortcut()
        preserveReaderFocus(owner)
        return token
    }

    @objc private func readerResigned(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              !isProvider(app) else { return }
        lastReader = app
    }

    @objc private func frontAppChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        if !isProvider(app) {
            lastReader = app
            if app.processIdentifier != focusReturnPID { focusReturnPID = nil }
        }
        updateCloseShortcut()
        restoreReaderIfNeeded()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        restoreReaderIfNeeded()
    }

    private func preserveReaderFocus(_ pid: pid_t?) {
        // Bound this to the service handoff. A later click on our menu must
        // not activate a document the user has already left.
        focusReturnPID = pid
        let token = selectionID
        DispatchQueue.main.async { [weak self] in
            guard let self, self.selectionID == token else { return }
            self.restoreReaderIfNeeded()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.selectionID == token else { return }
            self.focusReturnPID = nil
        }
    }

    private func restoreReaderIfNeeded() {
        // Only yield our own activation. Never pull a user out of a third app.
        guard let pid = focusReturnPID,
              let front = NSWorkspace.shared.frontmostApplication, isProvider(front),
              let app = NSRunningApplication(processIdentifier: pid),
              !isProvider(app), !app.isTerminated, !app.isHidden else { return }
        focusReturnPID = nil
        let accepted: Bool
        if #available(macOS 14.0, *) {
            NSApp.yieldActivation(to: app)
            accepted = app.activate(from: .current, options: [])
        } else {
            accepted = app.activate(options: [])
        }
        log(accepted ? "reader focus requested" : "reader focus request declined")
    }

    // Do not keep the close chord in unrelated applications after switching.
    private func updateCloseShortcut() {
        guard requestActive, let app = NSWorkspace.shared.frontmostApplication,
              isProvider(app) || app.processIdentifier == owner,
              !["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty"].contains(app.bundleIdentifier ?? "")
        else {
            closeShortcut.disable()
            return
        }
        guard !closeShortcut.registered else { return }
        let token = selectionID
        let result = closeShortcut.enable { [weak self] in
            guard let self, self.selectionID == token, self.requestActive else { return }
            self.dismiss("close shortcut")
        }
        if result == 0 { log("close shortcut ready") }
        else { log("close shortcut unavailable \(result)") }
    }

    private func invalidateRequest() {
        requestActive = false
        focusReturnPID = nil
        closeShortcut.disable()
        clicks.stop()
        owner = nil
        displayedSelection = nil
        busy = false
        selectionID = UUID()
        currentTranslation?.cancel()
        currentTranslation = nil
    }

    @objc private func closeCard() { dismiss("button or menu") }

    private func dismiss(_ reason: String) {
        let wasActive = requestActive || panel != nil
        invalidateRequest()
        let oldPanel = panel
        panel = nil
        oldPanel?.delegate = nil
        oldPanel?.orderOut(nil)
        oldPanel?.close()
        if wasActive { log("card closed via " + reason) }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        panel = nil
        invalidateRequest()
        log("card closed via window")
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        invalidateRequest()
        closeShortcut.tearDown()
    }

    // Interactive selection starts only from the user's menu command. Escape cancels.
    @objc private func captureRegion() {
        closeCard()
        let token = selectionID
        let pid = reader?.processIdentifier
        let capture = Process()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = folder.appendingPathComponent("region.png")
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-i", "-s", "-x", file.path]
        capture.terminationHandler = { [weak self] task in
            defer { try? FileManager.default.removeItem(at: folder) }
            guard task.terminationStatus == 0, let data = try? Data(contentsOf: file) else { return }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US"]
            try? VNImageRequestHandler(data: data, options: [:]).perform([request])
            let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            DispatchQueue.main.async {
                guard let self, self.selectionID == token else { return }
                _ = self.beginRequest(owner: pid)
                self.translateInput(ServiceSelection.parse(text))
            }
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try capture.run()
        } catch {
            try? FileManager.default.removeItem(at: folder)
            _ = beginRequest(owner: pid)
            show("无法启动系统框选，请检查屏幕录制权限。")
        }
    }

    private func requestTranslation(_ text: String) {
        busy = true
        let id = selectionID
        if LocalTranslation.enabled {
            currentTranslation = Task { @MainActor [weak self] in
                do {
                    let result = try await LocalTranslation.translate(text)
                    guard !Task.isCancelled, self?.selectionID == id else { return }
                    self?.log("local translation response")
                    self?.show(result)
                } catch {
                    guard !Task.isCancelled, self?.selectionID == id else { return }
                    self?.show("暂时无法在本机翻译。请确认 Ollama 已打开并装有 deepseek-r1:8b，然后重新选中并按 Control + Z。")
                }
            }
            return
        }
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
        guard requestActive else { return }
        busy = false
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
        let bounds = NSRect(x: max(screen.frame.minX + margin, x), y: y, width: width, height: height)
        let p = panel ?? PopupPanel(contentRect: bounds, styleMask: [.titled, .closable, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
        p.delegate = self
        p.animationBehavior = .none
        p.standardWindowButton(.closeButton)?.target = self
        p.standardWindowButton(.closeButton)?.action = #selector(closeCard)
        p.title = "译选  ·  Ctrl + Z 或点浮窗外收起"
        p.level = .floating
        p.isFloatingPanel = true
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.hasShadow = true
        p.setFrame(p.frameRect(forContentRect: bounds), display: false, animate: false)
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
        panel = p
        p.orderFrontRegardless()
        restoreReaderIfNeeded()
        log("panel visible \(p.isVisible)")
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { application.run() }
}
