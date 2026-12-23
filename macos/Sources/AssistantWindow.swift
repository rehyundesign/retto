// 레토와 대화 창. 레토를 더블클릭하거나 발바닥 메뉴의 "레토와 대화"로 연다.
//
// 틀은 VS Code 의 Claude 대화를 따른다: 가운데 폭을 제한한 대화 열, 테두리 상자에 든 내 말, 바탕 없는
// 레토 답, 왼쪽 점과 세로줄로 이어지는 작업 줄. 입력칸은 Orca 를 따른다: 둥근 카드 안에 글 자리와
// 아래 줄(첨부, 모델 고르기, 둥근 보내기 버튼), 카드 밑 작은 칩 줄(인증, 대화 길이, 쓰기와 읽기 범위).
// 색은 두 앱 값을 옮기지 않고 macOS 기본 색을 써서 밝은, 어두운 모드를 따라간다.
// 실행과 기록은 AssistantCore.swift 가 맡는다.

import AppKit
import UniformTypeIdentifiers

/// 대화 열 최대 폭. VS Code, Orca 모두 넓은 창에서도 글줄을 이 정도로 묶는다.
private let assistantColumnWidth: CGFloat = 700

private func effortLabel(_ value: String) -> String {
    switch value {
    case "low": return "낮음"
    case "medium": return "중간"
    case "high": return "높음"
    case "xhigh": return "매우 높음"
    case "max": return "최대"
    case "ultra": return "울트라"
    case "persistent": return "지속"
    default: return value
    }
}

/// 엔진별로 마지막에 고른 모델과 노력 수준. 새 대화가 이 값으로 시작한다.
private enum AssistantModelDefaults {
    static func model(_ engine: AssistantEngine) -> String? {
        UserDefaults.standard.string(forKey: "assistantModel.\(engine.rawValue)")
    }
    static func effort(_ engine: AssistantEngine) -> String? {
        UserDefaults.standard.string(forKey: "assistantEffort.\(engine.rawValue)")
    }
    static func set(model: String?, effort: String?, for engine: AssistantEngine) {
        UserDefaults.standard.set(model, forKey: "assistantModel.\(engine.rawValue)")
        UserDefaults.standard.set(effort, forKey: "assistantEffort.\(engine.rawValue)")
    }
}

// MARK: - 작은 부품

/// 둥근 모서리와 테두리가 있는 면. 색은 화면 모드가 바뀌면 다시 칠한다.
final class AssistantCardView: NSView {
    var radius: CGFloat = 14 { didSet { needsDisplay = true } }
    var fill: NSColor = .controlBackgroundColor { didSet { needsDisplay = true } }
    var stroke: NSColor = .separatorColor { didSet { needsDisplay = true } }

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        layer?.cornerRadius = radius
        layer?.borderWidth = 1
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fill.cgColor
            layer?.borderColor = stroke.cgColor
        }
    }
}

/// 둥근 보내기, 멈춤 버튼.
final class AssistantCircleButton: NSButton {
    var isStop = false { didSet { needsDisplay = true; setAccessibilityLabel(isStop ? "멈춤" : "보내기") } }

    override func draw(_ dirtyRect: NSRect) {
        let size = min(bounds.width, bounds.height)
        let circle = NSRect(x: (bounds.width - size) / 2, y: (bounds.height - size) / 2, width: size, height: size)
        let enabled = isEnabled || isStop
        (isStop ? NSColor.quaternaryLabelColor : (enabled ? NSColor.labelColor : NSColor.tertiaryLabelColor)).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let symbol = isStop ? "stop.fill" : "arrow.up"
        let config = NSImage.SymbolConfiguration(pointSize: isStop ? 10 : 12, weight: .bold)
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let tint = isStop ? NSColor.labelColor : NSColor.windowBackgroundColor
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            tint.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let rect = NSRect(x: circle.midX - image.size.width / 2, y: circle.midY - image.size.height / 2,
                          width: image.size.width, height: image.size.height)
        // 버튼 좌표는 위아래가 뒤집혀 있어 그대로 그리면 화살표가 아래를 본다.
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

/// 입력칸. 파일을 끌어다 놓거나 붙여넣으면(스크린샷 포함) 첨부로 받는다.
final class AssistantInputView: NSTextView {
    var onAttachFiles: (([URL]) -> Void)?
    var onAttachImage: ((Data) -> Void)?

    private func fileURLs(_ pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        let files = fileURLs(pasteboard)
        if !files.isEmpty {
            onAttachFiles?(files)
            return
        }
        // 글이 같이 있으면 글로 붙인다. 그림만 있을 때(스크린샷 복사)만 첨부로 받는다.
        if pasteboard.string(forType: .string) == nil,
           let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            onAttachImage?(png)
            return
        }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(sender.draggingPasteboard).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(sender.draggingPasteboard).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = fileURLs(sender.draggingPasteboard)
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        onAttachFiles?(files)
        return true
    }
}

/// 보내기 전 첨부. 파일은 원본 경로, 붙여넣은 그림은 데이터로 들고 있다가 보낼 때 대화 폴더에 복사한다.
private struct PendingAttachment {
    var file: URL?
    var imageData: Data?
    var name: String
}

// MARK: - 창

final class AssistantWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate, NSMenuDelegate {
    private let store: AssistantStore
    private let runner = AssistantRunner()
    private let window: NSWindow
    private let table = NSTableView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let transcript = NSTextView()
    private let transcriptScroll = NSScrollView()
    private let card = AssistantCardView()
    private let input = AssistantInputView()
    private let placeholder = NSTextField(labelWithString: "레토에게 무엇이든 물어보세요")
    private let attachRow = NSStackView()
    private let plusButton = NSButton()
    private let modelPicker = NSPopUpButton(frame: .zero, pullsDown: true)
    private let sendButton = AssistantCircleButton()
    private let chipRow = NSStackView()
    private let empty = NSTextField(labelWithString: "")

    private var conversations: [AssistantConversation] = []
    private var current: AssistantConversation?
    private var runningConversationId: String?
    /// 대화 끝에 다시 그리는 자리(써지는 중인 답, "작업 중" 줄)가 어디서 시작하는지.
    private var liveStart: Int?
    private var liveText = ""
    private var pending: [PendingAttachment] = []
    /// 보내지 않은 글. 창을 닫거나 대화를 옮겨도 남는다.
    private let draftKeyPrefix = "assistantDraft."
    private var owner = ""
    private var repos: [AssistantRepo] = []
    private var contextLoaded = false
    private var contextWaiters: [() -> Void] = []
    private var models: [AssistantEngine: [AssistantModelChoice]] = [
        .claude: assistantFallbackModels(.claude), .codex: assistantFallbackModels(.codex),
    ]
    private var modelsLoaded = false
    /// 새 대화(아직 보내기 전)의 엔진, 모델, 노력 수준.
    private var draftEngine = AssistantSettings.defaultEngine
    private let searchPath = assistantSearchPath(inherited: ProcessInfo.processInfo.environment["PATH"])

    init(store: AssistantStore = AssistantStore()) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "레토와 대화"
        window.minSize = NSSize(width: 640, height: 440)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("RettoAssistantWindow")
        if window.frame.origin == .zero { window.center() }
        buildLayout()
        reloadConversations()
        if let first = conversations.first { select(first) } else { showEmpty() }
    }

    // MARK: 열기

    func show() {
        installEditMenuIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(input)
        loadContext()
        loadModels()
    }

    /// 레토는 메뉴 막대 메뉴가 없는 앱이라, 편집 메뉴가 없으면 입력칸에서 붙여넣기 단축키가 안 먹는다.
    private func installEditMenuIfNeeded() {
        guard NSApp.mainMenu == nil else { return }
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "창 닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "편집")
        edit.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "실행 복귀", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "잘라내기", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "복사", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "모두 선택", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func loadContext(force: Bool = false, then completion: (() -> Void)? = nil) {
        if let completion { contextWaiters.append(completion) }
        if contextLoaded && !force {
            flushContextWaiters()
            return
        }
        let path = searchPath
        DispatchQueue.global(qos: .userInitiated).async {
            let login = currentGitHubLogin(searchPath: path)
            let found = discoverPersonalRepos(owner: login)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.owner = login
                self.repos = found
                self.contextLoaded = true
                self.updateChrome()
                self.flushContextWaiters()
            }
        }
    }

    private func flushContextWaiters() {
        let waiters = contextWaiters
        contextWaiters = []
        waiters.forEach { $0() }
    }

    private func loadModels() {
        guard !modelsLoaded else { return }
        modelsLoaded = true
        DispatchQueue.global(qos: .utility).async {
            var loaded: [AssistantEngine: [AssistantModelChoice]] = [:]
            for engine in AssistantEngine.allCases {
                if let list = loadOrcaModels(engine) { loaded[engine] = list }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                for (engine, list) in loaded { self.models[engine] = list }
                self.updateChrome()
            }
        }
    }

    // MARK: 화면 구성

    private func buildLayout() {
        let content = window.contentView!
        let split = NSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(split)
        NSLayoutConstraint.activate([
            split.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            split.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            split.topAnchor.constraint(equalTo: content.topAnchor),
            split.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        split.addArrangedSubview(buildSidebar())
        split.addArrangedSubview(buildMain())
        split.setHoldingPriority(.defaultHigh, forSubviewAt: 0)
    }

    private func buildSidebar() -> NSView {
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        sidebar.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        let preferred = sidebar.widthAnchor.constraint(equalToConstant: 220)
        preferred.priority = .defaultLow
        preferred.isActive = true

        let newButton = NSButton(title: "새 대화", target: self, action: #selector(newConversation))
        newButton.bezelStyle = .rounded
        newButton.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: nil)
        newButton.imagePosition = .imageLeading
        newButton.keyEquivalent = "n"
        newButton.keyEquivalentModifierMask = [.command]

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("conversation"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 44
        table.style = .sourceList
        table.dataSource = self
        table.delegate = self
        let menu = NSMenu()
        menu.addItem(withTitle: "기록 파일 보기", action: #selector(revealSelectedLog), keyEquivalent: "").target = self
        menu.addItem(withTitle: "작업 폴더 열기", action: #selector(openSelectedWorktrees), keyEquivalent: "").target = self
        menu.addItem(withTitle: "목록에서 지우기(기록은 남음)", action: #selector(removeSelected), keyEquivalent: "").target = self
        table.menu = menu
        let tableScroll = NSScrollView()
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.drawsBackground = false

        let settingsButton = NSButton(title: "연결 설정", target: self, action: #selector(showSettings))
        settingsButton.bezelStyle = .inline
        let logsButton = NSButton(title: "기록 폴더 열기", target: self, action: #selector(openLogs))
        logsButton.bezelStyle = .inline
        let footer = NSStackView(views: [settingsButton, logsButton])
        footer.orientation = .vertical
        footer.alignment = .leading
        footer.spacing = 6

        let stack = NSStackView(views: [newButton, tableScroll, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            stack.topAnchor.constraint(equalTo: sidebar.topAnchor),
            stack.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            tableScroll.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
        tableScroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        return sidebar
    }

    private func buildMain() -> NSView {
        let main = NSView()
        main.translatesAutoresizingMaskIntoConstraints = false
        main.widthAnchor.constraint(greaterThanOrEqualToConstant: 440).isActive = true

        // 머리줄: 대화 제목만.
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        let separator = NSBox()
        separator.boxType = .separator

        // 대화 내용. 넓은 창에서는 좌우 여백을 늘려 가운데 열로 묶는다.
        transcript.isEditable = false
        transcript.isSelectable = true
        transcript.drawsBackground = false
        transcript.textContainerInset = NSSize(width: 24, height: 16)
        transcript.isVerticallyResizable = true
        transcript.autoresizingMask = [.width]
        transcript.textContainer?.widthTracksTextView = true
        transcript.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]
        transcriptScroll.documentView = transcript
        transcriptScroll.hasVerticalScroller = true
        transcriptScroll.drawsBackground = false
        transcriptScroll.borderType = .noBorder
        transcriptScroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(transcriptResized),
                                               name: NSView.frameDidChangeNotification, object: transcriptScroll.contentView)

        empty.font = .systemFont(ofSize: 13)
        empty.textColor = .tertiaryLabelColor
        empty.alignment = .center
        empty.maximumNumberOfLines = 0
        empty.stringValue = "레토와 이야기해 보세요.\n개인 레포는 고칠 수 있고, GitHub 전체는 읽을 수 있어요."

        // 입력 카드(Orca 모양).
        card.fill = .controlBackgroundColor
        card.stroke = .separatorColor
        input.isRichText = false
        input.importsGraphics = false
        input.font = .systemFont(ofSize: 13)
        input.delegate = self
        input.drawsBackground = false
        input.isAutomaticQuoteSubstitutionEnabled = false
        input.isAutomaticDashSubstitutionEnabled = false
        input.textContainerInset = NSSize(width: 0, height: 2)
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.registerForDraggedTypes([.fileURL])
        input.setAccessibilityLabel("레토에게 보낼 말")
        input.onAttachFiles = { [weak self] urls in self?.addAttachments(urls) }
        input.onAttachImage = { [weak self] data in self?.addPastedImage(data) }
        let inputScroll = NSScrollView()
        inputScroll.documentView = input
        inputScroll.hasVerticalScroller = true
        inputScroll.autohidesScrollers = true
        inputScroll.drawsBackground = false
        inputScroll.borderType = .noBorder
        placeholder.font = .systemFont(ofSize: 13)
        placeholder.textColor = .placeholderTextColor

        attachRow.orientation = .horizontal
        attachRow.spacing = 6
        attachRow.isHidden = true

        plusButton.bezelStyle = .inline
        plusButton.isBordered = false
        plusButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "파일 첨부")
        plusButton.target = self
        plusButton.action = #selector(chooseFiles)
        plusButton.toolTip = "파일, 그림 첨부. 끌어다 놓거나 붙여넣어도 돼요."
        modelPicker.isBordered = false
        modelPicker.font = .systemFont(ofSize: 12)
        modelPicker.menu?.delegate = self
        modelPicker.setAccessibilityLabel("모델 고르기")
        (modelPicker.cell as? NSPopUpButtonCell)?.arrowPosition = .arrowAtBottom
        sendButton.isBordered = false
        sendButton.title = ""
        sendButton.target = self
        sendButton.action = #selector(sendOrStop)
        sendButton.setAccessibilityLabel("보내기")
        let bottomRow = NSStackView(views: [plusButton, NSView(), modelPicker, sendButton])
        bottomRow.spacing = 8

        for view in [attachRow, inputScroll, placeholder, bottomRow] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }

        chipRow.orientation = .horizontal
        chipRow.spacing = 14

        for view in [titleLabel, separator, transcriptScroll, empty, card, chipRow] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            main.addSubview(view)
        }

        let cardWidth = card.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -40)
        // 창 크기 유지(500)보다 낮아야 한다. 높으면 카드 폭을 맞추려고 창을 최소 크기로 줄인다.
        cardWidth.priority = NSLayoutConstraint.Priority(490)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: main.trailingAnchor, constant: -18),
            titleLabel.centerYAnchor.constraint(equalTo: main.topAnchor, constant: 20),
            separator.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            separator.topAnchor.constraint(equalTo: main.topAnchor, constant: 40),
            transcriptScroll.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            transcriptScroll.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            transcriptScroll.topAnchor.constraint(equalTo: separator.bottomAnchor),
            transcriptScroll.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -10),
            empty.centerXAnchor.constraint(equalTo: transcriptScroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: transcriptScroll.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: transcriptScroll.widthAnchor, constant: -60),

            card.centerXAnchor.constraint(equalTo: main.centerXAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: assistantColumnWidth),
            cardWidth,
            card.bottomAnchor.constraint(equalTo: chipRow.topAnchor, constant: -6),
            chipRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            chipRow.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor),
            chipRow.bottomAnchor.constraint(equalTo: main.bottomAnchor, constant: -10),

            attachRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            attachRow.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -12),
            attachRow.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            inputScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            inputScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            inputScroll.topAnchor.constraint(equalTo: attachRow.bottomAnchor, constant: 6),
            inputScroll.heightAnchor.constraint(equalToConstant: 52),
            placeholder.leadingAnchor.constraint(equalTo: inputScroll.leadingAnchor, constant: 5),
            placeholder.topAnchor.constraint(equalTo: inputScroll.topAnchor, constant: 2),
            bottomRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            bottomRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            bottomRow.topAnchor.constraint(equalTo: inputScroll.bottomAnchor, constant: 4),
            bottomRow.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
            sendButton.widthAnchor.constraint(equalToConstant: 28),
            sendButton.heightAnchor.constraint(equalToConstant: 28),
            plusButton.widthAnchor.constraint(equalToConstant: 24),
        ])
        return main
    }

    @objc private func transcriptResized() {
        let width = transcriptScroll.contentView.bounds.width
        let side = max(24, (width - assistantColumnWidth) / 2 + 20)
        if abs(transcript.textContainerInset.width - side) > 0.5 {
            transcript.textContainerInset = NSSize(width: side, height: 16)
        }
    }

    // MARK: 목록

    private func reloadConversations() {
        conversations = store.list()
        table.reloadData()
        if let current, let row = conversations.firstIndex(where: { $0.id == current.id }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { conversations.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let conversation = conversations[row]
        let title = NSTextField(labelWithString: conversation.title)
        title.font = .systemFont(ofSize: 13)
        title.lineBreakMode = .byTruncatingTail
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 a h:mm"
        let running = conversation.id == runningConversationId ? ", 답하는 중" : ""
        let detail = NSTextField(labelWithString: "\(conversation.engine.displayName), \(formatter.string(from: Date(timeIntervalSince1970: conversation.updatedAt)))\(running)")
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [title, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        guard row >= 0, row < conversations.count else { return }
        if conversations[row].id != current?.id { select(conversations[row]) }
    }

    private func select(_ conversation: AssistantConversation) {
        saveDraft()
        current = conversation
        restoreDraft()
        if let row = conversations.firstIndex(where: { $0.id == conversation.id }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        renderTranscript()
        updateChrome()
    }

    private func showEmpty() {
        saveDraft()
        current = nil
        restoreDraft()
        table.deselectAll(nil)
        renderTranscript()
        updateChrome()
    }

    @objc private func newConversation() {
        showEmpty()
        window.makeFirstResponder(input)
    }

    @objc private func removeSelected() {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard row >= 0, row < conversations.count else { return }
        let target = conversations[row]
        guard target.id != runningConversationId else { NSSound.beep(); return }
        store.delete(target)
        if target.id == current?.id { current = nil }
        reloadConversations()
        if current == nil {
            if let first = conversations.first { select(first) } else { showEmpty() }
        }
    }

    @objc private func revealSelectedLog() {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard row >= 0, row < conversations.count else { return }
        let url = store.logURL(conversations[row])
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(store.logsURL)
        }
    }

    @objc private func openSelectedWorktrees() {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard row >= 0, row < conversations.count else { return }
        let folders = store.worktrees(conversations[row])
        if folders.isEmpty {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(folders)
    }

    @objc private func openLogs() {
        NSWorkspace.shared.open(store.logsURL)
    }

    // MARK: 머리줄, 모델, 칩

    private var activeEngine: AssistantEngine { current?.engine ?? draftEngine }
    private var activeModel: String? { current != nil ? current?.model : AssistantModelDefaults.model(draftEngine) }
    private var activeEffort: String? { current != nil ? current?.effort : AssistantModelDefaults.effort(draftEngine) }

    private func modelChoice(engine: AssistantEngine, id: String?) -> AssistantModelChoice? {
        let list = models[engine] ?? []
        if let id, !id.isEmpty { return list.first { $0.id == id } }
        return list.first { $0.isDefault } ?? list.first
    }

    private func pickerTitle() -> String {
        let engine = activeEngine
        let choice = modelChoice(engine: engine, id: activeModel)
        var label = choice?.label ?? (activeModel ?? engine.displayName)
        if engine == .codex, choice == nil || choice?.id == "" { label = "Codex" }
        if engine == .claude, !label.lowercased().contains("claude"), choice == nil { label = "Claude \(label)" }
        let effort = activeEffort ?? choice?.defaultEffort
        return effort.map { "\(label) \(effortLabel($0))" } ?? label
    }

    private func updateChrome() {
        titleLabel.stringValue = current?.title ?? "새 대화"
        let busy = runningConversationId != nil
        sendButton.isStop = busy && runningConversationId == current?.id
        sendButton.isEnabled = !busy || runningConversationId == current?.id
        rebuildModelMenu()
        rebuildChips()
        updatePlaceholder()
    }

    private func rebuildModelMenu() {
        guard let menu = modelPicker.menu else { return }
        menu.removeAllItems()
        // 당김 메뉴는 첫 항목이 버튼 제목이 된다.
        menu.addItem(withTitle: pickerTitle(), action: nil, keyEquivalent: "")
        let started = current?.engineSessionId != nil
        let engine = activeEngine
        let selected = modelChoice(engine: engine, id: activeModel)
        for candidate in AssistantEngine.allCases {
            let header = NSMenuItem(title: candidate.displayName, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for choice in models[candidate] ?? [] {
                let item = NSMenuItem(title: "   " + choice.label, action: #selector(modelPicked(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = [candidate.rawValue, choice.id]
                item.state = candidate == engine && choice.id == selected?.id ? .on : .off
                // 이어가는 대화는 다른 엔진으로 못 바꾼다(기억이 끊긴다). 같은 엔진 안의 모델은 바꿀 수 있다.
                item.isEnabled = !(started && candidate != engine)
                if started && candidate != engine { item.toolTip = "다른 엔진은 새 대화에서 고를 수 있어요" }
                menu.addItem(item)
            }
        }
        let efforts = selected?.efforts ?? []
        if !efforts.isEmpty {
            menu.addItem(.separator())
            let header = NSMenuItem(title: "생각 수준", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            let currentEffort = activeEffort ?? selected?.defaultEffort
            for effort in efforts {
                let item = NSMenuItem(title: "   " + effortLabel(effort), action: #selector(effortPicked(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = effort
                item.state = effort == currentEffort ? .on : .off
                menu.addItem(item)
            }
        }
        modelPicker.synchronizeTitleAndSelectedItem()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === modelPicker.menu { rebuildModelMenu() }
    }

    @objc private func modelPicked(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2,
              let engine = AssistantEngine(rawValue: pair[0]) else { return }
        let model = pair[1].isEmpty ? nil : pair[1]
        let choice = modelChoice(engine: engine, id: model)
        // 모델이 그 노력 수준을 모르면 기본값으로 돌린다.
        var effort = activeEffort
        if let effort0 = effort, !(choice?.efforts.contains(effort0) ?? false) { effort = nil }
        if engine != activeEngine { effort = nil }
        apply(engine: engine, model: model, effort: effort)
    }

    @objc private func effortPicked(_ sender: NSMenuItem) {
        guard let effort = sender.representedObject as? String else { return }
        apply(engine: activeEngine, model: activeModel, effort: effort)
    }

    private func apply(engine: AssistantEngine, model: String?, effort: String?) {
        AssistantSettings.defaultEngine = engine
        AssistantModelDefaults.set(model: model, effort: effort, for: engine)
        if var conversation = current {
            if conversation.engineSessionId == nil { conversation.engine = engine }
            guard conversation.engine == engine else { updateChrome(); return }
            conversation.model = model
            conversation.effort = effort
            store.save(conversation)
            current = conversation
            reloadConversations()
        } else {
            draftEngine = engine
        }
        updateChrome()
    }

    private func chip(_ text: String, tooltip: String? = nil, color: NSColor = .secondaryLabelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = color
        label.toolTip = tooltip
        return label
    }

    private func rebuildChips() {
        chipRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let engine = activeEngine
        chipRow.addArrangedSubview(chip(AssistantSettings.auth(engine) == .apiKey ? "API 키" : "구독 로그인",
                                        tooltip: "왼쪽 아래 \"연결 설정\"에서 바꿔요"))
        if let used = current?.contextUsed {
            var text = "컨텍스트 \(shortTokenCount(used))"
            var color = NSColor.secondaryLabelColor
            if let window = current?.contextWindow, window > 0 {
                let percent = Int((Double(used) / Double(window) * 100).rounded())
                text = "컨텍스트 \(percent)% (\(shortTokenCount(used)) / \(shortTokenCount(window)))"
                // 한도에 가까우면 자동 압축이 곧 일어난다. 눈에 띄게 한다.
                if percent >= 80 { color = .systemOrange }
            }
            chipRow.addArrangedSubview(chip(text, tooltip: "이 대화가 지금 쓰는 길이예요. 한도에 가까워지면 앞부분이 요약(압축)돼요.", color: color))
        }
        if let conversation = current, let branch = conversation.branch {
            let folders = store.worktrees(conversation)
            if !folders.isEmpty {
                let names = folders.map(\.lastPathComponent).joined(separator: ", ")
                chipRow.addArrangedSubview(chip("브랜치: \(branch) (\(names))",
                                                tooltip: folders.map(\.path).joined(separator: "\n") + "\n왼쪽 목록에서 우클릭하면 작업 폴더를 열어요"))
            }
        }
        if contextLoaded {
            let write = owner.isEmpty ? "쓰기: GitHub 계정 확인 안 됨" : "쓰기: \(owner) 레포 \(Set(repos.map(\.slug)).count)개"
            chipRow.addArrangedSubview(chip(write, tooltip: repos.map { "\($0.slug)  \($0.path)" }.joined(separator: "\n")))
            chipRow.addArrangedSubview(chip("읽기: GitHub 전체"))
        } else {
            chipRow.addArrangedSubview(chip("GitHub 계정 확인 중"))
        }
    }

    private func updatePlaceholder() {
        placeholder.isHidden = !input.string.isEmpty || input.hasMarkedText()
    }

    // MARK: 첨부

    @objc private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "첨부"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            self?.addAttachments(panel.urls)
        }
    }

    private func addAttachments(_ urls: [URL]) {
        for url in urls where !url.hasDirectoryPath {
            pending.append(PendingAttachment(file: url, imageData: nil, name: url.lastPathComponent))
        }
        rebuildAttachRow()
    }

    private func addPastedImage(_ data: Data) {
        let count = pending.filter { $0.imageData != nil }.count
        pending.append(PendingAttachment(file: nil, imageData: data, name: "붙여넣은 그림 \(count + 1).png"))
        rebuildAttachRow()
    }

    private func rebuildAttachRow() {
        attachRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, item) in pending.enumerated() {
            let isImage = item.imageData != nil
                || assistantImageExtensions.contains(item.file?.pathExtension.lowercased() ?? "")
            let button = NSButton(title: item.name, target: self, action: #selector(removeAttachment(_:)))
            button.bezelStyle = .recessed
            button.controlSize = .small
            button.font = .systemFont(ofSize: 11)
            button.image = NSImage(systemSymbolName: isImage ? "photo" : "doc", accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.tag = index
            button.toolTip = "누르면 첨부에서 빼요"
            button.lineBreakMode = .byTruncatingMiddle
            button.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
            attachRow.addArrangedSubview(button)
        }
        attachRow.isHidden = pending.isEmpty
    }

    @objc private func removeAttachment(_ sender: NSButton) {
        guard sender.tag < pending.count else { return }
        pending.remove(at: sender.tag)
        rebuildAttachRow()
    }

    // MARK: 대화 내용

    private func renderTranscript() {
        let storage = transcript.textStorage!
        storage.setAttributedString(NSAttributedString())
        liveStart = nil
        let entries = current.map { store.entries($0) } ?? []
        for entry in entries { storage.append(attributed(entry)) }
        if current != nil, current?.id == runningConversationId, let engine = current?.engine {
            showLive(engine: engine)
        }
        empty.isHidden = !entries.isEmpty || current?.id == runningConversationId && current != nil
        transcriptResized()
        scrollToBottom()
    }

    private func appendToTranscript(_ entry: AssistantEntry, conversation: AssistantConversation) {
        store.append(entry, to: conversation)
        guard conversation.id == current?.id, let storage = transcript.textStorage else { return }
        empty.isHidden = true
        // 다 써진 답이나 작업 줄은 대화 끝의 "작업 중" 자리에 바꿔 끼운다. 같은 글이 두 번 보이지 않는다.
        if let start = liveStart, start <= storage.length {
            storage.replaceCharacters(in: NSRange(location: start, length: storage.length - start), with: attributed(entry))
            liveStart = nil
        } else {
            storage.append(attributed(entry))
        }
        if conversation.id == runningConversationId, entry.role != .user {
            liveText = ""
            showLive(engine: conversation.engine)
        }
        scrollToBottom()
    }

    /// 대화 끝을 다시 그린다. 답이 써지는 중이면 그 글을, 아니면 "작업 중" 줄을 보여 준다.
    private func showLive(engine: AssistantEngine) {
        guard let storage = transcript.textStorage else { return }
        let rendered: NSAttributedString = liveText.isEmpty
            ? timelineRow(label: "작업 중", detail: nil, dot: .tertiaryLabelColor, dim: true)
            : attributed(AssistantEntry(at: 0, role: .assistant, text: liveText, engine: engine))
        if let start = liveStart, start <= storage.length {
            storage.replaceCharacters(in: NSRange(location: start, length: storage.length - start), with: rendered)
        } else {
            liveStart = storage.length
            storage.append(rendered)
        }
        scrollToBottom()
    }

    private func dropLive() {
        guard let start = liveStart, let storage = transcript.textStorage, start <= storage.length else { return }
        storage.deleteCharacters(in: NSRange(location: start, length: storage.length - start))
        liveStart = nil
    }

    private func scrollToBottom() {
        transcript.layoutManager?.ensureLayout(for: transcript.textContainer!)
        transcript.scrollToEndOfDocument(nil)
    }

    private func textBlock() -> NSTextBlock {
        let block = NSTextBlock()
        // 폭을 주지 않으면 0 으로 잡혀 한 글자씩 세로로 쌓인다.
        block.setValue(100, type: .percentageValueType, for: .width)
        return block
    }

    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "a h:mm"
        return formatter
    }()

    /// 작업 줄 하나. 왼쪽 세로줄 위의 점, 굵은 동작 이름, 고정폭 강조색 대상.
    private func timelineRow(label: String, detail: String?, dot: NSColor, dim: Bool = false) -> NSAttributedString {
        let block = textBlock()
        block.setBorderColor(.separatorColor, for: .minX)
        block.setWidth(1, type: .absoluteValueType, for: .border, edge: .minX)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minX)
        block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(3, type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth(3, type: .absoluteValueType, for: .padding, edge: .maxY)
        let style = NSMutableParagraphStyle()
        style.textBlocks = [block]
        style.headIndent = 14
        let row = NSMutableAttributedString()
        row.append(NSAttributedString(string: "\u{25CF}  ", attributes: [
            .font: NSFont.systemFont(ofSize: 8), .foregroundColor: dot, .paragraphStyle: style, .baselineOffset: 1.5,
        ]))
        row.append(NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: dim ? .regular : .semibold),
            .foregroundColor: dim ? NSColor.secondaryLabelColor : NSColor.labelColor, .paragraphStyle: style,
        ]))
        if let detail, !detail.isEmpty {
            row.append(NSAttributedString(string: "  " + detail, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: NSColor.systemOrange, .paragraphStyle: style,
            ]))
        }
        row.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: style]))
        return row
    }

    private func attributed(_ entry: AssistantEntry) -> NSAttributedString {
        let result = NSMutableAttributedString()
        switch entry.role {
        case .user:
            // 시각은 오른쪽 위, 내 말은 테두리 있는 상자.
            let timeStyle = NSMutableParagraphStyle()
            timeStyle.alignment = .right
            timeStyle.paragraphSpacingBefore = 14
            result.append(NSAttributedString(string: timeFormatter.string(from: Date(timeIntervalSince1970: entry.at)) + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: NSColor.tertiaryLabelColor, .paragraphStyle: timeStyle,
            ]))
            let block = textBlock()
            block.backgroundColor = NSColor.controlBackgroundColor
            block.setBorderColor(.separatorColor)
            block.setWidth(1, type: .absoluteValueType, for: .border)
            block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
            block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .maxX)
            block.setWidth(9, type: .absoluteValueType, for: .padding, edge: .minY)
            block.setWidth(9, type: .absoluteValueType, for: .padding, edge: .maxY)
            // 상자 아래 여백(margin)에도 바탕이 칠해져 띠가 생겼다. 간격은 상자 밖 빈 줄로 준다.
            let style = NSMutableParagraphStyle()
            style.textBlocks = [block]
            style.lineSpacing = 3
            var body = entry.text
            let files = entry.attachments ?? []
            if !files.isEmpty {
                body += "\n" + files.map { "첨부: " + URL(fileURLWithPath: $0).lastPathComponent.replacingOccurrences(of: #"^\d+-"#, with: "", options: .regularExpression) }.joined(separator: "\n")
            }
            let text = NSMutableAttributedString(string: body, attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
            ])
            if !files.isEmpty, let range = body.range(of: "\n첨부: ") {
                let start = body.distance(from: body.startIndex, to: range.lowerBound)
                text.addAttributes([.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor],
                                   range: NSRange(location: start, length: (body as NSString).length - start))
            }
            // 그림은 상자 안에 작게 보여 준다.
            for path in files where assistantImageExtensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased()) {
                guard let image = NSImage(contentsOfFile: path), image.size.width > 0 else { continue }
                let scale = min(1, 220 / image.size.width, 160 / image.size.height)
                let attachment = NSTextAttachment()
                attachment.image = image
                attachment.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                text.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: style]))
                let piece = NSMutableAttributedString(attachment: attachment)
                piece.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: piece.length))
                text.append(piece)
            }
            text.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: style]))
            result.append(text)
            result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 6)]))
        case .assistant:
            // 작업 줄 바로 뒤에 붙지 않게 위에 작은 틈을 둔다.
            result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 5)]))
            result.append(renderMarkdown(entry.text))
            let gap = NSMutableParagraphStyle()
            gap.paragraphSpacing = 10
            result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 6), .paragraphStyle: gap]))
        case .tool:
            let parts = entry.text.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let label = parts.first ?? entry.text
            result.append(timelineRow(label: label, detail: parts.count > 1 ? parts[1] : nil, dot: .systemGreen))
        case .error:
            result.append(timelineRow(label: entry.text, detail: nil, dot: .systemRed))
        case .notice:
            result.append(timelineRow(label: entry.text, detail: nil, dot: .tertiaryLabelColor, dim: true))
        }
        return result
    }

    /// 코드 블록은 고정폭 글꼴과 바탕으로, 나머지는 굵게, 기울임, 인라인 코드만 살린다.
    private func renderMarkdown(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.lineSpacing = 3
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor, .paragraphStyle: bodyStyle,
        ]
        let parts = text.components(separatedBy: "```")
        for (index, part) in parts.enumerated() {
            if index % 2 == 1 {
                // 첫 줄은 언어 이름이라 뺀다.
                var code = part
                if let newline = code.firstIndex(of: "\n") { code = String(code[code.index(after: newline)...]) }
                while code.hasSuffix("\n") { code.removeLast() }
                let block = textBlock()
                block.backgroundColor = NSColor.textColor.withAlphaComponent(0.06)
                block.setWidth(10, type: .absoluteValueType, for: .padding)
                block.setWidth(6, type: .absoluteValueType, for: .margin, edge: .minY)
                block.setWidth(6, type: .absoluteValueType, for: .margin, edge: .maxY)
                let style = NSMutableParagraphStyle()
                style.textBlocks = [block]
                result.append(NSAttributedString(string: code + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
                ]))
            } else {
                var chunk = part
                // 코드 블록 앞뒤 빈 줄은 블록 여백이 대신한다.
                if index > 0 { while chunk.hasPrefix("\n") { chunk.removeFirst() } }
                if index < parts.count - 1 { while chunk.hasSuffix("\n") { chunk.removeLast() }; chunk += "\n" }
                if chunk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                result.append(inlineMarkdown(chunk, base: base))
            }
        }
        return result
    }

    private func inlineMarkdown(_ text: String, base: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: base)
        }
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            var attributes = base
            let piece = String(parsed[run.range].characters)
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    attributes[.font] = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
                    attributes[.backgroundColor] = NSColor.textColor.withAlphaComponent(0.07)
                } else if intent.contains(.stronglyEmphasized) {
                    attributes[.font] = NSFont.systemFont(ofSize: 13, weight: .semibold)
                } else if intent.contains(.emphasized) {
                    attributes[.font] = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 13), toHaveTrait: .italicFontMask)
                }
            }
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: piece, attributes: attributes))
        }
        return result
    }

    // MARK: 입력

    func textDidChange(_ notification: Notification) {
        saveDraft()
        updatePlaceholder()
    }

    private var draftKey: String { draftKeyPrefix + (current?.id ?? "new") }

    private func saveDraft() {
        let text = input.string
        if text.isEmpty { UserDefaults.standard.removeObject(forKey: draftKey) }
        else { UserDefaults.standard.set(text, forKey: draftKey) }
    }

    private func restoreDraft() {
        input.string = UserDefaults.standard.string(forKey: draftKey) ?? ""
        updatePlaceholder()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === input, commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        // 한글 조합 중 엔터는 조합을 끝내는 키라 보내지 않는다.
        if textView.hasMarkedText() { return false }
        send()
        return true
    }

    @objc private func sendOrStop() {
        if runningConversationId != nil, runningConversationId == current?.id { runner.stop() } else { send() }
    }

    private func notice(_ text: String, role: AssistantEntry.Role = .error, conversation: AssistantConversation) {
        appendToTranscript(AssistantEntry(at: Date().timeIntervalSince1970, role: role, text: text, engine: conversation.engine),
                           conversation: conversation)
    }

    private func send() {
        let text = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pending.isEmpty else { return }
        guard runningConversationId == nil else {
            NSSound.beep()
            return
        }
        UserDefaults.standard.removeObject(forKey: draftKey)
        var conversation: AssistantConversation
        if let current { conversation = current } else {
            conversation = store.create(engine: draftEngine)
            conversation.model = AssistantModelDefaults.model(draftEngine)
            conversation.effort = AssistantModelDefaults.effort(draftEngine)
        }
        let message = text.isEmpty ? "첨부한 파일을 봐 줘." : text
        if conversation.title == "새 대화" { conversation.title = assistantTitle(from: message) }
        conversation.updatedAt = Date().timeIntervalSince1970
        store.save(conversation)
        current = conversation

        // 첨부는 대화 폴더에 복사한 사본을 AI 에 넘긴다.
        var attachments: [String] = []
        for (index, item) in pending.enumerated() {
            if let file = item.file, let copy = store.storeAttachment(file, conversation: conversation) {
                attachments.append(copy.path)
            } else if let data = item.imageData, let copy = store.storePastedImage(data, conversation: conversation, index: index) {
                attachments.append(copy.path)
            }
        }
        let failedAttachments = pending.count - attachments.count
        pending = []
        rebuildAttachRow()
        input.string = ""
        UserDefaults.standard.removeObject(forKey: draftKey)
        updatePlaceholder()
        reloadConversations()
        titleLabel.stringValue = conversation.title
        appendToTranscript(AssistantEntry(at: Date().timeIntervalSince1970, role: .user, text: message,
                                          engine: conversation.engine, attachments: attachments.isEmpty ? nil : attachments),
                           conversation: conversation)
        if failedAttachments > 0 {
            notice("첨부 \(failedAttachments)개를 복사하지 못해 빼고 보냈어요.", role: .notice, conversation: conversation)
        }

        let engine = conversation.engine
        guard let executable = assistantExecutable(engine.executableName, searchPath: searchPath) else {
            notice("이 맥에서 \(engine.executableName) 를 찾지 못했어요. 설치하고 로그인한 뒤 다시 보내 주세요.", conversation: conversation)
            return
        }
        var apiKey: String?
        if AssistantSettings.auth(engine) == .apiKey {
            apiKey = AssistantKeychain.read(engine)
            if apiKey == nil {
                notice("\(engine.displayName) API 키가 비어 있어요. 왼쪽 아래 \"연결 설정\"에서 넣거나 구독 로그인으로 바꿔 주세요.", conversation: conversation)
                return
            }
        }

        runningConversationId = conversation.id
        liveText = ""
        liveStart = nil
        showLive(engine: engine)
        reloadConversations()
        updateChrome()
        loadContext { [weak self] in
            self?.launch(conversation: conversation, prompt: message, attachments: attachments,
                         executable: executable, apiKey: apiKey)
        }
    }

    private func launch(conversation original: AssistantConversation, prompt: String, attachments: [String],
                        executable: URL, apiKey: String?) {
        var conversation = self.conversation(original.id) ?? original
        // 브랜치는 첫 실행 때 제목으로 정하고, 제목이 바뀌어도 그대로 둔다.
        if conversation.branch == nil {
            conversation.branch = assistantBranchName(title: conversation.title, id: conversation.id)
            update(conversation)
        }
        let engine = conversation.engine
        let instructions = assistantInstructions(owner: owner, repos: repos, memoryPath: store.memoryURL.path)
        if engine == .codex { prepareAssistantGitDirs(repos) }
        let launch = assistantLaunch(engine: engine, prompt: prompt, sessionId: conversation.engineSessionId,
                                     repos: repos, store: store, instructions: instructions,
                                     model: conversation.model, effort: conversation.effort, attachments: attachments)
        var environment = assistantEnvironment(base: ProcessInfo.processInfo.environment, engine: engine, apiKey: apiKey,
                                               guardDirectory: installAssistantGuards(searchPath: searchPath)?.path)
        environment["RETTO_WORKTREES"] = store.worktreesURL(conversation).path
        environment["RETTO_BRANCH"] = conversation.branch
        let conversationId = conversation.id
        runner.run(executable: executable, launch: launch, environment: environment,
                   parse: engine == .claude ? parseClaudeStreamLine : parseCodexStreamLine,
                   onEvent: { [weak self] event in self?.handle(event, conversationId: conversationId) },
                   onExit: { [weak self] in self?.finishRun(conversationId: conversationId) })
    }

    private func finishRun(conversationId: String) {
        let wasCurrent = conversationId == current?.id
        if let fresh = store.list().first(where: { $0.id == conversationId }), wasCurrent { current = fresh }
        runningConversationId = nil
        if wasCurrent { dropLive() }
        liveText = ""
        reloadConversations()
        updateChrome()
        // Codex 는 대화 길이를 작업 기록에만 남긴다. 턴이 끝난 뒤 읽는다.
        guard let conversation = conversation(conversationId), conversation.engine == .codex,
              let thread = conversation.engineSessionId else { return }
        DispatchQueue.global(qos: .utility).async {
            let usage = codexContextUsage(threadId: thread)
            DispatchQueue.main.async { [weak self] in
                guard let self, let usage else { return }
                self.handle(.context(used: usage.used, window: usage.window), conversationId: conversationId)
            }
        }
    }

    private func conversation(_ id: String) -> AssistantConversation? {
        if current?.id == id { return current }
        return store.list().first { $0.id == id }
    }

    private func update(_ conversation: AssistantConversation) {
        store.save(conversation)
        if current?.id == conversation.id { current = conversation }
    }

    private func handle(_ event: AssistantEvent, conversationId: String) {
        guard var conversation = conversation(conversationId) else { return }
        let now = Date().timeIntervalSince1970
        let isCurrent = conversationId == current?.id
        switch event {
        case .session(let id):
            guard conversation.engineSessionId != id else { return }
            conversation.engineSessionId = id
            conversation.updatedAt = now
            update(conversation)
            updateChrome()
        case .delta(let piece):
            liveText += piece
            if isCurrent { showLive(engine: conversation.engine) }
        case .text(let text):
            liveText = ""
            appendToTranscript(AssistantEntry(at: now, role: .assistant, text: text, engine: conversation.engine),
                               conversation: conversation)
            conversation.updatedAt = now
            update(conversation)
        case .tool(let summary):
            appendToTranscript(AssistantEntry(at: now, role: .tool, text: summary, engine: conversation.engine),
                               conversation: conversation)
        case .failure(let message):
            // 멈추거나 실패하면 써지던 조각은 기록에 남기고 끝낸다.
            if !liveText.isEmpty {
                let partial = liveText
                liveText = ""
                appendToTranscript(AssistantEntry(at: now, role: .assistant, text: partial, engine: conversation.engine),
                                   conversation: conversation)
            }
            appendToTranscript(AssistantEntry(at: now, role: .error, text: message, engine: conversation.engine),
                               conversation: conversation)
        case .context(let used, let window):
            if let used { conversation.contextUsed = used }
            if let window { conversation.contextWindow = window }
            update(conversation)
            if isCurrent { rebuildChips() }
        case .done:
            break
        }
    }

    // MARK: 연결 설정

    @objc private func showSettings() {
        let alert = NSAlert()
        alert.messageText = "연결 설정"
        alert.informativeText = "기본은 각 프로그램에 로그인된 구독 계정이에요. API 키를 고르면 그 키로 돌아요. 키는 이 맥의 키체인에만 저장해요. 키 칸을 비워 두면 저장된 키를 그대로 둬요."
        var rows: [(AssistantEngine, NSPopUpButton, NSSecureTextField)] = []
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        for engine in AssistantEngine.allCases {
            let popup = NSPopUpButton()
            popup.addItems(withTitles: ["구독 로그인", "API 키"])
            popup.selectItem(at: AssistantSettings.auth(engine) == .apiKey ? 1 : 0)
            let field = NSSecureTextField()
            let saved = AssistantKeychain.read(engine) != nil
            field.placeholderString = saved ? "저장된 키 있음" : (engine == .claude ? "sk-ant-..." : "sk-...")
            field.widthAnchor.constraint(equalToConstant: 220).isActive = true
            let label = NSTextField(labelWithString: engine.displayName)
            label.font = .boldSystemFont(ofSize: 12)
            label.widthAnchor.constraint(equalToConstant: 56).isActive = true
            let row = NSStackView(views: [label, popup, field])
            row.spacing = 8
            stack.addArrangedSubview(row)
            rows.append((engine, popup, field))
        }
        let refresh = NSButton(title: "개인 레포 다시 찾기", target: self, action: #selector(refreshContext))
        refresh.bezelStyle = .inline
        stack.addArrangedSubview(refresh)
        stack.frame = NSRect(x: 0, y: 0, width: 420, height: 110)
        alert.accessoryView = stack
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")
        alert.addButton(withTitle: "저장된 키 지우기")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            for (engine, popup, field) in rows {
                let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty { AssistantKeychain.write(key, for: engine) }
                AssistantSettings.setAuth(popup.indexOfSelectedItem == 1 ? .apiKey : .subscription, for: engine)
            }
        case .alertThirdButtonReturn:
            for engine in AssistantEngine.allCases {
                AssistantKeychain.delete(engine)
                AssistantSettings.setAuth(.subscription, for: engine)
            }
        default:
            break
        }
        updateChrome()
    }

    @objc private func refreshContext() {
        contextLoaded = false
        updateChrome()
        loadContext(force: true)
    }

    // MARK: 미리보기

    func renderPreview(to path: String) -> Int32 {
        window.setContentSize(NSSize(width: 960, height: 680))
        window.appearance = NSAppearance(named: CommandLine.arguments.contains("--dark") ? .darkAqua : .aqua)
        contextLoaded = true
        owner = "rehyundesign"
        repos = [AssistantRepo(slug: "rehyundesign/retto", path: "/Users/luxia/Documents/retto"),
                 AssistantRepo(slug: "rehyundesign/claude-set", path: "/Users/luxia/Documents/git-rehyundesign")]
        models[.claude] = [AssistantModelChoice(id: "claude-opus-5-6", label: "Opus 5.6", efforts: ["low", "medium", "high"],
                                                defaultEffort: "medium", isDefault: true)]
        pending = [PendingAttachment(file: URL(fileURLWithPath: "/tmp/회의록-1222.md"), imageData: nil, name: "회의록-1222.md")]
        rebuildAttachRow()
        if CommandLine.arguments.contains("--idle") {
            runningConversationId = nil
        } else {
            runningConversationId = current?.id
        }
        renderTranscript()
        updateChrome()
        let view = window.contentView!
        view.layoutSubtreeIfNeeded()
        transcriptResized()
        renderTranscript()
        if CommandLine.arguments.contains("--simulate"), let conversation = current {
            // 실제 답이 올 때와 같은 순서로 사건을 넣어 본다.
            runningConversationId = conversation.id
            showLive(engine: conversation.engine)
            handle(.tool("명령 실행: retto 최근 PR 조회"), conversationId: conversation.id)
            handle(.delta("가장 최근"), conversationId: conversation.id)
            handle(.text("가장 최근 PR은 42번이에요."), conversationId: conversation.id)
            finishRun(conversationId: conversation.id)
        }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 1 }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        // 창 바탕은 contentView 밖에서 그려져 빠지므로 창 바탕색 위에 합친다.
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(bitmap)
        let output = NSImage(size: view.bounds.size)
        output.lockFocus()
        window.appearance?.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: view.bounds.size).fill()
        }
        image.draw(in: NSRect(origin: .zero, size: view.bounds.size))
        output.unlockFocus()
        guard let tiff = output.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try data.write(to: URL(fileURLWithPath: path)) } catch { return 1 }
        print(path)
        return 0
    }
}

/// 예시 대화로 창을 그려 PNG 로 남긴다. `--assistant-preview <png> [--dark] [--idle]`. 실제 기록은 건드리지 않는다.
func renderAssistantPreview(to path: String) -> Int32 {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("retto-assistant-preview-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AssistantStore(root: root)
    var older = store.create(engine: .codex)
    older.title = "planning 레포 지난주 결정 찾기"
    older.updatedAt -= 3600
    store.save(older)
    var conversation = store.create(engine: .claude)
    conversation.title = "retto 최근 PR 정리"
    conversation.engineSessionId = "preview"
    conversation.model = "claude-opus-5-6"
    conversation.effort = "medium"
    conversation.contextUsed = 24_300
    conversation.contextWindow = 200_000
    store.save(conversation)
    let now = Date().timeIntervalSince1970
    let entries = [
        AssistantEntry(at: now - 120, role: .user, text: "retto 레포 최근 PR 두 개만 알려 주고, README 에 대화 창 소개 한 줄 넣어 줘.", engine: .claude),
        AssistantEntry(at: now - 118, role: .tool, text: "명령 실행: gh pr list --repo rehyundesign/retto", engine: .claude),
        AssistantEntry(at: now - 116, role: .tool, text: "파일 고치기: README.md", engine: .claude),
        AssistantEntry(at: now - 110, role: .assistant, text: "최근 PR은 **#42** 와 **#40** 이에요.\n\n- #42: VS Code 작업 영역 창과 Orca 하위 폴더 세션 열기 수정\n- #40: 레토 0.12.2\n\nREADME 에 한 줄 넣었어요. push 는 직접 해 주세요.\n\n```bash\ngit -C ~/Documents/retto push\n```", engine: .claude),
        AssistantEntry(at: now - 30, role: .user, text: "다음엔 product-manager 레포 회의록도 같이 봐 줘", engine: .claude),
    ]
    for entry in entries { store.append(entry, to: conversation) }
    let assistant = AssistantWindow(store: store)
    return assistant.renderPreview(to: path)
}
