import Cocoa
import Foundation
import AVFoundation
import Speech
import QuartzCore
import UniformTypeIdentifiers

struct ButtonCfg: Codable {
    var id: String
    var label: String
    var combo: String
    var displayCombo: String?
    var actionType: String
    var value: String?
    var enter: Bool?
    var color: String?
}

struct AppConfig: Codable {
    var armed: Bool?
    var autoDictate: Bool?
    var windowAnchor: String?
    var agentStatus: String?
    var lastUserMessage: String?
    var lastAgentResponse: String?
    var buttons: [ButtonCfg]?
}

struct BridgeStatus: Codable {
    var connected: Bool?
    var vendorOk: Bool?
    var kbdOk: Bool?
    var vid: String?
    var pid: String?
    var msg: String?
}

struct StateResponse: Codable {
    var config: AppConfig
    var status: BridgeStatus
}

struct AgentEvent: Codable {
    var status: String?
    var response: String?
}

struct HUDCommand: Codable {
    var command: String?
}

struct DictationEvent: Codable {
    var active: Bool?
}

struct UserMsgEvent: Codable {
    var text: String?
}

class SSEClient: NSObject, URLSessionDataDelegate {
    private var task: URLSessionDataTask?
    private var buffer = ""
    var onEvent: ((String, String) -> Void)?

    func connect(url: URL) {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        var req = URLRequest(url: url)
        req.timeoutInterval = .infinity
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        task = session.dataTask(with: req)
        task?.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let chunk = String(data: data, encoding: .utf8) else { return }
        buffer += chunk
        while let range = buffer.range(of: "\n\n") {
            let block = String(buffer[..<range.lowerBound])
            buffer = String(buffer[range.upperBound...])
            var eventName = "message"
            var dataLines: [String] = []
            for line in block.components(separatedBy: "\n") {
                if line.hasPrefix("event:") {
                    eventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    dataLines.append(line.dropFirst(5).trimmingCharacters(in: .whitespaces))
                }
            }
            if !dataLines.isEmpty {
                onEvent?(eventName, dataLines.joined(separator: "\n"))
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if let url = URL(string: "http://127.0.0.1:4120/api/events") {
                self?.connect(url: url)
            }
        }
    }
}

class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

class ReplyTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onImagePaste: ((NSImage) -> Void)?

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            if event.charactersIgnoringModifiers?.lowercased() == "v" {
                paste(nil)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        // 1. Direct image on clipboard (screenshots, Copy Image)
        if let img = NSImage(pasteboard: pb) {
            onImagePaste?(img)
            return
        }
        // 2. Copied image file URL(s) from Finder
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            var pastedAny = false
            for u in urls {
                if ["png", "jpg", "jpeg", "webp", "gif", "heic", "tiff"].contains(u.pathExtension.lowercased()),
                   let img = NSImage(contentsOf: u) {
                    onImagePaste?(img)
                    pastedAny = true
                }
            }
            if pastedAny { return }
        }
        super.paste(sender)
    }
}

/// Individual floating Liquid Glass bubble (frosted vibrancy + specular rim + soft shadow, no outer app frame)
class LiquidBubbleView: NSView {
    let blur = NSVisualEffectView()
    private let sheen = CAGradientLayer()

    init(cornerRadius: CGFloat = 18, tint: NSColor = NSColor(white: 1.0, alpha: 0.07), border: NSColor = NSColor(white: 1.0, alpha: 0.22)) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.38
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -4)

        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.wantsLayer = true
        blur.layer?.cornerRadius = cornerRadius
        blur.layer?.masksToBounds = true
        blur.layer?.backgroundColor = tint.cgColor
        blur.layer?.borderWidth = 0.85
        blur.layer?.borderColor = border.cgColor
        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        sheen.colors = [
            NSColor(white: 1.0, alpha: 0.14).cgColor,
            NSColor(white: 1.0, alpha: 0.02).cgColor,
            NSColor(white: 1.0, alpha: 0.0).cgColor
        ]
        sheen.locations = [0.0, 0.35, 1.0]
        sheen.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheen.endPoint = CGPoint(x: 0.5, y: 0.0)
        blur.layer?.insertSublayer(sheen, at: 0)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        sheen.frame = blur.bounds
    }
}

/// Top-translucent gradient mask container so the top of the floating chat melts gently into the desktop
class TopFadeContainerView: NSView {
    private let fadeMask = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        fadeMask.colors = [
            NSColor(white: 1.0, alpha: 0.52).cgColor,
            NSColor(white: 1.0, alpha: 0.88).cgColor,
            NSColor(white: 1.0, alpha: 1.0).cgColor
        ]
        fadeMask.locations = [0.0, 0.22, 0.42]
        // In macOS CoreAnimation (y=1 is top, y=0 is bottom)
        fadeMask.startPoint = CGPoint(x: 0.5, y: 1.0)
        fadeMask.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.mask = fadeMask
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        fadeMask.frame = bounds
    }
}

class SpeechController {
    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var segmentID: Int = 0
    private var engineRunning = false
    private var committedPrefix = ""
    private var currentSegment = ""
    private var lastResultTime = Date()
    private var lastLoudTime = Date.distantPast
    private var watchdogTimer: Timer?
    private(set) var isListening = false

    var onTranscript: ((String) -> Void)?
    var onStateChange: ((Bool, String?) -> Void)?
    var onLevel: ((Double) -> Void)?

    private func log(_ msg: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(msg)\n"
        let path = "/tmp/voice_agent_speech.log"
        if let fh = FileHandle(forWritingAtPath: path) {
            fh.seekToEndOfFile()
            fh.write(Data(line.utf8))
            fh.closeFile()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(line.utf8))
        }
    }

    func toggle(existingText: String) {
        if isListening { stop() } else { start(existingText: existingText) }
    }

    func start(existingText: String) {
        guard !isListening else { return }
        log("start() called")
        committedPrefix = existingText.trimmingCharacters(in: .whitespacesAndNewlines)
        currentSegment = ""

        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard authStatus == .authorized else {
                    self.onStateChange?(false, "Speech permission needed")
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        if !granted {
                            self.onStateChange?(false, "Mic permission needed")
                            return
                        }
                        self.isListening = true
                        self.onStateChange?(true, nil)
                        if self.startAudioEngine() {
                            self.beginRecognitionSegment()
                        }
                    }
                }
            }
        }
    }

    private func startAudioEngine() -> Bool {
        if engineRunning && audioEngine.isRunning { return true }
        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 && format.channelCount > 0 else {
            isListening = false
            onStateChange?(false, "No audio input")
            return false
        }
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self = self else { return }
            self.request?.append(buffer)
            if let ch = buffer.floatChannelData?[0] {
                let n = Int(buffer.frameLength)
                var sum: Float = 0
                for i in 0..<n { sum += ch[i] * ch[i] }
                let rms = sqrt(sum / max(1, Float(n)))
                let level = min(1.0, Double(rms) * 14.0)
                if rms > 0.006 { self.lastLoudTime = Date() }
                DispatchQueue.main.async { self.onLevel?(level) }
            }
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
            engineRunning = true
            startWatchdog()
            return true
        } catch {
            isListening = false
            onStateChange?(false, "Audio start error")
            return false
        }
    }

    private func startWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isListening else { return }
            let now = Date()
            if now.timeIntervalSince(self.lastLoudTime) < 1.5 && now.timeIntervalSince(self.lastResultTime) > 3.5 {
                if !self.currentSegment.isEmpty {
                    self.committedPrefix = [self.committedPrefix, self.currentSegment]
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                    self.currentSegment = ""
                }
                self.beginRecognitionSegment()
            }
        }
    }

    private func beginRecognitionSegment() {
        guard isListening else { return }
        segmentID += 1
        let myID = segmentID

        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil

        guard let rec = recognizer, rec.isAvailable else {
            isListening = false
            stopAudioEngine()
            onStateChange?(false, "Speech unavailable")
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if #available(macOS 13.0, *) {
            req.addsPunctuation = true
            if rec.supportsOnDeviceRecognition {
                req.requiresOnDeviceRecognition = true
            }
        }
        self.request = req
        self.currentSegment = ""
        self.lastResultTime = Date()

        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.isListening, self.segmentID == myID else { return }
                if let res = result {
                    self.lastResultTime = Date()
                    let seg = res.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !seg.isEmpty {
                        if !self.currentSegment.isEmpty {
                            let prevWords = self.currentSegment.lowercased().split(separator: " ")
                            let newWords = seg.lowercased().split(separator: " ")
                            let sameStart = !prevWords.isEmpty && !newWords.isEmpty && prevWords[0] == newWords[0]
                            let droppedLen = seg.count + 8 < self.currentSegment.count
                            if !sameStart && (droppedLen || prevWords.count >= 3) {
                                self.committedPrefix = [self.committedPrefix, self.currentSegment]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " ")
                            }
                        }
                        self.currentSegment = seg
                        let full = [self.committedPrefix, self.currentSegment]
                            .filter { !$0.isEmpty }
                            .joined(separator: " ")
                        self.onTranscript?(full)
                    }
                    if res.isFinal {
                        if !self.currentSegment.isEmpty {
                            self.committedPrefix = [self.committedPrefix, self.currentSegment]
                                .filter { !$0.isEmpty }
                                .joined(separator: " ")
                            self.currentSegment = ""
                        }
                        self.beginRecognitionSegment()
                        return
                    }
                }
                if let err = error {
                    self.log("segment \(myID) error: \(err.localizedDescription)")
                    if !self.currentSegment.isEmpty {
                        self.committedPrefix = [self.committedPrefix, self.currentSegment]
                            .filter { !$0.isEmpty }
                            .joined(separator: " ")
                        self.currentSegment = ""
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if self.isListening && self.segmentID == myID {
                            self.beginRecognitionSegment()
                        }
                    }
                }
            }
        }
    }

    private func stopAudioEngine() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        engineRunning = false
        onLevel?(0)
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        segmentID += 1
        if !currentSegment.isEmpty {
            let full = [committedPrefix, currentSegment]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            onTranscript?(full)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        stopAudioEngine()
        onStateChange?(false, nil)
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSTextViewDelegate {
    let baseURL = "http://127.0.0.1:4120"
    let bubbleWidth: CGFloat = 410
    var statusItem: NSStatusItem!
    var armedMenuItem: NSMenuItem!
    var autoDictateMenuItem: NSMenuItem!
    var pinMenuItem: NSMenuItem!
    var anchorMenuItems: [String: NSMenuItem] = [:]
    var panel: HUDPanel!
    let sse = SSEClient()
    let speech = SpeechController()

    var config = AppConfig(armed: true, autoDictate: false, windowAnchor: "bottom-right", agentStatus: "idle", lastUserMessage: "", lastAgentResponse: "", buttons: [])
    var isPinned = true
    var windowAnchor = "bottom-right"
    var hasPositionedInitial = false

    // Floating bubbles (no app window chrome!)
    let mainStack = NSStackView()
    let headerPill = LiquidBubbleView(cornerRadius: 14, tint: NSColor(white: 0.10, alpha: 0.45), border: NSColor(white: 1.0, alpha: 0.20))
    let micDot = NSView()
    let micBadge = NSTextField(labelWithString: "READY")
    let micLevel = NSProgressIndicator()
    let agentBadge = NSTextField(labelWithString: "IDLE")

    let issueBanner = LiquidBubbleView(cornerRadius: 14, tint: NSColor.systemOrange.withAlphaComponent(0.24), border: NSColor.systemOrange.withAlphaComponent(0.55))
    let issueLabel = NSTextField(labelWithString: "")

    let youBubble = LiquidBubbleView(cornerRadius: 16, tint: NSColor.systemBlue.withAlphaComponent(0.20), border: NSColor.systemBlue.withAlphaComponent(0.42))
    let youScroll = NSScrollView()
    let youTextView = NSTextView()
    var youHeightConstraint: NSLayoutConstraint?
    var desiredYouH: CGFloat = 38

    let responseBubble = LiquidBubbleView(cornerRadius: 18, tint: NSColor(white: 0.08, alpha: 0.48), border: NSColor(white: 1.0, alpha: 0.22))
    let responseScroll = NSScrollView()
    let responseView = NSTextView()
    var responseHeightConstraint: NSLayoutConstraint?
    var desiredRespH: CGFloat = 70

    let replyBubble = LiquidBubbleView(cornerRadius: 18, tint: NSColor(white: 0.10, alpha: 0.56), border: NSColor(white: 1.0, alpha: 0.28))
    let attachScroll = NSScrollView()
    let attachBar = NSStackView()
    var attachedImages: [(id: String, path: String, image: NSImage, label: String)] = []
    let replyScroll = NSScrollView()
    let replyView = ReplyTextView()
    var replyHeightConstraint: NSLayoutConstraint?
    var desiredReplyH: CGFloat = 34
    let attachBtn = NSButton(title: "📎", target: nil, action: nil)
    let sendBtn = NSButton(title: "↑", target: nil, action: nil)

    var maxResponseHeight: CGFloat {
        let screenH = NSScreen.main?.visibleFrame.height ?? 900
        return floor(screenH * 0.50)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMainMenu()
        setupMenuBar()
        setupPanel()
        setupSpeech()
        fetchInitialState()
        startSSE()
        NSApp.activate(ignoringOtherApps: true)
    }

    func setupMainMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Voice Agent", action: #selector(quitApp), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        return true
    }

    func setupSpeech() {
        speech.onTranscript = { [weak self] text in
            guard let self = self else { return }
            self.replyView.string = text
            self.replyView.textColor = .white
            self.updateReplyHeight(animated: true)
            self.replyView.scrollToEndOfDocument(nil)
        }
        speech.onStateChange = { [weak self] active, errMsg in
            self?.updateDictationLight(active)
            if let err = errMsg { self?.showIssue(err) } else { self?.hideIssue() }
        }
        speech.onLevel = { [weak self] lvl in
            self?.micLevel.doubleValue = lvl * 100.0
        }
    }

    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🎛"
        let menu = NSMenu()
        menu.addItem(withTitle: "Show / Hide Voice Agent", action: #selector(togglePanel), keyEquivalent: "h")
        pinMenuItem = NSMenuItem(title: "Pin on Top", action: #selector(togglePin), keyEquivalent: "p")
        pinMenuItem.state = .on
        menu.addItem(pinMenuItem)

        let posItem = NSMenuItem(title: "Starting Position", action: nil, keyEquivalent: "")
        let posMenu = NSMenu(title: "Starting Position")
        for (key, title) in [("top-left", "Top Left"), ("top-right", "Top Right"), ("bottom-left", "Bottom Left"), ("bottom-right", "Bottom Right")] {
            let mi = NSMenuItem(title: title, action: #selector(selectAnchor(_:)), keyEquivalent: "")
            mi.representedObject = key
            mi.state = (key == windowAnchor) ? .on : .off
            posMenu.addItem(mi)
            anchorMenuItems[key] = mi
        }
        posItem.submenu = posMenu
        menu.addItem(posItem)

        menu.addItem(NSMenuItem.separator())
        armedMenuItem = NSMenuItem(title: "Hardware Buttons Armed", action: #selector(toggleArmed), keyEquivalent: "")
        armedMenuItem.state = .on
        menu.addItem(armedMenuItem)
        autoDictateMenuItem = NSMenuItem(title: "Auto-Dictate on Done", action: #selector(toggleAutoDictate), keyEquivalent: "")
        menu.addItem(autoDictateMenuItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Open Web Settings…", action: #selector(openWebPanel), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit Voice Agent", action: #selector(quitApp), keyEquivalent: "q")
        statusItem.menu = menu
    }

    func setupPanel() {
        let width = bubbleWidth + 28
        let initH: CGFloat = 280
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        // Anchor near bottom-right so chat bubbles float naturally upward
        let origin = NSPoint(x: screenFrame.maxX - width - 20, y: screenFrame.minY + 32)
        let frame = NSRect(origin: origin, size: NSSize(width: width, height: initH))

        panel = HUDPanel(
            contentRect: frame,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Voice Agent"
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 300, height: 180)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .darkAqua)

        // Transparent root with smooth top-edge translucency gradient
        let root = TopFadeContainerView(frame: NSRect(origin: .zero, size: frame.size))
        root.autoresizingMask = [.width, .height]
        panel.contentView = root

        let stack = mainStack
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        // Compact floating drag/status pill at top
        headerPill.translatesAutoresizingMaskIntoConstraints = false
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 7
        headerRow.edgeInsets = NSEdgeInsets(top: 5, left: 11, bottom: 5, right: 9)
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        let titleLbl = NSTextField(labelWithString: "Voice Agent")
        titleLbl.font = .systemFont(ofSize: 11.5, weight: .semibold)
        titleLbl.textColor = NSColor(white: 0.95, alpha: 0.92)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        micDot.wantsLayer = true
        micDot.layer?.cornerRadius = 3.5
        micDot.layer?.backgroundColor = NSColor.systemGray.withAlphaComponent(0.6).cgColor
        micDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            micDot.widthAnchor.constraint(equalToConstant: 7),
            micDot.heightAnchor.constraint(equalToConstant: 7)
        ])

        micBadge.font = .monospacedSystemFont(ofSize: 9.5, weight: .bold)
        micBadge.textColor = NSColor(white: 0.80, alpha: 0.85)

        micLevel.isIndeterminate = false
        micLevel.minValue = 0
        micLevel.maxValue = 100
        micLevel.doubleValue = 0
        micLevel.style = .bar
        micLevel.controlSize = .small
        micLevel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            micLevel.widthAnchor.constraint(equalToConstant: 32),
            micLevel.heightAnchor.constraint(equalToConstant: 5)
        ])

        agentBadge.font = .monospacedSystemFont(ofSize: 9.5, weight: .bold)
        agentBadge.textColor = NSColor(white: 0.78, alpha: 0.85)

        let gearBtn = NSButton(title: "⚙︎", target: self, action: #selector(openWebPanel))
        gearBtn.isBordered = false
        gearBtn.font = .systemFont(ofSize: 12)
        gearBtn.contentTintColor = NSColor(white: 0.82, alpha: 0.85)
        gearBtn.toolTip = "Open Web Settings"

        let hideBtn = NSButton(title: "✕", target: self, action: #selector(togglePanel))
        hideBtn.isBordered = false
        hideBtn.font = .systemFont(ofSize: 10.5, weight: .semibold)
        hideBtn.contentTintColor = NSColor(white: 0.75, alpha: 0.75)
        hideBtn.toolTip = "Hide (click Dock or 🎛 to reopen)"

        headerRow.addArrangedSubview(titleLbl)
        headerRow.addArrangedSubview(spacer)
        headerRow.addArrangedSubview(micDot)
        headerRow.addArrangedSubview(micBadge)
        headerRow.addArrangedSubview(micLevel)
        headerRow.addArrangedSubview(agentBadge)
        headerRow.addArrangedSubview(gearBtn)
        headerRow.addArrangedSubview(hideBtn)

        headerPill.addSubview(headerRow)
        NSLayoutConstraint.activate([
            headerRow.leadingAnchor.constraint(equalTo: headerPill.leadingAnchor),
            headerRow.trailingAnchor.constraint(equalTo: headerPill.trailingAnchor),
            headerRow.topAnchor.constraint(equalTo: headerPill.topAnchor),
            headerRow.bottomAnchor.constraint(equalTo: headerPill.bottomAnchor),
            headerPill.heightAnchor.constraint(equalToConstant: 28)
        ])
        stack.addArrangedSubview(headerPill)
        headerPill.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true

        // Issue banner (hidden unless disconnected or error)
        issueBanner.translatesAutoresizingMaskIntoConstraints = false
        issueLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        issueLabel.textColor = NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.62, alpha: 1.0)
        issueLabel.translatesAutoresizingMaskIntoConstraints = false
        issueBanner.addSubview(issueLabel)
        NSLayoutConstraint.activate([
            issueLabel.leadingAnchor.constraint(equalTo: issueBanner.leadingAnchor, constant: 12),
            issueLabel.trailingAnchor.constraint(equalTo: issueBanner.trailingAnchor, constant: -12),
            issueLabel.topAnchor.constraint(equalTo: issueBanner.topAnchor, constant: 6),
            issueLabel.bottomAnchor.constraint(equalTo: issueBanner.bottomAnchor, constant: -6),
            issueBanner.heightAnchor.constraint(equalToConstant: 28)
        ])
        issueBanner.isHidden = true
        stack.addArrangedSubview(issueBanner)
        issueBanner.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true

        // 1. Your Last Message bubble (dynamic to exact row count, max 110px)
        youBubble.translatesAutoresizingMaskIntoConstraints = false
        youScroll.hasVerticalScroller = true
        youScroll.autohidesScrollers = true
        youScroll.drawsBackground = false
        youScroll.translatesAutoresizingMaskIntoConstraints = false

        youTextView.frame = NSRect(x: 0, y: 0, width: bubbleWidth - 20, height: 32)
        youTextView.minSize = NSSize(width: 0, height: 24)
        youTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        youTextView.isVerticallyResizable = true
        youTextView.isHorizontallyResizable = false
        youTextView.autoresizingMask = [.width]
        youTextView.textContainer?.containerSize = NSSize(width: bubbleWidth - 20, height: CGFloat.greatestFiniteMagnitude)
        youTextView.textContainer?.widthTracksTextView = true
        youTextView.isEditable = false
        youTextView.isSelectable = true
        youTextView.drawsBackground = false
        youTextView.font = .systemFont(ofSize: 12)
        youTextView.textColor = NSColor(white: 0.96, alpha: 0.96)
        youTextView.textContainerInset = NSSize(width: 10, height: 7)
        youScroll.documentView = youTextView

        youBubble.addSubview(youScroll)
        NSLayoutConstraint.activate([
            youScroll.leadingAnchor.constraint(equalTo: youBubble.leadingAnchor),
            youScroll.trailingAnchor.constraint(equalTo: youBubble.trailingAnchor),
            youScroll.topAnchor.constraint(equalTo: youBubble.topAnchor),
            youScroll.bottomAnchor.constraint(equalTo: youBubble.bottomAnchor)
        ])
        let yh = youBubble.heightAnchor.constraint(equalToConstant: 38)
        yh.isActive = true
        youHeightConstraint = yh
        stack.addArrangedSubview(youBubble)
        youBubble.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true

        // 2. Agent Response bubble (dynamic to exact row count, up to half screen height!)
        responseBubble.translatesAutoresizingMaskIntoConstraints = false
        responseScroll.hasVerticalScroller = true
        responseScroll.autohidesScrollers = true
        responseScroll.drawsBackground = false
        responseScroll.translatesAutoresizingMaskIntoConstraints = false

        responseView.frame = NSRect(x: 0, y: 0, width: bubbleWidth - 20, height: 64)
        responseView.minSize = NSSize(width: 0, height: 40)
        responseView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        responseView.isVerticallyResizable = true
        responseView.isHorizontallyResizable = false
        responseView.autoresizingMask = [.width]
        responseView.textContainer?.containerSize = NSSize(width: bubbleWidth - 20, height: CGFloat.greatestFiniteMagnitude)
        responseView.textContainer?.widthTracksTextView = true
        responseView.linkTextAttributes = [
            .foregroundColor: NSColor(calibratedRed: 0.48, green: 0.76, blue: 1.0, alpha: 1.0),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        responseView.isEditable = false
        responseView.isSelectable = true
        responseView.drawsBackground = false
        responseView.font = .systemFont(ofSize: 12.5)
        responseView.textColor = NSColor(white: 0.94, alpha: 1.0)
        responseView.textContainerInset = NSSize(width: 11, height: 10)
        responseScroll.documentView = responseView

        responseBubble.addSubview(responseScroll)
        NSLayoutConstraint.activate([
            responseScroll.leadingAnchor.constraint(equalTo: responseBubble.leadingAnchor),
            responseScroll.trailingAnchor.constraint(equalTo: responseBubble.trailingAnchor),
            responseScroll.topAnchor.constraint(equalTo: responseBubble.topAnchor),
            responseScroll.bottomAnchor.constraint(equalTo: responseBubble.bottomAnchor)
        ])
        let rhResp = responseBubble.heightAnchor.constraint(equalToConstant: 70)
        rhResp.isActive = true
        responseHeightConstraint = rhResp
        stack.addArrangedSubview(responseBubble)
        responseBubble.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true

        // 3. Current User Reply bubble (dynamic to exact row count + Cmd+V image attachment preview)
        replyBubble.translatesAutoresizingMaskIntoConstraints = false
        let replyOuter = NSStackView()
        replyOuter.orientation = .vertical
        replyOuter.alignment = .leading
        replyOuter.spacing = 6
        replyOuter.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 6)
        replyOuter.translatesAutoresizingMaskIntoConstraints = false

        // Multi-image attachment thumbnail strip (hidden until >=1 image is pasted/attached)
        attachScroll.hasHorizontalScroller = true
        attachScroll.hasVerticalScroller = false
        attachScroll.autohidesScrollers = true
        attachScroll.drawsBackground = false
        attachScroll.translatesAutoresizingMaskIntoConstraints = false
        attachScroll.isHidden = true
        attachScroll.heightAnchor.constraint(equalToConstant: 56).isActive = true

        attachBar.orientation = .horizontal
        attachBar.alignment = .centerY
        attachBar.spacing = 8
        attachBar.edgeInsets = NSEdgeInsets(top: 2, left: 2, bottom: 2, right: 2)
        attachBar.translatesAutoresizingMaskIntoConstraints = false
        attachScroll.documentView = attachBar
        replyOuter.addArrangedSubview(attachScroll)

        let replyRow = NSStackView()
        replyRow.orientation = .horizontal
        replyRow.alignment = .bottom
        replyRow.spacing = 6
        replyRow.translatesAutoresizingMaskIntoConstraints = false

        replyScroll.hasVerticalScroller = true
        replyScroll.autohidesScrollers = true
        replyScroll.drawsBackground = false
        replyScroll.translatesAutoresizingMaskIntoConstraints = false
        let rh = replyScroll.heightAnchor.constraint(equalToConstant: 34)
        rh.isActive = true
        replyHeightConstraint = rh
        replyScroll.setContentHuggingPriority(.defaultLow, for: .horizontal)

        replyView.frame = NSRect(x: 0, y: 0, width: bubbleWidth - 92, height: 34)
        replyView.minSize = NSSize(width: 0, height: 34)
        replyView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        replyView.isVerticallyResizable = true
        replyView.isHorizontallyResizable = false
        replyView.autoresizingMask = [.width]
        replyView.textContainer?.containerSize = NSSize(width: bubbleWidth - 92, height: CGFloat.greatestFiniteMagnitude)
        replyView.textContainer?.widthTracksTextView = true
        replyView.isEditable = true
        replyView.isSelectable = true
        replyView.isRichText = false
        replyView.drawsBackground = false
        replyView.font = .systemFont(ofSize: 12.5)
        replyView.textColor = .white
        replyView.insertionPointColor = .white
        replyView.textContainerInset = NSSize(width: 4, height: 6)
        replyView.delegate = self
        replyView.onSubmit = { [weak self] in self?.sendReply() }
        replyView.onImagePaste = { [weak self] img in self?.attachImage(img, label: "Pasted image") }
        replyScroll.documentView = replyView

        attachBtn.isBordered = false
        attachBtn.font = .systemFont(ofSize: 14)
        attachBtn.contentTintColor = NSColor(white: 0.85, alpha: 0.9)
        attachBtn.toolTip = "Attach image (or press ⌘V to paste)"
        attachBtn.target = self
        attachBtn.action = #selector(pickImageFile)
        attachBtn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            attachBtn.widthAnchor.constraint(equalToConstant: 24),
            attachBtn.heightAnchor.constraint(equalToConstant: 28)
        ])

        sendBtn.wantsLayer = true
        sendBtn.isBordered = false
        sendBtn.font = .systemFont(ofSize: 14, weight: .bold)
        sendBtn.contentTintColor = .white
        sendBtn.layer?.backgroundColor = NSColor.systemBlue.cgColor
        sendBtn.layer?.cornerRadius = 14
        sendBtn.target = self
        sendBtn.action = #selector(sendReply)
        sendBtn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            sendBtn.widthAnchor.constraint(equalToConstant: 28),
            sendBtn.heightAnchor.constraint(equalToConstant: 28)
        ])

        replyRow.addArrangedSubview(replyScroll)
        replyRow.addArrangedSubview(attachBtn)
        replyRow.addArrangedSubview(sendBtn)
        replyOuter.addArrangedSubview(replyRow)
        replyBubble.addSubview(replyOuter)
        NSLayoutConstraint.activate([
            replyOuter.leadingAnchor.constraint(equalTo: replyBubble.leadingAnchor),
            replyOuter.trailingAnchor.constraint(equalTo: replyBubble.trailingAnchor),
            replyOuter.topAnchor.constraint(equalTo: replyBubble.topAnchor),
            replyOuter.bottomAnchor.constraint(equalTo: replyBubble.bottomAnchor),
            attachScroll.widthAnchor.constraint(equalTo: replyOuter.widthAnchor, constant: -14),
            replyRow.widthAnchor.constraint(equalTo: replyOuter.widthAnchor, constant: -14)
        ])
        stack.addArrangedSubview(replyBubble)
        replyBubble.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true

        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.updateYouHeight(animated: false, triggerWindowResize: false)
            self.updateResponseHeight(animated: false, triggerWindowResize: false)
            self.updateReplyHeight(animated: false, triggerWindowResize: false)
        }

        panel.makeKeyAndOrderFront(nil)
    }

    func showIssue(_ msg: String) {
        issueLabel.stringValue = "⚠︎ \(msg)"
        issueBanner.isHidden = false
        resizeWindowToFit(animated: true)
    }

    func hideIssue() {
        guard !issueBanner.isHidden else { return }
        issueBanner.isHidden = true
        resizeWindowToFit(animated: true)
    }

    func setChatOrder(userBelowAgent: Bool) {
        guard let youIdx = mainStack.arrangedSubviews.firstIndex(of: youBubble),
              let respIdx = mainStack.arrangedSubviews.firstIndex(of: responseBubble) else { return }
        if userBelowAgent && youIdx < respIdx {
            // Order: [Previous Agent Response] -> [Latest User Message] -> [Reply Input]
            mainStack.removeArrangedSubview(youBubble)
            let newRespIdx = mainStack.arrangedSubviews.firstIndex(of: responseBubble) ?? 0
            mainStack.insertArrangedSubview(youBubble, at: newRespIdx + 1)
        } else if !userBelowAgent && respIdx < youIdx {
            // Order: [User Message] -> [New Agent Response] -> [Reply Input]
            mainStack.removeArrangedSubview(responseBubble)
            let newYouIdx = mainStack.arrangedSubviews.firstIndex(of: youBubble) ?? 0
            mainStack.insertArrangedSubview(responseBubble, at: newYouIdx + 1)
        }
    }

    func setYouText(_ text: String, animate: Bool) {
        if animate { setChatOrder(userBelowAgent: true) }
        let attr = NSMutableAttributedString(
            string: "YOU  ",
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 9.5, weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 0.58, green: 0.82, blue: 1.0, alpha: 0.95)
            ]
        )
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineBreakMode = .byWordWrapping
        pStyle.lineSpacing = 2.0
        attr.append(NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: NSColor(white: 0.96, alpha: 0.96)
            ]
        ))
        attr.addAttribute(.paragraphStyle, value: pStyle, range: NSRange(location: 0, length: attr.length))
        youTextView.textStorage?.setAttributedString(attr)
        updateYouHeight(animated: animate)
        if animate { animateSlideUp(youBubble) }
    }

    var currentBubbleWidth: CGFloat {
        max(272, panel.frame.width - 28)
    }

    func measureTextHeight(_ tv: NSTextView, width: CGFloat, padY: CGFloat) -> CGFloat {
        let contentW = max(120, width - tv.textContainerInset.width * 2 - 12)
        tv.frame.size.width = width
        tv.textContainer?.containerSize = NSSize(width: contentW, height: .greatestFiniteMagnitude)
        if let storage = tv.textStorage, storage.length > 0 {
            let r = storage.boundingRect(
                with: NSSize(width: contentW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            return ceil(r.height) + tv.textContainerInset.height * 2 + padY
        }
        return 34
    }

    func updateYouHeight(animated: Bool, triggerWindowResize: Bool = true) {
        let usedH = measureTextHeight(youTextView, width: currentBubbleWidth, padY: 6)
        let targetH = min(130, max(34, usedH))
        desiredYouH = targetH
        youHeightConstraint?.constant = targetH
        if triggerWindowResize { resizeWindowToFit(animated: animated) }
    }

    func updateResponseHeight(animated: Bool, triggerWindowResize: Bool = true) {
        let usedH = measureTextHeight(responseView, width: currentBubbleWidth, padY: 10)
        let targetH = min(maxResponseHeight, max(60, usedH))
        desiredRespH = targetH
        responseHeightConstraint?.constant = targetH
        if triggerWindowResize { resizeWindowToFit(animated: animated) }
    }

    func updateReplyHeight(animated: Bool, triggerWindowResize: Bool = true) {
        let usedH = measureTextHeight(replyView, width: max(160, currentBubbleWidth - 52), padY: 6)
        let targetH = min(140, max(34, usedH))
        desiredReplyH = targetH
        replyHeightConstraint?.constant = targetH
        if triggerWindowResize { resizeWindowToFit(animated: animated) }
    }

    func snapToAnchor(_ anchor: String, animated: Bool) {
        guard let vis = NSScreen.main?.visibleFrame else { return }
        let pad: CGFloat = 20
        var f = panel.frame
        switch anchor {
        case "top-left":
            f.origin.x = vis.minX + pad
            f.origin.y = vis.maxY - f.height - pad
        case "top-right":
            f.origin.x = vis.maxX - f.width - pad
            f.origin.y = vis.maxY - f.height - pad
        case "bottom-left":
            f.origin.x = vis.minX + pad
            f.origin.y = vis.minY + pad
        default: // bottom-right
            f.origin.x = vis.maxX - f.width - pad
            f.origin.y = vis.minY + pad
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().setFrame(f, display: true)
            }
        } else {
            panel.setFrame(f, display: true)
        }
    }

    func resizeWindowToFit(animated: Bool) {
        let issueH: CGFloat = issueBanner.isHidden ? 0 : 36
        let attachH: CGFloat = attachScroll.isHidden ? 0 : 62
        let totalH = 12 + 28 + issueH + 8 + desiredYouH + 8 + desiredRespH + 8 + (desiredReplyH + 12 + attachH) + 14
        let screenMax = (NSScreen.main?.visibleFrame.height ?? 900) - 48
        let desiredH = min(screenMax, max(180, ceil(totalH)))
        var f = panel.frame
        let delta = desiredH - f.height
        if abs(delta) < 1.5 { return }
        f.size.height = desiredH
        if windowAnchor.hasPrefix("top-") {
            // Keep top edge pinned when anchored to top
            f.origin.y -= delta
        }
        if let vis = NSScreen.main?.visibleFrame {
            if f.maxY > vis.maxY - 12 {
                f.origin.y = max(vis.minY + 12, vis.maxY - 12 - f.size.height)
            }
            if f.minY < vis.minY + 12 {
                f.origin.y = vis.minY + 12
            }
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().setFrame(f, display: true)
            }
        } else {
            panel.setFrame(f, display: true)
        }
    }

    func animateSlideUp(_ view: NSView) {
        guard let layer = view.layer else { return }
        let anim = CABasicAnimation(keyPath: "transform.translation.y")
        anim.fromValue = -16.0
        anim.toValue = 0.0
        anim.duration = 0.28
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.35
        fade.toValue = 1.0
        fade.duration = 0.24

        layer.add(anim, forKey: "slideUp")
        layer.add(fade, forKey: "fadeIn")
    }

    func textDidChange(_ notification: Notification) {
        updateReplyHeight(animated: true)
    }

    func fetchInitialState() {
        guard let url = URL(string: "\(baseURL)/api/state") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let state = try? JSONDecoder().decode(StateResponse.self, from: data) else { return }
            DispatchQueue.main.async {
                self?.applyStatus(state.status)
                self?.applyConfig(state.config)
            }
        }.resume()
    }

    func startSSE() {
        sse.onEvent = { [weak self] event, dataStr in
            guard let self = self, let data = dataStr.data(using: .utf8) else { return }
            switch event {
            case "status":
                if let st = try? JSONDecoder().decode(BridgeStatus.self, from: data) {
                    self.applyStatus(st)
                }
            case "config":
                if let cfg = try? JSONDecoder().decode(AppConfig.self, from: data) {
                    self.applyConfig(cfg)
                }
            case "agent":
                if let ev = try? JSONDecoder().decode(AgentEvent.self, from: data) {
                    if let s = ev.status { self.updateAgentBadge(s) }
                    if let r = ev.response, !r.isEmpty {
                        self.setResponseText(r, animate: true)
                    }
                }
            case "dictation":
                if !self.speech.isListening, let ev = try? JSONDecoder().decode(DictationEvent.self, from: data) {
                    self.updateDictationLight(ev.active ?? false)
                }
            case "user_msg":
                if let ev = try? JSONDecoder().decode(UserMsgEvent.self, from: data), let t = ev.text, !t.isEmpty {
                    self.setYouText(t, animate: true)
                }
            case "hud_cmd":
                if let cmd = try? JSONDecoder().decode(HUDCommand.self, from: data) {
                    if cmd.command == "send" {
                        if self.speech.isListening { self.speech.stop() }
                        self.panel.makeFirstResponder(nil)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            self.sendReply()
                        }
                    } else if cmd.command == "toggle_speech" || cmd.command == "dictate" {
                        NSApp.activate(ignoringOtherApps: true)
                        self.panel.makeKeyAndOrderFront(nil)
                        self.speech.toggle(existingText: self.replyView.string)
                    } else if cmd.command == "start_speech" {
                        if !self.speech.isListening {
                            NSApp.activate(ignoringOtherApps: true)
                            self.panel.makeKeyAndOrderFront(nil)
                            self.speech.start(existingText: self.replyView.string)
                        }
                    } else if cmd.command == "stop_speech" {
                        self.speech.stop()
                    }
                }
            default:
                break
            }
        }
        if let url = URL(string: "\(baseURL)/api/events") {
            sse.connect(url: url)
        }
    }

    func applyStatus(_ st: BridgeStatus) {
        if st.connected == true { hideIssue() }
        else { showIssue(st.msg ?? "USB/Wireless keypad disconnected") }
    }

    func renderMarkdown(_ raw: String) -> NSAttributedString {
        let baseFont = NSFont.systemFont(ofSize: 12.5)
        let boldFont = NSFont.boldSystemFont(ofSize: 12.5)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        let hFont = NSFont.boldSystemFont(ofSize: 13.5)

        let bodyColor = NSColor(white: 0.93, alpha: 1.0)
        let headingColor = NSColor(calibratedRed: 0.56, green: 0.82, blue: 0.96, alpha: 1.0)
        let codeColor = NSColor(calibratedRed: 0.96, green: 0.84, blue: 0.48, alpha: 1.0)
        let codeBg = NSColor(white: 1.0, alpha: 0.10)
        let linkColor = NSColor(calibratedRed: 0.48, green: 0.76, blue: 1.0, alpha: 1.0)

        let result = NSMutableAttributedString()
        let lines = raw.components(separatedBy: "\n")

        func appendInline(_ text: String, font: NSFont, color: NSColor, target: NSMutableAttributedString) {
            // Handle **[label](url)** before plain [label](url) or **bold**
            let pattern = #"(\*\*\[[^\]]+\]\([^)]+\)\*\*|\[[^\]]+\]\([^)]+\)|`[^`]+`|\*\*[^*]+\*\*)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                target.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
                return
            }
            let ns = text as NSString
            var cursor = 0
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if match.range.location > cursor {
                    let plain = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                    target.append(NSAttributedString(string: plain, attributes: [.font: font, .foregroundColor: color]))
                }
                var token = ns.substring(with: match.range)
                var isBoldLink = false
                if token.hasPrefix("**[") && token.hasSuffix(")**") {
                    token = String(token.dropFirst(2).dropLast(2))
                    isBoldLink = true
                }
                if token.hasPrefix("["), let closeBracket = token.firstIndex(of: "]"),
                   let openParen = token.index(closeBracket, offsetBy: 1, limitedBy: token.endIndex),
                   token[openParen] == "(" {
                    let label = String(token[token.index(after: token.startIndex)..<closeBracket])
                    let urlStr = String(token[token.index(after: openParen)..<token.index(before: token.endIndex)])
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: isBoldLink ? boldFont : font,
                        .foregroundColor: linkColor,
                        .underlineStyle: NSUnderlineStyle.single.rawValue
                    ]
                    if let url = URL(string: urlStr) { attrs[.link] = url }
                    target.append(NSAttributedString(string: label, attributes: attrs))
                } else if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                    let inner = String(token.dropFirst().dropLast())
                    target.append(NSAttributedString(string: " \(inner) ", attributes: [
                        .font: codeFont,
                        .foregroundColor: codeColor,
                        .backgroundColor: codeBg
                    ]))
                } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                    let inner = String(token.dropFirst(2).dropLast(2)).replacingOccurrences(of: "`", with: "")
                    target.append(NSAttributedString(string: inner, attributes: [
                        .font: boldFont,
                        .foregroundColor: NSColor.white
                    ]))
                } else {
                    target.append(NSAttributedString(string: token, attributes: [.font: font, .foregroundColor: color]))
                }
                cursor = match.range.location + match.range.length
            }
            if cursor < ns.length {
                target.append(NSAttributedString(string: ns.substring(from: cursor), attributes: [.font: font, .foregroundColor: color]))
            }
        }

        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let pStyle = NSMutableParagraphStyle()
            pStyle.lineBreakMode = .byWordWrapping
            pStyle.lineSpacing = 2.5

            if trimmed.hasPrefix("#") {
                var text = trimmed
                while text.hasPrefix("#") { text.removeFirst() }
                text = text.trimmingCharacters(in: .whitespaces)
                pStyle.paragraphSpacingBefore = idx == 0 ? 0 : 6
                pStyle.paragraphSpacing = 3
                let lineAttr = NSMutableAttributedString()
                appendInline(text, font: hFont, color: headingColor, target: lineAttr)
                lineAttr.addAttribute(.paragraphStyle, value: pStyle, range: NSRange(location: 0, length: lineAttr.length))
                result.append(lineAttr)
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let body = String(trimmed.dropFirst(2))
                pStyle.headIndent = 14
                pStyle.firstLineHeadIndent = 4
                let lineAttr = NSMutableAttributedString(string: "• ", attributes: [.font: baseFont, .foregroundColor: headingColor])
                appendInline(body, font: baseFont, color: bodyColor, target: lineAttr)
                lineAttr.addAttribute(.paragraphStyle, value: pStyle, range: NSRange(location: 0, length: lineAttr.length))
                result.append(lineAttr)
            } else {
                pStyle.paragraphSpacing = 2
                let lineAttr = NSMutableAttributedString()
                appendInline(rawLine, font: baseFont, color: bodyColor, target: lineAttr)
                lineAttr.addAttribute(.paragraphStyle, value: pStyle, range: NSRange(location: 0, length: lineAttr.length))
                result.append(lineAttr)
            }
            if idx + 1 < lines.count {
                result.append(NSAttributedString(string: "\n"))
            }
        }
        return result
    }

    func setResponseText(_ text: String, animate: Bool) {
        if animate { setChatOrder(userBelowAgent: false) }
        responseView.textStorage?.setAttributedString(renderMarkdown(text))
        updateResponseHeight(animated: animate)
        if animate {
            animateSlideUp(responseBubble)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                self.responseScroll.contentView.animator().setBoundsOrigin(.zero)
            }
        }
    }

    func applyConfig(_ cfg: AppConfig) {
        config = cfg
        armedMenuItem.state = (cfg.armed ?? false) ? .on : .off
        autoDictateMenuItem.state = (cfg.autoDictate ?? false) ? .on : .off
        if let anchor = cfg.windowAnchor, ["top-left", "top-right", "bottom-left", "bottom-right"].contains(anchor) {
            let changed = anchor != windowAnchor
            windowAnchor = anchor
            for (k, mi) in anchorMenuItems { mi.state = (k == anchor) ? .on : .off }
            if !hasPositionedInitial || changed {
                hasPositionedInitial = true
                DispatchQueue.main.async { self.snapToAnchor(anchor, animated: changed) }
            }
        }
        updateAgentBadge(cfg.agentStatus ?? "idle")
        if let u = cfg.lastUserMessage, !u.isEmpty {
            setYouText(u, animate: false)
        }
        if let r = cfg.lastAgentResponse, !r.isEmpty {
            setResponseText(r, animate: false)
        }
    }

    func updateDictationLight(_ active: Bool) {
        if active {
            micDot.layer?.backgroundColor = NSColor.systemRed.cgColor
            micDot.layer?.shadowColor = NSColor.systemRed.cgColor
            micDot.layer?.shadowRadius = 5
            micDot.layer?.shadowOpacity = 0.95
            micBadge.stringValue = "LIVE"
            micBadge.textColor = .systemRed
        } else {
            micDot.layer?.backgroundColor = NSColor.systemGray.withAlphaComponent(0.6).cgColor
            micDot.layer?.shadowOpacity = 0
            micBadge.stringValue = "READY"
            micBadge.textColor = NSColor(white: 0.80, alpha: 0.85)
        }
    }

    func updateAgentBadge(_ status: String) {
        agentBadge.stringValue = status.uppercased()
        switch status.lowercased() {
        case "done": agentBadge.textColor = .systemGreen
        case "thinking", "running": agentBadge.textColor = .systemBlue
        case "waiting": agentBadge.textColor = .systemOrange
        default: agentBadge.textColor = NSColor(white: 0.78, alpha: 0.85)
        }
    }

    func rebuildAttachBar() {
        for v in attachBar.arrangedSubviews {
            attachBar.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for item in attachedImages {
            let wrap = NSView()
            wrap.wantsLayer = true
            wrap.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                wrap.widthAnchor.constraint(equalToConstant: 50),
                wrap.heightAnchor.constraint(equalToConstant: 50)
            ])

            let iv = NSImageView(image: item.image)
            iv.imageScaling = .scaleProportionallyUpOrDown
            iv.wantsLayer = true
            iv.layer?.cornerRadius = 8
            iv.layer?.masksToBounds = true
            iv.layer?.borderWidth = 0.8
            iv.layer?.borderColor = NSColor(white: 1.0, alpha: 0.28).cgColor
            iv.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: wrap.leadingAnchor),
                iv.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -4),
                iv.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 4),
                iv.bottomAnchor.constraint(equalTo: wrap.bottomAnchor)
            ])

            let rm = NSButton(title: "✕", target: self, action: #selector(removeAttachmentById(_:)))
            rm.identifier = NSUserInterfaceItemIdentifier(item.id)
            rm.isBordered = false
            rm.wantsLayer = true
            rm.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
            rm.layer?.cornerRadius = 8
            rm.font = .systemFont(ofSize: 9, weight: .bold)
            rm.contentTintColor = .white
            rm.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(rm)
            NSLayoutConstraint.activate([
                rm.widthAnchor.constraint(equalToConstant: 16),
                rm.heightAnchor.constraint(equalToConstant: 16),
                rm.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
                rm.topAnchor.constraint(equalTo: wrap.topAnchor)
            ])

            attachBar.addArrangedSubview(wrap)
        }
        attachScroll.isHidden = attachedImages.isEmpty
        resizeWindowToFit(animated: true)
    }

    func attachImage(_ img: NSImage, label: String) {
        guard let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let id = UUID().uuidString
        let outPath = "/tmp/voice_agent_attach_\(id).png"
        do {
            try png.write(to: URL(fileURLWithPath: outPath))
            attachedImages.append((id: id, path: outPath, image: img, label: label))
            rebuildAttachBar()
        } catch {}
    }

    @objc func removeAttachmentById(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        if let idx = attachedImages.firstIndex(where: { $0.id == id }) {
            let removed = attachedImages.remove(at: idx)
            try? FileManager.default.removeItem(atPath: removed.path)
            rebuildAttachBar()
        }
    }

    @objc func pickImageFile() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = true
        openPanel.allowedContentTypes = [.image]
        if openPanel.runModal() == .OK {
            for url in openPanel.urls {
                if let img = NSImage(contentsOf: url) {
                    attachImage(img, label: url.lastPathComponent)
                }
            }
        }
    }

    @objc func sendReply() {
        if speech.isListening { speech.stop() }
        let text = replyView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let paths = attachedImages.map { $0.path }
        guard (!text.isEmpty || !paths.isEmpty), let url = URL(string: "\(baseURL)/api/send-prompt") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = [
            "text": text,
            "targetApp": "Antigravity",
            "submit": true
        ]
        if !paths.isEmpty { payload["imagePaths"] = paths }
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req).resume()
        replyView.string = ""
        attachedImages.removeAll()
        rebuildAttachBar()
        updateReplyHeight(animated: true)
    }

    @objc func selectAnchor(_ sender: NSMenuItem) {
        guard let anchor = sender.representedObject as? String else { return }
        windowAnchor = anchor
        for (k, mi) in anchorMenuItems { mi.state = (k == anchor) ? .on : .off }
        snapToAnchor(anchor, animated: true)
        guard let url = URL(string: "\(baseURL)/api/config") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["windowAnchor": anchor])
        URLSession.shared.dataTask(with: req).resume()
    }

    func pushToggleConfig(armed: Bool, autoDictate: Bool) {
        guard let url = URL(string: "\(baseURL)/api/config") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = ["armed": armed, "autoDictate": autoDictate]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req).resume()
    }

    @objc func toggleArmed() {
        let next = armedMenuItem.state != .on
        armedMenuItem.state = next ? .on : .off
        pushToggleConfig(armed: next, autoDictate: autoDictateMenuItem.state == .on)
    }

    @objc func toggleAutoDictate() {
        let next = autoDictateMenuItem.state != .on
        autoDictateMenuItem.state = next ? .on : .off
        pushToggleConfig(armed: armedMenuItem.state == .on, autoDictate: next)
    }

    @objc func togglePin() {
        isPinned.toggle()
        pinMenuItem.state = isPinned ? .on : .off
        panel.level = isPinned ? .floating : .normal
    }

    @objc func togglePanel() {
        if panel.isVisible { panel.orderOut(nil) }
        else {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    @objc func openWebPanel() {
        if let url = URL(string: baseURL) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
