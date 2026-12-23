// 레토와 대화 창. 레토를 더블클릭하거나 발바닥 메뉴의 "레토와 대화"로 연다.
//
// 모양은 "레토의 숲" 시안을 따른다. 왼쪽 대화 목록과 대화 화면은 AssistantPage.swift 의 웹 화면이 그리고,
// 아래 입력칸(박음질 선 카드, 첨부, 모델 고르기, 보내기)과 그 밑 줄(대화 길이, 시간대, 연결 정보)은
// 맥 부품으로 그 위에 올린다. 한글 조합, 붙여넣기, 파일 끌어 놓기, 스킬 목록을 맥 입력칸 그대로 쓰려는 것.
// 다크 모드는 따로 없고, 대신 시각에 따라 아침, 낮, 노을, 밤 빛이 바뀐다.
// 실행과 기록은 AssistantCore.swift 가 맡는다.

import AppKit
import UniformTypeIdentifiers
import UserNotifications
import WebKit

/// 화면 배율. 시안 값은 1000pt 창 기준이라 보통 채팅 앱보다 커서 전체를 이 비율로 줄임.
/// 웹 화면은 pageZoom, 맥 부품은 az() 로 같은 비율을 씀. 글자는 따로 보통 맥 앱 크기(본문 13pt)로 맞춤.
let assistantScale: CGFloat = 0.75
private func az(_ value: CGFloat) -> CGFloat { value * assistantScale }

/// 대화 열 최대 폭. 시안의 .col, .dock 폭.
/// 왼쪽 목록 폭(펼침, 접음). 시안의 .side, .shut .side.
private let assistantSideWidth: CGFloat = az(244)
private let assistantSideShutWidth: CGFloat = az(88)

private func clay(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// 시안의 --rim: 면 색에 갈색(#94703A)을 16% 섞은 아래쪽 두께 색.
private func rimColor(_ color: NSColor) -> NSColor {
    color.usingColorSpace(.sRGB)?.blended(withFraction: 0.16, of: clay(0x94703A)) ?? color
}

private let assistantInk = clay(0x55422F)

private func roundedFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
    return NSFont(descriptor: rounded, size: size) ?? base
}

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

/// 대화 동작 설정. 설정 페이지 "대화 동작" 묶음. 값은 글자로 저장하고, 처음 값은 defaults 에 둠.
enum AssistantPrefs {
    static let defaults: [String: String] = [
        "sendKey": "enter", "escStops": "on", "scrollOnSend": "on", "timestamps": "on", "width": "normal",
        "textSize": "normal", "tasks": "closed", "picks": "on", "typing": "on", "ring": "always",
        "notify": "off", "cleanup": "never",
    ]
    /// 키마다 고를 수 있는 값. 이 밖의 값은 저장하지 않음.
    static let choices: [String: Set<String>] = [
        "sendKey": ["enter", "cmd"], "escStops": ["on", "off"], "scrollOnSend": ["on", "off"], "timestamps": ["on", "off"],
        "width": ["narrow", "normal", "wide"], "textSize": ["small", "normal", "large"], "tasks": ["closed", "open"],
        "picks": ["on", "off"], "typing": ["on", "off"], "ring": ["always", "half"], "notify": ["off", "sound", "banner"],
        "cleanup": ["never", "30", "90"],
    ]
    static func get(_ key: String) -> String {
        let value = UserDefaults.standard.string(forKey: "assistantPref.\(key)") ?? ""
        return choices[key]?.contains(value) == true ? value : defaults[key] ?? ""
    }
    static func set(_ key: String, _ value: String) {
        guard choices[key]?.contains(value) == true else { return }
        UserDefaults.standard.set(value, forKey: "assistantPref.\(key)")
    }
    static func on(_ key: String) -> Bool { get(key) == "on" }
    /// 대화 폭(시안 px). 입력 카드도 같은 폭을 씀.
    static var columnWidth: CGFloat { ["narrow": 560, "wide": 900][get("width")] ?? 700 }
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

/// 둥근 모서리와 테두리가 있는 면. 스킬 목록 판에 쓴다.
final class AssistantCardView: NSView {
    var radius: CGFloat = 18 { didSet { needsDisplay = true } }
    var fill: NSColor = clay(0xFFFBEC) { didSet { needsDisplay = true } }
    var stroke: NSColor = clay(0xE2D4AC) { didSet { needsDisplay = true } }

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.shadowColor = clay(0x96643C).cgColor
        layer?.shadowOpacity = 0.14
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -4)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        layer?.cornerRadius = radius
        layer?.borderWidth = 2
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = stroke.cgColor
    }
}

/// 시안의 .toy 버튼: 색 판, 안쪽 흰 테, 아래쪽 3pt 두께. 누르면 두께만큼 내려간다.
final class AssistantToyButton: NSButton {
    var fill = clay(0xF8E2A0) { didSet { needsDisplay = true } }
    var disabledFill: NSColor? { didSet { needsDisplay = true } }
    /// 아래쪽 두께 색을 따로 정할 때(보내기 버튼은 비활성이어도 초록 두께).
    var rim: NSColor? { didSet { needsDisplay = true } }
    var symbol: String? { didSet { needsDisplay = true } }
    var symbolSize: CGFloat = az(16)
    /// 둥근 버튼이면 지름, 알약이면 높이. 두께(3pt)는 따로.
    var faceHeight: CGFloat = az(44)
    var isPill = false
    var label = "" { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var labelFont = roundedFont(12, weight: .semibold)
    var depth: CGFloat = az(3)

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        if isPill {
            let width = (label as NSString).size(withAttributes: [.font: labelFont]).width
            return NSSize(width: ceil(width) + az(30), height: faceHeight + depth)
        }
        return NSSize(width: faceHeight, height: faceHeight + depth)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        title = ""
        setButtonType(.momentaryChange)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let face = bounds.height - depth
        let pressed = isHighlighted && isEnabled
        let color = isEnabled ? fill : (disabledFill ?? fill)
        let radius = isPill ? min(az(20), face / 2) : face / 2
        let body = NSRect(x: 0, y: pressed ? depth - 1 : 0, width: bounds.width, height: face)
        if !pressed {
            (rim ?? rimColor(color)).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: depth, width: bounds.width, height: face),
                         xRadius: radius, yRadius: radius).fill()
        }
        color.setFill()
        NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius).fill()
        let ring = NSBezierPath(roundedRect: body.insetBy(dx: 1, dy: 1), xRadius: radius - 1, yRadius: radius - 1)
        ring.lineWidth = 2
        NSColor(white: 1, alpha: 0.45).setStroke()
        ring.stroke()
        if let symbol {
            let config = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .bold)
            guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
            let tinted = NSImage(size: image.size, flipped: false) { rect in
                image.draw(in: rect)
                assistantInk.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            let rect = NSRect(x: body.midX - image.size.width / 2, y: body.midY - image.size.height / 2,
                              width: image.size.width, height: image.size.height)
            tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.55,
                        respectFlipped: true, hints: nil)
        } else if !label.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: assistantInk]
            let size = (label as NSString).size(withAttributes: attributes)
            (label as NSString).draw(at: NSPoint(x: body.midX - size.width / 2, y: body.midY - size.height / 2),
                                     withAttributes: attributes)
        }
    }
}

/// 입력 카드. 크림색 판, 아래쪽 두께와 그림자, 안쪽 8pt 에 박음질 점선.
final class AssistantComposerCard: NSView {
    private let rim = CALayer()
    private let body = CALayer()
    private let stitch = CAShapeLayer()
    private let radius: CGFloat = az(38)
    var focused = false {
        didSet { body.backgroundColor = (focused ? clay(0xFFFBEF) : clay(0xFFFBEC)).cgColor }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        rim.backgroundColor = clay(0xAA7850, 0.16).cgColor
        rim.cornerRadius = radius
        body.backgroundColor = clay(0xFFFBEC).cgColor
        body.cornerRadius = radius
        body.shadowColor = clay(0x96643C).cgColor
        body.shadowOpacity = 0.12
        body.shadowRadius = az(6)
        body.shadowOffset = CGSize(width: 0, height: -az(6))
        stitch.fillColor = nil
        stitch.strokeColor = clay(0xC49262, 0.5).cgColor
        stitch.lineWidth = 2
        stitch.lineDashPattern = [5, 4]
        for sub in [rim, body, stitch] { layer?.addSublayer(sub) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rim.frame = bounds.offsetBy(dx: 0, dy: -2)
        body.frame = bounds
        body.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        stitch.frame = bounds
        let inset = az(8)
        stitch.path = CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerWidth: radius - inset, cornerHeight: radius - inset, transform: nil)
        CATransaction.commit()
    }
}

/// 대화 길이 고리. Orca 입력칸의 원형 표시처럼 쓴 만큼 호를 채움.
final class AssistantRingView: NSView {
    var fraction: CGFloat = 0 { didSet { needsDisplay = true } }
    var warn = false { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 18, height: 18) }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        let track = NSBezierPath(ovalIn: rect)
        track.lineWidth = 2.5
        clay(0x78582D, 0.18).setStroke()
        track.stroke()
        guard fraction > 0 else { return }
        let arc = NSBezierPath()
        let center = NSPoint(x: rect.midX, y: rect.midY)
        arc.appendArc(withCenter: center, radius: rect.width / 2, startAngle: 90, endAngle: 90 - 360 * min(1, fraction), clockwise: true)
        arc.lineWidth = 2.5
        arc.lineCapStyle = .round
        (warn ? clay(0xE39C5B) : clay(0x7FA35A)).setStroke()
        arc.stroke()
    }
}

/// 자식이 없는 빈 자리는 누름을 아래(웹 화면)로 흘려보내는 판.
final class AssistantPassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view === self ? nil : view
    }
}

/// 제목 막대 대신 창을 끄는 띠. 창 맨 위 28pt.
final class AssistantDragStrip: NSView {
    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2 else {
            window?.performDrag(with: event)
            return
        }
        // 제목 막대 더블클릭 동작은 시스템 설정을 따른다.
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window?.performMiniaturize(nil)
        case "None": break
        default: window?.performZoom(nil)
        }
    }
}

/// 웹 화면. 파일을 끌어다 놓으면 화면을 옮기지 않고 첨부로 받는다.
final class AssistantWebView: WKWebView {
    var onDropFiles: (([URL]) -> Void)?

    private func files(_ sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        guard !urls.isEmpty else { return super.performDragOperation(sender) }
        onDropFiles?(urls)
        return true
    }
}

/// 웹 화면 메시지를 창에 넘긴다. 창을 약하게 잡아 서로 붙잡고 남지 않게.
private final class AssistantMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: AssistantWindow?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.receive(message.body)
    }
}

/// 입력칸. 파일을 끌어다 놓거나 붙여넣으면(스크린샷 포함) 첨부로 받는다.
final class AssistantInputView: NSTextView {
    var onAttachFiles: (([URL]) -> Void)?
    var onAttachImage: ((Data) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    /// ⌘엔터. 보내기 키 설정이 ⌘엔터일 때 보냄.
    /// 처리했으면 true. false 면 원래 키 처리로 넘김.
    var onCommandReturn: (() -> Bool)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.contains(.command), !hasMarkedText(),
           let onCommandReturn, onCommandReturn() {
            return
        }
        super.keyDown(with: event)
    }

    private func fileURLs(_ pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChange?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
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

/// 스킬 목록의 줄. 표가 포커스를 받지 않아도 고른 줄이 보이게 바탕을 직접 그린다.
private final class AssistantCompletionRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        clay(0xF8E2A0).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: az(12), yRadius: az(12)).fill()
    }
}

/// 입력칸 위에 뜨는 스킬 목록. 고르면 onPick 을 부른다. 포커스는 입력칸에 그대로 둔다.
final class AssistantCompletionList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let view = AssistantCardView()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private var height: NSLayoutConstraint!
    private var items: [AssistantSkill] = []
    var onPick: ((AssistantSkill) -> Void)?
    var isVisible: Bool { !view.isHidden }
    var selected: AssistantSkill? {
        let row = table.selectedRow
        return items.indices.contains(row) ? items[row] : nil
    }

    override init() {
        super.init()
        view.isHidden = true
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("skill"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = az(40)
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.backgroundColor = .clear
        table.style = .plain
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        height = view.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            height,
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
        ])
    }

    func show(_ skills: [AssistantSkill]) {
        let keep = selected?.name
        items = skills
        table.reloadData()
        let row = keep.flatMap { name in skills.firstIndex { $0.name == name } } ?? 0
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
        // 목록은 떠 있는 판이라 입력 카드 높이를 바꾸지 않는다. 6줄이 넘으면 안에서 스크롤.
        height.constant = CGFloat(min(skills.count, 6)) * table.rowHeight + 16
        view.isHidden = false
    }

    func hide() {
        view.isHidden = true
    }

    func move(_ step: Int) {
        guard !items.isEmpty else { return }
        let row = max(0, min(items.count - 1, table.selectedRow + step))
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func clicked() {
        if let skill = selected { onPick?(skill) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        AssistantCompletionRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let skill = items[row]
        let name = NSTextField(labelWithString: skill.name)
        name.font = .monospacedSystemFont(ofSize: 11.5, weight: .medium)
        name.textColor = assistantInk
        let summary = NSTextField(labelWithString: skill.summary)
        summary.font = roundedFont(10.5)
        summary.textColor = clay(0x80624D)
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let cell = NSTableCellView()
        for view in [name, summary] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
            name.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -12),
            name.topAnchor.constraint(equalTo: cell.topAnchor, constant: 5),
            summary.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -12),
            summary.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1),
        ])
        return cell
    }
}

// MARK: - 창

final class AssistantWindow: NSObject, NSWindowDelegate, NSTextViewDelegate, WKNavigationDelegate {
    private let store: AssistantStore
    private let runner = AssistantRunner()
    private let window: NSWindow
    private let web: AssistantWebView
    private let proxy = AssistantMessageProxy()
    private var pageReady = false

    // 입력칸과 그 아래 줄(맥 부품)
    private let dock = AssistantPassthroughView()
    private var dockLeading: NSLayoutConstraint!
    private let card = AssistantComposerCard()
    private let input = AssistantInputView()
    private var inputHeight: NSLayoutConstraint!
    private let placeholder = NSTextField(labelWithString: "무엇이든 물어보세요")
    private let attachRow = NSStackView()
    private let attachButton = AssistantToyButton()
    private let modelButton = AssistantToyButton()
    private let sendButton = AssistantToyButton()
    private var isStop = false
    private let ring = AssistantRingView()
    /// 입력 카드 아래 줄: 이 맥, 작업 폴더, 브랜치. Orca 입력칸 아래 줄과 같은 자리.
    private let machineButton = NSButton()
    private let folderButton = NSButton()
    private let branchButton = NSButton()
    private let dragStrip = AssistantDragStrip()
    /// / 나 $ 로 스킬을 부를 때 뜨는 목록.
    private let completion = AssistantCompletionList()
    private var skillCache: [AssistantEngine: [AssistantSkill]] = [:]

    /// 발바닥 메뉴의 레토 설정(표시, 동작, Slack) 원본 항목. 설정 페이지가 그대로 그리고, 누르면 같은 동작을 부름.
    /// AppDelegate 가 채움. 메뉴에 넣지 않고 읽기와 sendAction 에만 씀.
    var rettoSettingsItems: (() -> [NSMenuItem])?
    private var settingsOpen = false
    private var cardMaxWidth: NSLayoutConstraint!

    private var conversations: [AssistantConversation] = []
    private var current: AssistantConversation?
    private var runningConversationId: String?
    /// 써지는 중인 답과 이름표에 쓸 진행 상태.
    private var liveText = ""
    private var liveState = "생각 중"
    /// 보고 있지 않을 때 답이 끝난 대화. 목록에 살구색 점.
    private var unread: Set<String> = []
    private var sideShut = false
    /// 시간대를 손으로 바꿨으면 그 값. 비면 지금 시각을 따른다.
    private var timeOverride: String?
    private var timeTimer: Timer?
    private var thumbCache: [String: String] = [:]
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
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.add(proxy, name: "retto")
        web = AssistantWebView(frame: .zero, configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 570),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        proxy.target = self
        window.title = "레토와 대화"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = clay(0xF5F5E6)
        window.appearance = NSAppearance(named: .aqua)
        window.minSize = NSSize(width: 560, height: 420)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("RettoAssistantWindow.compact")
        if window.frame.origin == .zero { window.center() }
        buildLayout()
        reloadConversations()
        if let first = conversations.first { select(first) } else { showEmpty() }
        web.loadHTMLString(assistantPageHTML(), baseURL: nil)
    }

    // MARK: 열기

    func show() {
        cleanupOldConversations()
        installEditMenuIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(input)
        loadContext()
        loadModels()
        refreshTimeOfDay()
        timeTimer?.invalidate()
        timeTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refreshTimeOfDay() }
    }

    func windowWillClose(_ notification: Notification) {
        timeTimer?.invalidate()
        timeTimer = nil
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if let id = current?.id, unread.remove(id) != nil { pushList() }
    }

    /// 레토는 메뉴 막대 메뉴가 없는 앱이라, 편집 메뉴가 없으면 입력칸에서 붙여넣기 단축키가 안 먹는다.
    private func installEditMenuIfNeeded() {
        guard NSApp.mainMenu == nil else { return }
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let newItem = appMenu.addItem(withTitle: "새 대화", action: #selector(newConversation), keyEquivalent: "n")
        newItem.target = self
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
        web.translatesAutoresizingMaskIntoConstraints = false
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        web.allowsMagnification = false
        web.pageZoom = assistantScale
        web.onDropFiles = { [weak self] urls in self?.addAttachments(urls) }
        content.addSubview(web)

        dock.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(dock)
        dragStrip.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(dragStrip)
        completion.view.translatesAutoresizingMaskIntoConstraints = false
        completion.onPick = { [weak self] skill in self?.insertSkill(skill) }
        content.addSubview(completion.view)

        // 입력칸
        input.isRichText = false
        input.importsGraphics = false
        input.font = roundedFont(13)
        input.textColor = assistantInk
        input.insertionPointColor = assistantInk
        input.delegate = self
        input.drawsBackground = false
        input.isAutomaticQuoteSubstitutionEnabled = false
        input.isAutomaticDashSubstitutionEnabled = false
        input.textContainerInset = NSSize(width: 0, height: 3)
        input.textContainer?.lineFragmentPadding = 0
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.registerForDraggedTypes([.fileURL])
        input.setAccessibilityLabel("레토에게 보낼 말")
        input.onAttachFiles = { [weak self] urls in self?.addAttachments(urls) }
        input.onAttachImage = { [weak self] data in self?.addPastedImage(data) }
        input.onFocusChange = { [weak self] focused in self?.card.focused = focused }
        input.onCommandReturn = { [weak self] in
            guard let self, AssistantPrefs.get("sendKey") == "cmd", !self.completion.isVisible else { return false }
            self.send()
            return true
        }
        let inputScroll = NSScrollView()
        inputScroll.documentView = input
        inputScroll.hasVerticalScroller = true
        inputScroll.autohidesScrollers = true
        inputScroll.drawsBackground = false
        inputScroll.borderType = .noBorder
        placeholder.font = roundedFont(13)
        placeholder.textColor = clay(0x806A50)

        attachRow.orientation = .horizontal
        attachRow.spacing = az(8)
        attachRow.alignment = .centerY

        attachButton.fill = clay(0xF8E2A0)
        attachButton.symbol = "paperclip"
        attachButton.target = self
        attachButton.action = #selector(chooseFiles)
        attachButton.setAccessibilityLabel("파일 첨부")
        attachButton.toolTip = "파일, 그림 첨부. 끌어다 놓거나 붙여넣어도 돼요."
        modelButton.isPill = true
        modelButton.faceHeight = az(38)
        modelButton.fill = clay(0xF3E4BF)
        modelButton.target = self
        modelButton.action = #selector(showModelMenu)
        modelButton.setAccessibilityLabel("모델 고르기")
        sendButton.faceHeight = az(52)
        sendButton.symbolSize = az(17)
        sendButton.fill = clay(0xA5C77F)
        sendButton.disabledFill = clay(0xD9E4C2)
        sendButton.symbol = "arrow.up"
        sendButton.target = self
        sendButton.action = #selector(sendOrStop)
        sendButton.setAccessibilityLabel("보내기")
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottomRow = NSStackView(views: [attachButton, spacer, modelButton, ring, sendButton])
        bottomRow.spacing = az(9)
        bottomRow.alignment = .centerY

        let column = NSStackView(views: [attachRow, inputScroll, bottomRow])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = az(6)
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(placeholder)

        // 아래 줄: 이 맥, 작업 폴더, 브랜치
        ring.translatesAutoresizingMaskIntoConstraints = false
        for (button, symbol) in [(machineButton, "desktopcomputer"), (folderButton, "folder"), (branchButton, "arrow.triangle.branch")] {
            button.isBordered = false
            button.bezelStyle = .inline
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10.5, weight: .regular))
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.lineBreakMode = .byTruncatingMiddle
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        machineButton.isEnabled = false
        folderButton.target = self
        folderButton.action = #selector(openCurrentFolder)
        branchButton.target = self
        branchButton.action = #selector(openCurrentFolder)
        let footSpacer = NSView()
        footSpacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [machineButton, folderButton, branchButton, footSpacer])
        foot.spacing = 14
        foot.alignment = .centerY

        for view in [card, foot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            dock.addSubview(view)
        }
        inputHeight = inputScroll.heightAnchor.constraint(equalToConstant: az(30))
        let cardWidth = card.widthAnchor.constraint(equalTo: dock.widthAnchor, constant: -az(48))
        cardMaxWidth = card.widthAnchor.constraint(lessThanOrEqualToConstant: az(AssistantPrefs.columnWidth))
        // 창 크기 유지(500)보다 낮아야 한다. 높으면 카드 폭을 맞추려고 창을 최소 크기로 줄인다.
        cardWidth.priority = NSLayoutConstraint.Priority(490)
        dockLeading = dock.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: assistantSideWidth)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            web.topAnchor.constraint(equalTo: content.topAnchor),
            web.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            dragStrip.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            dragStrip.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            dragStrip.topAnchor.constraint(equalTo: content.topAnchor),
            dragStrip.heightAnchor.constraint(equalToConstant: 28),

            dockLeading,
            dock.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            dock.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            dock.topAnchor.constraint(equalTo: card.topAnchor),
            card.centerXAnchor.constraint(equalTo: dock.centerXAnchor),
            cardMaxWidth,
            cardWidth,
            card.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -8),
            foot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: az(18)),
            foot.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -az(18)),
            foot.bottomAnchor.constraint(equalTo: dock.bottomAnchor, constant: -10),
            ring.widthAnchor.constraint(equalToConstant: 18),
            ring.heightAnchor.constraint(equalToConstant: 18),

            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: az(24)),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -az(17)),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: az(17)),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -az(14)),
            inputScroll.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -az(7)),
            bottomRow.widthAnchor.constraint(equalTo: column.widthAnchor),
            inputHeight,
            placeholder.leadingAnchor.constraint(equalTo: inputScroll.leadingAnchor),
            placeholder.topAnchor.constraint(equalTo: inputScroll.topAnchor, constant: 3),
            attachButton.widthAnchor.constraint(equalToConstant: az(44)),
            attachButton.heightAnchor.constraint(equalToConstant: az(47)),
            modelButton.heightAnchor.constraint(equalToConstant: az(41)),
            sendButton.widthAnchor.constraint(equalToConstant: az(52)),
            sendButton.heightAnchor.constraint(equalToConstant: az(55)),

            completion.view.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            completion.view.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            completion.view.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -az(8)),
        ])
        card.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(dockMoved), name: NSView.frameDidChangeNotification, object: card)
        applyTimeColors()
    }

    /// 웹 화면은 입력칸 높이만큼 아래를 비우고 물결을 그 뒤에 깐다.
    @objc private func dockMoved() {
        guard let content = window.contentView else { return }
        let top = card.convert(card.bounds, to: content).maxY
        callPage("dock", Int((top / assistantScale).rounded()))
    }

    // MARK: 웹 화면과 주고받기

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // 처음 한 번 불러오는 것만 허용한다. 끌어 놓은 파일이나 링크로 화면이 바뀌지 않게.
        if navigationAction.request.url?.absoluteString == "about:blank" && !pageReady {
            decisionHandler(.allow)
            return
        }
        if let url = navigationAction.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageReady = false
        web.loadHTMLString(assistantPageHTML(), baseURL: nil)
    }

    private func callPage(_ function: String, _ payload: Any) {
        guard pageReady,
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed]),
              let json = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("R.\(function)(\(json))", completionHandler: nil)
    }

    fileprivate func receive(_ body: Any) {
        guard let message = body as? [String: Any], let action = message["a"] as? String else { return }
        switch action {
        case "ready":
            pageReady = true
            pushAll()
            pushSettings()
        case "select":
            if let id = message["id"] as? String, let target = conversations.first(where: { $0.id == id }) {
                if target.id != current?.id { select(target) } else { closeSettings() }
                window.makeFirstResponder(input)
            }
        case "new": newConversation()
        case "toggle": toggleSidebar()
        case "context": if let id = message["id"] as? String { showContextMenu(id) }
        case "gear": settingsOpen ? closeSettings() : openSettings()
        case "setclose": closeSettings()
        case "set": if let id = message["id"] as? String { settingsAction(id) }
        case "send":
            guard let text = message["text"] as? String, runningConversationId == nil else { NSSound.beep(); return }
            sendQuick(text)
        case "copy":
            guard let text = message["text"] as? String else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case "link":
            if let raw = message["url"] as? String, let url = URL(string: raw),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
        default: break
        }
    }

    /// 웹 화면이 쓰는 대화 동작 설정.
    private func pushPrefs() {
        callPage("prefs", ["timestamps": AssistantPrefs.on("timestamps"), "width": AssistantPrefs.columnWidth,
                           "size": ["small": 0.9, "large": 1.12][AssistantPrefs.get("textSize")] ?? 1,
                           "tasks": AssistantPrefs.get("tasks") == "open", "typing": AssistantPrefs.on("typing")])
    }

    private func pushAll() {
        pushPrefs()
        callPage("time", timeOfDay)
        callPage("shut", sideShut)
        dockMoved()
        pushList()
        pushChat()
        if runningConversationId != nil, runningConversationId == current?.id { pushLive() }
    }

    private let rowTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "a h:mm"
        return formatter
    }()

    private let rowDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일"
        return formatter
    }()

    private func pushList(effect: String? = nil) {
        let calendar = Calendar.current
        let items: [[String: Any]] = conversations.map { conversation in
            let date = Date(timeIntervalSince1970: conversation.updatedAt)
            let day = calendar.isDateInToday(date) ? "오늘" : calendar.isDateInYesterday(date) ? "어제" : "이전"
            let time = day == "오늘" ? rowTimeFormatter.string(from: date) : rowDateFormatter.string(from: date)
            return ["id": conversation.id, "t": conversation.title, "day": day, "tm": time,
                    "busy": conversation.id == runningConversationId, "un": unread.contains(conversation.id),
                    "ini": conversation.title.first.map { String($0).uppercased() } ?? "?"]
        }
        var payload: [String: Any] = ["items": items, "cur": current?.id ?? NSNull()]
        if let effect { payload["fx"] = effect }
        callPage("list", payload)
    }

    private func displayName(_ path: String) -> String {
        URL(fileURLWithPath: path).lastPathComponent
            .replacingOccurrences(of: #"^\d+-([0-9a-f]{4}-)?"#, with: "", options: .regularExpression)
    }

    /// 그림 첨부의 작은 미리보기. 한 번 만든 것은 다시 쓴다.
    private func thumbnail(_ path: String) -> String? {
        if let cached = thumbCache[path] { return cached }
        guard let image = NSImage(contentsOfFile: path), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 440 / image.size.width, 320 / image.size.height)
        let size = NSSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return nil }
        let url = "data:image/jpeg;base64," + data.base64EncodedString()
        thumbCache[path] = url
        return url
    }

    private func pageEntries(_ entries: [AssistantEntry]) -> [[String: Any]] {
        entries.map { entry in
            var item: [String: Any] = ["at": rowTimeFormatter.string(from: Date(timeIntervalSince1970: entry.at)),
                                       "w": entry.engine?.displayName ?? current?.engine.displayName ?? "Claude"]
            switch entry.role {
            case .user:
                item["r"] = "me"
                item["x"] = entry.text
                item["files"] = (entry.attachments ?? []).map { path -> [String: Any] in
                    let ext = URL(fileURLWithPath: path).pathExtension
                    var file: [String: Any] = ["name": displayName(path), "kind": ext.isEmpty ? "파일" : "\(ext.uppercased()) 파일"]
                    if assistantImageExtensions.contains(ext.lowercased()), let thumb = thumbnail(path) { file["thumb"] = thumb }
                    return file
                }
            case .assistant:
                item["r"] = "ai"
                item["x"] = assistantSplitPicks(entry.text).body
            case .tool:
                item["r"] = "tool"
                item["x"] = entry.text
                if let detail = entry.detail, !detail.isEmpty { item["d"] = detail }
                if let id = entry.toolId { item["tid"] = id }
            case .output:
                item["r"] = "out"
                item["x"] = entry.text
                if let id = entry.toolId { item["tid"] = id }
            case .error:
                item["r"] = "err"
                item["x"] = entry.text
            case .notice:
                item["r"] = "note"
                item["x"] = entry.text
            }
            return item
        }
    }

    /// 대화 화면 전체. 기록이 바뀔 때마다 다시 보낸다(써지는 글은 pushLive 가 따로).
    private func pushChat() {
        guard let conversation = current else {
            callPage("chat", ["id": "new", "title": "새 대화", "home": true, "entries": [], "running": false, "picks": []])
            return
        }
        let entries = store.entries(conversation)
        var picks: [String] = []
        let lastUser = entries.lastIndex(where: { $0.role == .user }) ?? -1
        if AssistantPrefs.on("picks"), let lastAnswer = entries.lastIndex(where: { $0.role == .assistant }), lastAnswer > lastUser {
            picks = assistantSplitPicks(entries[lastAnswer].text).picks
        }
        callPage("chat", ["id": conversation.id, "title": conversation.title, "home": false,
                          "entries": pageEntries(entries), "running": conversation.id == runningConversationId,
                          "picks": picks])
    }

    private func pushLive() {
        callPage("live", ["text": assistantHidePicks(liveText), "state": liveState])
    }

    // MARK: 왼쪽 목록

    private func reloadConversations() {
        conversations = store.list()
        pushList()
    }

    /// 설정 "오래된 대화 정리". 마지막으로 바뀐 지 N일 지난 대화를 목록에서 뺌(기록 파일은 남음). 보는 중, 답하는 중은 남김.
    /// 창을 열 때(show)와 설정에서 정리를 켤 때만 부름.
    private func cleanupOldConversations() {
        guard let days = Double(AssistantPrefs.get("cleanup")) else { return }
        let old = oldConversations(days: days)
        guard !old.isEmpty else { return }
        for item in old {
            store.delete(item)
            unread.remove(item.id)
        }
        reloadConversations()
    }

    private func oldConversations(days: Double) -> [AssistantConversation] {
        let limit = Date().timeIntervalSince1970 - days * 86_400
        return store.list().filter { $0.updatedAt < limit && $0.id != current?.id && $0.id != runningConversationId }
    }

    /// 정리를 켜기 전에 지금 빠질 개수를 알리고 묻기.
    private func confirmCleanup(days: Double) -> Bool {
        let count = oldConversations(days: days).count
        let alert = NSAlert()
        alert.messageText = "\(Int(days))일 넘은 대화를 목록에서 뺄까요?"
        alert.informativeText = (count > 0 ? "지금 \(count)개가 목록에서 빠져요. " : "지금 빠질 대화는 없어요. ")
            + "기록 파일은 남지만 앱에서 이어서 대화할 수는 없어요. 앞으로도 창을 열 때마다 같은 기준으로 정리해요."
        alert.addButton(withTitle: "정리 켜기")
        alert.addButton(withTitle: "취소")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func select(_ conversation: AssistantConversation) {
        closeSettings()
        saveDraft()
        current = conversation
        unread.remove(conversation.id)
        restoreDraft()
        pushList()
        pushChat()
        if runningConversationId == conversation.id { pushLive() }
        updateChrome()
    }

    private func showEmpty() {
        closeSettings()
        saveDraft()
        current = nil
        restoreDraft()
        pushList()
        pushChat()
        updateChrome()
    }

    @objc private func newConversation() {
        showEmpty()
        window.makeFirstResponder(input)
    }

    private func toggleSidebar() {
        sideShut.toggle()
        callPage("shut", sideShut)
        let width = sideShut ? assistantSideShutWidth : assistantSideWidth
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.45
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 1.1, 0.5, 1)
            context.allowsImplicitAnimation = true
            dockLeading.animator().constant = width
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    private func showContextMenu(_ id: String) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (title, action) in [("기록 파일 보기", #selector(revealLog(_:))), ("작업 폴더 열기", #selector(openWorktrees(_:))),
                                ("목록에서 지우기(기록은 남음)", #selector(removeConversation(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = id
            if action == #selector(removeConversation(_:)) && id == runningConversationId { item.isEnabled = false }
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: web.convert(window.mouseLocationOutsideOfEventStream, from: nil), in: web)
    }

    // MARK: 설정 페이지

    private func openSettings() {
        settingsOpen = true
        dock.isHidden = true
        completion.hide()
        pushSettings()
    }

    private func closeSettings() {
        guard settingsOpen else { return }
        settingsOpen = false
        dock.isHidden = false
        callPage("settings", NSNull())
        window.makeFirstResponder(input)
    }

    private func option(_ title: String, _ id: String, on: Bool = false, off: Bool = false) -> [String: Any] {
        ["t": title, "id": id, "on": on, "off": off]
    }

    /// 발바닥 메뉴 항목 하나를 설정 묶음으로 바꿈. 하위 메뉴는 고르기 줄, 바로 누르는 항목은 버튼.
    private func menuSection(_ item: NSMenuItem, path: String) -> [String: Any] {
        var rows: [[String: Any]] = []
        guard let submenu = item.submenu else {
            let title = item.title.replacingOccurrences(of: "…", with: "")
            return ["title": title.hasPrefix("Slack") ? "Slack" : title,
                    "rows": [["label": title, "opts": [option("열기", "m:\(path)", off: !item.isEnabled || item.action == nil)]]]]
        }
        var loose: [[String: Any]] = []
        for (j, child) in submenu.items.enumerated() where !child.isSeparatorItem && !child.isHidden {
            if let grand = child.submenu {
                var opts: [[String: Any]] = []
                for (k, leaf) in grand.items.enumerated() where !leaf.isHidden {
                    if leaf.isSeparatorItem { if !opts.isEmpty { opts.append(["br": true]) }; continue }
                    opts.append(option(leaf.title, "m:\(path).\(j).\(k)", on: leaf.state == .on,
                                       off: !leaf.isEnabled || leaf.action == nil))
                }
                rows.append(["label": child.title, "opts": opts])
            } else {
                loose.append(option(child.title, "m:\(path).\(j)", on: child.state == .on,
                                    off: !child.isEnabled || child.action == nil))
            }
        }
        if !loose.isEmpty { rows.insert(["label": "바로 하기", "opts": loose], at: 0) }
        return ["title": item.title, "rows": rows]
    }

    private func pushSettings() {
        guard settingsOpen else { return }
        var sections: [[String: Any]] = []

        // 대화 동작
        func pref(_ label: String, _ key: String, _ choices: [(String, String)], sub: String? = nil) -> [String: Any] {
            var row: [String: Any] = ["label": label, "opts": choices.map { option($0.0, "pref:\(key):\($0.1)", on: AssistantPrefs.get(key) == $0.1) }]
            if let sub { row["sub"] = sub }
            return row
        }
        let onOff = [("켜기", "on"), ("끄기", "off")]
        sections.append(["title": "대화 동작", "rows": [
            pref("보내기 키", "sendKey", [("엔터", "enter"), ("⌘엔터", "cmd")], sub: "다른 키는 줄바꿈"),
            pref("Esc 로 답 멈추기", "escStops", onOff),
            pref("보낼 때 맨 아래로", "scrollOnSend", onOff),
            pref("메시지 시각", "timestamps", [("보이기", "on"), ("숨기기", "off")]),
            pref("대화 폭", "width", [("좁게", "narrow"), ("보통", "normal"), ("넓게", "wide")]),
            pref("글자 크기", "textSize", [("작게", "small"), ("보통", "normal"), ("크게", "large")], sub: "대화 글만"),
            pref("작업 줄", "tasks", [("접어 두기", "closed"), ("펼쳐 두기", "open")]),
            pref("대답 고르기 버튼", "picks", onOff),
            pref("타자 효과", "typing", onOff, sub: "끄면 답이 한 번에 보임"),
            pref("대화 길이 고리", "ring", [("항상", "always"), ("50% 넘을 때만", "half")]),
            pref("답이 끝나면 알림", "notify", [("끄기", "off"), ("소리", "sound"), ("맥 알림", "banner")], sub: "다른 대화를 보거나 창이 뒤에 있을 때"),
            pref("오래된 대화 정리", "cleanup", [("안 함", "never"), ("30일", "30"), ("90일", "90")], sub: "목록에서만 빼고 기록 파일은 남김"),
        ]])

        // 대화: 새 대화가 시작할 엔진, 모델, 생각 수준
        let engine = AssistantSettings.defaultEngine
        let list = models[engine] ?? []
        let model = AssistantModelDefaults.model(engine) ?? list.first(where: \.isDefault)?.id
        let choice = modelChoice(engine: engine, id: model)
        let effort = AssistantModelDefaults.effort(engine) ?? choice?.defaultEffort
        var chatRows: [[String: Any]] = [
            ["label": "기본 엔진", "sub": "새 대화가 이 엔진으로 시작", "opts": AssistantEngine.allCases.map {
                option($0.displayName, "engine:\($0.rawValue)", on: $0 == engine) }],
            ["label": "기본 모델", "opts": list.map { option($0.label, "model:\($0.id)", on: $0.id == model) }],
        ]
        if let efforts = choice?.efforts, !efforts.isEmpty {
            chatRows.append(["label": "생각 수준", "opts": efforts.map { option(effortLabel($0), "effort:\($0)", on: $0 == effort) }])
        }
        sections.append(["title": "대화 기본값", "rows": chatRows])

        // 연결: 로그인 방식, API 키, 쓰기와 읽기 범위
        var linkRows: [[String: Any]] = AssistantEngine.allCases.map { engine in
            let auth = AssistantSettings.auth(engine)
            let hasKey = AssistantKeychain.read(engine) != nil
            let note = auth == .apiKey ? (hasKey ? "API 키로 실행" : "키가 없어 구독 계정으로 실행") : "이 맥에 로그인된 구독 계정으로 실행"
            return ["label": "\(engine.displayName) 로그인", "sub": note, "opts": [
                option("구독 계정", "auth:\(engine.rawValue):subscription", on: auth == .subscription),
                option("API 키", "auth:\(engine.rawValue):apiKey", on: auth == .apiKey),
            ]]
        }
        linkRows.append(["label": "API 키", "sub": "키체인에만 저장", "opts": [option("키 넣기, 바꾸기", "apikey")]])
        let write = !contextLoaded ? "GitHub 계정 확인 중" : owner.isEmpty ? "GitHub 계정 확인 안 됨" : "\(owner) 계정 레포 \(Set(repos.map(\.slug)).count)개"
        linkRows.append(["label": "쓰기", "sub": "대화마다 전용 작업 폴더와 retto/ 브랜치", "text": write])
        linkRows.append(["label": "읽기", "text": "GitHub 전체"])
        sections.append(["title": "연결", "rows": linkRows])

        // 레토: 발바닥 메뉴와 같은 항목
        for (index, item) in (rettoSettingsItems?() ?? []).enumerated() {
            sections.append(menuSection(item, path: "\(index)"))
        }

        sections.append(["title": "기록", "rows": [
            ["label": "대화 기록", "sub": "대화마다 파일 하나", "text": store.logsURL.path, "opts": [option("폴더 열기", "logs")]],
        ]])
        callPage("settings", ["sections": sections])
    }

    private func settingsAction(_ id: String) {
        let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
        guard let kind = parts.first else { return }
        switch kind {
        case "pref":
            guard parts.count == 3, AssistantPrefs.choices[parts[1]]?.contains(parts[2]) == true else { return }
            if parts[1] == "cleanup", let days = Double(parts[2]), !confirmCleanup(days: days) { return }
            AssistantPrefs.set(parts[1], parts[2])
            switch parts[1] {
            case "width":
                cardMaxWidth.constant = az(AssistantPrefs.columnWidth)
            case "notify" where parts[2] == "banner":
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            case "cleanup":
                cleanupOldConversations()
            default:
                break
            }
            pushPrefs()
            pushChat()
            updateFooter()
        case "engine":
            guard parts.count == 2, let engine = AssistantEngine(rawValue: parts[1]) else { return }
            AssistantSettings.defaultEngine = engine
            if current == nil { draftEngine = engine }
            updateChrome()
        case "model":
            guard parts.count >= 2 else { return }
            let engine = AssistantSettings.defaultEngine
            let model = parts.dropFirst().joined(separator: ":")
            guard models[engine]?.contains(where: { $0.id == model }) == true else { return }
            var effort = AssistantModelDefaults.effort(engine)
            if let value = effort, !(modelChoice(engine: engine, id: model)?.efforts.contains(value) ?? false) { effort = nil }
            AssistantModelDefaults.set(model: model, effort: effort, for: engine)
            updateChrome()
        case "effort":
            guard parts.count == 2 else { return }
            let engine = AssistantSettings.defaultEngine
            let model = AssistantModelDefaults.model(engine) ?? models[engine]?.first(where: \.isDefault)?.id
            guard modelChoice(engine: engine, id: model)?.efforts.contains(parts[1]) == true else { return }
            AssistantModelDefaults.set(model: model, effort: parts[1], for: engine)
            updateChrome()
        case "auth":
            guard parts.count == 3, let engine = AssistantEngine(rawValue: parts[1]), let auth = AssistantAuth(rawValue: parts[2]) else { return }
            if auth == .apiKey && AssistantKeychain.read(engine) == nil { showSettings() }
            else { AssistantSettings.setAuth(auth, for: engine) }
        case "apikey":
            showSettings()
        case "logs":
            openLogs()
        case "m":
            guard parts.count == 2 else { return }
            let path = parts[1].split(separator: ".").compactMap { Int($0) }
            var items = rettoSettingsItems?() ?? []
            var target: NSMenuItem?
            for index in path {
                guard items.indices.contains(index) else { return }
                target = items[index]
                items = target?.submenu?.items ?? []
            }
            guard let item = target, item.isEnabled, let action = item.action else { return }
            NSApp.sendAction(action, to: item.target, from: item)
            // 메뉴 동작이 체크 표시와 제목을 고친 뒤 다시 그림.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.pushSettings() }
        default:
            return
        }
        pushSettings()
    }

    @objc private func removeConversation(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let target = conversations.first(where: { $0.id == id }) else { return }
        guard target.id != runningConversationId else { NSSound.beep(); return }
        store.delete(target)
        unread.remove(id)
        if target.id == current?.id { current = nil }
        reloadConversations()
        if current == nil {
            if let first = conversations.first { select(first) } else { showEmpty() }
        }
    }

    @objc private func revealLog(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let target = conversations.first(where: { $0.id == id }) else { return }
        let url = store.logURL(target)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(store.logsURL)
        }
    }

    @objc private func openWorktrees(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let target = conversations.first(where: { $0.id == id }) else { return }
        let folders = store.worktrees(target)
        if folders.isEmpty { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting(folders)
    }

    @objc private func openLogs() {
        NSWorkspace.shared.open(store.logsURL)
    }

    // MARK: 시간대

    private var timeOfDay: String {
        if let timeOverride { return timeOverride }
        let hour = Calendar.current.component(.hour, from: Date())
        return hour < 6 || hour >= 20 ? "밤" : hour < 11 ? "아침" : hour < 17 ? "낮" : "노을"
    }

    private func refreshTimeOfDay() {
        callPage("time", timeOfDay)
        applyTimeColors()
    }

    /// 밤에는 물결 위 아래 줄 글자를 밝게 바꾼다.
    private func applyTimeColors() {
        let color = timeOfDay == "밤" ? clay(0xFFF6E3) : clay(0x3F4A45)
        for button in [machineButton, folderButton, branchButton] {
            button.contentTintColor = color
            button.attributedTitle = NSAttributedString(string: button.title, attributes: [.font: roundedFont(11), .foregroundColor: color])
        }
    }

    // MARK: 입력칸, 모델, 아래 줄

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
        let busy = runningConversationId != nil
        let stop = busy && runningConversationId == current?.id
        isStop = stop
        sendButton.symbol = stop ? "stop.fill" : "arrow.up"
        sendButton.symbolSize = stop ? 14 : 17
        sendButton.fill = stop ? clay(0xF2B8B5) : clay(0xA5C77F)
        sendButton.rim = stop ? clay(0xD8928D) : clay(0x8DB266)
        sendButton.setAccessibilityLabel(stop ? "멈춤" : "보내기")
        updateSendEnabled()
        modelButton.label = pickerTitle()
        modelButton.toolTip = modelTooltip()
        updateFooter()
        updatePlaceholder()
    }

    private func updateSendEnabled() {
        let busyElsewhere = runningConversationId != nil && runningConversationId != current?.id
        let hasContent = !input.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty
        sendButton.isEnabled = isStop || (!busyElsewhere && hasContent)
        sendButton.needsDisplay = true
    }

    /// 실제로 쓰인 모델을 알면 그 이름, 모르면 고른 모델 이름에 "(요청)".
    private func modelDescription() -> String? {
        guard let conversation = current else { return nil }
        let list = models[conversation.engine] ?? []
        func label(_ id: String) -> String {
            list.first { $0.id == id }?.label ?? list.first { id.hasPrefix($0.id) }?.label ?? id
        }
        if let confirmed = conversation.confirmedModel { return "\(conversation.engine.displayName) \(label(confirmed))" }
        if let requested = modelChoice(engine: conversation.engine, id: conversation.model) {
            return "\(conversation.engine.displayName) \(requested.label) (요청)"
        }
        return conversation.engine.displayName
    }

    private func modelTooltip() -> String {
        guard let description = modelDescription() else { return "모델과 생각 수준 고르기" }
        return "이 대화의 모델: \(description)"
    }

    private func updateFooter() {
        // 대화 길이 고리
        var tip = "대화 길이: 이 대화가 쓰는 AI 기억 양. 한도에 가까워지면 앞부분이 요약(압축)돼요."
        ring.fraction = 0
        ring.warn = false
        if let used = current?.contextUsed {
            if let limit = current?.contextWindow, limit > 0 {
                let fraction = Double(used) / Double(limit)
                let percent = Int((fraction * 100).rounded())
                ring.fraction = CGFloat(fraction)
                ring.warn = percent >= 80
                tip = "대화 길이 \(percent)% (\(shortTokenCount(used)) / \(shortTokenCount(limit))). " + tip
            } else {
                tip = "대화 길이 \(shortTokenCount(used)). " + tip
            }
        } else {
            tip = "대화 길이 0%. " + tip
        }
        ring.toolTip = tip
        ring.setAccessibilityLabel(tip)
        ring.isHidden = AssistantPrefs.get("ring") == "half" && ring.fraction < 0.5

        // 이 맥, 작업 폴더, 브랜치
        machineButton.title = Host.current().localizedName ?? "이 맥"
        machineButton.toolTip = "이 맥에서 실행"
        let folders = current.map { store.worktrees($0) } ?? []
        if let first = folders.first {
            folderButton.title = first.lastPathComponent + (folders.count > 1 ? " 외 \(folders.count - 1)개" : "")
            folderButton.toolTip = "작업 폴더 열기\n" + folders.map(\.path).joined(separator: "\n")
        } else {
            folderButton.title = "레토 홈"
            folderButton.toolTip = "레토 홈 폴더 열기\n" + store.homeURL.path
        }
        if let branch = current?.branch, !folders.isEmpty {
            branchButton.title = branch
            branchButton.toolTip = "브랜치: \(branch)"
            branchButton.isHidden = false
        } else {
            branchButton.isHidden = true
        }
        applyTimeColors()
    }

    /// 아래 줄 폴더, 브랜치를 누르면 Finder 로 엶. 작업 폴더가 없으면 레토 홈.
    @objc private func openCurrentFolder() {
        let folders = current.map { store.worktrees($0) } ?? []
        if folders.isEmpty { NSWorkspace.shared.open(store.homeURL) }
        else { NSWorkspace.shared.activateFileViewerSelecting(folders) }
    }

    private var currentEngine: AssistantEngine { current?.engine ?? draftEngine }

    private func skills(for engine: AssistantEngine) -> [AssistantSkill] {
        if let cached = skillCache[engine] { return cached }
        let list = assistantSkillCatalog(engine: engine)
        skillCache[engine] = list
        return list
    }

    /// 입력칸 글이 / (Codex 는 $) 로 시작하면 스킬 목록을 띄운다. 넣기만 하고 보내지는 않는다.
    private func updateCompletion() {
        let trigger: Character = currentEngine == .claude ? "/" : "$"
        guard !input.hasMarkedText(), let query = assistantCompletionQuery(input.string, trigger: trigger) else {
            completion.hide()
            return
        }
        let matches = assistantFilterSkills(skills(for: currentEngine), query: query)
        if matches.isEmpty { completion.hide() } else { completion.show(matches) }
    }

    private func insertSkill(_ skill: AssistantSkill) {
        let trigger = currentEngine == .claude ? "/" : "$"
        input.string = "\(trigger)\(skill.name) "
        input.setSelectedRange(NSRange(location: (input.string as NSString).length, length: 0))
        completion.hide()
        saveDraft()
        inputChanged()
        window.makeFirstResponder(input)
    }

    private func buildModelMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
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
        return menu
    }

    @objc private func showModelMenu() {
        buildModelMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: modelButton.bounds.height + 4), in: modelButton)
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
        updateCompletion()
    }

    private func updatePlaceholder() {
        placeholder.isHidden = !input.string.isEmpty || input.hasMarkedText()
    }

    /// 입력칸은 글이 늘면 다섯 줄 남짓까지 자라고, 그 위로는 안에서 스크롤한다.
    private func updateInputHeight() {
        guard let manager = input.layoutManager, let container = input.textContainer else { return }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container).height + input.textContainerInset.height * 2
        let height = min(az(140), max(az(30), ceil(used)))
        if abs(inputHeight.constant - height) > 0.5 { inputHeight.constant = height }
    }

    private func inputChanged() {
        updatePlaceholder()
        updateInputHeight()
        updateSendEnabled()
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

    /// 보내기 전 첨부 칩: 살구색 종이, 파일 이름과 종류, "빼기".
    private func rebuildAttachRow() {
        attachRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, item) in pending.enumerated() {
            let chip = NSView()
            chip.wantsLayer = true
            chip.layer?.backgroundColor = clay(0xFFF9E9).cgColor
            chip.layer?.cornerRadius = az(14)
            chip.layer?.borderWidth = 1.5
            chip.layer?.borderColor = clay(0xEADBB8).cgColor
            let paper = NSView()
            paper.wantsLayer = true
            paper.layer?.backgroundColor = clay(0xF2B8B5).cgColor
            paper.layer?.cornerRadius = az(5)
            let name = NSTextField(labelWithString: item.name)
            name.font = roundedFont(11, weight: .semibold)
            name.textColor = assistantInk
            name.lineBreakMode = .byTruncatingMiddle
            name.widthAnchor.constraint(lessThanOrEqualToConstant: az(150)).isActive = true
            let ext = item.imageData != nil ? "PNG" : (item.file?.pathExtension.uppercased() ?? "")
            let kind = NSTextField(labelWithString: ext.isEmpty ? "파일" : "\(ext) 파일")
            kind.font = roundedFont(10)
            kind.textColor = clay(0x80624D)
            let text = NSStackView(views: [name, kind])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 0
            let remove = NSButton(title: "", target: self, action: #selector(removeAttachment(_:)))
            remove.isBordered = false
            remove.attributedTitle = NSAttributedString(string: "빼기", attributes: [
                .font: roundedFont(10), .foregroundColor: clay(0x6B5233), .underlineStyle: NSUnderlineStyle.single.rawValue,
            ])
            remove.tag = index
            remove.setAccessibilityLabel("\(item.name) 빼기")
            let row = NSStackView(views: [paper, text, remove])
            row.spacing = az(8)
            row.alignment = .centerY
            row.edgeInsets = NSEdgeInsets(top: az(6), left: az(8), bottom: az(6), right: az(10))
            row.translatesAutoresizingMaskIntoConstraints = false
            chip.addSubview(row)
            NSLayoutConstraint.activate([
                paper.widthAnchor.constraint(equalToConstant: az(20)),
                paper.heightAnchor.constraint(equalToConstant: az(24)),
                row.leadingAnchor.constraint(equalTo: chip.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: chip.trailingAnchor),
                row.topAnchor.constraint(equalTo: chip.topAnchor),
                row.bottomAnchor.constraint(equalTo: chip.bottomAnchor),
            ])
            attachRow.addArrangedSubview(chip)
        }
        attachRow.isHidden = pending.isEmpty
        updateSendEnabled()
    }

    @objc private func removeAttachment(_ sender: NSButton) {
        guard sender.tag < pending.count else { return }
        pending.remove(at: sender.tag)
        rebuildAttachRow()
    }

    // MARK: 입력

    func textDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextView) === input else { return }
        saveDraft()
        inputChanged()
        updateCompletion()
    }

    private var draftKey: String { draftKeyPrefix + (current?.id ?? "new") }

    private func saveDraft() {
        let text = input.string
        if text.isEmpty { UserDefaults.standard.removeObject(forKey: draftKey) }
        else { UserDefaults.standard.set(text, forKey: draftKey) }
    }

    private func restoreDraft() {
        input.string = UserDefaults.standard.string(forKey: draftKey) ?? ""
        inputChanged()
        updateCompletion()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === input else { return false }
        // 스킬 목록이 떠 있으면 위아래로 고르고, 엔터나 탭은 넣기만, Esc 는 닫기.
        if completion.isVisible, !textView.hasMarkedText() {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)): completion.move(-1); return true
            case #selector(NSResponder.moveDown(_:)): completion.move(1); return true
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                if let skill = completion.selected { insertSkill(skill) }
                return true
            case #selector(NSResponder.cancelOperation(_:)): completion.hide(); return true
            default: break
            }
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            // Esc 로 답 멈추기
            guard AssistantPrefs.on("escStops"), runningConversationId != nil, runningConversationId == current?.id else { return false }
            runner.stop()
            return true
        }
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        // 한글 조합 중 엔터는 조합을 끝내는 키라 보내지도 줄을 바꾸지도 않는다.
        if textView.hasMarkedText() { return false }
        // 보내기 키가 ⌘엔터면 엔터는 줄바꿈.
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true || AssistantPrefs.get("sendKey") == "cmd" {
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        send()
        return true
    }

    @objc private func sendOrStop() {
        if runningConversationId != nil, runningConversationId == current?.id { runner.stop() } else { send() }
    }

    private func notice(_ text: String, role: AssistantEntry.Role = .error, conversation: AssistantConversation) {
        appendEntry(AssistantEntry(at: Date().timeIntervalSince1970, role: role, text: text, engine: conversation.engine),
                    conversation: conversation)
    }

    /// 기록에 한 줄 남기고, 지금 보는 대화면 화면을 다시 그린다.
    private func appendEntry(_ entry: AssistantEntry, conversation: AssistantConversation) {
        store.append(entry, to: conversation)
        if conversation.id == current?.id { pushChat() }
    }

    /// 대답 고르기와 추천 질문. 입력칸에 쓰던 글과 첨부는 건드리지 않고 그 말만 보냄.
    private func sendQuick(_ text: String) {
        let draft = input.string
        let held = pending
        pending = []
        input.string = text
        send()
        input.string = draft
        pending = held
        rebuildAttachRow()
        inputChanged()
        saveDraft()
    }

    private func send() {
        let text = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pending.isEmpty else { return }
        guard runningConversationId == nil else {
            NSSound.beep()
            return
        }
        if AssistantPrefs.on("scrollOnSend") { callPage("bottom", true) }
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
        completion.hide()
        UserDefaults.standard.removeObject(forKey: draftKey)
        inputChanged()
        conversations = store.list()
        store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .user, text: message,
                                    engine: conversation.engine, attachments: attachments.isEmpty ? nil : attachments),
                     to: conversation)
        if failedAttachments > 0 {
            store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .notice,
                                        text: "첨부 \(failedAttachments)개를 복사하지 못해 빼고 보냈어요.", engine: conversation.engine),
                         to: conversation)
        }

        let engine = conversation.engine
        guard let executable = assistantExecutable(engine.executableName, searchPath: searchPath) else {
            store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .error,
                                        text: "이 맥에서 \(engine.executableName) 를 찾지 못했어요. 설치하고 로그인한 뒤 다시 보내 주세요.",
                                        engine: engine), to: conversation)
            pushList()
            pushChat()
            return
        }
        var apiKey: String?
        if AssistantSettings.auth(engine) == .apiKey {
            apiKey = AssistantKeychain.read(engine)
            if apiKey == nil {
                store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .error,
                                            text: "\(engine.displayName) API 키가 비어 있어요. 톱니바퀴의 \"연결 설정\"에서 넣거나 구독 로그인으로 바꿔 주세요.",
                                            engine: engine), to: conversation)
                pushList()
                pushChat()
                return
            }
        }

        runningConversationId = conversation.id
        liveText = ""
        liveState = "생각 중"
        pushList()
        pushChat()
        pushLive()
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
        // 샌드박스는 있는 폴더만 열어 주므로 이 대화의 작업 폴더 자리를 먼저 만든다.
        let worktreesPath = store.worktreesURL(conversation).path
        try? FileManager.default.createDirectory(atPath: worktreesPath, withIntermediateDirectories: true)
        let launch = assistantLaunch(engine: engine, prompt: prompt, sessionId: conversation.engineSessionId,
                                     repos: repos, store: store, instructions: instructions,
                                     model: conversation.model, effort: conversation.effort, attachments: attachments,
                                     worktreesPath: worktreesPath)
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

    /// 답이 끝났는데 보고 있지 않을 때. 설정에 따라 소리나 맥 알림.
    private func notifyFinished(_ conversationId: String) {
        switch AssistantPrefs.get("notify") {
        case "sound":
            NSSound(named: "Glass")?.play()
        case "banner":
            let content = UNMutableNotificationContent()
            content.title = "레토 답이 끝났어요"
            content.body = conversation(conversationId)?.title ?? "대화"
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "retto-\(conversationId)", content: content, trigger: nil))
        default:
            break
        }
    }

    private func finishRun(conversationId: String) {
        let wasCurrent = conversationId == current?.id
        if let fresh = store.list().first(where: { $0.id == conversationId }), wasCurrent { current = fresh }
        runningConversationId = nil
        // 써지던 조각이 남았으면(기록 사건 없이 끝남) 버리지 않고 남긴다.
        if !liveText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let conversation = conversation(conversationId) {
            store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .assistant, text: liveText,
                                        engine: conversation.engine), to: conversation)
        }
        liveText = ""
        liveState = "생각 중"
        if !wasCurrent || !window.isKeyWindow {
            unread.insert(conversationId)
            notifyFinished(conversationId)
        }
        conversations = store.list()
        pushList()
        if wasCurrent { pushChat() }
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

    private func setLiveState(_ state: String, conversationId: String) {
        guard liveState != state else { return }
        liveState = state
        if conversationId == current?.id { pushLive() }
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
            liveState = "답 쓰는 중"
            if isCurrent { pushLive() }
        case .text(let text):
            liveText = ""
            conversation.updatedAt = now
            update(conversation)
            appendEntry(AssistantEntry(at: now, role: .assistant, text: text, engine: conversation.engine),
                        conversation: conversation)
            if isCurrent { pushLive() }
        case .tool(let summary, let detail, let id):
            appendEntry(AssistantEntry(at: now, role: .tool, text: summary, engine: conversation.engine,
                                       detail: detail, toolId: id),
                        conversation: conversation)
            // Claude 는 도구를 시작할 때 알리고, Codex 는 끝난 뒤 알린다.
            setLiveState(conversation.engine == .claude ? assistantStatusLabel(summary) : "생각 중", conversationId: conversationId)
        case .toolOutput(let text, let id):
            appendEntry(AssistantEntry(at: now, role: .output, text: text, engine: conversation.engine, toolId: id),
                        conversation: conversation)
            setLiveState("생각 중", conversationId: conversationId)
        case .activity(let text):
            setLiveState(assistantStatusLabel(text), conversationId: conversationId)
        case .model(let id):
            guard conversation.confirmedModel != id else { return }
            conversation.confirmedModel = id
            update(conversation)
            if isCurrent { modelButton.toolTip = modelTooltip() }
        case .failure(let message):
            // 멈추거나 실패하면 써지던 조각은 기록에 남기고 끝낸다.
            if !liveText.isEmpty {
                let partial = liveText
                liveText = ""
                store.append(AssistantEntry(at: now, role: .assistant, text: partial, engine: conversation.engine),
                             to: conversation)
            }
            appendEntry(AssistantEntry(at: now, role: .error, text: message, engine: conversation.engine),
                        conversation: conversation)
        case .context(let used, let window):
            if let used { conversation.contextUsed = used }
            if let window { conversation.contextWindow = window }
            update(conversation)
            if isCurrent { updateFooter() }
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

    private func spin(until done: () -> Bool, timeout: TimeInterval) {
        let limit = Date().addingTimeInterval(timeout)
        while !done() && Date() < limit {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    func renderPreview(to path: String) -> Int32 {
        let arguments = CommandLine.arguments
        var size = NSSize(width: 760, height: 580)
        if let index = arguments.firstIndex(of: "--height"), index + 1 < arguments.count, let height = Double(arguments[index + 1]) {
            size.height = CGFloat(height)
        }
        // 화면 밖 위치가 실제 창 위치로 저장되지 않게 자동 저장을 끔.
        window.setFrameAutosaveName("")
        window.setContentSize(size)
        // 웹 화면은 보이는 창에서만 그려져서, 화면 밖 구석에 거의 투명하게 띄운다.
        window.alphaValue = 0.01
        window.setFrameOrigin(NSPoint(x: -size.width + 40, y: 0))
        window.orderFrontRegardless()
        contextLoaded = true
        owner = "rehyundesign"
        repos = [AssistantRepo(slug: "rehyundesign/retto", path: "/Users/luxia/Documents/retto"),
                 AssistantRepo(slug: "rehyundesign/claude-set", path: "/Users/luxia/Documents/git-rehyundesign")]
        models[.claude] = [AssistantModelChoice(id: "claude-opus-5-6", label: "Opus 5.6", efforts: ["low", "medium", "high"],
                                                defaultEffort: "medium", isDefault: true)]
        if let index = arguments.firstIndex(of: "--time"), index + 1 < arguments.count { timeOverride = arguments[index + 1] }
        if arguments.contains("--home") { showEmpty() }
        if arguments.contains("--attach") {
            pending = [PendingAttachment(file: URL(fileURLWithPath: "/tmp/회의록-1222.md"), imageData: nil, name: "회의록-1222.md")]
            rebuildAttachRow()
        }
        if arguments.contains("--slash") {
            skillCache[.claude] = [AssistantSkill(name: "luxia-writing", summary: "문체 규칙과 검사기. 넘기기 전에 AI 티를 찾아 고침"),
                                   AssistantSkill(name: "luxia-planning", summary: "목업 전 제품 기획서 작성과 보완"),
                                   AssistantSkill(name: "luxia-posting", summary: "LinkedIn 포스트와 댓글 작성")]
            input.string = "/lux"
            inputChanged()
            updateCompletion()
        }
        if let conversation = current, arguments.contains("--running") {
            runningConversationId = conversation.id
            liveState = "명령 실행 중"
            if arguments.contains("--typing") {
                liveState = "답 쓰는 중"
                liveText = "다음 회의록은 product-manager 레포의 meetings 폴더에서 찾을게요."
            }
        }
        updateChrome()
        applyTimeColors()
        spin(until: { pageReady }, timeout: 15)
        guard pageReady else { return 1 }
        if arguments.contains("--shut") {
            sideShut = true
            callPage("shut", true)
            dockLeading.constant = assistantSideShutWidth
        }
        if arguments.contains("--settings") {
            // 미리보기에는 발바닥 메뉴가 없어 같은 모양의 예시 항목을 넣음.
            if rettoSettingsItems == nil { rettoSettingsItems = { previewRettoSettingsItems() } }
            openSettings()
        }
        if arguments.contains("--unread"), let other = conversations.first(where: { $0.id != current?.id }) {
            unread.insert(other.id)
            pushList()
        }
        window.contentView?.layoutSubtreeIfNeeded()
        dockMoved()
        // 화면 밖 창에서는 웹 움직임이 멈춰 첫 장면(투명)에 걸린다. 미리보기는 움직임 없이 마지막 모습으로 찍는다.
        var styled = false
        web.evaluateJavaScript("""
            (()=>{const s=document.createElement('style');s.textContent='*,*:before{animation:none!important;transition:none!important}';document.head.append(s);return 1})()
            """) { _, _ in styled = true }
        spin(until: { styled }, timeout: 5)
        if runningConversationId != nil { pushLive() }
        // 글자가 다 써지고 들어오는 움직임이 끝날 때까지 기다린다.
        spin(until: { false }, timeout: arguments.contains("--typing") ? 4 : 1.6)
        var shot: NSImage?
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        web.takeSnapshot(with: configuration) { image, _ in shot = image }
        spin(until: { shot != nil }, timeout: 10)
        guard let shot, let content = window.contentView else { return 1 }
        let output = NSImage(size: content.bounds.size)
        output.lockFocus()
        shot.draw(in: web.frame)
        // 맥 부품(입력칸, 아래 줄, 스킬 목록)은 웹 화면 위에 따로 그려 합친다.
        for view in [dock, completion.view] where !view.isHidden {
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let piece = NSImage(size: view.bounds.size)
            piece.addRepresentation(bitmap)
            piece.draw(in: view.frame)
        }
        output.unlockFocus()
        window.orderOut(nil)
        guard let tiff = output.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try data.write(to: URL(fileURLWithPath: path)) } catch { return 1 }
        print(path)
        return 0
    }
}

/// 예시 대화로 창을 그려 PNG 로 남긴다. 실제 기록은 건드리지 않는다.
/// `--assistant-preview <png> [--home] [--running] [--typing] [--shut] [--unread] [--slash] [--attach] [--time 밤]`
func renderAssistantPreview(to path: String) -> Int32 {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("retto-assistant-preview-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AssistantStore(root: root)
    let now = Date().timeIntervalSince1970
    func older(_ title: String, engine: AssistantEngine, daysAgo: Double) {
        var item = store.create(engine: engine)
        item.title = title
        item.updatedAt = now - daysAgo * 86_400
        store.save(item)
    }
    older("주간 정리 초안", engine: .claude, daysAgo: 5)
    older("스킨 크기 버그 원인 찾기", engine: .codex, daysAgo: 4)
    older("README 첫 문장 다듬기", engine: .claude, daysAgo: 1)
    older("planning 지난주 결정 찾기", engine: .codex, daysAgo: 1.02)
    var conversation = store.create(engine: .claude)
    conversation.title = "retto 최근 PR 정리"
    conversation.engineSessionId = "preview"
    conversation.model = "claude-opus-5-6"
    conversation.effort = "medium"
    conversation.contextUsed = 24_300
    conversation.contextWindow = 200_000
    conversation.branch = "rehyundesign/etc"
    store.save(conversation)
    try? FileManager.default.createDirectory(at: store.worktreesURL(conversation).appendingPathComponent("retto"),
                                             withIntermediateDirectories: true)
    let running = CommandLine.arguments.contains("--running")
    var entries = [
        AssistantEntry(at: now - 120, role: .user, text: "retto 레포 최근 PR 두 개만 알려 주고, README에 대화 창 소개 한 줄 넣어 줘.", engine: .claude),
        AssistantEntry(at: now - 118, role: .tool, text: "명령 실행: gh pr list --repo rehyundesign/retto", engine: .claude,
                       detail: "gh pr list --repo rehyundesign/retto --limit 2", toolId: "t1"),
        AssistantEntry(at: now - 117, role: .output, text: "42  VS Code 작업 영역 창과 Orca 하위 폴더 세션 열기 수정\n40  release: 레토 0.12.2", engine: .claude, toolId: "t1"),
        AssistantEntry(at: now - 116, role: .tool, text: "파일 고치기: README.md", engine: .claude,
                       detail: "/Users/luxia/orca/workspaces/retto/README.md\n- 화면 구석에서 세션 상태를 보여 줌\n+ 화면 구석에서 세션 상태를 보여 줌\n+ 더블클릭하면 레토와 대화 창이 열림", toolId: "t2"),
        AssistantEntry(at: now - 110, role: .assistant, text: "최근 PR은 **#42**와 **#40**이에요.\n\n- #42: VS Code 작업 영역 창과 Orca 하위 폴더 세션 열기 수정\n- #40: 레토 0.12.2\n\n`README.md`에 한 줄 넣었어요. push는 직접 해 주세요.\n\n```bash\ngit -C ~/Documents/retto push\n```\n\n[[고르기: 좋아, 이어서 해 줘 | 다른 방법은 없어? | 오늘은 여기까지]]", engine: .claude),
    ]
    if running {
        entries.append(AssistantEntry(at: now - 30, role: .user, text: "다음엔 product-manager 레포 회의록도 같이 봐 줘", engine: .claude))
        entries.append(AssistantEntry(at: now - 28, role: .tool, text: "명령 실행: gh repo view rehyundesign/product-manager", engine: .claude, toolId: "t3"))
    }
    for entry in entries { store.append(entry, to: conversation) }
    conversation.confirmedModel = "claude-opus-5-6"
    store.save(conversation)
    let assistant = AssistantWindow(store: store)
    return assistant.renderPreview(to: path)
}

/// 설정 페이지 미리보기용. 발바닥 메뉴의 표시, 동작, Slack 과 같은 모양(동작은 없음).
private func previewRettoSettingsItems() -> [NSMenuItem] {
    func group(_ title: String, _ options: [String], on: Int, extra: [String] = [], extraOn: Int = -1) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        for (index, name) in options.enumerated() {
            let option = NSMenuItem(title: name, action: #selector(NSObject.description), keyEquivalent: "")
            option.state = index == on ? .on : .off
            menu.addItem(option)
        }
        if !extra.isEmpty {
            menu.addItem(.separator())
            for (index, name) in extra.enumerated() {
                let option = NSMenuItem(title: name, action: #selector(NSObject.description), keyEquivalent: "")
                option.state = index == extraOn ? .on : .off
                menu.addItem(option)
            }
        }
        item.submenu = menu
        return item
    }
    func leaf(_ title: String, on: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(NSObject.description), keyEquivalent: "")
        item.state = on ? .on : .off
        return item
    }
    let display = NSMenuItem(title: "표시", action: nil, keyEquivalent: "")
    let displayMenu = NSMenu(title: "표시")
    [leaf("레토 숨기기"), leaf("클릭 통과 켜기"),
     group("레토 크기", ["작게", "보통", "크게"], on: 1),
     group("스킨", ["클래식", "하나", "하울"], on: 0),
     group("서체", ["손글씨", "기본 서체"], on: 0, extra: ["글자 작게", "글자 보통", "글자 크게"], extraOn: 1),
     group("위치", ["오른쪽 아래", "왼쪽 아래", "오른쪽 위", "왼쪽 위"], on: 0)].forEach(displayMenu.addItem)
    display.submenu = displayMenu
    let behavior = NSMenuItem(title: "동작", action: nil, keyEquivalent: "")
    let behaviorMenu = NSMenu(title: "동작")
    [leaf("Claude 앱 안에서 세션 선택", on: true), leaf("로그인할 때 자동 실행", on: true)].forEach(behaviorMenu.addItem)
    behavior.submenu = behaviorMenu
    return [display, behavior, leaf("Slack 설정 (연결됨)…")]
}
