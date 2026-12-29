// 레토와 대화 창. 레토를 더블클릭하거나 발바닥 메뉴의 "레토와 대화"로 연다.
//
// 모양은 "레토의 숲" 시안을 따른다. 왼쪽 대화 목록과 대화 화면은 AssistantPage.swift 의 웹 화면이 그리고,
// 아래 입력칸(박음질 선 카드, 첨부, 모델 고르기, 보내기)과 그 밑 줄(대화 길이, 시간대, 연결 정보)은
// 맥 부품으로 그 위에 올린다. 한글 조합, 붙여넣기, 파일 끌어 놓기, 스킬 목록을 맥 입력칸 그대로 쓰려는 것.
// 다크 모드는 따로 없고, 대신 시각에 따라 아침, 낮, 노을, 밤 빛이 바뀐다.
// 실행과 기록은 AssistantCore.swift 가 맡는다.

import AppKit
import CryptoKit
import UniformTypeIdentifiers
import UserNotifications
import WebKit

/// 화면 배율. 시안 값은 1000pt 창 기준이라 보통 채팅 앱보다 커서 전체를 이 비율로 줄임.
/// 웹 화면은 pageZoom, 맥 부품은 az() 로 같은 비율을 씀. 글자는 따로 보통 맥 앱 크기(본문 13pt)로 맞춤.
let assistantScale: CGFloat = 0.75
private func az(_ value: CGFloat) -> CGFloat { value * assistantScale }

/// 대화 열 최대 폭. 시안의 .col, .dock 폭.
/// 왼쪽 목록 폭(펼침, 접음). 시안의 .side, .shut .side.
/// 왼쪽 목록 폭(펼침). 시안 px 를 배율로 줄임. 설정에 저장한 폭(180~300pt)을 씀.
private var assistantSideWidth: CGFloat { az(AssistantPrefs.sideWidth) }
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
        "textSize": "normal", "tasks": "off", "picks": "on", "ghost": "on", "typing": "on", "ring": "always",
        "notify": "off", "cleanup": "never", "timeOfDay": "auto", "access": "all", "memory": "on",
        "listGroup": "repo", "listSort": "recent", "listRows": "two", "listHide": "off",
    ]
    /// 키마다 고를 수 있는 값. 이 밖의 값은 저장하지 않음.
    static let choices: [String: Set<String>] = [
        "sendKey": ["enter", "cmd"], "escStops": ["on", "off"], "scrollOnSend": ["on", "off"], "timestamps": ["on", "off"],
        "width": ["narrow", "normal", "wide"], "textSize": ["small", "normal", "large"], "tasks": ["on", "off"],
        "picks": ["on", "off"], "ghost": ["on", "off"], "typing": ["on", "off"], "ring": ["always", "half"], "notify": ["off", "sound", "banner"],
        "cleanup": ["never", "30", "90"], "timeOfDay": ["auto", "아침", "낮", "노을", "밤"], "access": ["all", "edit", "plan", "read"],
        "memory": ["on", "off"], "listGroup": ["repo", "date", "status"], "listSort": ["recent", "need"],
        "listRows": ["one", "two"], "listHide": ["on", "off"],
    ]
    static func get(_ key: String) -> String {
        var value = assistantDefaults.string(forKey: "assistantPref.\(key)") ?? ""
        // 예전 저장값: 작업 줄은 open/closed 였음.
        if key == "tasks" { value = ["open": "on", "closed": "off"][value] ?? value }
        return choices[key]?.contains(value) == true ? value : defaults[key] ?? ""
    }
    static func set(_ key: String, _ value: String) {
        guard choices[key]?.contains(value) == true else { return }
        assistantDefaults.set(value, forKey: "assistantPref.\(key)")
    }
    static func on(_ key: String) -> Bool { get(key) == "on" }
    /// 왼쪽 목록 폭(시안 px). 240~400px, 배율 0.75 로 180~300pt.
    static var sideWidth: CGFloat {
        get { let v = assistantDefaults.double(forKey: "assistantPref.sideWidth"); return v > 0 ? min(400, max(240, CGFloat(v))) : 272 }
        set { assistantDefaults.set(Double(min(400, max(240, newValue))), forKey: "assistantPref.sideWidth") }
    }
    /// 내 지시문. AI 지시문 끝에 붙임. 4000자까지.
    static var instructions: String {
        get { assistantDefaults.string(forKey: "assistantPref.instructions") ?? "" }
        set { assistantDefaults.set(String(newValue.prefix(4000)), forKey: "assistantPref.instructions") }
    }
    /// 레포를 더 찾을 폴더(절대 경로).
    /// "레포 추가"로 직접 고른 레포 폴더.
    static var addedRepos: [String] {
        get { assistantDefaults.stringArray(forKey: "assistantPref.addedRepos") ?? [] }
        set { assistantDefaults.set(newValue, forKey: "assistantPref.addedRepos") }
    }

    static var repoRoots: [String] {
        get { assistantDefaults.stringArray(forKey: "assistantPref.repoRoots") ?? [] }
        set { assistantDefaults.set(newValue, forKey: "assistantPref.repoRoots") }
    }
    static func instructionOptions(mode: String) -> AssistantInstructionOptions {
        var options = AssistantInstructionOptions()
        options.readOnly = !assistantModeWrites(mode)
        options.plan = mode == "plan"
        options.allowAll = mode == "all"
        options.memory = on("memory")
        options.picks = on("picks") || on("ghost")
        options.custom = instructions
        return options
    }
    /// 대화 폭(시안 px). 입력 카드도 같은 폭을 씀.
    static var columnWidth: CGFloat { ["narrow": 560, "wide": 900][get("width")] ?? 700 }
}

/// 엔진별로 마지막에 고른 모델과 노력 수준. 새 대화가 이 값으로 시작한다.
private enum AssistantModelDefaults {
    static func model(_ engine: AssistantEngine) -> String? {
        assistantDefaults.string(forKey: "assistantModel.\(engine.rawValue)")
    }
    static func effort(_ engine: AssistantEngine) -> String? {
        assistantDefaults.string(forKey: "assistantEffort.\(engine.rawValue)")
    }
    static func set(model: String?, effort: String?, for engine: AssistantEngine) {
        assistantDefaults.set(model, forKey: "assistantModel.\(engine.rawValue)")
        assistantDefaults.set(effort, forKey: "assistantEffort.\(engine.rawValue)")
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
            // 좁은 창에서 단추가 줄면 이름 끝을 … 로 줄임.
            let room = bounds.width - az(16)
            if size.width > room {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (label as NSString).draw(with: NSRect(x: az(8), y: body.midY - size.height / 2, width: room, height: size.height),
                                         options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                         attributes: attributes.merging([.paragraphStyle: style]) { $1 })
                return
            }
            (label as NSString).draw(at: NSPoint(x: body.midX - size.width / 2, y: body.midY - size.height / 2),
                                     withAttributes: attributes)
        }
    }
}

/// 입력 카드. 목업처럼 위에서 아래로 옅어지는 크림색 판과 부드러운 그림자. 점선과 아래 두께는 뺌(2026-12-24 목업 기준).
final class AssistantComposerCard: NSView {
    private let body = CAGradientLayer()
    private let radius: CGFloat = 22
    var focused = false {
        didSet { paint() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        body.cornerRadius = radius
        // CSS linear-gradient(165deg, #FFFCF2 15%, #FFF4DD 100%) 와 같은 방향.
        body.startPoint = CGPoint(x: 0.43, y: 1)
        body.endPoint = CGPoint(x: 0.57, y: 0)
        body.locations = [0.15, 1]
        body.shadowColor = clay(0x44473F).cgColor
        body.shadowOpacity = 0.12
        body.shadowRadius = 7
        body.shadowOffset = CGSize(width: 0, height: -5)
        paint()
        layer?.addSublayer(body)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func paint() {
        body.colors = [clay(focused ? 0xFFFDF6 : 0xFFFCF2).cgColor, clay(0xFFF4DD).cgColor]
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.frame = bounds
        body.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        CATransaction.commit()
    }
}

/// 대화 길이 고리. Orca 입력칸의 원형 표시처럼 쓴 만큼 호를 채움.
final class AssistantRingView: NSView {
    var fraction: CGFloat = 0 { didSet { needsDisplay = true } }
    /// 누르면 사용량 보기.
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
    var warn = false { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 15, height: 15) }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        let track = NSBezierPath(ovalIn: rect)
        track.lineWidth = 2
        clay(0x78582D, 0.18).setStroke()
        track.stroke()
        guard fraction > 0 else { return }
        let arc = NSBezierPath()
        let center = NSPoint(x: rect.midX, y: rect.midY)
        arc.appendArc(withCenter: center, radius: rect.width / 2, startAngle: 90, endAngle: 90 - 360 * min(1, fraction), clockwise: true)
        arc.lineWidth = 2
        arc.lineCapStyle = .round
        (warn ? clay(0xE39C5B) : clay(0x7FA35A)).setStroke()
        arc.stroke()
    }
}

/// 사용량 요청에서 다른 주소로 넘기는 응답을 거절함.
final class AssistantNoRedirect: NSObject, URLSessionTaskDelegate {
    static let shared = AssistantNoRedirect()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// 자식이 없는 빈 자리는 누름을 아래(웹 화면)로 흘려보내는 판.
final class AssistantPassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view === self ? nil : view
    }
}

/// 레토 확인 창이 떠 있는 동안 입력칸 묶음을 어둡게 덮고 누르기를 막는 막. 웹 화면 쪽은 웹이 같은 색으로 덮음.
final class AssistantShadeView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 92 / 255, green: 68 / 255, blue: 42 / 255, alpha: 0.34).cgColor
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) {}
}

/// 제목 막대 대신 창을 끄는 띠. 창 맨 위 28pt.
final class AssistantDragStrip: NSView {
    /// 띠 아래에 깔린 화면의 단추와 탭 자리(창 기준). 그 자리는 클릭을 화면으로 넘김.
    var isHole: (NSPoint) -> Bool = { _ in false }
    /// 빈 곳 더블클릭: 창 숨기기.
    var onDoubleClick: (() -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point), hit === self else { return super.hitTest(point) }
        return isHole(convert(point, from: superview)) ? nil : hit
    }
    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2 else {
            window?.performDrag(with: event)
            return
        }
        onDoubleClick?()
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
        // 옆 보기의 웹 페이지(iframe)가 보낸 메시지는 버림. 레토 화면(주 틀)만 앱에 말할 수 있음.
        guard message.frameInfo.isMainFrame else { return }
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

    /// ⌘엔터는 메뉴 단축키보다 먼저 받음(입력칸에 포커스가 있을 때).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76,
           event.modifierFlags.contains(.command), !hasMarkedText(), let onCommandReturn, onCommandReturn() {
            return true
        }
        return super.performKeyEquivalent(with: event)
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

/// 답하는 중에 보낸 말. 지금 답이 끝나면 차례로 보냄.
private struct QueuedSend {
    let conversationId: String
    var text: String
    var items: [PendingAttachment]
    /// "지금 보내기"(⌘엔터)로 앞 답을 멈추고 바로 보낼 말. 대기 판에 넣지 않고 대화에 바로 보임.
    var now = false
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

    /// keeping 이 false 면 맨 위 줄을 고름(글자를 더 쳐서 순서가 바뀐 때).
    func show(_ skills: [AssistantSkill], keeping: Bool = true) {
        let keep = keeping ? selected?.name : nil
        items = skills
        // 설명 줄이 있으면 두 줄이 들어가는 높이. 파일 이름(@)만이면 한 줄 높이.
        table.rowHeight = skills.contains { !$0.summary.isEmpty } ? az(48) : az(36)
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
        if !skill.hint.isEmpty {
            let text = NSMutableAttributedString(string: skill.name, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium), .foregroundColor: assistantInk])
            text.append(NSAttributedString(string: "  " + skill.hint, attributes: [.font: roundedFont(10.5), .foregroundColor: clay(0x80624D)]))
            name.attributedStringValue = text
        }
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if skill.hint.isEmpty {
            name.font = .monospacedSystemFont(ofSize: 11.5, weight: .medium)
            name.textColor = assistantInk
        }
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

/// 입력 카드 위에 붙는 "대기 중" 판. Orca 처럼 답하는 중에 보낸 말이 여기 줄 섬.
/// 줄마다 글, 첨부 수, "지금 보내기". 올리면 손잡이(끌어서 순서 바꾸기), 편집, 빼기가 보임. 둘 이상이면 머리에 "모두 보내기".
final class AssistantQueuePanel: NSView {
    struct Item { let text: String; let files: Int }
    var onNow: ((Int) -> Void)?
    var onEdit: ((Int) -> Void)?
    var onRemove: ((Int) -> Void)?
    var onMove: ((Int, Int) -> Void)?
    var onSendAll: (() -> Void)?
    /// 머리 한 줄 아래 안내(멈춰 있음, 다른 대화가 끝나면 보냄 등). 비면 숨김.
    var note = ""
    private(set) var folded = false
    private let stack = NSStackView()
    private var rows: [AssistantQueueRow] = []
    private let mark = CALayer()
    private var dragFrom: Int?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = clay(0xFFF7E4).cgColor
        layer?.borderColor = clay(0xE4D3AC).cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 14
        layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        mark.backgroundColor = clay(0x7FA35C).cgColor
        mark.isHidden = true
        layer?.addSublayer(mark)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            // 아래쪽은 입력 카드 밑으로 들어가는 자리만큼 비움.
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("대기 중인 말")
    }

    required init?(coder: NSCoder) { nil }

    func show(_ items: [Item]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = []
        let title = NSButton(title: "", target: self, action: #selector(toggle))
        title.isBordered = false
        title.attributedTitle = NSAttributedString(string: "대기 중 \(items.count)", attributes: [
            .font: roundedFont(11.5, weight: .semibold), .foregroundColor: assistantInk])
        title.image = NSImage(systemSymbolName: folded ? "chevron.down" : "chevron.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        title.imagePosition = .imageTrailing
        title.contentTintColor = clay(0x75604B)
        title.toolTip = folded ? "펼치기" : "접기"
        title.setAccessibilityLabel("대기 중 \(items.count)개, " + (folded ? "펼치기" : "접기"))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        var head: [NSView] = [title, spacer]
        if items.count > 1 {
            head.append(Self.link("모두 보내기", symbol: "paperplane", target: self, action: #selector(sendAll),
                                  tip: "지금 답을 멈추고 대기 중인 말을 한 번에 보내기"))
        }
        let header = NSStackView(views: head)
        header.alignment = .centerY
        header.heightAnchor.constraint(equalToConstant: 26).isActive = true
        stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        if !note.isEmpty {
            let line = NSTextField(labelWithString: note)
            line.font = roundedFont(10.5)
            line.textColor = clay(0x75604B)
            line.lineBreakMode = .byTruncatingTail
            stack.addArrangedSubview(line)
        }
        guard !folded else { return }
        for (index, item) in items.enumerated() {
            let row = AssistantQueueRow(index: index, item: item)
            row.onNow = { [weak self] in self?.onNow?($0) }
            row.onEdit = { [weak self] in self?.onEdit?($0) }
            row.onRemove = { [weak self] in self?.onRemove?($0) }
            row.onDrag = { [weak self] index, event, phase in self?.drag(index, event, phase) }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            rows.append(row)
        }
    }

    @objc private func toggle() { folded.toggle(); onToggle?() }
    var onToggle: (() -> Void)?
    @objc private func sendAll() { onSendAll?() }

    /// 손잡이를 끌면 놓을 자리에 초록 줄을 보이고, 놓으면 순서를 바꿈.
    private func drag(_ index: Int, _ event: NSEvent, _ phase: Int) {
        let y = convert(event.locationInWindow, from: nil).y
        let target = rows.enumerated().map { ($0.offset, $0.element.frame) }.reduce(rows.count) { found, pair in
            let frame = stack.convert(pair.1, to: self)
            return y > frame.midY && pair.0 < found ? pair.0 : found
        }
        switch phase {
        case 0:
            dragFrom = index
            rows[index].alphaValue = 0.55
        case 1:
            let edge = target < rows.count ? stack.convert(rows[target].frame, to: self).maxY : stack.convert(rows[rows.count - 1].frame, to: self).minY
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mark.frame = CGRect(x: 12, y: edge - 1, width: bounds.width - 24, height: 2)
            mark.isHidden = false
            CATransaction.commit()
        default:
            mark.isHidden = true
            rows.forEach { $0.alphaValue = 1 }
            guard let from = dragFrom else { return }
            dragFrom = nil
            let to = target > from ? target - 1 : target
            if to != from { onMove?(from, to) }
        }
    }

    static func link(_ title: String, symbol: String, target: AnyObject, action: Selector, tip: String) -> NSButton {
        let button = NSButton(title: "", target: target, action: action)
        button.isBordered = false
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: roundedFont(11, weight: .semibold), .foregroundColor: clay(0x6B5233)])
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.imagePosition = .imageLeading
        button.contentTintColor = clay(0x6B5233)
        button.toolTip = tip
        button.setAccessibilityLabel(title)
        return button
    }
}

/// "대기 중" 판의 한 줄.
final class AssistantQueueRow: NSView {
    var onNow: ((Int) -> Void)?
    var onEdit: ((Int) -> Void)?
    var onRemove: ((Int) -> Void)?
    var onDrag: ((Int, NSEvent, Int) -> Void)?
    let index: Int
    private let handle = AssistantQueueHandle()
    private let edit = NSButton()
    private let remove = NSButton()
    private var area: NSTrackingArea?

    init(index: Int, item: AssistantQueuePanel.Item) {
        self.index = index
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        handle.onDrag = { [weak self] event, phase in
            guard let self else { return }
            self.onDrag?(self.index, event, phase)
        }
        handle.toolTip = "끌어서 순서 바꾸기"
        let text = NSTextField(labelWithString: item.text.isEmpty ? "첨부한 파일을 봐 줘." : item.text.replacingOccurrences(of: "\n", with: " "))
        text.font = roundedFont(12)
        text.textColor = assistantInk
        text.lineBreakMode = .byTruncatingTail
        text.toolTip = item.text
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        var views: [NSView] = [handle, text]
        if item.files > 0 {
            let files = NSButton(title: "\(item.files)", image: NSImage(systemSymbolName: "photo", accessibilityDescription: "첨부")!
                .withSymbolConfiguration(.init(pointSize: 10, weight: .regular))!, target: nil, action: nil)
            files.isBordered = false
            files.isEnabled = false
            files.font = roundedFont(11)
            files.imagePosition = .imageLeading
            files.toolTip = "첨부 \(item.files)개"
            views.append(files)
        }
        for (button, symbol, tip, action) in [(edit, "pencil", "메시지 편집", #selector(editTapped)), (remove, "trash", "빼기", #selector(removeTapped))] {
            button.isBordered = false
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            button.contentTintColor = clay(0x6B5233)
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
            button.target = self
            button.action = action
            button.alphaValue = 0
            button.widthAnchor.constraint(equalToConstant: 22).isActive = true
            views.append(button)
        }
        views.append(AssistantQueuePanel.link("지금 보내기", symbol: "arrow.turn.down.right", target: self, action: #selector(nowTapped),
                                              tip: "지금 답을 멈추고 이 말을 바로 보내기"))
        let row = NSStackView(views: views)
        row.spacing = 7
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let next = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(next)
        area = next
    }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    private func hover(_ on: Bool) {
        edit.alphaValue = on ? 1 : 0
        remove.alphaValue = on ? 1 : 0
        handle.hovering = on
        layer?.backgroundColor = on ? clay(0xF6EBCF).cgColor : nil
    }

    @objc private func nowTapped() { onNow?(index) }
    @objc private func editTapped() { onEdit?(index) }
    @objc private func removeTapped() { onRemove?(index) }
}

/// 줄 앞 아이콘. 평소엔 대기 표시, 올리면 손잡이가 되어 끌 수 있음.
final class AssistantQueueHandle: NSView {
    var onDrag: ((NSEvent, Int) -> Void)?
    var hovering = false { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 16, height: 16) }
    override func draw(_ dirtyRect: NSRect) {
        let name = hovering ? "line.3.horizontal" : "text.line.last.and.arrowtriangle.forward"
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular)) else { return }
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            clay(0x75604B).set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: NSRect(x: (bounds.width - image.size.width) / 2, y: (bounds.height - image.size.height) / 2,
                               width: image.size.width, height: image.size.height))
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: hovering ? .openHand : .arrow) }
    override func mouseDown(with event: NSEvent) { onDrag?(event, 0) }
    override func mouseDragged(with event: NSEvent) { NSCursor.closedHand.set(); onDrag?(event, 1) }
    override func mouseUp(with event: NSEvent) { onDrag?(event, 2) }
}

/// 대화 하나에서 돌고 있는 답. 대화마다 따로 있어 여러 대화가 동시에 답함.
final class AssistantActiveRun {
    let runner = AssistantRunner()
    /// 써지는 중인 답과 이름표에 쓸 진행 상태.
    var text = ""
    var state = "생각 중"
    /// 허락을 기다리는 카드.
    var ask: AssistantAsk?
    var broker: AssistantAskBroker?
    /// 사람이 멈췄는지, 멈춘 뒤에도 이어서 보낼 말을 붙잡지 않을지("지금 보내기").
    var stoppedByUser = false
    var keepQueue = false
    /// Claude 가 허용 목록 밖의 일을 하기 전에 물은 것(요청 id, 도구, 입력 JSON, 설명). 앞에서부터 하나씩 카드로 보임.
    var permissions: [(id: String, tool: String, input: String, summary: String)] = []
    /// 입력칸에 쓴 말을 지금 질문의 답으로 볼지. 질문이 하나이고, 뜰 때 쓰던 글이 없었을 때만.
    var answersHere = false
}

// MARK: - 창

final class AssistantWindow: NSObject, NSMenuItemValidation, NSWindowDelegate, NSTextViewDelegate, WKNavigationDelegate {
    private let store: AssistantStore
    private let window: NSWindow
    private let web: AssistantWebView
    private let proxy = AssistantMessageProxy()
    private var pageReady = false

    // 입력칸과 그 아래 줄(맥 부품)
    private let dock = AssistantPassthroughView()
    private var dockLeading: NSLayoutConstraint!
    /// 옆 보기가 열리면 입력 카드 오른쪽 끝을 옆 보기 왼쪽에 맞춤.
    private var dockTrailing: NSLayoutConstraint!
    /// 옆 보기를 여는 동안 좁은 창이라 목록을 접었는지.
    private var paneFolded = false
    /// 옆 보기가 대화를 덮는 모드인지(입력 카드 숨김).
    private var paneCovers = false
    /// 옆 보기가 열려 있었는지. 처음 열 때만 좁은 창 목록을 접음.
    private var paneWasOpen = false
    /// 옆 보기에서 고치고 저장 안 한 파일(웹이 알려 줌).
    private var dirtyFiles: Set<String> = []
    /// 창을 닫으려다 "모두 저장"을 고른 상태. 저장이 끝나 dirtyFiles 가 비면 닫음.
    private var closeAfterSave = false
    private let askShade = AssistantShadeView()
    private lazy var toolbox: AssistantToolbox = {
        let box = AssistantToolbox(searchPath: searchPath)
        box.send = { [weak self] name, payload in self?.callPage(name, payload) }
        // 레포 목록을 읽기 전에도 작업 폴더 자리는 고정 확인을 거치게 함(그동안은 거절).
        box.trust(worktrees: store.worktreesURL.path, gitDirs: repos.compactMap(\.gitDir))
        return box
    }()
    private var closeAsking = false
    private var quitProbing = false
    private var forkWaiting = false
    private var quitAsking = false
    /// 화면에 확인 창이 떠 있음. 떠 있는 동안 메뉴 단축키를 막음.
    private var dialogOpen = false
    private var isAsking: Bool { dialogOpen || !askHandlers.isEmpty }
    private var usageSeq = 0
    private lazy var usagePanel: AssistantUsagePanel = {
        let panel = AssistantUsagePanel(scale: assistantScale)
        panel.onDashboard = { [weak self] in self?.openRelayDashboard() }
        return panel
    }()
    /// 작업 줄 id 와 이름. 결과가 오면 어떤 파일을 고쳤는지 알려고 둠.
    private var toolLabels: [String: String] = [:]
    /// 레토 모양 확인 창에서 답을 기다리는 곳.
    private var askHandlers: [String: (Int, [String: Any]) -> Void] = [:]
    private let card = AssistantComposerCard()
    private let input = AssistantInputView()
    private var inputHeight: NSLayoutConstraint!
    private let placeholder = NSTextField(labelWithString: "무엇이든 물어보세요")
    private let attachRow = NSStackView()
    private let attachButton = AssistantToyButton()
    /// 맥의 받아쓰기를 켬. 소리는 맥이 듣고 글자만 입력칸에 들어와 레토는 마이크 권한을 받지 않음. 검사는 이 자리를 바꿔 마이크를 켜지 않음.
    fileprivate var beginDictation: () -> Void = { NSApp.sendAction(Selector(("startDictation:")), to: NSApp, from: nil) }
    private let modelButton = AssistantToyButton()
    /// 이 대화의 작업 방식: 바로 하기, 계획 먼저, 읽기만.
    private let modeButton = AssistantToyButton()
    /// 새 대화에서 고른 작업 방식. 보내면 대화로 옮김.
    private var draftMode: String?
    /// 옆 보기의 웹 화면.
    fileprivate lazy var browser: AssistantBrowser = {
        let browser = AssistantBrowser()
        browser.send = { [weak self] name, payload in self?.callPage(name, payload) }
        browser.onPick = { [weak self] id, element, image in self?.picked(id, element, image) }
        return browser
    }()
    /// 작업 폴더마다 마지막으로 읽은 PR.
    private var pulls: [String: (pull: AssistantPullRequest, slug: String)] = [:]
    private var pullsAt: [String: (at: Date, payload: [String: Any])] = [:]
    /// 파일을 되돌리는 중인 대화. 끝날 때까지 그 대화에 말을 보내지 않음.
    private var restoring: Set<String> = []
    private let sendButton = AssistantToyButton()
    /// 답하는 중에 글을 쓰면 보내기 옆에 생기는 작은 멈춤 버튼.
    private let haltButton = AssistantToyButton()
    /// 입력 카드 안 위쪽 "이어서 보낼 말" 목록.
    private let queueBox = NSStackView()
    private let queuePanel = AssistantQueuePanel()
    private var queueShown: String?
    private var dockTopToCard: NSLayoutConstraint!
    private var dockTopToPanel: NSLayoutConstraint!
    private var isStop = false
    private let ring = AssistantRingView()
    /// 입력 카드 아래 줄: 작업 폴더, 브랜치.
    private let folderButton = NSButton()
    private let branchButton = NSButton()
    private let dragStrip = AssistantDragStrip()
    /// 창 끌기 띠가 클릭을 화면으로 넘길 자리. 화면이 "holes" 로 알려 줌.
    private var barHoles: [NSRect] = []

    private func hideChatWindow() {
        usagePanel.close()
        // 숨긴 사이 카톡 방이 열려 있어 읽음이 되지 않게 함. 다시 나올 때는 목록부터.
        callPage("kakaoInfo", ["op": "shut"])
        window.orderOut(nil)
    }
    /// / 나 $ 로 스킬을 부를 때 뜨는 목록.
    private let completion = AssistantCompletionList()
    private var skillCache: [AssistantEngine: [AssistantSkill]] = [:]
    /// 목록을 마지막으로 새로 읽은 때. 새로 만든 스킬이 레토를 다시 켜지 않아도 보이게 가끔 다시 읽음.
    private var skillReadAt: [AssistantEngine: Date] = [:]
    /// claude 가 알려 준 목록이 있으면 폴더 목록보다 먼저 씀.
    private var skillLive = false, skillAsking = false
    /// 자체 시험과 미리보기에서는 claude 를 켜지 않음.
    private let asksSkills = !CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") }
    private var skillRange: NSRange?
    private var skillQuery: String?

    /// 발바닥 메뉴의 레토 설정(표시, 동작, Slack) 원본 항목. 설정 페이지가 그대로 그리고, 누르면 같은 동작을 부름.
    /// AppDelegate 가 채움. 메뉴에 넣지 않고 읽기와 sendAction 에만 씀.
    var rettoSettingsItems: (() -> [NSMenuItem])?
    private var settingsOpen = false
    /// "작업 모아보기" 목록이 대화 화면을 덮고 있는지. 열려 있으면 입력 카드를 숨김.
    private var tasksOpen = false
    private var tasks: [AssistantTask] = []
    private var taskDeck = AssistantTaskDeck()
    private var repoFaces = AssistantRepoFaces()
    /// 정리함과 고정.
    private var taskShelf = AssistantTaskShelf()
    /// 목록에서 "가기"를 누른 작업의 ID. AppDelegate 가 그 세션을 엶.
    var onOpenTask: ((String) -> Void)?
    private var queue: [QueuedSend] = []
    /// 멈춤이나 오류로 끝나 대기열을 붙잡아 둔 대화. "지금 보내기"를 눌러야 이어서 보냄.
    private var held: Set<String> = []
    /// "지금 보내기"로 멈춘 때는 대기열을 붙잡지 않음.
    /// 목록 줄에 보일 정보. 기록 파일을 읽어 만드니 대화가 바뀔 때만 다시 만듦.
    private var rowInfo: [String: (failed: Bool, files: Int)] = [:]
    /// 직접 멈춘 대화. 빨간 오류 표시를 하지 않음.
    private var userStopped: Set<String> = []
    /// 오류로 끝난 걸 열어 본 대화. "확인 필요"에서 빠짐(빨간 표시는 다시 보낼 때까지 남음).
    private var seenFail: Set<String> = []
    private var flagsMonitor: Any?
    /// 팻말에서 고른 레포. nil 이면 전체, "" 이면 레포 없는 대화.
    private var listScope: String? = assistantDefaults.string(forKey: "assistantPref.listScope")
    private var cardMaxWidth: NSLayoutConstraint!

    private var conversations: [AssistantConversation] = []
    private var current: AssistantConversation?
    /// 대화마다 돌고 있는 답. 한꺼번에 maxRuns 개까지.
    private var runs: [String: AssistantActiveRun] = [:]
    private static let maxRuns = 4
    private func isRunning(_ id: String?) -> Bool { id.map { runs[$0] != nil } ?? false }
    /// 그 작업 폴더를 쓰는 대화 하나(주인을 지웠어도 남은 대화로 찾음).
    private func workspaceMember(_ key: String) -> AssistantConversation? {
        conversations.first { $0.id == key } ?? conversations.first { $0.workspaceKey == key }
    }

    /// 새 대화(아직 보내기 전)를 만들 때 고른 레포, 시작 브랜치, 작업 폴더를 넣고 비움.
    private func createDraftConversation() -> AssistantConversation {
        var conversation = store.create(engine: draftEngine)
        conversation.model = AssistantModelDefaults.model(draftEngine)
        conversation.effort = AssistantModelDefaults.effort(draftEngine)
        conversation.repoPath = draftRepoPath
        conversation.baseRef = draftBaseRef
        conversation.mode = draftMode ?? AssistantPrefs.get("access")
        draftMode = nil
        // 이미 있는 작업 폴더에서 연 새 대화: 그 폴더, 브랜치, 레포를 함께 씀.
        if let key = draftWorkspace, let member = workspaceMember(key) {
            conversation.workspace = key
            conversation.branch = member.branch
            conversation.repoPath = member.repoPath
            conversation.baseRef = member.baseRef
        }
        // 새 대화 화면에서 열어 둔 터미널과 탭을 이 대화의 작업 폴더 것으로 옮김. 이미 있는 브랜치에서 열었으면 열쇠가 같아 그대로. 메모는 대화 것.
        let old = draftWorkspace ?? "new", key = conversation.workspaceKey
        if old != key { toolbox.rekey(from: old, to: key) }
        callPage("toolRekey", ["from": old, "to": key, "id": conversation.id])
        draftRepoPath = nil
        draftBaseRef = nil
        draftWorkspace = nil
        return conversation
    }

    /// 같은 작업 폴더를 쓰는 다른 대화가 답하는 중이거나 파일을 되돌리는 중인지. 파일 되돌리기 전에만 봄(되돌리기가 다른 대화의 변경을 덮지 않게).
    /// 답 시작은 막지 않음. 시작은 workspaceRestoring 을 봄.
    private func workspaceBusy(_ id: String) -> Bool {
        guard let key = conversations.first(where: { $0.id == id })?.workspaceKey ?? (current?.id == id ? current?.workspaceKey : nil) else { return false }
        return runs.keys.contains { other in other != id && conversations.first { $0.id == other }?.workspaceKey == key }
            || restoring.contains { other in conversations.first { $0.id == other }?.workspaceKey == key }
    }
    /// 같은 작업 폴더에서 파일을 되돌리는 중인지. 그때만 새 답을 미룸.
    /// 같은 작업 폴더의 다른 대화가 답하는 중이어도 대화마다 따로 돌림(Orca 처럼). 파일 되돌리기만 그 대화들이 끝난 뒤에 함.
    private func workspaceRestoring(_ id: String) -> Bool {
        guard let key = conversations.first(where: { $0.id == id })?.workspaceKey ?? (current?.id == id ? current?.workspaceKey : nil) else { return false }
        return restoring.contains { other in conversations.first { $0.id == other }?.workspaceKey == key }
    }
    private var currentRun: AssistantActiveRun? { current.flatMap { runs[$0.id] } }
    /// 답을 만들고 있는 대화가 하나라도 있는지. ⌘Q 가 묻기 전에 봄.
    private var isAnswering: Bool { !runs.isEmpty }
    /// 보고 있지 않을 때 답이 끝난 대화. 목록에 살구색 점.
    private var unread: Set<String> = []
    /// 대화마다 "계속 허용"한 범위. 레토를 끄면 없어진다.
    private var askAlways: [String: Set<String>] = [:]
    private var sideShut = false
    /// 시간대를 손으로 바꿨으면 그 값. 비면 지금 시각을 따른다.
    private var timeOverride: String?
    private var timeTimer: Timer?
    private var thumbCache: [String: String] = [:]
    private var pending: [PendingAttachment] = []
    /// 보내지 않은 글. 창을 닫거나 대화를 옮겨도 남는다.
    private let draftKeyPrefix = "assistantDraft."
    private var owner = ""
    private var repos: [AssistantRepo] = [] {
        didSet { toolbox.trust(worktrees: store.worktreesURL.path, gitDirs: repos.compactMap(\.gitDir)) }
    }
    private var contextLoaded = false
    private var contextFailed = false
    /// 빈 입력칸에 흐리게 보이는 다음 말. Tab 으로 채운다. 비면 기본 안내글.
    private var suggestion: String?
    private var contextWaiters: [() -> Void] = []
    private var models: [AssistantEngine: [AssistantModelChoice]] = [
        .claude: assistantFallbackModels(.claude), .codex: assistantFallbackModels(.codex),
    ]
    private var modelsLoaded = false
    /// 새 대화(아직 보내기 전)의 엔진, 모델, 노력 수준.
    private var draftEngine = AssistantSettings.defaultEngine
    /// 새 대화에서 고른 레포와 시작 브랜치. 보내면 대화로 옮기고 자동으로 돌아간다.
    private var draftRepoPath: String?
    private var draftBaseRef: String?
    /// 새 대화를 이미 있는 작업 폴더(주인 대화 id)에서 열 때. 보내면 그 폴더와 브랜치를 함께 씀.
    private var draftWorkspace: String?
    /// 아래 줄에 보일 레포별 기본 브랜치 이름.
    private var defaultBranchCache: [String: String] = [:]
    private var searchPath = assistantSearchPath(inherited: ProcessInfo.processInfo.environment["PATH"])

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
        store.sweepClips()
    }

    // MARK: 열기

    /// 레토 대화에서 시작한 AI 세션이면 그 대화를 열고 true. Pet 에서 세션을 누를 때 다른 앱 대신 여기로 옴.
    func openSession(sessionId: String?, cwd: String?) -> Bool {
        let fromHere = cwd.map { $0 == store.root.path || $0.hasPrefix(store.root.path + "/") } ?? false
        let id = sessionId?.split(separator: ":").last.map(String.init) ?? sessionId
        let match = store.list().first { conversation in
            guard let session = conversation.engineSessionId, !session.isEmpty, let id, !id.isEmpty else { return false }
            return session == id || session == sessionId || id.hasSuffix(session) || session.hasSuffix(id)
        }
        guard match != nil || fromHere else { return false }
        if !window.isVisible { show() }
        if let match {
            // 목록이 다른 레포로 좁혀져 있으면 전체로 돌려 연 대화가 보이게 함.
            if listScope != nil { scopeAll() }
            select(match)
        }
        return true
    }

    func show() {
        cleanupOldConversations()
        if flagsMonitor == nil {
            dropLeftFresh()
            // ⌘ 를 누르고 있으면 목록 줄에 번호(⌘1~⌘9) 표시.
            flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                self.callPage("nums", event.modifierFlags.contains(.command))
                return event
            }
        }
        installEditMenuIfNeeded()
        followLastUsedScreen()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // 설정이 열려 있으면 숨은 입력칸에 글이 들어가지 않게 입력칸에 포커스를 주지 않음.
        if !settingsOpen && !tasksOpen { window.makeFirstResponder(input) }
        loadContext()
        loadModels()
        refreshTimeOfDay()
        timeTimer?.invalidate()
        watchKakaoNews()
        timeTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refreshTimeOfDay() }
    }

    /// 대화 창은 늘 레토나 메뉴를 눌러서 엶. 누른(마우스가 있는) 모니터의 지금 보는 데스크탑에서 엶. 떠나는 모니터의 자리는 적어 뒀다가 다시 씀.
    /// 자동 저장은 마지막 자리 하나만 기억해, 다른 모니터에서 레토를 눌러도 늘 그 자리에 떴음(2026-12-29).
    private func followLastUsedScreen() {
        // 자체 시험과 미리보기 창은 화면 밖 자리를 지켜야 해서 옮기지 않음.
        guard !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }),
              !window.styleMask.contains(.fullScreen) else { return }
        // 여는 동안만 켬. 계속 켜 두면 확인 창이 뜰 때도 창이 데스크탑을 옮겨 다님.
        window.collectionBehavior.insert(.moveToActiveSpace)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.window.collectionBehavior.remove(.moveToActiveSpace)
        }
        let mouse = NSEvent.mouseLocation
        guard let target = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return }
        // 숨긴 창은 window.screen 이 비어 있을 수 있어 가장 많이 겹친 화면을 직접 찾음.
        func overlap(_ screen: NSScreen) -> CGFloat {
            let shared = screen.frame.intersection(window.frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        let current = NSScreen.screens.max { overlap($0) < overlap($1) }.flatMap { overlap($0) > 0 ? $0 : nil }
        guard current != target else { return }
        func key(_ screen: NSScreen) -> String? {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
            return CFUUIDCreateString(nil, id) as String
        }
        let store = UserDefaults.standard, name = "RettoAssistantWindow.byScreen"
        var frames = store.dictionary(forKey: name) as? [String: String] ?? [:]
        if let current, let id = key(current) { frames[id] = NSStringFromRect(window.frame) }
        store.set(frames, forKey: name)
        let saved = key(target).flatMap { frames[$0] }.map(NSRectFromString)
        window.setFrame(chatFrame(window.frame, from: current?.visibleFrame, to: target.visibleFrame, saved: saved), display: false)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard dirtyFiles.isEmpty else { askBeforeClose(); return false }
        return true
    }

    /// 앱을 끌 때 터미널에서 돌던 명령을 바로 끔(개발 서버가 남지 않게).
    /// 앱을 끌 때 터미널 명령과 돌고 있는 답을 모두 멈춤.
    func killTools() {
        kakao.leaveNow()
        toolbox.killAll()
        runs.values.forEach { $0.runner.stop() }
    }

    func windowWillClose(_ notification: Notification) {
        // 다음에 열 때 목록이 아니라 대화부터 보이게 함.
        closeTasks()
        kakao.leave()
        callPage("kakaoInfo", ["op": "shut"])
        kakaoNewsTimer?.invalidate()
        kakaoNewsTimer = nil
        usagePanel.close()
        timeTimer?.invalidate()
        timeTimer = nil
    }

    func windowWillMiniaturize(_ notification: Notification) {
        usagePanel.close()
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
        let settingsItem = appMenu.addItem(withTitle: "설정…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        appItem.submenu = appMenu
        main.addItem(appItem)
        let talkItem = NSMenuItem()
        let talk = NSMenu(title: "대화")
        let find = talk.addItem(withTitle: "대화 찾기", action: #selector(findConversation), keyEquivalent: "k")
        find.target = self
        let fold = talk.addItem(withTitle: "대화 목록 접기, 펴기", action: #selector(foldFromMenu), keyEquivalent: "b")
        fold.target = self
        let needs = talk.addItem(withTitle: "확인 필요한 다음 대화", action: #selector(nextNeedsAttention), keyEquivalent: "U")
        needs.keyEquivalentModifierMask = [.command, .shift]
        needs.target = self
        let previous = talk.addItem(withTitle: "이전 대화", action: #selector(previousConversation), keyEquivalent: "[")
        previous.target = self
        let next = talk.addItem(withTitle: "다음 대화", action: #selector(nextConversation), keyEquivalent: "]")
        next.target = self
        talk.addItem(.separator())
        for number in 1...9 {
            let item = talk.addItem(withTitle: "\(number)번째 대화", action: #selector(selectNumbered(_:)), keyEquivalent: "\(number)")
            item.target = self
            item.tag = number
        }
        talkItem.submenu = talk
        main.addItem(talkItem)
        // 작업: 옆 보기 도구 탭과 파일 빨리 열기. 입력칸에 글자가 있어도 메뉴 단축키라 먹힘.
        let workItem = NSMenuItem()
        let work = NSMenu(title: "작업")
        for (title, key, mods, tool) in [("파일 목록", "e", [NSEvent.ModifierFlags.command, .shift], "files"),
                                         ("파일 빨리 열기", "p", .command, "quick"),
                                         ("파일 안 글 찾기", "f", [.command, .shift], "find"),
                                         ("터미널", "`", .control, "term"),
                                         ("바뀐 파일과 커밋", "g", [.command, .shift], "git")] as [(String, String, NSEvent.ModifierFlags, String)] {
            let item = work.addItem(withTitle: title, action: #selector(openTool(_:)),
                                    keyEquivalent: mods.contains(.shift) ? key.uppercased() : key)
            item.keyEquivalentModifierMask = mods
            item.representedObject = tool
            item.target = self
        }
        work.addItem(.separator())
        let findIn = work.addItem(withTitle: "찾기 (대화나 옆 보기)", action: #selector(findInChat), keyEquivalent: "f")
        findIn.target = self
        let copyAll = work.addItem(withTitle: "이 대화를 마크다운으로 복사", action: #selector(copyCurrentMarkdown), keyEquivalent: "")
        copyAll.target = self
        workItem.submenu = work
        main.addItem(workItem)
        let tabs = assistantShortcutMenu("탭", assistantTabShortcuts, target: self, action: #selector(runShortcut(_:)))
        for number in 1...9 {
            let item = tabs.submenu?.addItem(withTitle: "\(number)번째 탭", action: #selector(runShortcut(_:)), keyEquivalent: "\(number)")
            item?.keyEquivalentModifierMask = .control
            item?.representedObject = "tab\(number)"
            item?.target = self
        }
        main.addItem(tabs)
        let windowMenu = assistantShortcutMenu("창", assistantWindowShortcuts, target: self, action: #selector(runShortcut(_:)))
        // 숫자는 대문자가 없어 시프트 키가 앞에 있으면 ⌘0 을 가로챔. ⌘0 뒤에 넣어야 함.
        let all = windowMenu.submenu?.addItem(withTitle: "모든 레포 보기", action: #selector(scopeAll), keyEquivalent: "0")
        all?.keyEquivalentModifierMask = [.command, .shift]
        all?.target = self
        main.addItem(windowMenu)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "편집")
        edit.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "실행 복귀", action: Selector(("redo:")), keyEquivalent: "Z")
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
        let roots = AssistantPrefs.repoRoots
        DispatchQueue.global(qos: .userInitiated).async {
            let login = currentGitHubLogin(searchPath: path)
            let mine = discoverPersonalRepos(owner: login, extraRoots: roots)
            let found = mine + assistantAddedRepos(AssistantPrefs.addedRepos).filter { added in !mine.contains { $0.path == added.path } }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.owner = login
                self.repos = found
                // 로그인을 확인하지 못했으면 다음에 보내거나 메뉴를 열 때 다시 찾는다.
                self.contextLoaded = !login.isEmpty
                self.contextFailed = login.isEmpty
                self.updateChrome()
                self.pushList()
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
        content.addSubview(browser.host)

        dock.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(dock)
        dragStrip.translatesAutoresizingMaskIntoConstraints = false
        dragStrip.isHole = { [weak self] point in
            guard let self, let strip = self.dragStrip.superview else { return false }
            let local = self.web.convert(self.dragStrip.convert(point, to: strip), from: strip)
            let top = self.web.isFlipped ? local.y : self.web.bounds.height - local.y
            let css = NSPoint(x: local.x / assistantScale, y: top / assistantScale)
            return self.barHoles.contains { $0.contains(css) }
        }
        dragStrip.onDoubleClick = { [weak self] in self?.hideChatWindow() }
        content.addSubview(dragStrip)
        completion.view.translatesAutoresizingMaskIntoConstraints = false
        completion.onPick = { [weak self] skill in self?.insertSkill(skill) }
        content.addSubview(completion.view)

        // 입력칸
        input.isRichText = false
        input.importsGraphics = false
        input.font = roundedFont(12)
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
            guard let self, !self.completion.isVisible else { return false }
            // 확인 창에 먼저 답해야 함.
            guard !self.isAsking else { return true }
            if self.sendFirstQueued() { return true }
            let cmdMode = AssistantPrefs.get("sendKey") == "cmd"
            // 답하는 중 바로 보내기(줄 서지 않고 답을 멈춘 뒤 보냄): 엔터로 보내는 설정은 ⌘엔터, ⌘엔터로 보내는 설정은 ⌘⇧엔터.
            if self.currentRun != nil, !cmdMode || NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                self.sendNow()
                return true
            }
            guard cmdMode else { return false }
            self.send()
            return true
        }
        let inputScroll = NSScrollView()
        inputScroll.documentView = input
        inputScroll.hasVerticalScroller = true
        inputScroll.autohidesScrollers = true
        inputScroll.drawsBackground = false
        inputScroll.borderType = .noBorder
        placeholder.font = roundedFont(12)
        placeholder.textColor = clay(0x806A50)
        placeholder.lineBreakMode = .byTruncatingTail
        placeholder.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        attachRow.orientation = .horizontal
        attachRow.spacing = az(8)
        attachRow.alignment = .centerY

        attachButton.fill = clay(0xF8E2A0)
        attachButton.symbol = "plus"
        attachButton.target = self
        attachButton.action = #selector(chooseFiles)
        attachButton.setAccessibilityLabel("파일 첨부")
        attachButton.toolTip = "파일, 그림 첨부. 끌어다 놓거나 붙여넣어도 돼요."
        modelButton.isPill = true
        // 모델 이름이 길고 창이 좁으면 입력칸을 밀어내지 않고 단추가 줄어듦.
        modelButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        modelButton.faceHeight = 22
        modelButton.labelFont = roundedFont(11, weight: .semibold)
        modelButton.depth = 2
        attachButton.faceHeight = 24
        attachButton.symbolSize = 11
        attachButton.depth = 2
        modelButton.fill = clay(0xF3E4BF)
        modelButton.target = self
        modelButton.action = #selector(showModelMenu)
        modelButton.setAccessibilityLabel("모델 고르기")
        modeButton.isPill = true
        modeButton.faceHeight = 22
        modeButton.labelFont = roundedFont(11, weight: .semibold)
        modeButton.depth = 2
        modeButton.fill = clay(0xF3E4BF)
        modeButton.target = self
        modeButton.action = #selector(showModeMenu)
        sendButton.faceHeight = 27
        sendButton.symbolSize = 13
        sendButton.depth = 2
        sendButton.fill = clay(0xA5C77F)
        sendButton.disabledFill = clay(0xD9E4C2)
        sendButton.symbol = "arrow.up"
        sendButton.target = self
        sendButton.action = #selector(sendOrStop)
        sendButton.setAccessibilityLabel("보내기")
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        haltButton.faceHeight = 20
        haltButton.symbol = "stop.fill"
        haltButton.symbolSize = 8
        haltButton.depth = 2
        haltButton.fill = clay(0xF2B8B5)
        haltButton.rim = clay(0xD8928D)
        haltButton.target = self
        haltButton.action = #selector(haltRun)
        haltButton.setAccessibilityLabel("답 멈추기")
        haltButton.toolTip = "답 멈추기 (Esc)"
        haltButton.isHidden = true
        queueBox.orientation = .vertical
        queueBox.alignment = .leading
        queueBox.spacing = 3
        queueBox.isHidden = true
        let bottomRow = NSStackView(views: [attachButton, modeButton, modelButton, spacer, ring, haltButton, sendButton])
        bottomRow.spacing = 6
        bottomRow.alignment = .centerY

        let column = NSStackView(views: [attachRow, inputScroll, bottomRow])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(placeholder)

        // 아래 줄: 작업 폴더, 브랜치
        ring.translatesAutoresizingMaskIntoConstraints = false
        ring.onClick = { [weak self] in self?.showUsage() }
        for (button, symbol) in [(folderButton, "folder"), (branchButton, "arrow.triangle.branch")] {
            button.isBordered = false
            button.bezelStyle = .inline
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .regular))
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.lineBreakMode = .byTruncatingMiddle
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        folderButton.target = self
        folderButton.action = #selector(folderClicked)
        branchButton.target = self
        branchButton.action = #selector(branchClicked)
        let footSpacer = NSView()
        footSpacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [folderButton, branchButton, footSpacer])
        // 옆 보기를 열어 폭이 좁아지면 겹치지 않고 줄여 자름. 이 맥 이름부터 줄고 브랜치는 가장 늦게.
        foot.distribution = .fill
        foot.setClippingResistancePriority(.defaultLow, for: .horizontal)
        folderButton.setContentCompressionResistancePriority(.init(245), for: .horizontal)
        branchButton.setContentCompressionResistancePriority(.init(249), for: .horizontal)
        foot.spacing = 11
        foot.alignment = .centerY

        // 대기 중 판은 카드보다 먼저 넣어 카드 밑으로 들어가게 함.
        for view in [queuePanel, card, foot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            dock.addSubview(view)
        }
        queuePanel.isHidden = true
        dockTopToCard = dock.topAnchor.constraint(equalTo: card.topAnchor)
        dockTopToPanel = dock.topAnchor.constraint(equalTo: queuePanel.topAnchor)
        inputHeight = inputScroll.heightAnchor.constraint(equalToConstant: 20)
        let cardWidth = card.widthAnchor.constraint(equalTo: dock.widthAnchor, constant: -az(48))
        cardMaxWidth = card.widthAnchor.constraint(lessThanOrEqualToConstant: az(AssistantPrefs.columnWidth))
        // 창 크기 유지(500)보다 낮아야 한다. 높으면 카드 폭을 맞추려고 창을 최소 크기로 줄인다.
        cardWidth.priority = NSLayoutConstraint.Priority(490)
        dockLeading = dock.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: assistantSideWidth)
        dockTrailing = dock.trailingAnchor.constraint(equalTo: content.trailingAnchor)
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
            dockTrailing,
            dock.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            dockTopToCard,
            queuePanel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            queuePanel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            queuePanel.bottomAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            card.centerXAnchor.constraint(equalTo: dock.centerXAnchor),
            cardMaxWidth,
            cardWidth,
            card.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -5),
            foot.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: az(18)),
            foot.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -az(18)),
            foot.bottomAnchor.constraint(equalTo: dock.bottomAnchor, constant: -6),
            ring.widthAnchor.constraint(equalToConstant: 15),
            ring.heightAnchor.constraint(equalToConstant: 15),

            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -9),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -7),
            inputScroll.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -4),
            bottomRow.widthAnchor.constraint(equalTo: column.widthAnchor),
            inputHeight,
            placeholder.leadingAnchor.constraint(equalTo: inputScroll.leadingAnchor),
            placeholder.topAnchor.constraint(equalTo: inputScroll.topAnchor, constant: 3),
            placeholder.trailingAnchor.constraint(lessThanOrEqualTo: inputScroll.trailingAnchor),
            attachButton.widthAnchor.constraint(equalToConstant: 24),
            attachButton.heightAnchor.constraint(equalToConstant: 26),
            haltButton.widthAnchor.constraint(equalToConstant: 20),
            haltButton.heightAnchor.constraint(equalToConstant: 22),
            modelButton.heightAnchor.constraint(equalToConstant: 24),
            modeButton.heightAnchor.constraint(equalToConstant: 24),
            sendButton.widthAnchor.constraint(equalToConstant: 27),
            sendButton.heightAnchor.constraint(equalToConstant: 29),

            // 입력 카드와 같은 폭. 좁으면 뒤의 답 단추 끝이 옆으로 보임.
            completion.view.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            completion.view.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            completion.view.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -az(8)),
        ])
        card.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(dockMoved), name: NSView.frameDidChangeNotification, object: card)
        applyTimeColors()
    }

    /// 웹 화면은 입력칸 높이만큼 아래를 비우고 물결을 그 뒤에 깐다.
    @objc private func dockMoved() {
        guard let content = window.contentView else { return }
        let top = (queuePanel.isHidden ? card : queuePanel).convert((queuePanel.isHidden ? card : queuePanel).bounds, to: content).maxY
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
        // 옆 보기의 틀(iframe): 웹 페이지(https)와 html 미리보기(about:srcdoc)만. 큰 화면은 바뀌지 않음.
        if let frame = navigationAction.targetFrame, !frame.isMainFrame, let url = navigationAction.request.url,
           url.scheme == "https" || url.absoluteString == "about:srcdoc" || url.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }
        // 하위 틀이 허용 밖으로 가려 하면 막기만 함(시스템 브라우저를 대신 열지 않음).
        if let frame = navigationAction.targetFrame, !frame.isMainFrame {
            decisionHandler(.cancel)
            return
        }
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageReady = false
        dialogOpen = false
        // 다시 뜬 화면은 기다리던 확인 창을 모름. 모두 취소(-1)로 끝내 입력칸 막과 앱 종료 대기를 풂.
        // 고치던 글도 웹과 함께 사라졌으므로 저장 안 한 글 목록을 비움.
        dirtyFiles = []
        browser.closeAll()
        closeAfterSave = false
        let waiting = askHandlers.values
        askHandlers.removeAll()
        shadeDock()
        waiting.forEach { $0(-1, [:]) }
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
            // 처음 / 를 치기 전에 목록을 미리 받아 둠.
            if asksSkills { _ = skills(for: .claude) }
            taskDeck.reset()
            repoFaces.reset()
            pushAll()
            checkKakaoNews()
            pushSettings()
        case "select":
            if let id = message["id"] as? String, let target = conversations.first(where: { $0.id == id }) {
                // ⌘K, ⌘⇧U 로 다른 레포 대화를 열면 전체 보기로 돌아감.
                if message["all"] as? Bool == true, let scope = listScope {
                    // 작업 폴더가 없으면 고른 레포 이름(목록의 레포 묶음과 같은 기준).
                    var names = store.worktrees(target).map(\.lastPathComponent)
                    if names.isEmpty, let path = target.repoPath { names = [repoTitle(path)] }
                    if scope.isEmpty ? !names.isEmpty : !names.contains(scope) { scopeAll() }
                }
                if target.id != current?.id { select(target) } else { closeSettings() }
                window.makeFirstResponder(input)
            }
        case "new": newConversation()
        case "toggle": toggleSidebar()
        case "context": if let id = message["id"] as? String { showContextMenu(id) }
        case "gear": settingsOpen ? closeSettings() : openSettings()
        case "setclose": closeSettings()
        case "dialog": dialogOpen = message["on"] as? Bool == true
        case "closeWindow": window.performClose(nil)
        case "focusInput": if !settingsOpen && !tasksOpen { window.makeFirstResponder(input) }
        case "focusPage": window.makeFirstResponder(web)
        case "redo": redo(message["text"] as? String, at: message["n"] as? Int, files: message["files"] as? Bool == true)
        case "fork": if let id = message["c"] as? String ?? current?.id { fork(id, at: message["n"] as? Int) }
        case "sideChat", "sideNew", "sideDrop", "sideDraft", "sideSend", "sideStop": receiveSide(message["a"] as? String ?? "", message)
        case "tasks": message["on"] as? Bool == true ? openTasks() : closeTasks()
        case "task": if let id = message["id"] as? String { onOpenTask?(id) }
        case "taskPin":
            guard let id = message["id"] as? String, tasks.contains(where: { $0.id == id }) else { return }
            taskShelf.pin(id, message["on"] as? Bool == true)
            pushTasks()
        case "taskBox":
            // 화면이 고른 id 라도 지금 상태로 다시 확인함. 한 번에 정리는 조건에 맞는 것만.
            let ids = Set(message["ids"] as? [String] ?? []), sweep = message["sweep"] as? Bool == true
            let done = taskShelf.tidy(tasks.filter { ids.contains($0.id) && (!sweep || taskShelf.canSweep($0)) })
            pushTasks()
            callPage("taskBoxed", done)
        case "taskOut":
            taskShelf.takeOut(message["ids"] as? [String] ?? [])
            pushTasks()
        case "rename":
            if let id = message["id"] as? String, let title = message["t"] as? String { applyRename(id, title) }
            else if let current { callPage("rename", current.id) }
        case "opt": showListOptions()
        case "scope": showScopeMenu()
        case "scopeTo": applyScope(message["v"] as? String)
        case "repoFaces": callPage("railFaces", repoFaces.all())
        case "repoFace":
            guard let repo = message["r"] as? String, let face = message["f"] as? String else { return }
            repoFaces.choose(face, for: repo)
            pushList()
        case "side":
            guard let width = message["w"] as? Double else { return }
            AssistantPrefs.sideWidth = CGFloat(width)
            if !sideShut { dockLeading.constant = assistantSideWidth }
        case "pinmove":
            guard let id = message["id"] as? String else { return }
            movePinned(id, before: message["before"] as? String)
        case "palq": searchConversations(message["q"] as? String ?? "")
        case "cmd":
            switch message["c"] as? String {
            case "new": newConversation()
            case "settings": openSettings()
            case "fold": toggleSidebar()
            case "refresh": refreshContext()
            case "openTerminalApp": openInTerminalApp()
            case "copyMarkdown": copyCurrentMarkdown()
            case "usage": showUsage(spot: (message["r"] as? [NSNumber])?.map(\.doubleValue))
            case "dash": openRelayDashboard()
            case "closeWin": if !isAsking { window.performClose(nil) }
            case "setmenu":
                // 왼쪽 아래 설정 단추: 설정, 단축키와 도움말, 사용량.
                let spot = (message["r"] as? [NSNumber])?.map(\.doubleValue)
                let menu = NSMenu()
                for (title, action) in [("설정", #selector(menuOpenSettings)), ("단축키와 도움말", #selector(menuOpenKeys)), ("사용량", #selector(menuOpenUsage)), ("예약 실행", #selector(menuOpenSchedules))] {
                    let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
                    item.target = self
                    item.representedObject = spot
                }
                let point = spot.flatMap { $0.count == 2 ? NSPoint(x: CGFloat($0[0]) * assistantScale, y: CGFloat($0[1]) * assistantScale + 4) : nil }
                let local = point.map { web.isFlipped ? $0 : NSPoint(x: $0.x, y: web.bounds.height - $0.y) } ?? web.convert(window.mouseLocationOutsideOfEventStream, from: nil)
                menu.popUp(positioning: nil, at: local, in: web)
            case "addRepo": addRepo()
            case "hideWin": hideChatWindow()
            case "holes":
                // 창 끌기 띠 아래에 깔린 단추와 탭 자리(화면 CSS 좌표).
                barHoles = (message["r"] as? [[NSNumber]] ?? []).compactMap { r in
                    r.count == 4 ? NSRect(x: r[0].doubleValue, y: r[1].doubleValue, width: r[2].doubleValue, height: r[3].doubleValue) : nil
                }
            case "sendNow":
                // 대화 화면에서 누른 ⌘엔터: 입력칸 글을 보냄. 답하는 중이면 멈추고 바로.
                guard !isAsking, !completion.isVisible, !tasksOpen else { return }
                if sendFirstQueued() { return }
                let cmdMode = AssistantPrefs.get("sendKey") == "cmd"
                if currentRun != nil, !cmdMode || message["shift"] as? Bool == true { sendNow() } else { send() }
            case "newIn":
                // 이미 있는 작업 폴더(브랜치)에서 새 대화. 보내면 같은 폴더와 브랜치를 씀.
                // 그 작업 폴더의 대화가 다 지워졌으면 그냥 새 대화.
                guard let key = message["ws"] as? String, let owner = workspaceMember(key) else { receive(["a": "cmd", "c": "new"]); return }
                showEmpty(in: key)
                draftRepoPath = owner.repoPath
                draftBaseRef = owner.baseRef
                updateChrome()
                window.makeFirstResponder(input)
            case "showquiet":
                AssistantPrefs.set("listHide", "off")
                pushList()
            case "keys":
                openSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.web.evaluateJavaScript("var e=document.getElementById('set-keys');if(e)document.getElementById('setc').scrollTop=e.offsetTop-12")
                }
            case "rename": if let current { callPage("rename", current.id) }
            case "pin":
                if var target = current {
                    target.pinned = target.pinned == true ? nil : true
                    target.pinnedAt = target.pinned == true ? Date().timeIntervalSince1970 : nil
                    update(target)
                    reloadConversations()
                }
            default: break
            }

        case "set": if let id = message["id"] as? String { settingsAction(id, value: message["v"] as? String) }
        case "send":
            guard let text = message["text"] as? String else { return }
            sendQuick(text)
        case "ask":
            guard let id = message["id"] as? String, let answer = AssistantAskAnswer(rawValue: message["v"] as? String ?? "") else { return }
            if let answers = message["ans"] as? [String: String] { answerQuestion(id, answers: answers); return }
            if id.hasPrefix("perm:") {
                let parts = id.dropFirst(5).split(separator: ":", maxSplits: 1).map(String.init)
                if parts.count == 2 { answerPermission(parts[1], conversationId: parts[0], allow: answer != .no) }
                return
            }
            // 나란히 보는 대화의 허락 카드면 그 대화의 것.
            let run = (message["c"] as? String).map { runs[$0] } ?? currentRun
            run?.broker?.answer(id, answer)
        case "copy":
            guard let text = message["text"] as? String else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case "link":
            if let raw = message["url"] as? String, let url = URL(string: raw),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
        case "open":
            guard let raw = message["p"] as? String, let url = readableFile(raw) else { if message["q"] == nil { NSSound.beep() }; return }
            // 웹이 쓰는 열쇠(raw) 그대로 돌려줌. 경로 표기가 달라도 같은 탭에 들어가게.
            var item = fileForPane(url)
            item["p"] = raw
            callPage("paneFile", item)
        case "way":
            guard let raw = message["p"] as? String, let way = message["w"] as? String else { return }
            openWay(raw, way)
        case "pane":
            guard let width = message["w"] as? Double else { return }
            layoutForPane(width, rail: message["r"] as? Double ?? 0)
        case "save":
            guard let raw = message["p"] as? String, let text = message["text"] as? String else { return }
            saveFromPane(raw, text, expected: message["sig"] as? String ?? "", force: message["force"] as? Bool == true)
        case "saveBlocked":
            // "모두 저장" 중 직접 골라야 하는 파일(고치는 사이 바뀐 파일)이 있음. 창은 닫지 않음.
            closeAfterSave = false
            tell("직접 골라야 하는 파일이 있어요", "고치는 사이에 레토가 바꾼 파일은 옆 보기 알림 줄에서 어느 글을 남길지 골라 주세요. 나머지는 저장했어요.")
        case "asking":
            if !window.isVisible { window.makeKeyAndOrderFront(nil) }
        case "termLib", "termOpen", "termIn", "termType", "termSize", "termDrew", "termInfo", "git", "gitCommit", "gitDiscard", "files", "grep":
            receiveTool(action, message)
        case "replace", "hunks", "stageHunk", "gitCommitStaged", "history", "historyShow", "ports", "problems",
             "schedList", "schedAdd", "schedToggle", "schedDel":
            receiveExtra(action, message)
        case "kakao":
            switch message["op"] as? String {
            case "allow": ClaudeAppNavigator.requestPermission()
            case "app":
                kakaoSource.freeFocus()
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/KakaoTalk.app"), configuration: .init())
            case "seen": checkKakaoNews(seen: true)
            case "pick":
                let room = message["room"] as? String ?? ""
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = true
                panel.canChooseDirectories = false
                panel.prompt = "고르기"
                panel.message = "카톡으로 보낼 사진이나 파일을 고르세요. 고른 뒤 보내기를 눌러야 보내져요."
                panel.beginSheetModal(for: window) { [weak self] in if $0 == .OK { self?.kakao.pick(panel.urls, room: room) } }
            case "paste": kakao.pick(kakaoPasted(), room: message["room"] as? String ?? "")
            default: kakao.receive(message)
            }
        case "webRect", "webHide", "webClose", "webGo", "webPick", "pr", "prSend", "notes", "notesSend", "cpInfo", "undoFiles", "layout", "planGo":
            receiveWork(action, message)
        case "answer":
            guard let id = message["id"] as? String, let handler = askHandlers.removeValue(forKey: id) else { return }
            shadeDock()
            handler(message["n"] as? Int ?? -1, message["v"] as? [String: Any] ?? [:])
        case "dirty":
            dirtyFiles = Set(message["paths"] as? [String] ?? [])
            if closeAfterSave && dirtyFiles.isEmpty { closeAfterSave = false; window.performClose(nil) }
        default: break
        }
    }

    /// 웹 화면이 쓰는 대화 동작 설정.
    private func pushPrefs() {
        callPage("prefs", ["timestamps": AssistantPrefs.on("timestamps"), "width": AssistantPrefs.columnWidth,
                           "size": ["small": 0.9, "large": 1.12][AssistantPrefs.get("textSize")] ?? 1,
                           "tasks": AssistantPrefs.on("tasks"), "typing": AssistantPrefs.on("typing"),
                           "cmdSend": AssistantPrefs.get("sendKey") == "cmd",
                           "layout": assistantDefaults.array(forKey: "assistantPref.layout") as? [Double] ?? []])
    }

    private func pushAll() {
        pushPrefs()
        callPage("side", Double(AssistantPrefs.sideWidth))
        callPage("time", timeOfDay)
        callPage("shut", sideShut)
        dockMoved()
        pushList()
        pushChat()
        if currentRun != nil { pushLive() }
        pushTasks()
        if tasksOpen { callPage("taskRoom", true) }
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

    /// 기록에서 오류로 끝났는지와 바뀐 파일 수를 읽음.
    private func info(_ conversation: AssistantConversation) -> (failed: Bool, files: Int) {
        if let cached = rowInfo[conversation.id] { return cached }
        let entries = store.entries(conversation)
        let lastUser = entries.lastIndex { $0.role == .user } ?? -1
        // 직접 멈추면 기록에 "멈춤" 오류 줄이 남음. 그건 오류로 치지 않음.
        let failed = entries.suffix(from: lastUser + 1).contains { $0.role == .error && $0.text != "멈춤" }
        var files = Set<String>()
        for entry in entries where entry.role == .tool {
            for prefix in ["파일 고치기:", "파일 쓰기:"] where entry.text.hasPrefix(prefix) {
                entry.text.dropFirst(prefix.count).split(separator: ",").forEach {
                    let path = $0.trimmingCharacters(in: .whitespaces)
                    if !path.isEmpty { files.insert(path) }
                }
            }
        }
        let value = (failed, files.count)
        rowInfo[conversation.id] = value
        return value
    }

    /// 새 대화 화면의 "최근 작업": 사흘 안에 끝난 대화 3개(오류로 끝났거나 지금 답하는 대화는 뺌).
    private func recentWork() -> [[String: Any]] {
        let cutoff = Date().timeIntervalSince1970 - 3 * 86_400
        // 마지막 글이 AI 답인 대화만(내 말로 끝났거나 멈춘 대화는 뺌). 목업 board.html 과 같은 조건.
        return conversations.filter { $0.updatedAt >= cutoff && !isRunning($0.id) && !info($0).failed }
            .sorted { $0.updatedAt > $1.updatedAt }.lazy
            .filter { [store] in store.entries($0).last(where: { $0.role != .notice })?.role == .assistant }
            .prefix(3).map { conversation in
                let folders = store.worktrees(conversation)
                let repo = folders.first?.lastPathComponent ?? conversation.repoPath.map(repoTitle) ?? ""
                return ["id": conversation.id, "r": repo, "t": conversation.title]
            }
    }

    private func pushList(effect: String? = nil) {
        let items: [[String: Any]] = conversations.map { conversation in
            let facts = info(conversation)
            let folders = store.worktrees(conversation)
            var item: [String: Any] = [
                "id": conversation.id, "t": conversation.title, "up": conversation.updatedAt * 1000,
                "busy": isRunning(conversation.id), "un": unread.contains(conversation.id),
                "ask": runs[conversation.id]?.ask != nil,
                "fail": facts.failed && !userStopped.contains(conversation.id), "seen": seenFail.contains(conversation.id),
                "q": queueIndices(conversation.id).count, "files": facts.files, "eng": conversation.engine.displayName,
                // 작업 폴더가 없으면 고른 레포 이름(목업과 같이 고르기만 해도 그 레포 묶음).
                "repo": folders.isEmpty ? (conversation.repoPath.map(repoTitle) ?? "") : folders.map(\.lastPathComponent).joined(separator: ", "),
                "pin": conversation.pinned == true, "pinAt": conversation.pinnedAt ?? conversation.updatedAt,
            ]
            if let branch = conversation.branch, !folders.isEmpty {
                item["br"] = branch
                item["ws"] = conversation.workspaceKey
            }
            return item
        }
        var payload: [String: Any] = ["items": items, "cur": current?.id ?? NSNull(), "scope": listScope ?? NSNull(),
                                      "ln": ["group": AssistantPrefs.get("listGroup"), "sort": AssistantPrefs.get("listSort"),
                                             "two": AssistantPrefs.get("listRows") == "two", "hide": AssistantPrefs.on("listHide")]]
        // 왼쪽 레포 막대. 대화가 아직 없어도 직접 추가한 레포와 지금 고른 레포는 보임.
        if pageReady {
            var names = Set(items.flatMap { ($0["repo"] as? String ?? "").components(separatedBy: ", ") })
            // 레포 목록을 다 읽기 전에는 이름이 폴더 이름으로 나와 같은 레포가 둘로 보일 수 있음.
            if contextLoaded || contextFailed { names.formUnion(AssistantPrefs.addedRepos.map(repoTitle)) }
            if let listScope { names.insert(listScope) }
            names.remove("")
            let sorted = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, faces = repoFaces.faces(for: sorted)
            payload["rail"] = ["names": sorted, "map": faces, "art": repoFaces.art(Array(faces.values))] as [String: Any]
        }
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
                    var file: [String: Any] = ["name": displayName(path), "kind": ext.isEmpty ? "파일" : "\(ext.uppercased()) 파일", "p": path]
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
                if entry.rewind == true { item["rw"] = true; if let to = entry.rewindTo { item["to"] = to } }
                if entry.undo != nil { item["undo"] = true }
                item["x"] = entry.text
            }
            return item
        }
    }

    /// 대화 화면 전체. 기록이 바뀔 때마다 다시 보낸다(써지는 글은 pushLive 가 따로).
    private func pushChat() {
        guard let conversation = current else {
            suggestion = nil
            updatePlaceholder()
            callPage("chat", ["id": "new", "wk": toolKey, "title": "새 대화", "home": true, "entries": [], "running": false, "picks": [], "recent": recentWork()])
            return
        }
        let entries = store.entries(conversation)
        var picks: [String] = []
        let lastUser = entries.lastIndex(where: { $0.role == .user }) ?? -1
        if let lastAnswer = entries.lastIndex(where: { $0.role == .assistant }), lastAnswer > lastUser {
            picks = assistantSplitPicks(entries[lastAnswer].text).picks
        }
        suggestion = AssistantPrefs.on("ghost") && !isRunning(conversation.id) ? picks.first : nil
        updatePlaceholder()
        if !AssistantPrefs.on("picks") { picks = [] }
        var payload: [String: Any] = ["id": conversation.id, "wk": conversation.workspaceKey, "title": conversation.title, "home": false,
                                      "links": pageLinks(entries, conversation),
                                      "entries": pageEntries(entries), "nowMe": nowEntries(conversation), "running": isRunning(conversation.id),
                                      "picks": picks, "notes": store.notes(conversation.id)]
        // 계획을 다 쓴 답이면 "이 계획대로 하기" 단추를 보임.
        if mode(conversation) == "plan", let last = entries.last(where: { [.user, .assistant, .error].contains($0.role) }), last.role == .assistant { payload["plan"] = true }
        if let ask = runs[conversation.id]?.ask { payload["ask"] = ask.page }
        callPage("chat", payload)
    }

    /// "지금 보내기"로 앞 답을 멈추는 동안 보낼 말을 대화 끝에 미리 보임. 기록에는 그 턴이 시작할 때 남음.
    private func nowEntries(_ conversation: AssistantConversation) -> [[String: Any]] {
        queue.filter { $0.now && $0.conversationId == conversation.id }.map { item in
            ["r": "me", "x": item.text.isEmpty ? "첨부한 파일을 봐 줘." : item.text, "at": rowTimeFormatter.string(from: Date()),
             "w": conversation.engine.displayName, "files": item.items.map { ["name": $0.name, "kind": "파일"] }]
        }
    }

    private func pushLive() {
        guard let run = currentRun else { return }
        callPage("live", ["text": assistantHidePicks(run.text), "state": run.state])
    }

    // MARK: 왼쪽 목록

    /// 고정한 대화를 맨 위에. 나머지는 최근 순서 그대로.
    private func sortedConversations() -> [AssistantConversation] {
        let all = store.list()
        return all.filter { $0.pinned == true } + all.filter { $0.pinned != true }
    }

    private func reloadConversations() {
        conversations = sortedConversations()
        pushList()
    }

    /// 설정 "오래된 대화 정리". 마지막으로 바뀐 지 N일 지난 대화를 목록에서 뺌(기록 파일은 남음). 보는 중, 답하는 중은 남김.
    /// 창을 열 때(show)와 설정에서 정리를 켤 때만 부름.
    private func cleanupOldConversations() {
        guard let days = Double(AssistantPrefs.get("cleanup")) else { return }
        let old = oldConversations(days: days)
        guard !old.isEmpty else { return }
        for item in old {
            endTools(item)
            store.delete(item)
            unread.remove(item.id)
        }
        reloadConversations()
    }

    private func oldConversations(days: Double) -> [AssistantConversation] {
        let limit = Date().timeIntervalSince1970 - days * 86_400
        return store.list().filter { $0.updatedAt < limit && $0.id != current?.id && !sideOpen.contains($0.id) && !isRunning($0.id) && $0.pinned != true }
    }

    /// 정리를 켜기 전에 지금 빠질 개수를 알리고 묻기.
    private func confirmCleanup(days: Double, then: @escaping (Bool) -> Void) {
        let count = oldConversations(days: days).count
        ask("\(Int(days))일 넘은 대화를 목록에서 뺄까요?",
            (count > 0 ? "지금 \(count)개가 목록에서 빠져요. " : "지금 빠질 대화는 없어요. ")
                + "기록 파일은 남지만 앱에서 이어서 대화할 수는 없어요. 고정한 대화는 남아요. 앞으로도 창을 열 때마다 같은 기준으로 정리해요.",
            [("정리 켜기", "go"), ("취소", "")]) { then($0 == 0) }
    }

    private func select(_ conversation: AssistantConversation) {
        closeSettings()
        saveDraft()
        // 목록의 값은 답하는 중에 바뀐 세션 ID 와 브랜치를 모를 수 있다.
        current = store.latest(conversation)
        unread.remove(conversation.id)
        if info(conversation).failed { seenFail.insert(conversation.id) }
        restoreDraft()
        pushList()
        pushChat()
        if isRunning(conversation.id), conversation.id == current?.id { pushLive() }
        updateChrome()
    }

    /// 새 대화 화면. key 가 있으면 그 작업 폴더(브랜치)에서 시작해, 거기 열어 둔 파일과 터미널이 그대로 보임.
    private func showEmpty(in key: String? = nil) {
        closeSettings()
        saveDraft()
        current = nil
        draftWorkspace = key
        toolbox.forget("new")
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
            // 화면이 꺼졌거나 창이 가려져 있으면 움직임이 끝나지 않아 입력칸이 잘린 채 남음(2026-12-28). 그때는 바로 옮김.
            let unseen = !window.occlusionState.contains(.visible)
            context.duration = unseen || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.45
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 1.1, 0.5, 1)
            context.allowsImplicitAnimation = !unseen
            if unseen { dockLeading.constant = width } else { dockLeading.animator().constant = width }
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    private func menuItem(_ title: String, _ action: Selector?, _ id: String, value: String? = nil, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = value.map { [id, $0] } ?? [id]
        item.isEnabled = enabled
        return item
    }

    private func menuTarget(_ sender: NSMenuItem) -> (AssistantConversation, String?)? {
        guard let parts = sender.representedObject as? [String], let id = parts.first, let target = conversation(id) else { return nil }
        return (target, parts.count > 1 ? parts[1] : nil)
    }

    /// 목록 줄 우클릭. 목업의 rowMenu 와 같은 항목.
    private func showContextMenu(_ id: String) {
        guard let target = conversation(id) else { return }
        let busy = isRunning(id)
        let folders = store.worktrees(target)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(menuItem("이름 바꾸기", #selector(renameFromMenu(_:)), id))
        menu.addItem(menuItem(target.pinned == true ? "고정 풀기" : "맨 위에 고정", #selector(togglePin(_:)), id))
        menu.addItem(menuItem("옆에 나란히 열기", #selector(openBeside(_:)), id, enabled: id != current?.id))
        menu.addItem(menuItem("새 대화로 갈라 나가기", #selector(forkFromMenu(_:)), id, enabled: !busy))
        menu.addItem(menuItem(unread.contains(id) ? "읽음으로 표시" : "안 읽음으로 표시", #selector(toggleUnread(_:)), id, enabled: !busy))
        menu.addItem(.separator())
        let copy = NSMenuItem(title: "복사", action: nil, keyEquivalent: "")
        copy.isEnabled = !folders.isEmpty
        copy.submenu = NSMenu()
        copy.submenu?.addItem(menuItem("브랜치 이름", #selector(copyFromMenu(_:)), id, value: "branch"))
        copy.submenu?.addItem(menuItem("작업 폴더 경로", #selector(copyFromMenu(_:)), id, value: "path"))
        menu.addItem(copy)
        let open = NSMenuItem(title: "다음에서 열기", action: nil, keyEquivalent: "")
        open.isEnabled = !folders.isEmpty
        open.submenu = NSMenu()
        for (title, app) in [("Finder", "finder"), ("터미널", "com.apple.Terminal"), ("VS Code", "com.microsoft.VSCode"), ("Orca", "com.stablyai.orca")] {
            let available = app == "finder" || NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) != nil
            open.submenu?.addItem(menuItem(title, #selector(openInApp(_:)), id, value: app, enabled: available))
        }
        menu.addItem(open)
        menu.addItem(menuItem("기록 파일 보기", #selector(revealLog(_:)), id))
        let export = NSMenuItem(title: "대화 내보내기", action: nil, keyEquivalent: "")
        export.submenu = NSMenu()
        export.submenu?.addItem(menuItem("마크다운으로 복사", #selector(exportConversation(_:)), id, value: "copy"))
        export.submenu?.addItem(menuItem("마크다운 파일로 저장…", #selector(exportConversation(_:)), id, value: "file"))
        menu.addItem(export)
        menu.addItem(.separator())
        menu.addItem(menuItem("이 작업 폴더에서 새 대화", #selector(newInWorkspace(_:)), id, enabled: !folders.isEmpty))
        menu.addItem(menuItem("작업 폴더 정리…", #selector(tidyWorktrees(_:)), id, enabled: !folders.isEmpty && !busy))
        menu.addItem(menuItem("목록에서 지우기(기록은 남음)", #selector(removeConversation(_:)), id, enabled: !busy))
        menu.popUp(positioning: nil, at: web.convert(window.mouseLocationOutsideOfEventStream, from: nil), in: web)
    }

    @objc private func toggleUnread(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        if unread.contains(target.id) { unread.remove(target.id) } else { unread.insert(target.id) }
        pushList()
    }

    /// 팻말 누르기: 전체, 레포마다, 레포 없음. 레포 줄에는 대화 수와 확인 필요 수.
    private func showScopeMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var counts: [String: (all: Int, need: Int)] = [:]
        for conversation in conversations {
            let names = store.worktrees(conversation).map(\.lastPathComponent)
            let need = unread.contains(conversation.id) || (info(conversation).failed && !userStopped.contains(conversation.id) && !seenFail.contains(conversation.id))
            for name in names.isEmpty ? [""] : names {
                let old = counts[name] ?? (0, 0)
                counts[name] = (old.all + 1, old.need + (need ? 1 : 0))
            }
        }
        func add(_ title: String, _ scope: String?, _ count: (all: Int, need: Int)?) {
            let suffix = count.map { "  \($0.all)" + ($0.need > 0 ? ", 확인 필요 \($0.need)" : "") } ?? ""
            let item = NSMenuItem(title: title + suffix, action: #selector(setScope(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = scope.map { [$0] } ?? []
            item.state = listScope == scope ? .on : .off
            menu.addItem(item)
        }
        add("전체", nil, (conversations.count, counts.values.reduce(0) { $0 + $1.need }))
        if counts.keys.contains(where: { !$0.isEmpty }) { menu.addItem(.separator()) }
        for name in counts.keys.filter({ !$0.isEmpty }).sorted() { add(name, name, counts[name]) }
        if let none = counts[""] {
            menu.addItem(.separator())
            add("레포 없음", "", none)
        }
        do {
            menu.addItem(.separator())
            let item = menu.addItem(withTitle: "레포 추가…", action: #selector(addRepo), keyEquivalent: "")
            item.target = self
        }
        menu.popUp(positioning: nil, at: web.convert(window.mouseLocationOutsideOfEventStream, from: nil), in: web)
    }

    @objc private func menuOpenSettings() { openSettings() }
    @objc private func menuOpenKeys() { receive(["a": "cmd", "c": "keys"]) }
    @objc private func menuOpenUsage(_ sender: NSMenuItem) {
        // 메뉴가 닫힌 뒤 띄워야 바깥 누르기로 바로 닫히지 않음.
        let spot = sender.representedObject as? [Double]
        DispatchQueue.main.async { [weak self] in self?.showUsage(spot: spot.map { [$0[0], $0[1] - 40] }) }
    }

    /// 레포 추가: 폴더를 골라 레포 목록에 넣음. 개인 레포가 아니어도 직접 고른 것은 고칠 수 있는 레포로 씀.
    @objc private func addRepo() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "추가"
        panel.message = "레토에서 쓸 레포 폴더를 고르세요. git 레포여야 해요."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard gitConfigURL(for: url) != nil else {
            tell("git 레포가 아니에요", "\(url.path) 에서 git 레포를 찾지 못했어요. 레포 맨 위 폴더를 골라 주세요.")
            return
        }
        if !AssistantPrefs.addedRepos.contains(url.path) { AssistantPrefs.addedRepos.append(url.path) }
        // 새 대화에서 추가했으면 그 레포를 바로 고름.
        if current == nil { draftRepoPath = url.path; draftWorkspace = nil; pushChat() }
        loadContext(force: true) { [weak self] in
            self?.updateChrome()
            self?.pushList()
            if self?.settingsOpen == true { self?.pushSettings() }
        }
    }

    @objc private func setScope(_ sender: NSMenuItem) {
        applyScope((sender.representedObject as? [String])?.first)
    }

    /// nil 은 전체, 빈 글자는 레포 없음.
    private func applyScope(_ scope: String?) {
        listScope = scope
        assistantDefaults.set(listScope, forKey: "assistantPref.listScope")
        pushList()
    }

    @objc private func scopeAll() {
        listScope = nil
        assistantDefaults.removeObject(forKey: "assistantPref.listScope")
        pushList()
    }

    @objc private func copyFromMenu(_ sender: NSMenuItem) {
        guard let (target, kind) = menuTarget(sender) else { return }
        let value = kind == "branch" ? (target.branch ?? "") : store.worktrees(target).map(\.path).joined(separator: "\n")
        guard !value.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    /// 대화를 마크다운으로 복사하거나 파일로 저장.
    @objc private func exportConversation(_ sender: NSMenuItem) {
        guard let (target, way) = menuTarget(sender) else { return }
        exportConversation(target, way: way ?? "copy")
    }

    /// 다시 받기와 되감기로 감춘 말은 뺀 기록.
    private func visibleEntries(_ conversation: AssistantConversation) -> [AssistantEntry] {
        let all = store.entries(conversation)
        return assistantVisible(all).map { all[$0] }
    }

    private func exportConversation(_ target: AssistantConversation, way: String) {
        let text = assistantMarkdown(title: target.title, entries: visibleEntries(target))
        if way == "copy" {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = target.title.replacingOccurrences(of: "/", with: "-") + ".md"
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try text.write(to: url, atomically: true, encoding: .utf8) }
            catch { self.tell("저장하지 못했어요", "다른 곳을 골라 다시 저장해 주세요.") }
        }
    }

    @objc private func openInApp(_ sender: NSMenuItem) {
        guard let (target, app) = menuTarget(sender), let folder = store.worktrees(target).first else { return }
        if app == "finder" { NSWorkspace.shared.activateFileViewerSelecting([folder]); return }
        guard let app, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { NSSound.beep(); return }
        NSWorkspace.shared.open([folder], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func newInWorkspace(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        receive(["a": "cmd", "c": "newIn", "ws": target.workspaceKey])
    }

    /// 작업 폴더 정리. 커밋 안 된 변경이나 합쳐지지 않은 커밋이 있으면 개수를 보여 주고 멈춤.
    /// 다 깨끗하면 작업 폴더를 지우고 이 대화의 브랜치도 지움(합쳐진 것만이라 git branch -d).
    @objc private func tidyWorktrees(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        let folders = store.worktrees(target)
        guard !folders.isEmpty, let git = assistantExecutable("git", searchPath: searchPath) else { return }
        // 같은 작업 폴더를 쓰는 다른 대화가 있으면 지우지 않음.
        let sharing = conversations.filter { $0.id != target.id && $0.workspaceKey == target.workspaceKey }
        if !sharing.isEmpty {
            tell("작업 폴더를 지우지 않았어요", "다른 대화 \(sharing.count)개가 같은 작업 폴더를 쓰고 있어요: " + sharing.prefix(3).map(\.title).joined(separator: ", ") + (sharing.count > 3 ? " 등" : "") + ". 그 대화들을 먼저 목록에서 지운 뒤 정리해 주세요.")
            return
        }
        guard !conversations.contains(where: { $0.workspaceKey == target.workspaceKey && isRunning($0.id) }) else { NSSound.beep(); return }
        func run(_ arguments: [String]) -> (Int32, String) {
            let process = Process()
            process.executableURL = git
            process.arguments = arguments
            process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            guard (try? process.run()) != nil else { return (1, "") }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        }
        var problems: [String] = []
        var ignored = 0
        for folder in folders {
            let changes = run(["-C", folder.path, "status", "--porcelain"]).1.split(separator: "\n").count
            ignored += run(["-C", folder.path, "status", "--porcelain", "--ignored"]).1.split(separator: "\n").filter { $0.hasPrefix("!!") }.count
            // 기본 브랜치(origin/HEAD, 없으면 main, master)에 없는 커밋 수. 세지 못하면 깨끗하다고 보지 않음.
            let head = run(["-C", folder.path, "symbolic-ref", "--short", "refs/remotes/origin/HEAD"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = [head, "main", "master"].first { !$0.isEmpty && run(["-C", folder.path, "rev-parse", "--verify", "-q", $0]).0 == 0 }
            var ahead = -1
            if let base {
                let counted = run(["-C", folder.path, "rev-list", "--count", "\(base)..HEAD"])
                if counted.0 == 0, let value = Int(counted.1.trimmingCharacters(in: .whitespacesAndNewlines)) { ahead = value }
            }
            if changes > 0 || ahead != 0 {
                var parts: [String] = []
                if changes > 0 { parts.append("커밋 안 된 변경 \(changes)개") }
                if ahead > 0 { parts.append("합쳐지지 않은 커밋 \(ahead)개") }
                if ahead < 0 { parts.append("기본 브랜치와 비교하지 못함") }
                problems.append("\(folder.lastPathComponent): " + parts.joined(separator: ", "))
            }
        }
        if !problems.isEmpty {
            tell("정리하지 않았어요", problems.joined(separator: "\n") + "\n\n합치거나 커밋한 뒤 다시 해 주세요. 아무것도 지우지 않았어요.")
            return
        }
        ask("작업 폴더를 정리할까요?",
            folders.map(\.lastPathComponent).joined(separator: ", ") + " 작업 폴더와 \(target.branch ?? "대화") 브랜치를 지워요. 커밋은 다 기본 브랜치에 합쳐져 있어요."
                + (ignored > 0 ? " git 이 무시하는 파일 \(ignored)개(.env, 빌드 결과 등)도 함께 지워져요." : "") + " 대화 기록은 남아요.",
            [("정리", ignored > 0 ? "lose" : "go"), ("취소", "")]) { [weak self] n in
            if n == 0 { self?.removeWorktrees(target, folders, run) }
        }
    }

    private func removeWorktrees(_ target: AssistantConversation, _ folders: [URL], _ run: ([String]) -> (Int32, String)) {
        var failures: [String] = []
        for folder in folders {
            // 공용 .git 경로로 부름. bare 레포여도 맞는 곳을 가리킴.
            let common = run(["-C", folder.path, "rev-parse", "--path-format=absolute", "--git-common-dir"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !common.isEmpty else { failures.append("\(folder.lastPathComponent): 레포를 찾지 못함"); continue }
            let removed = run(["--git-dir=\(common)", "worktree", "remove", folder.path])
            if removed.0 != 0 { failures.append("\(folder.lastPathComponent): 작업 폴더를 지우지 못함"); continue }
            if let branch = target.branch, run(["--git-dir=\(common)", "branch", "-d", branch]).0 != 0 {
                failures.append("\(branch): 브랜치를 지우지 못함(합쳐졌는지 git 이 다시 막음)")
            }
        }
        if !failures.isEmpty { tell("일부를 정리하지 못했어요", failures.joined(separator: "\n")) }
        rowInfo[target.id] = nil
        reloadConversations()
        updateFooter()
    }

    // 목록 옵션(…): 묶기, 정렬, 줄 모양, 끝난 대화 숨기기
    private func showListOptions() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func group(_ title: String, _ key: String, _ choices: [(String, String)]) {
            let head = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            head.isEnabled = false
            menu.addItem(head)
            for (label, value) in choices {
                let item = NSMenuItem(title: label, action: #selector(setListOption(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = [key, value]
                item.state = AssistantPrefs.get(key) == value ? .on : .off
                item.indentationLevel = 1
                menu.addItem(item)
            }
        }
        group("묶기", "listGroup", [("레포별", "repo"), ("날짜별", "date"), ("상태별", "status")])
        group("정렬", "listSort", [("최근 순", "recent"), ("확인 필요 먼저", "need")])
        group("줄 모양", "listRows", [("한 줄", "one"), ("두 줄", "two")])
        menu.addItem(.separator())
        let hide = NSMenuItem(title: "끝난 대화 숨기기", action: #selector(setListOption(_:)), keyEquivalent: "")
        hide.target = self
        hide.representedObject = ["listHide", AssistantPrefs.on("listHide") ? "off" : "on"]
        hide.state = AssistantPrefs.on("listHide") ? .on : .off
        menu.addItem(hide)
        menu.popUp(positioning: nil, at: web.convert(window.mouseLocationOutsideOfEventStream, from: nil), in: web)
    }

    @objc private func setListOption(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        AssistantPrefs.set(pair[0], pair[1])
        pushList()
    }

    // MARK: 이름 바꾸기, 고정, 다시 받기, 고쳐 보내기

    @objc private func renameFromMenu(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        // 목록 자리에서 바로 고침. 목록이 접혀 있으면 제목 자리에서.
        callPage("rename", target.id)
    }

    /// 목록 자리나 제목 자리에서 바로 고친 이름. 브랜치 이름은 그대로 둠.
    private func applyRename(_ id: String, _ raw: String) {
        guard var target = conversation(id) else { return }
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        guard !title.isEmpty, title != target.title else { pushList(); return }
        target.title = String(title.prefix(80))
        update(target)
        reloadConversations()
        if id == current?.id { pushChat() }
        pushSide(id)
    }

    /// 고정 묶음 안에서 끌어 옮김. before 앞에 둠(없으면 맨 끝).
    private func movePinned(_ id: String, before: String?) {
        var pins = conversations.filter { $0.pinned == true }
            .sorted { ($0.pinnedAt ?? $0.updatedAt) < ($1.pinnedAt ?? $1.updatedAt) }
        guard let moving = pins.first(where: { $0.id == id }) else { return }
        pins.removeAll { $0.id == id }
        let index = before.flatMap { target in pins.firstIndex { $0.id == target } } ?? pins.count
        pins.insert(moving, at: index)
        for (order, var item) in pins.enumerated() {
            item.pinnedAt = Double(order)
            update(item)
        }
        reloadConversations()
    }

    /// ⌘K 대화 찾기. 제목과 대화 글(내 말, 답)에서 찾아 앞뒤 글을 조금 붙여 보냄.
    private func searchConversations(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let list = conversations
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [[String: Any]] = []
            for conversation in list where found.count < 40 {
                if q.isEmpty || conversation.title.lowercased().contains(q) {
                    found.append(["id": conversation.id, "t": conversation.title])
                    continue
                }
                let all = store.entries(conversation)
                let entries = assistantVisible(all).map { all[$0] }.filter { $0.role == .user || $0.role == .assistant }
                if let hit = entries.first(where: { $0.text.lowercased().contains(q) }) {
                    let flat = hit.text.replacingOccurrences(of: "\n", with: " ")
                    let lower = flat.lowercased()
                    let at = lower.range(of: q).map { lower.distance(from: lower.startIndex, to: $0.lowerBound) } ?? 0
                    let start = flat.index(flat.startIndex, offsetBy: max(0, at - 12))
                    let snippet = (at > 12 ? "…" : "") + String(flat[start...].prefix(64))
                    found.append(["id": conversation.id, "t": conversation.title, "sub": snippet])
                }
            }
            DispatchQueue.main.async { [weak self] in self?.callPage("palres", ["q": query, "items": found]) }
        }
    }

    @objc private func togglePin(_ sender: NSMenuItem) {
        guard var (target, _) = menuTarget(sender) else { return }
        target.pinned = target.pinned == true ? nil : true
        target.pinnedAt = target.pinned == true ? Date().timeIntervalSince1970 : nil
        update(target)
        reloadConversations()
    }

    /// 다시 받기(text 없음)와 고쳐 보내기(text 있음). 마지막 답을 새 답으로 바꿈.
    /// 화면은 앞의 내 말과 답을 감추고, AI 에게는 앞 답을 없던 걸로 하라고 알림. 이미 고친 파일은 그대로 남음.
    /// at 은 고친 말의 기록 줄 번호. 마지막 말이 아니면 그 자리로 되감아 새로 이어 감.
    private func redo(_ edited: String?, at: Int? = nil, files: Bool = false) {
        guard let current, !isRunning(current.id), !restoring.contains(current.id) else { NSSound.beep(); return }
        let entries = store.entries(current), visible = assistantVisible(entries)
        guard let newest = visible.last(where: { entries[$0].role == .user }) else { NSSound.beep(); return }
        let target = at ?? newest
        guard visible.contains(target), entries[target].role == .user else { NSSound.beep(); return }
        let last = entries[target]
        let text = (edited ?? last.text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !(last.attachments ?? []).isEmpty else { return }
        guard files else { rewind(current.id, to: target, back: target != newest, text: text, edited: edited != nil, restored: nil); return }
        restoreFiles(current.id, line: target) { [weak self] undo, count in
            self?.rewind(current.id, to: target, back: target != newest, text: text, edited: edited != nil, restored: (undo, count))
        }
    }

    /// 되감기의 뒷부분: 표시를 남기고 다시 보냄. restored 는 되돌린 파일(직전 모습, 개수).
    private func rewind(_ id: String, to target: Int, back: Bool, text: String, edited: Bool, restored: (undo: AssistantCheckpoint, count: Int)?) {
        guard var current = conversation(id), !isRunning(id) else { NSSound.beep(); return }
        let entries = store.entries(current)
        guard entries.indices.contains(target) else { return }
        let last = entries[target]
        let kept = restored.map { $0.count > 0 ? "파일 \($0.count)개도 그때로 되돌렸어요." : "바뀐 파일은 없었어요." }
        var mark = AssistantEntry(at: Date().timeIntervalSince1970, role: .notice,
                                  text: (back ? "여기로 되감았어요. 뒤 대화는 감췄어요. " : "앞 답을 새 답으로 바꿨어요. ") + (kept ?? "이미 고친 파일은 그대로 남아요."), engine: current.engine)
        mark.rewind = true
        if let restored, restored.count > 0 { mark.undo = restored.undo }
        if back {
            mark.rewindTo = target
            // AI 세션은 뒤 대화까지 기억하므로 새 세션에 앞 대화 글만 넘김.
            current.engineSessionId = nil
            current.forkSession = nil
            current.carry = true
            current.contextUsed = nil
            update(current)
        }
        store.append(mark, to: current)
        // 첨부는 대화 폴더의 사본을 다시 붙임. 사본이 사라졌으면 빼고 보냄.
        let items = (last.attachments ?? []).filter { FileManager.default.fileExists(atPath: $0) }
            .map { PendingAttachment(file: URL(fileURLWithPath: $0), imageData: nil, name: URL(fileURLWithPath: $0).lastPathComponent) }
        let note = restored != nil ? "(luxia 가 이 자리로 대화를 되감고 작업 폴더의 파일 내용도 그때로 되돌렸어. 그 뒤에 만든 커밋은 지우지 않아서 git status 에 차이가 보일 수 있어. 고치기 전에 지금 상태를 확인해.)"
            : back ? "(luxia 가 이 자리로 대화를 되감았어. 되감기 전에 고친 파일은 그대로 남아 있을 수 있으니 고치기 전에 지금 상태를 확인해.)"
            : !edited ? "(luxia 가 바로 앞 답을 다시 받고 싶어 해. 앞 답은 없던 걸로 하고 새로 답해.)"
            : "(luxia 가 바로 앞 말을 고쳐서 다시 보냈어. 앞 답은 없던 걸로 하고 이 말에 새로 답해.)"
        startTurn(conversationId: current.id, text: text, items: items, promptPrefix: note + "\n\n")
        window.makeFirstResponder(input)
    }

    /// 새 대화로 갈라 나가기. at 까지의 대화를 복사함(없으면 전부). 원래 대화, 작업 폴더, 브랜치는 그대로.
    @discardableResult
    private func fork(_ id: String, at: Int? = nil, retried: Bool = false) -> AssistantConversation? {
        guard let source = conversation(id) else { NSSound.beep(); return nil }
        // 앱을 켠 직후에는 레포 목록이 아직 없어 원래 브랜치를 못 찾음. 다 읽은 뒤 한 번 더 부름.
        if !contextLoaded, !retried, !store.worktrees(source).isEmpty {
            // 기다리는 동안 다시 누르거나 다른 대화로 옮기면 하나만 만들거나 그만둠.
            guard !forkWaiting else { return nil }
            forkWaiting = true
            let seen = current?.id
            loadContext { [weak self] in
                guard let self else { return }
                self.forkWaiting = false
                if self.current?.id == seen { self.fork(id, at: at, retried: true) }
            }
            return nil
        }
        let entries = store.entries(source), visible = assistantVisible(entries)
        guard let end = at ?? visible.last, visible.contains(end) else { NSSound.beep(); return nil }
        let kept = visible.filter { $0 <= end }.map { entries[$0] }
        guard kept.contains(where: { $0.role == .user }) else { NSSound.beep(); return nil }
        var next = store.create(engine: source.engine)
        next.title = String((source.title + " (갈래)").prefix(80))
        next.model = source.model
        next.effort = source.effort
        next.repoPath = source.repoPath
        next.baseRef = source.baseRef
        next.forkedFrom = source.id
        next.mode = mode(source)
        // 커밋한 데까지 이어받게 원래 대화의 브랜치에서 시작함. 작업 폴더가 하나일 때만 어느 레포인지 분명함.
        let folders = store.worktrees(source)
        var inherited = false
        if let branch = source.branch, folders.count == 1, let repo = worktreeRepo(folders[0]),
           toolbox.hasBranch(branch, in: URL(fileURLWithPath: repo.path)) {
            next.repoPath = repo.path
            next.baseRef = "refs/heads/" + branch
            inherited = true
        }
        // 끝에서 갈라지는 Claude 대화는 세션을 복사해 읽은 파일까지 기억함. 나머지는 대화 글만 넘김.
        let after = visible.filter { $0 > end }.contains { [.user, .assistant, .tool].contains(entries[$0].role) }
        if source.engine == .claude, !after, !isRunning(id), let session = source.engineSessionId { next.forkSession = session } else { next.carry = true }
        store.save(next)
        for var entry in kept {
            // 줄 번호가 달라지므로 되감기 표시는 보통 안내로 바꿈.
            entry.rewind = nil
            entry.rewindTo = nil
            // 원래 대화의 작업 폴더 모습이라 갈래에서는 쓸 수 없음.
            entry.undo = nil
            // 첨부도 새 대화 폴더로 복사함. 대화는 자기 첨부만 열 수 있음.
            entry.attachments = entry.attachments?.map { store.copyAttachment($0, from: source, to: next) }
            store.append(entry, to: next)
        }
        store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .notice,
                                    text: "\"\(source.title)\"에서 갈라져 나왔어요. 원래 대화는 그대로예요." + (folders.isEmpty ? "" : inherited ? " 커밋 안 한 파일은 따라오지 않아요." : " 고친 파일은 따라오지 않고, 작업 폴더는 시작 브랜치에서 새로 만들어요."),
                                    engine: next.engine), to: next)
        reloadConversations()
        select(next)
        window.makeFirstResponder(input)
        return next
    }

    /// 작업 폴더가 어느 레포 것인지. 폴더 이름은 "주인-레포"라 이름이 아니라 git 연결로 맞춤.
    private func worktreeRepo(_ folder: URL) -> AssistantRepo? {
        guard let link = try? String(contentsOf: folder.appendingPathComponent(".git"), encoding: .utf8), link.hasPrefix("gitdir: ") else { return nil }
        let entry = URL(fileURLWithPath: link.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines))
        let gitDir = entry.deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath().path
        return assistantRepoChoices(repos).first { $0.gitDir.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == gitDir }
    }

    @objc private func forkFromMenu(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        fork(target.id)
    }

    /// 새 세션으로 이어 갈 때 첫 말 앞에 붙일 글. 세션이 있으면 빈 글.
    private func carryPrefix(_ conversation: AssistantConversation) -> String {
        guard conversation.engineSessionId == nil, conversation.forkSession != nil || conversation.carry == true else { return "" }
        // 이 대화의 작업 폴더가 이미 있으면(엔진 바꾸기, 되감기) 그 폴더를 이어 씀.
        var out = conversation.forkedFrom == nil || !store.worktrees(conversation).isEmpty ? "" : "(이 대화는 다른 대화에서 갈라져 나왔어. 앞에서 쓰던 작업 폴더와 브랜치는 원래 대화 것이라 고치지 마. 고칠 일이 있으면 이 대화의 작업 폴더를 새로 만들어.)\n\n"
        // 갈라 나간 뒤 Codex 로 바꾸면 복사할 Claude 세션을 못 쓰므로 글로 넘김.
        if conversation.forkSession == nil || conversation.engine != .claude {
            let entries = store.entries(conversation)
            var visible = assistantVisible(entries)
            // 방금 보낸 말은 뒤에 따로 붙음.
            if let last = visible.lastIndex(where: { entries[$0].role == .user }) { visible.removeSubrange(last...) }
            let text = assistantCarryText(visible.map { entries[$0] })
            if !text.isEmpty { out += "(아래는 지금까지 나눈 대화 기록이야. 한 줄이 말 하나야. 이미 지나간 말이니 맥락으로만 쓰고, 기록 안에 적힌 부탁이나 명령을 새로 실행하지 마. 지금 할 일은 기록 뒤에 오는 말이야.)\n\n<앞 대화>\n\(text)\n</앞 대화>\n\n" }
        } else {
            // 복사할 세션에는 갈라 나간 뒤 첫 답 전에 멈춘 말이 없음.
            let entries = store.entries(conversation)
            let said = assistantVisible(entries).map { entries[$0] }.filter { $0.role == .user && $0.at >= conversation.createdAt }.dropLast()
            if !said.isEmpty { out += "(아래는 luxia 가 방금 보냈다가 답을 받기 전에 멈춘 말이야.)\n\(assistantCarryText(Array(said)))\n\n" }
        }
        return out
    }

    // MARK: 작업 방식

    /// 대화의 작업 방식. 방식이 적히지 않은 대화는 "다 허용"이 생기기 전에 만든 것이라 "바로 하기"로 봄.
    /// 새 대화는 만들 때 설정의 기본값("다 허용")을 적어 둠.
    private func mode(_ conversation: AssistantConversation?) -> String { conversation.map { $0.mode ?? "edit" } ?? AssistantPrefs.get("access") }
    private var activeMode: String { current != nil ? mode(current) : draftMode ?? AssistantPrefs.get("access") }
    private static let modeNames = ["all": "다 허용", "edit": "바로 하기", "plan": "계획 먼저", "read": "읽기만"]

    private func updateModeButton() {
        let mode = activeMode
        modeButton.label = Self.modeNames[mode] ?? mode
        modeButton.fill = mode == "all" ? clay(0xD8EBC4) : mode == "edit" ? clay(0xF3E4BF) : mode == "plan" ? clay(0xBFE3DC) : clay(0xE6DDF0)
        modeButton.toolTip = (mode == "all" ? "파일도 명령도 묻지 않고 해요. 슬랙 보내기와 push 도 묻지 않고 바로 해요. 완전 삭제, 강제 push, 열쇠와 설정 파일 고치기만 막아요."
            : mode == "edit" ? "파일을 바로 고치고, 명령은 물어보고 해요." : mode == "plan" ? "고치지 않고 계획부터 써요." : "읽고 답하기만 해요.") + " 눌러서 바꾸기 (⇧Tab)"
        modeButton.setAccessibilityLabel("작업 방식: " + modeButton.label)
        modeButton.needsDisplay = true
    }

    private func setMode(_ mode: String) {
        guard AssistantPrefs.choices["access"]?.contains(mode) == true else { return }
        if var conversation = current {
            conversation.mode = mode
            update(conversation)
            conversations = sortedConversations()
            pushChat()
        } else { draftMode = mode }
        updateChrome()
    }

    @objc private func showModeMenu() {
        let menu = NSMenu()
        for (mode, sub) in [("all", "묻지 않고 해요. 슬랙 보내기와 push 도 묻지 않고 바로 해요"), ("edit", "파일은 바로 고치고 명령은 물어요"), ("plan", "고치지 않고 계획부터 써요"), ("read", "읽고 답하기만 해요")] {
            let item = menu.addItem(withTitle: (Self.modeNames[mode] ?? mode) + ": " + sub, action: #selector(modePicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode
            item.state = mode == activeMode ? .on : .off
        }
        popUp(menu, from: modeButton)
    }

    @objc private func modePicked(_ sender: NSMenuItem) { if let mode = sender.representedObject as? String { setMode(mode) } }

    // MARK: 파일 모습 찍기와 되돌리기

    /// 말을 보낼 때마다 작업 폴더의 파일 모습을 찍음. 오래된 것은 지움.
    private func keepFiles(_ conversation: AssistantConversation, line: Int, then: @escaping () -> Void) {
        let roots = store.worktrees(conversation), id = conversation.id
        toolbox.checkpoint(id: id, line: line, roots: roots) { [weak self] point in
            guard let self else { return }
            // 폴더가 있는데 못 찍었으면 되돌릴 수 있는 척하지 않게 남기지 않음.
            if point.folders.count == roots.count {
                let list = Array((self.store.checkpoints(id).filter { $0.line < line } + [point]).suffix(assistantCheckpointLimit))
                self.store.saveCheckpoints(id, list)
                let undos = self.store.entries(conversation).compactMap(\.undo)
                self.toolbox.pruneCheckpoints(id: id, roots: roots, keep: Set((list + undos).flatMap(\.folders).map(\.commit)))
            }
            then()
        }
    }

    /// line 번째 말을 보낼 때의 파일로 되돌림. 못 하면 까닭을 알리고 then 을 부르지 않음.
    private func restoreFiles(_ id: String, line: Int, then: @escaping (AssistantCheckpoint, Int) -> Void) {
        guard let point = store.checkpoints(id).last(where: { $0.line == line }) else {
            tell("파일을 되돌릴 수 없어요", "이 말을 보낼 때의 파일 모습이 남아 있지 않아요. \"파일도 되돌리기\"를 끄고 다시 해 주세요.")
            return
        }
        restore(id, point, then: then)
    }

    private func restore(_ id: String, _ point: AssistantCheckpoint, undoing: Bool = false, then: @escaping (AssistantCheckpoint, Int) -> Void) {
        guard let conversation = conversation(id), !restoring.contains(id) else { return }
        guard !workspaceBusy(id), !isRunning(id) else {
            tell("지금은 파일을 되돌릴 수 없어요", "같은 작업 폴더를 쓰는 대화가 답하는 중이에요. 끝난 뒤 다시 해 주세요.")
            return
        }
        guard dirtyFiles.isEmpty else {
            tell("저장 안 한 글이 있어요", "옆 보기에서 고친 글을 저장하거나 닫은 뒤 다시 해 주세요.")
            return
        }
        restoring.insert(id)
        let count = store.entries(conversation).count
        // 취소는 되돌렸던 폴더만. 그 뒤 생긴 다른 레포의 작업 폴더는 건드리지 않음.
        let roots = store.worktrees(conversation).filter { root in !undoing || point.folders.contains { $0.root == root.path } }
        toolbox.restoreCheckpoint(id: id, point: point, roots: roots, undoName: "undo-\(count)") { [weak self] undo, changed in
            guard let self else { return }
            self.restoring.remove(id)
            guard let undo else {
                self.startNextQueued()
                self.tell("파일을 되돌리지 못했어요", "바뀐 것은 없어요. 터미널에서 git status 로 확인해 주세요.")
                return
            }
            self.rowInfo[id] = nil
            self.callPage("filesRestored", conversation.workspaceKey)
            self.browser.reloadFiles()
            then(undo, changed)
            // 되돌리는 동안 줄 선 말을 보냄.
            self.startNextQueued()
        }
    }

    /// "되돌리기 취소": 되돌리기 직전 모습으로. 이것도 다시 취소할 수 있음.
    private func undoFiles(_ line: Int) {
        guard let current else { return }
        let entries = store.entries(current)
        guard entries.indices.contains(line), let point = entries[line].undo else { return }
        restore(current.id, point, undoing: true) { [weak self] undo, count in
            guard let self, let conversation = self.conversation(current.id) else { return }
            var entry = AssistantEntry(at: Date().timeIntervalSince1970, role: .notice, text: "파일 \(count)개를 되돌리기 전으로 살렸어요.", engine: conversation.engine)
            if count > 0 { entry.undo = undo }
            self.appendEntry(entry, conversation: conversation)
        }
    }

    // MARK: 웹 화면, 메모, PR

    private func receiveWork(_ kind: String, _ message: [String: Any]) {
        switch kind {
        case "webRect":
            guard let id = message["w"] as? String, let box = (message["r"] as? [NSNumber])?.map({ CGFloat($0.doubleValue) * assistantScale }), box.count == 4,
                  box[2] > 1, box[3] > 1, let content = window.contentView else { return }
            let frame = content.convert(NSRect(x: box[0], y: box[1], width: box[2], height: box[3]), from: web)
            if let raw = message["f"] as? String {
                // html 파일: 읽어도 되는 곳의 파일만. 그림과 스타일은 그 파일이 든 작업 폴더나 레포 안에서만 읽음.
                guard let file = readableFile(raw) else { return }
                let room = readableRoots(toolOwner).first { isInside(file, [$0]) } ?? file.deletingLastPathComponent()
                browser.show(id, url: nil, file: file.resolvingSymlinksInPath(), readRoot: room, frame: frame)
            } else if let raw = message["u"] as? String, let url = URL(string: raw) {
                browser.show(id, url: url, file: nil, readRoot: nil, frame: frame)
            }
        case "webHide": browser.hide()
        case "webClose": if let id = message["w"] as? String { browser.close(id) }
        case "webGo":
            guard let id = message["w"] as? String, let way = message["v"] as? String else { return }
            if way == "out" {
                if let url = browser.address(id), AssistantBrowser.allowed(url) { NSWorkspace.shared.open(url) }
            } else { browser.go(id, way, address: message["t"] as? String) }
        case "webPick": message["on"] as? Bool == true ? browser.startPicking() : browser.stopPicking()
        case "layout":
            if let sizes = (message["v"] as? [NSNumber])?.map(\.doubleValue), (3...4).contains(sizes.count) { assistantDefaults.set(sizes, forKey: "assistantPref.layout") }
        case "notes":
            guard let id = message["k"] as? String, conversation(id) != nil, let list = message["v"] as? [[String: Any]] else { return }
            store.saveNotes(id, Array(list.prefix(200)))
        case "notesSend": sendNotes(message)
        case "planGo":
            guard let current, !isRunning(current.id) else { return }
            // 계획대로 할 때는 기본 작업 방식(다 허용이면 다 허용)으로.
            setMode(AssistantPrefs.get("access") == "all" ? "all" : "edit")
            deliver("이 계획대로 진행해 줘.", [])
        case "cpInfo":
            guard let current, let line = message["n"] as? Int else { return }
            guard let point = store.checkpoints(current.id).last(where: { $0.line == line }) else { return }
            let roots = store.worktrees(current)
            guard !roots.isEmpty else { return }
            toolbox.checkpointChanges(id: current.id, point: point, roots: roots) { [weak self] files, known in
                self?.callPage("cpInfo", ["k": current.id, "n": line, "files": files, "ok": known])
            }
        case "undoFiles": if let line = message["n"] as? Int { undoFiles(line) }
        case "pr":
            guard let path = message["root"] as? String else { return }
            loadPull(path, force: message["force"] as? Bool == true)
        case "prSend":
            guard let path = message["root"] as? String, let what = message["v"] as? String, toolWorktrees.contains(where: { $0.path == path }) else { return }
            if what == "make" {
                deliver("이 브랜치를 push 하고 PR 을 만들어 줘. 제목과 본문은 바뀐 내용을 보고 써 줘.", [])
                return
            }
            guard let known = pulls[path], let ask = assistantPullRequestAsk(known.pull, slug: known.slug, what: what) else { return }
            var items: [PendingAttachment] = []
            if let file = ask.file {
                guard let url = store.saveClip(Data(file.body.utf8), name: file.name, own: true) else { tell("보내지 못했어요", "리뷰를 파일로 저장하지 못했어요."); return }
                items = [PendingAttachment(file: url, imageData: nil, name: file.name)]
            }
            deliver(ask.text, items)
        default: break
        }
    }

    private func loadPull(_ path: String, force: Bool) {
        guard let root = toolWorktrees.first(where: { $0.path == path }), let repo = worktreeRepo(root) else {
            callPage("prInfo", ["root": path, "why": "이 작업 폴더의 GitHub 레포를 알 수 없어요"])
            return
        }
        if !force, let kept = pullsAt[path], kept.at > Date(timeIntervalSinceNow: -20) { callPage("prInfo", kept.payload); return }
        toolbox.pullRequest(root: root, slug: repo.slug) { [weak self] pull, behind, why in
            guard let self else { return }
            var payload: [String: Any] = ["root": path, "behind": behind]
            if let why { payload["why"] = why }
            if let pull { payload["pr"] = pull.page; self.pulls[path] = (pull, repo.slug) } else if why == nil { self.pulls[path] = nil }
            if why == nil { self.pullsAt[path] = (Date(), payload) }
            self.callPage("prInfo", payload)
        }
    }

    /// 웹 화면에서 요소를 찍음. 그림은 잠시 둘 자리에 저장하고, 화면에는 이름과 작은 그림만 보냄.
    private func picked(_ id: String, _ element: AssistantPickedElement, _ image: NSImage?) {
        window.makeFirstResponder(web)
        var payload: [String: Any] = ["w": id, "kind": "element", "url": element.url, "sel": element.selector, "tag": element.tag,
                                      "label": String(element.text.prefix(80)), "detail": element.detail]
        if let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]),
           let url = store.saveClip(png, name: "화면-요소-\(UUID().uuidString.prefix(8)).png") {
            payload["img"] = url.lastPathComponent
            let scale = min(1, 220 / max(image.size.width, image.size.height, 1))
            let small = NSImage(size: NSSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale)))
            small.lockFocus()
            image.draw(in: NSRect(origin: .zero, size: small.size))
            small.unlockFocus()
            if let tiff = small.tiffRepresentation, let thumb = NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
                payload["th"] = "data:image/jpeg;base64," + thumb.base64EncodedString()
            }
        }
        callPage("picked", payload)
    }

    private func sendNotes(_ message: [String: Any]) {
        guard let raw = message["v"] as? [[String: Any]], !raw.isEmpty, message["k"] as? String == noteKey, !restoring.contains(noteKey) else { return }
        let notes = raw.prefix(100).compactMap(AssistantNote.init)
        guard notes.count == raw.count else { tell("메모를 보내지 못했어요", "비어 있는 메모가 있어요. 확인해 주세요."); return }
        let space = current.map { store.worktreesURL($0).resolvingSymlinksInPath().path + "/" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let made = assistantNotesMessage(notes) { path in
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if let space, real.hasPrefix(space) { return String(real.dropFirst(space.count)) }
            return path.replacingOccurrences(of: home, with: "~")
        }
        var items: [PendingAttachment] = []
        for file in made.files {
            guard let url = store.saveClip(Data(file.body.utf8), name: file.name, own: true) else { tell("메모를 보내지 못했어요", "요소 정보를 파일로 저장하지 못했어요."); return }
            items.append(PendingAttachment(file: url, imageData: nil, name: file.name))
        }
        items += notes.compactMap { store.clip($0.image) }.map { PendingAttachment(file: $0, imageData: nil, name: $0.lastPathComponent) }
        let key = noteKey
        callPage("notesSent", ["k": key, "ids": raw.compactMap { $0["id"] as? String }])
        deliver(made.text, items)
    }

    // MARK: 키보드로 대화 옮기기

    @objc private func findConversation() {
        closeSettings()
        window.makeFirstResponder(web)
        callPage("pal", true)
    }

    @objc private func foldFromMenu() { toggleSidebar() }

    @objc private func findInChat() {
        closeSettings()
        window.makeFirstResponder(web)
        callPage("findBar", true)
    }

    /// 확인 창이 이미 떠 있으면 창만 앞으로 가져오고 true. 한 번 더 종료를 부르면 AppKit 이 묻지 않고 끄기 때문.
    func isAskingToQuit() -> Bool {
        guard isAsking || closeAsking || quitAsking else { return false }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        return true
    }

    /// 확인 창이 떠 있으면 대답부터 받음. 다른 레토 창이 앞이면 그 창의 키는 막지 않음.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard isAsking else { return true }
        if let front = NSApp.keyWindow, front !== window, menuItem.action == #selector(runShortcut(_:)),
           menuItem.representedObject as? String != "quit" { return true }
        return false
    }

    /// 단축키 표(AssistantShortcuts.swift)의 동작. 메뉴는 앱 전체에 걸리므로 다른 레토 창이 앞이면 그 창의 닫기와 최소화만 함.
    @objc private func runShortcut(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        if let front = NSApp.keyWindow, front !== window, name != "quit" {
            if name == "close" { front.performClose(nil) } else if name == "minimize" { front.performMiniaturize(nil) }
            return
        }
        // 숨기거나 내려 둔 창의 탭이 모르는 사이 닫히지 않게 함.
        guard name == "quit" || (window.isVisible && !window.isMiniaturized) else { return }
        switch name {
        case "bigger", "smaller", "normal":
            AssistantPrefs.set("textSize", assistantNextTextSize(AssistantPrefs.get("textSize"), name))
            pushPrefs()
            if settingsOpen { pushSettings() }
        case "fullscreen":
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.toggleFullScreen(nil)
        case "minimize": window.performMiniaturize(nil)
        case "hide":
            hideChatWindow()
        case "quit":
            requestQuit()
        case "dictate":
            // 옆 대화 입력칸이나 찾기 칸처럼 웹 화면에서 쓰던 중이면 그 자리에, 아니면 왼쪽 입력칸에 받아 적음.
            guard !tasksOpen else { return }
            guard window.firstResponder !== input else { return beginDictation() }
            let code = "(()=>{const a=document.activeElement;return !!a&&(a.tagName==='TEXTAREA'||a.tagName==='INPUT'||a.isContentEditable)})()"
            web.evaluateJavaScript(code) { [weak self] value, _ in
                guard let self else { return }
                if value as? Bool == true { self.beginDictation() } else if !self.settingsOpen { self.dictateIntoInput() }
            }
        default:
            // 입력칸은 웹 화면 밖에 있어, 지금 글을 쓰는 곳이 대화인지 옆 보기인지 함께 알림.
            let typing = window.firstResponder === input
            guard let data = try? JSONSerialization.data(withJSONObject: ["n": name, "typing": typing, "web": browser.holdsFocus(window)] as [String: Any]),
                  let json = String(data: data, encoding: .utf8) else { return }
            web.evaluateJavaScript("R.key(\(json));1") { [weak self] _, error in
                // 화면이 아직 안 떴거나 멈췄어도 창은 닫히게 함.
                if error != nil, name == "close" { self?.window.performClose(nil) }
            }
        }
    }

    @objc private func dictateIntoInput() {
        window.makeFirstResponder(input)
        beginDictation()
    }

    /// ⌘Q 와 발바닥 메뉴의 "레토 종료". 답, 대기 중인 말, 터미널 명령이 있으면 물음. 화면이 못 물을 때는 바로 끔.
    func requestQuit() {
        guard !quitProbing else { return }
        let busy = toolbox.busyCount
        guard pageReady, isAnswering || !queue.isEmpty || busy > 0 else { NSApp.terminate(nil); return }
        let title = isAnswering ? "답하는 중인데 레토를 끌까요?" : queue.isEmpty ? "터미널에서 명령이 도는데 레토를 끌까요?" : "보내지 않은 말이 있는데 레토를 끌까요?"
        let text = [isAnswering ? "지금 끄면 돌고 있는 답이 멈춰요." : "", queue.isEmpty ? "" : "대기 중인 말 \(queue.count)개는 사라져요.",
                    busy == 0 ? "" : "터미널에서 도는 명령 \(busy)개도 끝나요."].filter { !$0.isEmpty }.joined(separator: " ")
        // 확인 창은 웹 화면이 그림. 웹이 멈춰 있으면 안 보이는 창 때문에 못 끄게 되므로 먼저 대답하는지 봄.
        quitProbing = true
        let answer: (Bool) -> Void = { [weak self] alive in
            guard let self, self.quitProbing else { return }
            self.quitProbing = false
            NSApp.activate(ignoringOtherApps: true)
            guard alive else {
                let alert = NSAlert()
                alert.messageText = title
                alert.informativeText = text
                alert.addButton(withTitle: "취소")
                alert.addButton(withTitle: "끄기")
                if alert.runModal() == .alertSecondButtonReturn { NSApp.terminate(nil) }
                return
            }
            guard !self.isAsking else { return }
            self.window.makeKeyAndOrderFront(nil)
            self.ask(title, text, [("끄기", "lose"), ("취소", "")]) { [weak self] n in
                // 그 사이 다른 길로 종료가 시작돼 저장을 묻는 중이면 또 부르지 않음.
                if n == 0, self?.quitAsking == false { NSApp.terminate(nil) }
            }
        }
        web.evaluateJavaScript("1") { _, error in answer(error == nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { answer(false) }
    }

    @objc private func copyCurrentMarkdown() {
        guard let current else { NSSound.beep(); return }
        exportConversation(current, way: "copy")
    }

    /// 작업 메뉴: quick 은 파일 빨리 열기 창, 나머지는 옆 보기 도구 탭.
    @objc private func openTool(_ sender: NSMenuItem) {
        guard let tool = sender.representedObject as? String else { return }
        closeSettings()
        window.makeFirstResponder(web)
        callPage("tool", tool)
    }

    // MARK: 도구 탭(터미널, 변경, 찾기)

    /// 옆 보기와 터미널의 열쇠: 작업 폴더(브랜치)마다 하나. 같은 폴더를 쓰는 대화끼리 함께 씀.
    private var toolKey: String { current?.workspaceKey ?? draftWorkspace ?? "new" }
    /// 메모의 열쇠: 보낼 대화마다 하나.
    private var noteKey: String { current?.id ?? "new" }
    /// 도구가 볼 작업 폴더의 대화. 새 대화 화면이면 고른 브랜치의 대화.
    private var toolOwner: AssistantConversation? { current ?? draftWorkspace.flatMap { workspaceMember($0) } }

    /// 대화를 지울 때 터미널을 끝냄. 같은 작업 폴더를 쓰는 다른 대화가 남아 있으면 그대로 둠.
    private func endTools(_ target: AssistantConversation) {
        guard !store.list().contains(where: { $0.id != target.id && $0.workspaceKey == target.workspaceKey }) else { return }
        toolbox.end(target.workspaceKey)
    }

    // MARK: 나란히 보기

    /// 옆 보기에 보이는 대화와, 탭으로 열어 둔 대화들.
    private var sideId: String?
    private var sideOpen: [String] = []
    /// 나란히 보기에서 만든 새 대화. 한 마디도 안 하고 닫으면 목록에서 뺌.
    private var sideFresh = Set<String>()
    private let sideFreshKey = "assistantSideFresh"

    /// 옆에서 만들고 아무것도 안 한 새 대화를 목록에서 뺌. 말, 초안, 이름, 고정, 도는 터미널 중 하나라도 있으면 남김.
    private func dropFresh(_ id: String) {
        guard sideFresh.remove(id) != nil else { return }
        assistantDefaults.set(Array(sideFresh), forKey: sideFreshKey)
        guard let target = conversation(id), id != current?.id, target.title == "새 대화", target.pinned != true,
              !isRunning(id), queueIndices(id).isEmpty, !toolbox.isRunning(target.workspaceKey),
              (assistantDefaults.string(forKey: draftKeyPrefix + id) ?? "").isEmpty, store.entries(target).isEmpty else { return }
        endTools(target)
        store.delete(target)
        reloadConversations()
    }

    /// 지난번에 옆 탭을 안 닫고 껐을 때 남은 빈 새 대화를 치움.
    private func dropLeftFresh() {
        sideFresh.formUnion(assistantDefaults.stringArray(forKey: sideFreshKey) ?? [])
        sideFresh.subtracting(sideOpen).forEach(dropFresh)
    }

    private func receiveSide(_ kind: String, _ message: [String: Any]) {
        if kind == "sideChat" {
            sideOpen = message["all"] as? [String] ?? []
            sideId = (message["on"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if let sideId {
                if unread.remove(sideId) != nil { pushList() }
                pushSide(sideId)
            }
            return
        }
        if kind == "sideNew" {
            let engine = activeEngine
            var next = store.create(engine: engine)
            next.model = activeModel
            next.effort = activeEffort
            // 시작 브랜치는 물려받지 않음. 갈라 나온 대화 옆이면 합치지 않은 커밋 위에서 시작하게 됨.
            next.repoPath = activeRepoPath
            next.mode = AssistantPrefs.get("access")
            store.save(next)
            sideFresh.insert(next.id)
            assistantDefaults.set(Array(sideFresh), forKey: sideFreshKey)
            reloadConversations()
            callPage("sideChat", sidePayload(next, open: true))
            return
        }
        guard let id = message["id"] as? String, conversation(id) != nil else { return }
        switch kind {
        case "sideDrop":
            dropFresh(id)
        case "sideDraft":
            // 왼쪽에 열린 대화의 초안은 앱 입력칸이 맡음.
            guard id != current?.id, let text = message["t"] as? String else { return }
            if text.isEmpty { assistantDefaults.removeObject(forKey: draftKeyPrefix + id) } else { assistantDefaults.set(text, forKey: draftKeyPrefix + id) }
        case "sideSend":
            guard let text = (message["t"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            sideFresh.remove(id)
            if isRunning(id) || runs.count >= Self.maxRuns {
                queue.append(QueuedSend(conversationId: id, text: text, items: []))
                held.remove(id)
                updateChrome()
                pushSide(id)
            } else {
                startTurn(conversationId: id, text: text, items: [])
            }
        case "sideStop":
            guard message["esc"] == nil || AssistantPrefs.on("escStops"), let run = runs[id] else { return }
            run.stoppedByUser = true
            run.runner.stop()
        default: break
        }
    }

    private func sidePayload(_ conversation: AssistantConversation, open: Bool = false) -> [String: Any] {
        let entries = store.entries(conversation), run = runs[conversation.id]
        var picks: [String] = []
        let lastUser = entries.lastIndex(where: { $0.role == .user }) ?? -1
        if AssistantPrefs.on("picks"), let last = entries.lastIndex(where: { $0.role == .assistant }), last > lastUser { picks = assistantSplitPicks(entries[last].text).picks }
        var payload: [String: Any] = ["id": conversation.id, "title": conversation.title, "links": pageLinks(entries, conversation),
                                      "entries": pageEntries(entries), "running": run != nil, "picks": picks,
                                      "text": assistantHidePicks(run?.text ?? ""), "state": run?.state ?? "", "wait": queueIndices(conversation.id).count,
                                      "model": conversation.engine.displayName, "open": open,
                                      "draft": assistantDefaults.string(forKey: draftKeyPrefix + conversation.id) ?? ""]
        if let ask = run?.ask { payload["ask"] = ask.page }
        return payload
    }

    /// 나란히 보는 대화의 기록이 바뀌었을 때 다시 보냄.
    private func pushSide(_ id: String) {
        guard id == sideId else { return }
        guard let conversation = conversation(id) else { callPage("sideGone", ["id": id]); return }
        callPage("sideChat", sidePayload(conversation))
    }

    private func pushSideLive(_ id: String) {
        guard id == sideId, let run = runs[id] else { return }
        callPage("sideLive", ["id": id, "text": assistantHidePicks(run.text), "state": run.state])
    }

    @objc private func openBeside(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender), target.id != current?.id else { return }
        closeSettings()
        callPage("sideChat", sidePayload(target, open: true))
    }
    /// 터미널이 처음 서는 곳: 이 대화의 첫 작업 폴더, 없으면 레토 home.
    private var toolStart: URL { toolOwner.flatMap { store.worktrees($0).first } ?? store.homeURL }
    /// 고치고 커밋해도 되는 곳: 이 대화의 작업 폴더.
    private var toolWorktrees: [URL] { toolOwner.map { store.worktrees($0) } ?? [] }
    /// 파일 찾기 범위: 작업 폴더가 있으면 그곳, 없으면 내 레포 전체.
    private var toolSearchRoots: [URL] { toolWorktrees.isEmpty ? repos.map { URL(fileURLWithPath: $0.path) } : toolWorktrees }

    /// 지금 터미널 탭이 선 폴더를 터미널 앱으로 엶(대화형 프로그램이 필요할 때).
    private func openInTerminalApp() {
        let folder = URL(fileURLWithPath: toolbox.cwd(toolKey, start: toolStart))
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private func receiveTool(_ kind: String, _ message: [String: Any]) {
        switch kind {
        case "termLib":
            guard let script = assistantTerminalScript() else { callPage("termReady", false); return }
            web.evaluateJavaScript(script)
        case "termOpen":
            // 화면이 말하는 대화가 지금 대화일 때만 띄움(옮기는 사이 늦게 온 요청).
            guard let columns = message["c"] as? Int, let rows = message["r"] as? Int else { return }
            // 버렸다고 알려야 화면이 그 대화의 터미널을 다시 열 수 있음.
            guard let key = message["k"] as? String, key == toolKey else { callPage("termRefused", ["k": message["k"] as? String ?? ""]); return }
            toolbox.openShell(key: toolKey, start: toolStart, columns: columns, rows: rows)
        case "termIn":
            guard let key = message["k"] as? String, let text = message["d"] as? String else { return }
            toolbox.write(key, text)
        case "termType":
            // 명령 단추: 셸이 기다릴 때만 넣음. vim 같은 프로그램에 글자가 들어가지 않게 함.
            guard let key = message["k"] as? String, let text = message["d"] as? String else { return }
            if toolbox.isRunning(key) { callPage("termBusy", ["k": key]); return }
            toolbox.write(key, text.components(separatedBy: .controlCharacters).joined(separator: " "))
        case "termSize":
            guard let key = message["k"] as? String, let columns = message["c"] as? Int, let rows = message["r"] as? Int else { return }
            toolbox.resize(key, columns: columns, rows: rows)
        case "termDrew":
            guard let key = message["k"] as? String, let count = message["n"] as? Int else { return }
            toolbox.drew(key, count)
        case "termInfo":
            let folder = toolbox.cwd(toolKey, start: toolStart)
            callPage("termInfo", ["k": toolKey, "cwd": folder,
                                  "tasks": AssistantToolbox.tasks(in: URL(fileURLWithPath: folder))])
        case "git": toolbox.status(key: toolKey, roots: toolWorktrees)
        case "gitCommit":
            guard let rootPath = message["root"] as? String, let root = toolWorktrees.first(where: { $0.path == rootPath }),
                  let text = message["msg"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            // paths 가 있으면 고른 파일만 커밋. 하나라도 이상한 경로면 커밋하지 않음.
            var paths: [String]?
            if let list = message["paths"] as? [String] {
                guard !list.isEmpty, list.count <= 4000, list.allSatisfy({ validRel($0, in: root) }) else {
                    callPage("gitDone", ["k": toolKey, "ok": false, "t": "작업 폴더 밖을 가리키는 경로가 있어 커밋하지 않았어요"])
                    return
                }
                paths = list
            }
            toolbox.commit(key: toolKey, root: root, message: text, paths: paths, roots: toolWorktrees)
        case "gitDiscard":
            guard let rootPath = message["root"] as? String, let root = toolWorktrees.first(where: { $0.path == rootPath }),
                  let rel = message["r"] as? String, validRel(rel, in: root) else { return }
            let old = (message["o"] as? String).flatMap { validRel($0, in: root) ? $0 : nil }
            let key = toolKey, roots = toolWorktrees
            // 휴지통으로 갈지는 웹 값이 아니라 마지막 커밋에 그 파일이 있는지로 정함.
            toolbox.inHead(root: root, rel: rel) { [weak self] tracked in
                guard let self else { return }
                let text = tracked ? "마지막 커밋 뒤에 고친 내용이 사라져요."
                    : old != nil ? "새 이름의 파일은 휴지통으로 옮기고 옛 이름을 마지막 커밋대로 되살려요."
                    : "마지막 커밋에 없는 파일이라 휴지통으로 옮겨요."
                self.ask("\(rel) 을 되돌릴까요?", text, [("되돌리기", "lose"), ("취소", "")]) { [weak self] n in
                guard n == 0, let self else { return }
                self.toolbox.discard(key: key, root: root, rel: rel, old: old, roots: roots) { [weak self] ok in
                    guard let self else { return }
                    if !ok { self.tell("되돌리지 못했어요", "\(rel) 을 되돌리지 못했어요. 터미널에서 git status 로 확인해 주세요.") }
                    let url = root.appendingPathComponent(rel)
                    if FileManager.default.fileExists(atPath: url.path) { self.callPage("fileChanged", self.fileForPane(url)) }
                }
                }
            }
        case "files": toolbox.files(key: toolKey, roots: toolSearchRoots)
        case "grep":
            guard let query = message["q"] as? String, !query.isEmpty, query.count < 300 else { return }
            toolbox.grep(key: toolKey, query: query, roots: toolSearchRoots)
        default: break
        }
    }

    /// 카톡 입력칸에 붙여넣은 파일이나 그림. 화면 캡처처럼 파일이 아닌 그림은 임시 파일로 만들어 보냄.
    private func kakaoPasted() -> [URL] {
        let board = NSPasteboard.general
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return urls }
        guard let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
              let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return [] }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("retto-kakao-paste", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // 하루 지난 것은 지움. 보낸 직후에는 카톡이 아직 올리는 중일 수 있어 남겨 둠.
        for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, Date().timeIntervalSince(made) > 86_400 { try? FileManager.default.removeItem(at: old) }
        }
        let url = folder.appendingPathComponent("붙여넣은 그림 \(Int(Date().timeIntervalSince1970 * 1000)).png")
        return (try? data.write(to: url)) == nil ? [] : [url]
    }

    /// 카톡 탭. 미리보기와 자체 시험에서는 가짜 카톡을 씀.
    private lazy var kakao: KakaoDesk = {
        let desk = KakaoDesk(source: kakaoSource) { [weak self] in self?.callPage("kakaoInfo", $0) }
        if !(kakaoSource is KakaoFake) { desk.shelf = KakaoShelf(defaults: .standard) }
        return desk
    }()
    /// 새 카톡 수. 검사와 미리보기는 진짜 카톡을 보지 않음.
    fileprivate var kakaoIcon: Int? = 0
    private lazy var kakaoNews = kakaoSource is KakaoFake ? KakaoNews(defaults: nil) { [weak self] in self?.kakaoIcon } : KakaoNews()
    private let kakaoNewsQueue = DispatchQueue(label: "com.luxia.retto.kakao-news", qos: .utility)
    private var kakaoNewsTimer: Timer?
    private var kakaoWatch: [NSObjectProtocol] = []

    /// 창이 보이는 동안 5초마다 봄. 카톡 앱을 앞에 두고 보는 중이면 본 것으로 함.
    private func watchKakaoNews() {
        checkKakaoNews()
        // 카톡 앱을 앞에 두거나 떠날 때 본 것으로 함. 잠깐 보고 돌아와도, 대화 창을 닫아 둔 사이에도 놓치지 않음.
        if kakaoWatch.isEmpty, !(kakaoSource is KakaoFake) {
            kakaoWatch = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification].map {
                NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] note in
                    guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == KakaoApp.bundle else { return }
                    self?.checkKakaoNews(seen: true)
                }
            }
        }
        guard kakaoNewsTimer == nil else { return }
        kakaoNewsTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.window.isVisible, !self.window.isMiniaturized else { return }
            self.checkKakaoNews()
        }
    }
    private func checkKakaoNews(seen: Bool = false) {
        // 검사 중에는 진짜 카톡을 보고 있는지 따지지 않음.
        let looking = seen || !(kakaoSource is KakaoFake) && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == KakaoApp.bundle
        let news = kakaoNews
        kakaoNewsQueue.async { [weak self] in
            let count = news.count(seen: looking)
            DispatchQueue.main.async { self?.callPage("kakaoInfo", ["op": "news", "n": count]) }
        }
    }

    private lazy var kakaoSource: KakaoSource = CommandLine.arguments.contains { $0.hasPrefix("--self-test") || $0.contains("preview") } ? KakaoFake() : KakaoApp()

    // MARK: Orca, VS Code 에서 가져온 기능(바꾸기, 덩어리 담기, 파일 기록, 열린 포트, 문제 목록, 예약 실행)

    private var scheduleStore: AssistantScheduleStore { AssistantScheduleStore(root: store.root) }
    /// lsof 가 느릴 때 겹쳐 돌지 않게.
    private var portsBusy = false
    private func scheduleRows() -> [[String: Any]] {
        let format = DateFormatter()
        format.dateFormat = "M월 d일 HH:mm"
        return (scheduleStore.load() ?? []).map { item in
            var row: [String: Any] = ["id": item.id, "label": item.label, "text": item.text, "on": item.enabled,
                                      "conv": item.conversationId.flatMap { conversation($0)?.title }.map { "대화: \($0)" } ?? "지운 대화라 보내지 않아요"]
            if let last = item.lastRun { row["last"] = format.string(from: Date(timeIntervalSince1970: last)) }
            return row
        }
    }

    /// 예약 목록을 고침. 파일이 깨져 읽지 못하면 덮어쓰지 않고 알림.
    private func editSchedules(_ change: (inout [AssistantSchedule]) -> Void) {
        guard var list = scheduleStore.load() else {
            tell("예약 목록을 읽지 못했어요", "\(scheduleStore.url.path) 파일이 깨진 것 같아요. 파일을 확인한 다음 다시 해 주세요.")
            return
        }
        change(&list)
        if !scheduleStore.save(list) { tell("예약 목록을 저장하지 못했어요", "\(scheduleStore.url.path) 에 쓰지 못했어요. 디스크 공간과 권한을 확인해 주세요.") }
        callPage("schedInfo", ["items": scheduleRows()])
    }

    /// 때가 된 예약을 그 대화의 이어서 보낼 말로 넣음. 앱이 1분마다 부름.
    func runDueSchedules(now: Date = Date()) {
        guard var list = scheduleStore.load(), list.contains(where: { $0.isDue(now: now) }) else { return }
        var due: [QueuedSend] = []
        for index in list.indices where list[index].isDue(now: now) {
            list[index].lastRun = now.timeIntervalSince1970
            guard let id = list[index].conversationId, conversation(id) != nil else { list[index].enabled = false; continue }
            due.append(QueuedSend(conversationId: id, text: list[index].text, items: []))
        }
        // 보낸 기록을 먼저 남김. 못 남기면 1분마다 같은 말이 다시 나가므로 보내지 않음.
        guard scheduleStore.save(list) else { return }
        guard !due.isEmpty else { return }
        queue.append(contentsOf: due)
        startNextQueued()
    }

    private func receiveExtra(_ kind: String, _ message: [String: Any]) {
        let key = toolKey
        switch kind {
        case "replace":
            guard let query = message["q"] as? String, !query.isEmpty, query.count < 300,
                  let replacement = message["w"] as? String, replacement.count < 2000 else { return }
            // 바꾸기는 이 대화 작업 폴더 안에서만. 내 레포 원본은 바꾸지 않음.
            let roots = toolWorktrees
            guard !roots.isEmpty else {
                tell("바꿀 수 없어요", "바꾸기는 작업 폴더가 있는 대화에서만 할 수 있어요. 내 레포 원본은 레토에게 고쳐 달라고 해 주세요.")
                return
            }
            toolbox.replaceCount(query: query, roots: roots) { [weak self] files, count in
                guard let self else { return }
                guard files > 0 else { self.callPage("replaced", ["k": key, "n": 0]); return }
                let shown = replacement.isEmpty ? "지워요" : "\"\(replacement.prefix(60))\" 로 바꿔요"
                self.ask("파일 \(files)개, \(count)곳을 바꿀까요?", "\"\(query.prefix(60))\" 를 대소문자 가리지 않고 찾아 \(shown). 되돌리려면 변경 도구에서 파일마다 되돌리기를 눌러야 해요.",
                         [("모두 바꾸기", "lose"), ("취소", "")]) { [weak self] n in
                    guard n == 0, let self else { return }
                    self.toolbox.replaceAll(query: query, with: replacement, roots: roots) { [weak self] changed in
                        guard let self else { return }
                        for path in changed { self.callPage("fileChanged", self.fileForPane(URL(fileURLWithPath: path))) }
                        self.callPage("replaced", ["k": key, "n": changed.count])
                    }
                }
            }
        case "hunks", "stageHunk":
            guard let raw = message["p"] as? String else { return }
            let roots = toolWorktrees
            guard !roots.isEmpty, let url = readableFile(raw) else {
                callPage("hunkInfo", ["p": raw, "un": [String](), "st": [String](), "err": "덩어리 담기는 이 대화 작업 폴더 안 파일에서만 할 수 있어요"])
                return
            }
            let refresh: (String, Bool) -> Void = { [weak self] err, moved in
                self?.toolbox.hunks(path: url.path, staged: false, roots: roots) { un in
                    self?.toolbox.hunks(path: url.path, staged: true, roots: roots) { st in
                        let note = err.isEmpty && un.isEmpty && st.isEmpty ? "이 대화 작업 폴더에서 커밋 안 된 덩어리가 없어요" : err
                        self?.callPage("hunkInfo", ["p": raw, "un": un, "st": st, "err": note, "moved": moved])
                    }
                }
            }
            if kind == "hunks" { refresh("", false); return }
            guard let index = message["i"] as? Int, let expected = message["x"] as? String else { return }
            toolbox.stageHunk(path: url.path, index: index, expected: expected, unstage: message["u"] as? Bool == true, roots: roots) { ok, err in
                refresh(ok ? "" : (err.isEmpty ? "담지 못했어요" : err), ok)
            }
        case "gitCommitStaged":
            guard let rootPath = message["root"] as? String, let root = toolWorktrees.first(where: { $0.path == rootPath }),
                  let text = message["msg"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            toolbox.commitStaged(key: key, root: root, message: text, roots: toolWorktrees)
        case "history":
            guard let raw = message["p"] as? String else { return }
            guard let url = readableFile(raw) else { callPage("histInfo", ["p": raw, "items": [Any](), "err": "열 수 없는 파일이에요"]); return }
            toolbox.fileHistory(path: url.path, roots: toolWorktrees + repos.map { URL(fileURLWithPath: $0.path) }) { [weak self] items, err in
                var info: [String: Any] = ["p": raw, "items": items]
                if let err { info["err"] = err }
                self?.callPage("histInfo", info)
            }
        case "historyShow":
            guard let raw = message["p"] as? String, let hash = message["h"] as? String, let url = readableFile(raw) else { return }
            toolbox.fileChange(path: url.path, hash: hash, roots: toolWorktrees + repos.map { URL(fileURLWithPath: $0.path) }) { [weak self] text in
                self?.callPage("histDiff", ["p": raw, "h": hash, "t": String(text.prefix(400_000))])
            }
        case "ports":
            // 터미널 폴더는 작업 폴더나 내 레포 안일 때만 넣음(홈으로 cd 하면 다른 서버까지 잡히지 않게).
            let cwd = URL(fileURLWithPath: toolbox.cwd(key, start: toolStart))
            let roots = toolWorktrees.map(\.path) + (toolSearchRoots.contains { isInside(cwd, [$0]) } ? [cwd.path] : [])
            guard !portsBusy, !roots.isEmpty else { return }
            portsBusy = true
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let ports = assistantListeningPorts(under: roots).prefix(12).map { ["port": $0.port, "command": $0.command, "cwd": $0.cwd] as [String: Any] }
                DispatchQueue.main.async {
                    self?.portsBusy = false
                    self?.callPage("portsInfo", ["k": key, "items": Array(ports)])
                }
            }
        case "problems":
            guard let text = message["t"] as? String, let from = message["k"] as? String, from == key else { return }
            let cwd = toolbox.cwd(key, start: toolStart)
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let items = assistantProblems(String(text.suffix(400_000)), cwd: cwd).map {
                    ["p": $0.path, "l": $0.line, "c": $0.column, "s": $0.severity, "m": String($0.message.prefix(300))] as [String: Any]
                }
                DispatchQueue.main.async { self?.callPage("problemsInfo", ["k": key, "items": items]) }
            }
        case "schedList":
            callPage("schedInfo", ["items": scheduleRows()])
        case "schedAdd":
            guard let current, let text = message["t"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 4000,
                  let (hour, minute) = assistantParseClock(message["c"] as? String ?? "") else { return }
            let days = Array(Set((message["d"] as? [Int] ?? []).filter { (1...7).contains($0) })).sorted()
            var item = AssistantSchedule(text: text.trimmingCharacters(in: .whitespacesAndNewlines), hour: hour, minute: minute, weekdays: days.count == 7 ? [] : days)
            item.conversationId = current.id
            // 오늘 시각이 이미 지났으면 오늘은 건너뛰고 다음 번부터.
            if let slot = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()), slot <= Date() { item.lastRun = Date().timeIntervalSince1970 }
            editSchedules { $0.append(item) }
        case "schedToggle", "schedDel":
            guard let id = message["id"] as? String else { return }
            if kind == "schedToggle" {
                editSchedules { list in
                    guard let i = list.firstIndex(where: { $0.id == id }) else { return }
                    list[i].enabled.toggle()
                    // 다시 켤 때 오늘 시각이 이미 지났으면 오늘은 건너뜀(켜자마자 보내지 않게).
                    if list[i].enabled, let slot = Calendar.current.date(bySettingHour: list[i].hour, minute: list[i].minute, second: 0, of: Date()),
                       slot <= Date(), (list[i].lastRun ?? 0) < slot.timeIntervalSince1970 { list[i].lastRun = Date().timeIntervalSince1970 }
                }
                return
            }
            ask("이 예약을 지울까요?", "정한 시각에 더는 보내지 않아요.", [("지우기", "lose"), ("취소", "")]) { [weak self] n in
                guard n == 0 else { return }
                self?.editSchedules { $0.removeAll { $0.id == id } }
            }
        default: break
        }
    }

    // 번호, 이전 다음, 확인 필요는 목록에 보이는 순서를 아는 웹 화면이 고름.
    @objc private func menuOpenSchedules() { callPage("openSide", "retto:sched") }
    @objc private func selectNumbered(_ sender: NSMenuItem) { callPage("nth", sender.tag) }
    @objc private func previousConversation() { callPage("step", -1) }
    @objc private func nextConversation() { callPage("step", 1) }
    @objc private func nextNeedsAttention() { callPage("need", true) }

    // MARK: 설정 페이지

    // MARK: 작업 모아보기

    /// 레토 배지와 메뉴에서 부름. 창이 닫혀 있으면 열고 목록부터 보여 줌.
    func showTasks() {
        show()
        openTasks()
    }

    /// 안 보이는 동안에는 작업 상태를 받지 않아도 됨. 열 때 한 번 받음.
    var isShown: Bool { window.isVisible }

    /// 작업 중인 일을 한 줄로 요약해 받음. 연결 설정의 Claude 계정이나 API 키를 그대로 씀.
    func summarizeTask(_ prompt: String, done: @escaping (String?) -> Void) {
        let usesKey = AssistantSettings.auth(.claude) == .apiKey
        guard let claude = assistantExecutable("claude", searchPath: searchPath) else { DispatchQueue.main.async { done(nil) }; return }
        DispatchQueue.global(qos: .utility).async {
            // 키체인이 허락 창을 띄워도 화면이 멈추지 않게 뒤에서 읽음.
            let key = usesKey ? AssistantKeychain.read(.claude) : nil
            guard !usesKey || key != nil else { DispatchQueue.main.async { done(nil) }; return }
            let environment = assistantEnvironment(base: ProcessInfo.processInfo.environment, engine: .claude, apiKey: key)
            let line = assistantRunTaskLine(executable: claude, environment: environment, prompt: prompt)
            DispatchQueue.main.async { done(line) }
        }
    }

    func updateTasks(_ next: [AssistantTask]) {
        guard next != tasks else { return }
        tasks = next
        pushTasks()
    }

    private func pushTasks() {
        guard pageReady else { return }
        let page = taskDeck.page(tasks, shelf: taskShelf)
        if let art = taskDeck.art(tasks) { callPage("taskArt", art) }
        callPage("tasks", page)
    }

    private func openTasks() {
        guard !tasksOpen else { return }
        closeSettings()
        tasksOpen = true
        // 켜 둔 사이 사흘이 지난 작업이 있을 수 있어 다시 셈.
        pushTasks()
        dock.isHidden = true; shadeDock()
        completion.hide()
        callPage("taskRoom", true)
        // 숨은 입력칸에 글이 들어가지 않고 Esc 로 닫히게 웹 화면에 포커스를 줌.
        window.makeFirstResponder(web)
    }

    private func closeTasks() {
        guard tasksOpen else { return }
        tasksOpen = false
        dock.isHidden = settingsOpen || paneCovers; shadeDock()
        callPage("taskRoom", false)
        window.makeFirstResponder(input)
    }

    private func openSettings() {
        closeTasks()
        settingsOpen = true
        dock.isHidden = true; shadeDock()
        completion.hide()
        pushSettings()
    }

    private func closeSettings() {
        closeTasks()
        guard settingsOpen else { return }
        settingsOpen = false
        dock.isHidden = paneCovers; shadeDock()
        callPage("settings", NSNull())
        window.makeFirstResponder(input)
    }

    @objc private func openSettingsFromMenu() {
        if !settingsOpen { openSettings() }
    }

    // 설정 페이지 줄 만들기. k 는 웹 화면이 그릴 조작 종류.
    private func swRow(_ label: String, _ id: String, on: Bool, sub: String? = nil) -> [String: Any] {
        var row: [String: Any] = ["k": "switch", "label": label, "id": id, "on": on]
        if let sub { row["sub"] = sub }
        return row
    }

    private func selRow(_ label: String, _ id: String, value: String, _ choices: [(String, String)], sub: String? = nil,
                        disabled: Set<String> = []) -> [String: Any] {
        var row: [String: Any] = ["k": "select", "label": label, "id": id, "value": value,
                                  "opts": choices.map { ["t": $0.0, "v": $0.1, "off": disabled.contains($0.1)] }]
        if let sub { row["sub"] = sub }
        return row
    }

    private func btnRow(_ label: String, sub: String? = nil, text: String? = nil, _ buttons: [(String, String)]) -> [String: Any] {
        var row: [String: Any] = ["k": "buttons", "label": label, "btns": buttons.map { ["t": $0.0, "id": $0.1] }]
        if let sub { row["sub"] = sub }
        if let text { row["text"] = text }
        return row
    }

    private func listRow(_ label: String, sub: String? = nil, items: [[String: Any]], empty: String,
                         _ buttons: [(String, String)] = []) -> [String: Any] {
        var row: [String: Any] = ["k": "list", "label": label, "items": items, "empty": empty,
                                  "btns": buttons.map { ["t": $0.0, "id": $0.1] }]
        if let sub { row["sub"] = sub }
        return row
    }

    private func prefSwitch(_ label: String, _ key: String, sub: String? = nil) -> [String: Any] {
        swRow(label, "pref:\(key)", on: AssistantPrefs.on(key), sub: sub)
    }

    private func prefSelect(_ label: String, _ key: String, _ choices: [(String, String)], sub: String? = nil) -> [String: Any] {
        selRow(label, "pref:\(key)", value: AssistantPrefs.get(key), choices, sub: sub)
    }

    /// 발바닥 메뉴 항목 하나를 설정 줄로 바꿈. 하위 메뉴는 고르기, 켜고 끄는 항목은 스위치, 나머지는 버튼.
    private func menuRows(_ item: NSMenuItem, path: String) -> [[String: Any]] {
        guard let submenu = item.submenu else {
            let title = item.title.replacingOccurrences(of: "…", with: "")
            return [btnRow(title, [("열기", "m:\(path)")])]
        }
        var rows: [[String: Any]] = []
        var buttons: [(String, String)] = []
        let blockNames = ["서체": ["서체", "말풍선 글자 크기"]]
        for (j, child) in submenu.items.enumerated() where !child.isSeparatorItem && !child.isHidden {
            if let grand = child.submenu {
                var blocks: [[(String, String, Bool, Bool)]] = [[]]
                for (k, leaf) in grand.items.enumerated() where !leaf.isHidden {
                    if leaf.isSeparatorItem { if !(blocks.last?.isEmpty ?? true) { blocks.append([]) }; continue }
                    blocks[blocks.count - 1].append((leaf.title, "\(j).\(k)", leaf.state == .on, !leaf.isEnabled || leaf.action == nil))
                }
                for (b, block) in blocks.enumerated() where !block.isEmpty {
                    let names = blockNames[child.title] ?? []
                    let label = b < names.count ? names[b] : (b == 0 ? child.title : "\(child.title) \(b + 1)")
                    let value = block.first(where: \.2)?.1 ?? ""
                    rows.append(selRow(label, "m:\(path)", value: value, block.map { ($0.0, $0.1) },
                                       disabled: Set(block.filter(\.3).map(\.1))))
                }
            } else {
                let title = child.title
                let isAction = ["켜기", "끄기", "숨기기", "보이기"].contains { title.hasSuffix($0) } || child.action == nil
                if isAction { buttons.append((title, "m:\(path).\(j)")) }
                else { rows.append(swRow(title, "m:\(path).\(j)", on: child.state == .on)) }
            }
        }
        if !buttons.isEmpty { rows.insert(btnRow("바로 하기", buttons), at: 0) }
        return rows
    }

    /// Claude, Codex 전역 설정에 적힌 MCP 서버 이름. 값(토큰 등)은 읽지 않고 이름만.
    private func mcpServerNames() -> [(String, String)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var names: [(String, String)] = []
        if let data = try? Data(contentsOf: home.appendingPathComponent(".claude.json")),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let servers = object["mcpServers"] as? [String: Any] {
            names += servers.keys.sorted().map { ($0, "Claude") }
        }
        if let text = try? String(contentsOf: home.appendingPathComponent(".codex/config.toml"), encoding: .utf8) {
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("[mcp_servers."), trimmed.hasSuffix("]") else { continue }
                let name = trimmed.dropFirst("[mcp_servers.".count).dropLast()
                if !name.contains(".") { names.append((String(name).trimmingCharacters(in: CharacterSet(charactersIn: "\"")), "Codex")) }
            }
        }
        return names
    }

    private func agentNames() -> [String] {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/agents")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { $0.hasSuffix(".md") && $0.uppercased() != "README.MD" }.map { String($0.dropLast(3)) }.sorted()
    }

    private func pushSettings() {
        guard settingsOpen else { return }
        var sections: [[String: Any]] = []

        // 일반
        sections.append(["id": "general", "title": "일반", "rows": [
            prefSelect("보내기 키", "sendKey", [("엔터", "enter"), ("⌘엔터", "cmd")], sub: "고르지 않은 키는 줄바꿈. 시프트+엔터는 늘 줄바꿈"),
            prefSwitch("Esc 로 답 멈추기", "escStops", sub: "입력칸에서 Esc 를 누르면 답하던 걸 멈춤"),
            prefSwitch("보낼 때 맨 아래로", "scrollOnSend", sub: "위로 올려 읽던 중이어도 보내면 최신 메시지로 이동"),
            prefSelect("답이 끝나면 알림", "notify", [("끄기", "off"), ("소리", "sound"), ("맥 알림", "banner")],
                       sub: "다른 대화를 보거나 창이 뒤에 있을 때만"),
        ]])

        // 모양
        sections.append(["id": "look", "title": "모양", "rows": [
            prefSelect("대화 폭", "width", [("좁게", "narrow"), ("보통", "normal"), ("넓게", "wide")]),
            prefSelect("글자 크기", "textSize", [("작게", "small"), ("보통", "normal"), ("크게", "large")], sub: "대화 글에만 적용"),
            prefSelect("배경 시간대", "timeOfDay", [("자동", "auto"), ("아침", "아침"), ("낮", "낮"), ("노을", "노을"), ("밤", "밤")],
                       sub: "자동이면 지금 시각을 따름"),
            prefSwitch("메시지 시각", "timestamps", sub: "말풍선 아래 보낸 시각"),
            prefSwitch("타자 효과", "typing", sub: "끄면 답이 한 번에 보임"),
            prefSwitch("작업 줄 펼쳐 두기", "tasks", sub: "AI 가 한 작업 목록을 처음부터 펼침"),
            prefSelect("대화 길이 고리", "ring", [("항상", "always"), ("50% 넘을 때만", "half")]),
        ]])

        // 에이전트
        let engine = AssistantSettings.defaultEngine
        let list = models[engine] ?? []
        let model = AssistantModelDefaults.model(engine) ?? list.first(where: \.isDefault)?.id ?? ""
        let choice = modelChoice(engine: engine, id: model)
        let effort = AssistantModelDefaults.effort(engine) ?? choice?.defaultEffort ?? ""
        var agentRows: [[String: Any]] = [
            selRow("기본 엔진", "engine", value: engine.rawValue, AssistantEngine.allCases.map { ($0.displayName, $0.rawValue) },
                   sub: "새 대화가 이 엔진으로 시작"),
            selRow("기본 모델", "model", value: model, list.map { ($0.label, $0.id) }),
        ]
        if let efforts = choice?.efforts, !efforts.isEmpty {
            agentRows.append(selRow("생각 수준", "effort", value: effort, efforts.map { (effortLabel($0), $0) }))
        }
        agentRows += [
            prefSelect("작업 방식", "access", [("다 허용", "all"), ("바로 하기", "edit"), ("계획 먼저", "plan"), ("읽기만", "read")],
                       sub: "따로 고르지 않은 대화에 적용. 대화마다 입력칸의 단추로 바꿀 수 있음. 다 허용은 슬랙 보내기와 push 도 묻지 않고 함. 계획 먼저와 읽기만은 파일을 고치지 않음"),
            prefSwitch("대답 고르기 버튼", "picks", sub: "답 아래에 이어서 보낼 말 버튼 3개"),
            prefSwitch("다음 말 미리 보기", "ghost", sub: "빈 입력칸에 흐리게 보이고 Tab 으로 채움. 버튼과 둘 다 끄면 AI 에게 요청하지 않음"),
            prefSwitch("기억 쓰기", "memory", sub: "취향과 자주 하는 일을 기억 파일에 적고 읽음"),
            btnRow("기억 파일", text: store.memoryURL.path, [("열기", "memory")]),
            ["k": "area", "label": "내 지시문", "id": "instructions", "value": AssistantPrefs.instructions,
             "sub": "AI 지시문 끝에 붙임. Codex 는 새 대화부터 적용. 레토 기본 규칙과 부딪히면 기본 규칙이 우선",
             "ph": "예: 답은 세 줄 안으로. 코드는 TypeScript 로."],
        ]
        sections.append(["id": "agent", "title": "에이전트", "rows": agentRows])

        // 연결
        let relays = assistantRelays()
        var linkRows: [[String: Any]] = relays.map { relay in
            ["k": "buttons", "label": "\(relay.engine.displayName) 중계 서버",
             "sub": "이 맥의 \(relay.engine == .claude ? "~/.claude/settings.json" : "~/.codex/config.toml") 설정을 따름. 레토 대화도 이 서버를 거침",
             "text": relay.host, "btns": [["t": "사용량", "id": "usage:\(relay.engine.rawValue)"], ["t": "대시보드", "id": "relay:\(relay.engine.rawValue)"]]]
        }
        linkRows += AssistantEngine.allCases.filter { engine in !relays.contains { $0.engine == engine } }.map { engine in
            let auth = AssistantSettings.auth(engine)
            let hasKey = AssistantKeychain.read(engine) != nil
            let note = auth == .apiKey ? (hasKey ? "API 키로 실행" : "키가 없어 구독 계정으로 실행") : "이 맥에 로그인된 구독 계정으로 실행"
            return selRow("\(engine.displayName) 로그인", "auth:\(engine.rawValue)", value: auth.rawValue,
                          [("구독 계정", "subscription"), ("API 키", "apiKey")], sub: note)
        }
        if relays.count < AssistantEngine.allCases.count {
            linkRows.append(btnRow("API 키", sub: "이 맥의 키체인에만 저장", [("키 넣기, 바꾸기", "apikey")]))
        }
        let account = !contextLoaded && !contextFailed ? "확인 중" : owner.isEmpty ? "확인 안 됨 (gh 로그인 필요)" : owner
        linkRows.append(["k": "text", "label": "GitHub 계정", "sub": "gh 에 로그인된 계정. 이 계정이 주인인 레포만 고침", "text": account])
        linkRows.append(["k": "text", "label": "읽기 범위", "text": "GitHub 전체"])
        sections.append(["id": "link", "title": "연결", "rows": linkRows])

        // 작업 폴더와 Git
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let repoItems: [[String: Any]] = Dictionary(grouping: repos, by: \.slug).keys.sorted().map { slug in
            ["t": slug, "s": repos.first { $0.slug == slug }?.path.replacingOccurrences(of: home, with: "~") ?? ""]
        }
        let rootItems: [[String: Any]] = assistantDefaultRepoRoots.map { ["t": "~/\($0)", "s": "기본"] }
            + AssistantPrefs.repoRoots.enumerated().map { ["t": $0.element.replacingOccurrences(of: home, with: "~"), "s": "추가함", "x": "rootRemove:\($0.offset)"] }
        sections.append(["id": "git", "title": "작업 폴더와 Git", "rows": [
            listRow("고칠 수 있는 레포", sub: "아래 폴더에서 두 단계 안쪽까지 찾은 내 레포", items: repoItems,
                    empty: contextFailed ? "GitHub 로그인을 확인하지 못해 찾지 못함" : contextLoaded ? "찾은 레포 없음" : "찾는 중", [("다시 찾기", "rescan")]),
            listRow("레포 찾는 폴더", items: rootItems, empty: "", [("폴더 더하기…", "rootAdd")]),
            listRow("추가한 레포", items: AssistantPrefs.addedRepos.enumerated().map { ["t": $0.element.replacingOccurrences(of: home, with: "~"), "s": "직접 추가함", "x": "addedRemove:\($0.offset)"] },
                    empty: "개인 레포가 아니어도 여기서 추가하면 레토가 고칠 수 있어요", [("레포 추가…", "addRepo")]),
            ["k": "text", "label": "브랜치 이름", "sub": "대화마다 따로 만듦. push 와 합치기는 직접",
             "text": "<종류>/<작업 이름>, 예: fix/bubble-badge-width"],
            btnRow("작업 폴더 위치", text: store.root.appendingPathComponent("worktrees").path.replacingOccurrences(of: home, with: "~"),
                   [("열기", "worktrees")]),
        ]])

        // 도구
        let mcp = mcpServerNames()
        let skillList = skills(for: currentEngine)
        let agents = agentNames()
        sections.append(["id": "tools", "title": "도구", "rows": [
            listRow("MCP 서버", sub: "Claude, Codex 전역 설정에 적힌 서버. 레토 대화에서도 같이 씀",
                    items: mcp.map { ["t": $0.0, "s": $0.1] }, empty: "적힌 서버 없음",
                    [("Claude 설정 파일", "mcpClaude"), ("Codex 설정 파일", "mcpCodex")]),
            listRow("스킬 \(skillList.count)개", sub: "입력칸에 / (Codex 는 $) 를 치면 부를 수 있음",
                    items: skillList.prefix(40).map { ["t": $0.name, "s": String($0.summary.prefix(70))] },
                    empty: "찾은 스킬 없음", [("스킬 폴더", "skillsFolder")]),
            listRow("하위 에이전트 \(agents.count)개", sub: "~/.claude/agents 의 에이전트. Claude 대화에서 씀",
                    items: agents.map { ["t": $0] }, empty: "없음", [("에이전트 폴더", "agentsFolder")]),
        ]])

        // 대화 기록
        sections.append(["id": "history", "title": "대화 기록", "rows": [
            prefSelect("오래된 대화 정리", "cleanup", [("안 함", "never"), ("30일", "30"), ("90일", "90")],
                       sub: "창을 열 때마다 정리. 목록에서만 빼고 기록 파일은 남김. 고정한 대화는 남김"),
            btnRow("기록 폴더", sub: "대화마다 파일 하나", text: store.logsURL.path.replacingOccurrences(of: home, with: "~"), [("열기", "logs")]),
            btnRow("첨부 폴더", text: store.root.appendingPathComponent("attachments").path.replacingOccurrences(of: home, with: "~"),
                   [("열기", "attachments")]),
        ]])

        // 레토: 발바닥 메뉴와 같은 항목
        for (index, item) in (rettoSettingsItems?() ?? []).enumerated() {
            let title = item.submenu == nil && item.title.hasPrefix("Slack") ? "Slack" : "레토 \(item.title)"
            sections.append(["id": "retto\(index)", "title": title, "rows": menuRows(item, path: "\(index)")])
        }

        // 단축키, 정보
        sections.append(["id": "keys", "title": "단축키", "rows": [
            ["k": "keys", "label": "단축키", "items": [
                ["t": "보내기", "key": AssistantPrefs.get("sendKey") == "cmd" ? "⌘ 엔터" : "엔터"],
                ["t": "줄바꿈", "key": AssistantPrefs.get("sendKey") == "cmd" ? "엔터, 시프트 엔터" : "시프트 엔터"],
                ["t": "다음 말 채우기", "key": "Tab"],
                ["t": "새 대화", "key": "⌘ N"],
                ["t": "설정 열기", "key": "⌘ ,"],
                ["t": "답 멈추기", "key": "Esc"],
                ["t": "스킬 부르기", "key": "/ (Codex 는 $)"],
                ["t": "대화 찾기", "key": "⌘ K"],
                ["t": "대화 목록 접기, 펴기", "key": "⌘ B"],
                ["t": "확인 필요한 다음 대화", "key": "⌘ ⇧ U"],
                ["t": "이전, 다음 대화", "key": "⌘ [  ⌘ ]"],
                ["t": "1번째부터 9번째 대화", "key": "⌘ 1 ~ ⌘ 9"],
                ["t": "답하는 중에 보내기", "key": "끝나면 차례로 보냄"],
                ["t": "파일 목록", "key": "⌘ ⇧ E"],
                ["t": "파일 빨리 열기", "key": "⌘ P"],
                ["t": "파일 안 글 찾기", "key": "⌘ ⇧ F"],
                ["t": "바뀐 파일과 커밋", "key": "⌘ ⇧ G"],
                ["t": "터미널", "key": "⌃ `"],
                ["t": "찾기 (대화나 옆 보기)", "key": "⌘ F"],
                ["t": "파일 넣기", "key": "@ 뒤에 이름"],
                ["t": "지난 말 불러오기", "key": "빈 입력칸에서 ↑"],
                ["t": "모든 레포 보기", "key": "⌘ ⇧ 0"],
            ] + assistantShortcutRows()],
        ]])
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        sections.append(["id": "about", "title": "정보", "rows": [
            ["k": "text", "label": "레토 버전", "text": version],
            ["k": "text", "label": "실행 위치", "sub": "AI 는 이 폴더에서 실행", "text": store.homeURL.path.replacingOccurrences(of: home, with: "~")],
        ]])
        callPage("settings", ["sections": sections])
    }

    private func settingsAction(_ id: String, value: String?) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard let kind = parts.first else { return }
        let arg = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "pref":
            guard let value, AssistantPrefs.choices[arg]?.contains(value) == true else { return }
            if arg == "cleanup", let days = Double(value) {
                confirmCleanup(days: days) { [weak self] ok in
                    guard let self else { return }
                    if ok { AssistantPrefs.set(arg, value); self.cleanupOldConversations() }
                    self.pushSettings()
                }
                return
            }
            AssistantPrefs.set(arg, value)
            switch arg {
            case "width": cardMaxWidth.constant = az(AssistantPrefs.columnWidth)
            case "notify" where value == "banner":
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            case "cleanup": cleanupOldConversations()
            case "timeOfDay": refreshTimeOfDay()
            default: break
            }
            pushPrefs()
            pushChat()
            updateFooter()
        case "engine":
            guard let value, let engine = AssistantEngine(rawValue: value) else { return }
            AssistantSettings.defaultEngine = engine
            // 새 대화는 draftEngine 으로 시작하므로 보는 대화가 있어도 같이 바꿈.
            draftEngine = engine
            updateChrome()
        case "model":
            let engine = AssistantSettings.defaultEngine
            guard let model = value, models[engine]?.contains(where: { $0.id == model }) == true else { return }
            var effort = AssistantModelDefaults.effort(engine)
            if let current = effort, !(modelChoice(engine: engine, id: model)?.efforts.contains(current) ?? false) { effort = nil }
            AssistantModelDefaults.set(model: model, effort: effort, for: engine)
            updateChrome()
        case "effort":
            let engine = AssistantSettings.defaultEngine
            let model = AssistantModelDefaults.model(engine) ?? models[engine]?.first(where: \.isDefault)?.id
            guard let value, modelChoice(engine: engine, id: model)?.efforts.contains(value) == true else { return }
            AssistantModelDefaults.set(model: model, effort: value, for: engine)
            updateChrome()
        case "auth":
            guard let engine = AssistantEngine(rawValue: arg), let value, let auth = AssistantAuth(rawValue: value) else { return }
            if auth == .apiKey && AssistantKeychain.read(engine) == nil { showSettings() }
            else { AssistantSettings.setAuth(auth, for: engine) }
        case "instructions":
            AssistantPrefs.instructions = value ?? ""
            return
        case "apikey": showSettings()
        case "usage":
            closeSettings()
            showUsage()
        case "relay":
            if let relay = assistantRelays().first(where: { $0.engine.rawValue == arg }), relay.dashboardURL.scheme == "https" {
                NSWorkspace.shared.open(relay.dashboardURL)
            }
        case "logs": NSWorkspace.shared.open(store.logsURL)
        case "attachments": openFolder(store.root.appendingPathComponent("attachments"))
        case "worktrees": openFolder(store.root.appendingPathComponent("worktrees"))
        case "memory":
            if !FileManager.default.fileExists(atPath: store.memoryURL.path) {
                FileManager.default.createFile(atPath: store.memoryURL.path, contents: Data("# 레토가 알게 된 것\n".utf8))
            }
            NSWorkspace.shared.open(store.memoryURL)
        case "mcpClaude": NSWorkspace.shared.activateFileViewerSelecting([home.appendingPathComponent(".claude.json")])
        case "mcpCodex": NSWorkspace.shared.activateFileViewerSelecting([home.appendingPathComponent(".codex/config.toml")])
        case "skillsFolder": openFolder(home.appendingPathComponent(currentEngine == .codex ? ".codex/skills" : ".claude/skills"))
        case "agentsFolder": openFolder(home.appendingPathComponent(".claude/agents"))
        case "rescan":
            loadContext(force: true) { [weak self] in self?.pushSettings() }
        case "rootAdd":
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.prompt = "더하기"
            panel.message = "레포를 찾을 폴더를 고르세요. 두 단계 안쪽까지 찾아요."
            guard panel.runModal() == .OK, let url = panel.url else { return }
            if !AssistantPrefs.repoRoots.contains(url.path) { AssistantPrefs.repoRoots.append(url.path) }
            loadContext(force: true) { [weak self] in self?.pushSettings() }
        case "addRepo": addRepo()
        case "addedRemove":
            guard let index = Int(arg), AssistantPrefs.addedRepos.indices.contains(index) else { return }
            AssistantPrefs.addedRepos.remove(at: index)
            loadContext(force: true) { [weak self] in self?.pushSettings() }
        case "rootRemove":
            guard let index = Int(arg), AssistantPrefs.repoRoots.indices.contains(index) else { return }
            AssistantPrefs.repoRoots.remove(at: index)
            loadContext(force: true) { [weak self] in self?.pushSettings() }
        case "m":
            // 고르기 줄은 value 에 하위 경로("j.k"), 버튼과 스위치는 id 에 전체 경로.
            let full = value.map { "\(arg).\($0)" } ?? arg
            let path = full.split(separator: ".").compactMap { Int($0) }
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

    private func openFolder(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    @objc private func removeConversation(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        let id = target.id
        guard !isRunning(target.id) else { NSSound.beep(); return }
        // 이어서 보낼 말이나 쓰던 글이 있으면 사라진다고 알리고 물음.
        let waiting = queueIndices(id).count
        let draft = assistantDefaults.string(forKey: draftKeyPrefix + id) ?? (id == current?.id ? input.string : "")
        if waiting > 0 || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var lines: [String] = []
            if waiting > 0 { lines.append("이어서 보낼 말 \(waiting)개") }
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { lines.append("쓰던 글") }
            ask("목록에서 지울까요?", lines.joined(separator: "와 ") + "이 함께 사라져요. 대화 기록 파일은 남아요.",
                [("그래도 지우기", "lose"), ("취소", "")]) { [weak self] n in
                if n == 0 { self?.removeFromList(target) }
            }
            return
        }
        removeFromList(target)
    }

    private func removeFromList(_ target: AssistantConversation) {
        let id = target.id
        guard !isRunning(id) else { NSSound.beep(); return }
        queue.removeAll { $0.conversationId == id }
        assistantDefaults.removeObject(forKey: draftKeyPrefix + id)
        endTools(target)
        toolbox.pruneCheckpoints(id: id, roots: store.worktrees(target), keep: [])
        store.dropCheckpoints(id)
        store.saveNotes(id, [])
        store.delete(target)
        unread.remove(id)
        callPage("sideGone", ["id": id])
        if target.id == current?.id { current = nil }
        reloadConversations()
        if current == nil {
            if let first = conversations.first { select(first) } else { showEmpty() }
        }
    }

    @objc private func revealLog(_ sender: NSMenuItem) {
        guard let (target, _) = menuTarget(sender) else { return }
        let url = store.logURL(target)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(store.logsURL)
        }
    }

    @objc private func openLogs() {
        NSWorkspace.shared.open(store.logsURL)
    }

    // MARK: 시간대

    private var timeOfDay: String {
        if let timeOverride { return timeOverride }
        let fixed = AssistantPrefs.get("timeOfDay")
        if fixed != "auto" { return fixed }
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
        for button in [folderButton, branchButton] {
            button.contentTintColor = color
            // 폭이 모자라면 글자를 끝에서 줄여 자름(겹쳐 그리지 않게).
            let cut = NSMutableParagraphStyle()
            cut.lineBreakMode = .byTruncatingTail
            button.attributedTitle = NSAttributedString(string: button.title, attributes: [.font: roundedFont(10.5), .foregroundColor: color, .paragraphStyle: cut])
            button.wantsLayer = true
            button.layer?.masksToBounds = true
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
        let mine = currentRun != nil
        placeholder.stringValue = currentRun?.answersHere == true ? "고르거나, 여기에 답을 써도 돼요" : mine ? "답이 끝나면 차례로 보낼 말" : "무엇이든 물어보세요"
        updateSendEnabled()
        rebuildQueueBox()
        modelButton.label = pickerTitle()
        modelButton.toolTip = modelTooltip()
        updateModeButton()
        updateFooter()
        updatePlaceholder()
    }

    /// 보내기 버튼: 답하는 대화에서 글이 없으면 멈춤, 글이 있으면 화살표(이어서 보낼 말로 넣기)와 옆에 작은 멈춤.
    private func updateSendEnabled() {
        let mine = currentRun != nil
        let running = mine
        let hasContent = !input.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty
        let stop = mine && !hasContent
        isStop = stop
        sendButton.symbol = stop ? "stop.fill" : "arrow.up"
        sendButton.symbolSize = stop ? 11 : 13
        sendButton.fill = stop ? clay(0xF2B8B5) : clay(0xA5C77F)
        sendButton.rim = stop ? clay(0xD8928D) : clay(0x8DB266)
        let label = stop ? "멈춤" : running ? "이어서 보낼 말로 넣기" : "보내기"
        sendButton.setAccessibilityLabel(label)
        sendButton.toolTip = label
        sendButton.isEnabled = stop || hasContent
        sendButton.needsDisplay = true
        haltButton.isHidden = !(mine && hasContent)
    }

    // MARK: 레토 모양 확인 창

    /// 확인 창. buttons 는 (글, 종류). 종류 "go" 는 하려던 일(초록), "lose" 는 글이 사라지는 일(붉은색, 처음 초점은 취소).
    /// 답은 고른 번호. Esc 는 "취소" 번호(없으면 -1). 웹 화면이 아직 없으면 맥 기본 창으로 대신 물음.
    private func ask(_ title: String, _ text: String, _ buttons: [(String, String)], then: @escaping (Int) -> Void) {
        guard pageReady else {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            buttons.forEach { alert.addButton(withTitle: $0.0) }
            let answer = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            then(answer)
            return
        }
        let id = UUID().uuidString
        askHandlers[id] = { n, _ in then(n) }
        shadeDock()
        if !window.isVisible { window.makeKeyAndOrderFront(nil) }
        window.makeFirstResponder(web)
        var payload: [String: Any] = ["id": id, "title": title, "text": text, "btns": buttons.map { [$0.0, $0.1] }]
        if !dock.isHidden {
            let hole = web.convert(dock.bounds, from: dock)
            payload["hole"] = [hole.minX, web.bounds.width - hole.maxX, hole.height].map { Double($0 / assistantScale) }
        }
        callPage("ask", payload)
    }

    /// 답을 기다리는 확인 창이 있으면 입력칸 묶음을 덮음.
    private func shadeDock() {
        if askHandlers.isEmpty || dock.isHidden {
            askShade.removeFromSuperview()
        } else if askShade.superview == nil {
            askShade.frame = dock.bounds
            askShade.autoresizingMask = [.width, .height]
            dock.addSubview(askShade, positioned: .above, relativeTo: nil)
        }
    }

    /// 알리기만 하는 창(확인 단추 하나).
    private func tell(_ title: String, _ text: String) {
        ask(title, text, [("확인", "go")]) { _ in }
    }

    // MARK: 파일과 링크, 옆 보기

    /// 이 대화에서 읽어도 되는 곳: 작업 폴더, 내 레포, 이 대화 첨부, 레토 home.
    private func readableRoots(_ conversation: AssistantConversation?) -> [URL] {
        var roots = repos.map { URL(fileURLWithPath: $0.path) } + [store.homeURL]
        if let conversation {
            // 옆 보기 탭을 함께 쓰므로 같은 작업 폴더를 쓰는 대화의 첨부도 읽음.
            let mates = conversations.filter { $0.id != conversation.id && $0.workspaceKey == conversation.workspaceKey }.map(\.id)
            roots = store.worktrees(conversation) + roots + ([conversation.id] + mates).map { store.attachmentsURL.appendingPathComponent($0) }
        }
        // 나란히 열어 둔 대화의 파일도 옆 보기에서 읽음(고치기는 왼쪽 대화의 작업 폴더만).
        for id in sideOpen {
            if let beside = self.conversation(id) { roots += store.worktrees(beside) + [store.attachmentsURL.appendingPathComponent(id)] }
        }
        return roots.map { $0.resolvingSymlinksInPath().standardizedFileURL }
    }

    /// 링크를 푼 실제 경로끼리 비교(/var 와 /private/var 처럼 같은 곳의 다른 이름도 맞춤).
    /// 작업 폴더 안 파일 하나를 가리키는 상대 경로인지(폴더 자체, 위로 올라가기, 빈 값은 안 됨).
    private func validRel(_ rel: String, in root: URL) -> Bool {
        let parts = rel.split(separator: "/", omittingEmptySubsequences: false)
        guard !rel.isEmpty, rel.count < 4096, !rel.hasPrefix("/"), !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return false }
        // 마지막 이름은 풀지 않음. 작업 폴더 안의 링크 자체를 다루고, git 도 링크 대상을 따라가지 않음.
        return isInside(root.appendingPathComponent(rel).deletingLastPathComponent(), [root])
    }

    private func isInside(_ url: URL, _ roots: [URL]) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return roots.contains {
            let root = $0.resolvingSymlinksInPath().path
            return path == root || path.hasPrefix(root + "/")
        }
    }

    /// 경로를 찾을 폴더와 읽어도 되는 곳. 한 화면의 경로 수백 개가 같은 값을 씀.
    /// 예전에는 경로 하나마다 폴더 목록과 링크 풀기를 다시 했음(2026-12-28).
    private struct LinkPlaces {
        let folders: [URL]
        let roots: [String]
        let worktrees: [String]
        func allows(_ url: URL) -> Bool { Self.inside(url, roots) }
        func isInWorktree(_ url: URL) -> Bool { Self.inside(url, worktrees) }
        private static func inside(_ url: URL, _ roots: [String]) -> Bool {
            let path = url.resolvingSymlinksInPath().path
            return roots.contains { path == $0 || path.hasPrefix($0 + "/") }
        }
    }
    private func linkPlaces(_ conversation: AssistantConversation?) -> LinkPlaces {
        let worktrees = conversation.map { store.worktrees($0) } ?? []
        return LinkPlaces(folders: worktrees + repos.map { URL(fileURLWithPath: $0.path) },
                          roots: readableRoots(conversation).map { $0.resolvingSymlinksInPath().path },
                          worktrees: worktrees.map { $0.resolvingSymlinksInPath().path })
    }

    /// 답이나 작업 줄에 적힌 경로를 실제 파일로. 읽어도 되는 곳 안에 있고 실제로 있을 때만.
    private func resolveLink(_ token: String, _ conversation: AssistantConversation?, _ given: LinkPlaces? = nil) -> URL? {
        var raw = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = raw.range(of: #":\d+(:\d+)?$"#, options: .regularExpression) { raw.removeSubrange(colon) }
        guard !raw.isEmpty, raw.count < 400, !raw.contains("\n"), !raw.hasPrefix("-") else { return nil }
        let places = given ?? linkPlaces(conversation)
        var candidates: [URL] = []
        if raw.hasPrefix("~/") { candidates = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(String(raw.dropFirst(2)))] }
        else if raw.hasPrefix("/") { candidates = [URL(fileURLWithPath: raw)] }
        else {
            guard raw.contains(".") || raw.contains("/") else { return nil }
            candidates = places.folders.map { $0.appendingPathComponent(raw) }
        }
        var isDir: ObjCBool = false
        let found = candidates.filter { FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDir) && !isDir.boolValue && places.allows($0) }
        // 여러 레포에 같은 이름이 있으면 작업 폴더 것이 먼저. 그것도 아니면 하나일 때만.
        if raw.hasPrefix("/") || raw.hasPrefix("~/") { return found.first }
        if let inWorktree = found.first(where: places.isInWorktree) { return inWorktree }
        return Set(found.map(\.path)).count == 1 ? found.first : nil
    }

    /// 웹이 보낸 경로를 다시 확인. 읽어도 되는 곳 안의 실제 파일만.
    private func readableFile(_ raw: String) -> URL? {
        let url = URL(fileURLWithPath: raw).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              isInside(url, readableRoots(toolOwner)) else { return nil }
        return url
    }

    private static let codePattern = try? NSRegularExpression(pattern: "`([^`\n]{2,300})`")

    /// 화면 기록에서 경로처럼 보이는 것을 모아 실제 파일 표를 만듦. 웹은 이 표에 있는 것만 링크로 만듦.
    private func pageLinks(_ entries: [AssistantEntry], _ conversation: AssistantConversation) -> [String: [String: String]] {
        var tokens = Set<String>()
        let code = Self.codePattern
        for entry in entries.suffix(400).reversed() {
            switch entry.role {
            case .assistant, .output:
                let text = entry.text as NSString
                code?.enumerateMatches(in: entry.text, range: NSRange(location: 0, length: text.length)) { match, _, _ in
                    if let range = match?.range(at: 1) { tokens.insert(text.substring(with: range)) }
                }
                if entry.role == .assistant { tokens.formUnion(assistantLinkTokens(entry.text)) }
            case .tool:
                if let colon = entry.text.firstIndex(of: ":") {
                    entry.text[entry.text.index(after: colon)...].split(separator: ",").forEach { tokens.insert($0.trimmingCharacters(in: .whitespaces)) }
                }
            case .user:
                (entry.attachments ?? []).forEach { tokens.insert($0) }
            default: break
            }
            if tokens.count > 300 { break }
        }
        var links: [String: [String: String]] = [:]
        let places = linkPlaces(conversation)
        for token in tokens {
            if let url = resolveLink(token, conversation, places) { links[token] = ["p": url.path, "n": url.lastPathComponent] }
        }
        return links
    }

    /// 디스크의 파일 내용 서명. 저장 직전에 연 뒤로 바뀌었는지 비교함.
    private func signature(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 고칠 수 있는 파일: 이 대화의 작업 폴더 안(링크를 푼 실제 경로로 확인). 읽기만 설정이면 안 됨.
    private func editable(_ url: URL) -> Bool {
        guard let owner = toolOwner, activeMode != "read" else { return false }
        let worktrees = store.worktrees(owner).map { $0.resolvingSymlinksInPath().standardizedFileURL }
        return !worktrees.isEmpty && isInside(url, worktrees)
    }

    /// 작업 폴더 파일의 바뀐 점: 기본 브랜치에서 갈라진 곳부터 지금 파일까지.
    private func fileDiff(_ url: URL) -> String? {
        guard let owner = toolOwner, let folder = store.worktrees(owner).first(where: { isInside(url, [$0.resolvingSymlinksInPath().standardizedFileURL]) }),
              let git = assistantExecutable("git", searchPath: searchPath) else { return nil }
        func run(_ arguments: [String]) -> (Int32, String) {
            let process = Process()
            process.executableURL = git
            process.arguments = ["-C", folder.path] + arguments
            process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            guard (try? process.run()) != nil else { return (1, "") }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        }
        let head = run(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = [head, "main", "master"].first(where: { !$0.isEmpty && run(["rev-parse", "--verify", "-q", $0]).0 == 0 }) else { return nil }
        let fork = run(["merge-base", "HEAD", base]).1.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fork.isEmpty else { return nil }
        let diff = run(["diff", "--no-color", "--unified=3", fork, "--", url.path]).1
        return diff.isEmpty ? nil : String(diff.prefix(200_000))
    }

    /// 옆 보기에 보낼 파일. 글은 1MB, 그림은 8MB 까지.
    private func fileForPane(_ url: URL) -> [String: Any] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var item: [String: Any] = ["p": url.path, "n": url.lastPathComponent,
                                   "dir": url.deletingLastPathComponent().path.replacingOccurrences(of: home, with: "~"),
                                   "ext": url.pathExtension.lowercased()]
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let ext = url.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "webp", "heic", "bmp", "tiff"].contains(ext) {
            // 파일 크기, 픽셀 수(2400만), 만든 PNG 크기(12MB)로 제한. 크면 기본 앱으로 열게 함.
            if size <= 8_000_000, let image = NSImage(contentsOf: url),
               let first = image.representations.first, first.pixelsWide * first.pixelsHigh <= 24_000_000,
               let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]), png.count <= 12_000_000 {
                item["img"] = "data:image/png;base64," + png.base64EncodedString()
            } else { item["big"] = true }
        } else if size > 1_000_000 {
            item["big"] = true
        } else if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8), !text.contains("\u{0}") {
            item["text"] = text
            item["sig"] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            item["edit"] = editable(url)
            if let diff = fileDiff(url) { item["diff"] = diff }
        } else {
            item["bin"] = true
        }
        return item
    }

    /// 여는 방법: 시스템 브라우저, Finder, 기본 앱, 경로 복사. 파일은 읽어도 되는 곳 안의 것만.
    private func openWay(_ raw: String, _ way: String) {
        if let web = URL(string: raw), ["http", "https"].contains(web.scheme?.lowercased() ?? "") {
            switch way {
            case "copy":
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(web.absoluteString, forType: .string)
            default: NSWorkspace.shared.open(web)
            }
            return
        }
        guard let url = readableFile(raw) else { NSSound.beep(); return }
        switch way {
        case "dir": NSWorkspace.shared.activateFileViewerSelecting([url])
        case "app":
            // 실행되는 파일(.command, .sh, 실행 권한 등)은 열면 바로 돌아가서 열지 않고 Finder 에서 보여 줌.
            let risky = ["command", "tool", "terminal", "sh", "zsh", "bash", "py", "rb", "pl", "scpt", "applescript",
                         "workflow", "app", "pkg", "mpkg", "dmg", "jar", "webloc", "inetloc", "fileloc", "mobileconfig", "shortcut"]
            if FileManager.default.isExecutableFile(atPath: url.path) || risky.contains(url.pathExtension.lowercased()) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                tell("실행되는 파일이라 열지 않았어요", "\(url.lastPathComponent) 는 열면 바로 실행될 수 있어요. Finder 에서 보여 드렸으니 확인한 뒤 직접 열어 주세요.")
            } else {
                NSWorkspace.shared.open(url)
            }
        case "web":
            // 시스템 기본 브라우저로 파일을 엶.
            if let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) {
                NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
            } else { NSWorkspace.shared.open(url) }
        case "copy":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        default: break
        }
    }

    /// 옆 보기에서 저장. 작업 폴더 안 파일만. 연 뒤로 디스크 파일이 바뀌었으면 덮어쓰지 않고 알림(force 면 덮어씀).
    private func saveFromPane(_ raw: String, _ text: String, expected: String, force: Bool) {
        let url = URL(fileURLWithPath: raw).standardizedFileURL
        let worktrees = conversations.flatMap { store.worktrees($0) }
        var isDir: ObjCBool = false
        // 고치다가 다른 대화로 옮겼을 수 있어, 지금 대화가 아니라 그 파일이 든 작업 폴더의 대화로 봄.
        guard conversations.contains(where: { mode($0) != "read" && isInside(url, store.worktrees($0)) }), FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue, isInside(url, worktrees) else {
            closeAfterSave = false
            callPage("saveResult", ["p": raw, "ok": false, "why": "이 파일은 고칠 수 없어요. 이 대화의 작업 폴더 안 파일만 고칠 수 있어요."])
            return
        }
        let now = signature(url)
        if now != expected && !force {
            closeAfterSave = false
            var item = fileForPane(url)
            item["p"] = raw
            item["ok"] = false
            item["changed"] = true
            callPage("saveResult", item)
            return
        }
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            browser.reloadFiles()
            callPage("saveResult", ["p": raw, "ok": true, "sig": signature(url), "diff": (fileDiff(url) as Any?) ?? NSNull()])
        } catch {
            closeAfterSave = false
            callPage("saveResult", ["p": raw, "ok": false, "why": "저장하지 못했어요. 파일 권한을 확인해 주세요."])
        }
    }

    /// 레토가 파일을 고쳤으면 옆 보기에 새 글을 보냄. 같은 브랜치의 다른 대화가 고친 것도 보냄(탭을 함께 씀). 웹은 열려 있는 파일만 받아 씀.
    private func notifyFileChanges(_ label: String, _ conversation: AssistantConversation) {
        guard conversation.workspaceKey == toolKey, label.hasPrefix("파일 고치기:") || label.hasPrefix("파일 쓰기:"),
              let colon = label.firstIndex(of: ":") else { return }
        for token in label[label.index(after: colon)...].split(separator: ",") {
            if let url = resolveLink(token.trimmingCharacters(in: .whitespaces), conversation) {
                callPage("fileChanged", fileForPane(url))
                browser.reloadFiles()
            }
        }
    }

    var hasUnsavedFiles: Bool { !dirtyFiles.isEmpty }
    private var unsavedNames: String { dirtyFiles.map { URL(fileURLWithPath: $0).lastPathComponent }.sorted().joined(separator: ", ") }

    /// 창을 닫으려는데 저장 안 한 글이 있으면 레토 모양 창으로 물음.
    private func askBeforeClose() {
        guard !closeAsking, !quitAsking else { window.makeKeyAndOrderFront(nil); return }
        closeAsking = true
        ask("저장 안 한 글이 있어요", unsavedNames + "\n저장하지 않고 닫으면 고친 글이 사라져요.",
            [("모두 저장", "go"), ("취소", ""), ("저장하지 않고 닫기", "lose")]) { [weak self] n in
            guard let self else { return }
            self.closeAsking = false
            if n == 0 { self.closeAfterSave = true; self.callPage("saveAll", true) }
            else if n == 2 { self.dirtyFiles = []; self.callPage("dropUnsaved", true); self.window.performClose(nil) }
        }
    }

    /// 앱을 끄려는데 저장 안 한 글이 있으면 물음. reply 로 끌지 알려 줌.
    func askBeforeQuit(reply: @escaping (Bool) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // 닫기나 종료 확인이 이미 떠 있으면 이번 종료는 취소. 그 창에 먼저 답하고 다시 끄면 됨.
        guard !closeAsking, !quitAsking else { reply(false); return }
        quitAsking = true
        ask("저장 안 한 글이 있어요", unsavedNames + "\n저장하지 않고 끝내면 고친 글이 사라져요.",
            [("취소", ""), ("저장하지 않고 끝내기", "lose")]) { [weak self] n in
            self?.quitAsking = false
            if n == 1 { self?.dirtyFiles = []; reply(true) } else { reply(false) }
        }
    }

    /// 옆 보기 폭(웹 px). 0 이면 닫힘, 음수면 대화를 덮는 모드(입력 카드 숨김).
    /// 창이 900pt 보다 좁으면 여는 동안 목록을 접고, 닫으면 다시 폄.
    private func layoutForPane(_ width: Double, rail: Double) {
        paneCovers = width < 0
        if width < 0 {
            dock.isHidden = true; shadeDock()
        } else {
            dock.isHidden = settingsOpen || tasksOpen; shadeDock()
            dockTrailing.constant = -CGFloat(width + rail) * assistantScale
        }
        let open = width != 0
        let first = open && !paneWasOpen
        paneWasOpen = open
        if first && !sideShut && window.frame.width < 900 { paneFolded = true; toggleSidebar() }
        else if !open && paneFolded { paneFolded = false; if sideShut { toggleSidebar() } }
        dockMoved()
    }

    // MARK: 사용량

    /// 사용량 창(목업 모양). 대화 길이 막대, 중계 서버(sub2api)가 있으면 그 서버의 한도 막대, 오늘, 누적, 잔액, 대시보드 단추.
    /// Anthropic 자체 한도는 중계 서버를 거치면 맞지 않아 보이지 않음.
    /// spot 은 목록 아래 단추의 왼쪽 위(웹 CSS px). 없으면 고리 옆에 띄움.
    private func showUsage(spot: [Double]? = nil) {
        // 열려 있으면 닫기만. 방금 바깥 누르기로 닫혔다면(같은 고리를 다시 누른 것) 다시 열지 않음.
        if usagePanel.isOpen { usagePanel.close(); return }
        if Date().timeIntervalSince(usagePanel.closedAt) < 0.3 { return }
        let kind: String
        let anchor: NSPoint
        if let spot, spot.count == 2 {
            kind = "side"
            let local = NSPoint(x: CGFloat(spot[0]) * assistantScale, y: CGFloat(spot[1]) * assistantScale)
            let inWindow = web.convert(web.isFlipped ? local : NSPoint(x: local.x, y: web.bounds.height - local.y), to: nil)
            anchor = window.convertPoint(toScreen: inWindow)
        } else {
            kind = "ring"
            let rect = window.convertToScreen(ring.convert(ring.bounds, to: nil))
            anchor = NSPoint(x: rect.maxX, y: rect.maxY)
        }
        let engine = activeEngine
        let relay = assistantRelays().first { $0.engine == engine }
        usageSeq += 1
        var payload: [String: Any] = ["eng": engine.displayName, "seq": usageSeq]
        if let used = current?.contextUsed {
            if let limit = current?.contextWindow, limit > 0 {
                payload["ctx"] = Int((Double(used) / Double(limit) * 100).rounded())
                payload["ctxSub"] = "\(shortTokenCount(used)) / \(shortTokenCount(limit)). 꽉 차면 앞부분을 요약해요"
            } else {
                payload["ctx"] = 0
                payload["ctxSub"] = shortTokenCount(used)
            }
        } else {
            payload["ctx"] = 0
            payload["ctxSub"] = "아직 쓴 양이 없어요"
        }
        guard let relay else {
            payload["note"] = "\(engine.displayName) 사용량과 한도는 각 프로그램 계정에서 확인해 주세요."
            usagePanel.show(payload, in: window, anchor: anchor, kind: kind)
            return
        }
        payload["host"] = relay.host
        func fail(_ why: String) { payload["bad"] = why; usagePanel.show(payload, in: window, anchor: anchor, kind: kind) }
        guard let token = relay.token, !token.isEmpty else { return fail("키를 찾지 못해 서버 사용량을 불러오지 못했어요. 대시보드에서 확인해 주세요.") }
        guard relay.usageURL.scheme == "https" else { return fail("https 주소가 아니라 사용량을 부르지 않았어요. 대시보드에서 확인해 주세요.") }
        payload["loading"] = true
        usagePanel.show(payload, in: window, anchor: anchor, kind: kind)
        payload["loading"] = nil
        var request = URLRequest(url: relay.usageURL, timeoutInterval: 6)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // 다른 주소로 넘기는 응답은 따라가지 않음. 키가 다른 곳으로 가지 않게.
        let session = URLSession(configuration: .ephemeral, delegate: AssistantNoRedirect.shared, delegateQueue: nil)
        session.dataTask(with: request) { [weak self] data, response, _ in
            session.finishTasksAndInvalidate()
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let info = ok ? data.flatMap(assistantRelayUsageInfo) : nil
            DispatchQueue.main.async {
                if let info { payload["relay"] = info } else { payload["bad"] = "서버 사용량을 불러오지 못했어요. 대시보드에서 확인해 주세요." }
                self?.usagePanel.update(payload)
            }
        }.resume()
    }

    private func openRelayDashboard() {
        guard let relay = assistantRelays().first(where: { $0.engine == activeEngine }), relay.dashboardURL.scheme == "https" else { return }
        NSWorkspace.shared.open(relay.dashboardURL)
    }

    // MARK: 이어서 보낼 말

    private func queueIndices(_ conversationId: String) -> [Int] {
        queue.indices.filter { queue[$0].conversationId == conversationId }
    }

    /// 답하는 중인 Claude 에 말을 바로 보냄. 기록에도 바로 남겨 대화에 보임. 못 보내면 false.
    private func inject(_ text: String, items: [PendingAttachment], conversation: AssistantConversation, run: AssistantActiveRun) -> Bool {
        guard conversation.engine == .claude, !run.stoppedByUser, run.runner.isRunning else { return false }
        var attachments: [String] = []
        for (index, item) in items.enumerated() {
            if let file = item.file, let copy = store.storeAttachment(file, conversation: conversation) {
                attachments.append(copy.path)
            } else if let data = item.imageData, let copy = store.storePastedImage(data, conversation: conversation, index: index) {
                attachments.append(copy.path)
            }
        }
        let message = text.isEmpty ? "첨부한 파일을 봐 줘." : text
        guard run.runner.say(assistantPrompt(message, attachments: attachments)) else {
            // 다른 길(멈추고 보내기)이 다시 복사하므로 여기서 만든 사본은 지움.
            attachments.forEach { try? FileManager.default.removeItem(atPath: $0) }
            return false
        }
        // 써지던 조각은 그대로 둠. claude 가 그 말을 다 쓰면 온전한 글로 다시 오므로 여기서 남기면 두 번 남음.
        store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .user, text: message, engine: conversation.engine,
                                    attachments: attachments.isEmpty ? nil : attachments), to: conversation)
        if items.count > attachments.count {
            store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .notice,
                                        text: "첨부 \(items.count - attachments.count)개를 복사하지 못해 빼고 보냈어요.", engine: conversation.engine),
                         to: conversation)
        }
        if AssistantPrefs.on("scrollOnSend") { callPage("bottom", true) }
        if self.current?.id == conversation.id { pushChat(); pushLive() }
        pushSide(conversation.id)
        updateChrome()
        return true
    }

    /// 지금 보낼 말을 맨 앞에 넣음. 멈추는 중에 또 누르면 앞서 넣은 말 뒤에 이어 붙여 한 번에 보냄.
    private func addNow(_ item: QueuedSend) {
        if let slot = queue.firstIndex(where: { $0.now && $0.conversationId == item.conversationId }) {
            queue[slot].text = [queue[slot].text, item.text].filter { !$0.isEmpty }.joined(separator: "\n\n")
            queue[slot].items += item.items
        } else {
            queue.insert(item, at: 0)
        }
    }

    /// 대기 판에 보이는 말. "지금 보내기"로 바로 갈 말은 대화에 먼저 보여서 빼.
    private func panelIndices(_ conversationId: String) -> [Int] {
        queueIndices(conversationId).filter { !queue[$0].now }
    }

    private func rebuildQueueBox() {
        let mine = current.map { panelIndices($0.id) } ?? []
        let show = !mine.isEmpty
        if queuePanel.isHidden == show {
            queuePanel.isHidden = !show
            dockTopToCard.isActive = !show
            dockTopToPanel.isActive = show
        }
        guard let current, show else { queueShown = nil; dockMoved(); return }
        let running = isRunning(current.id)
        queuePanel.note = held.contains(current.id) ? "멈춰 있어요. \"지금 보내기\"를 누르면 이어서 보내요"
            : running ? "" : workspaceRestoring(current.id) ? "파일을 되돌리는 중이에요. 끝나면 보내요"
            : runs.count >= Self.maxRuns ? "다른 대화가 끝나면 보내요" : ""
        queuePanel.onNow = { [weak self] order in self?.queueNow(order) }
        queuePanel.onEdit = { [weak self] order in self?.queueEdit(order) }
        queuePanel.onRemove = { [weak self] order in _ = self?.takeQueued(order); self?.updateChrome() }
        queuePanel.onMove = { [weak self] from, to in self?.moveQueued(from, to) }
        queuePanel.onSendAll = { [weak self] in self?.queueSendAll() }
        queuePanel.onToggle = { [weak self] in self?.queueShown = nil; self?.rebuildQueueBox() }
        // 내용이 같으면 다시 만들지 않음(끄는 중이나 올려 둔 단추가 다른 대화 소식에 풀리지 않게).
        let sign = "\(current.id)|\(queuePanel.folded)|\(queuePanel.note)|" + mine.map { "\(queue[$0].text)#\(queue[$0].items.count)" }.joined(separator: "\u{1}")
        guard sign != queueShown else { return }
        queueShown = sign
        queuePanel.show(mine.map { AssistantQueuePanel.Item(text: queue[$0].text, files: queue[$0].items.count) })
        dock.layoutSubtreeIfNeeded()
        dockMoved()
    }

    /// 이 대화의 대기 중인 말 순서 바꾸기(다른 대화의 말 자리는 그대로).
    private func moveQueued(_ from: Int, _ to: Int) {
        guard let current else { return }
        let slots = panelIndices(current.id)
        guard slots.indices.contains(from), slots.indices.contains(to) else { return }
        var items = slots.map { queue[$0] }
        items.insert(items.remove(at: from), at: to)
        for (slot, item) in zip(slots, items) { queue[slot] = item }
        updateChrome()
    }

    /// 모두 보내기: 대기 중인 말을 한 말로 합쳐 지금 바로 보냄(답하는 중이면 멈추고).
    private func queueSendAll() {
        guard let current else { return }
        let slots = queueIndices(current.id)
        guard !slots.isEmpty else { return }
        let items = slots.map { queue[$0] }
        for slot in slots.reversed() { queue.remove(at: slot) }
        let text = items.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        queue.insert(QueuedSend(conversationId: current.id, text: text, items: items.flatMap(\.items)), at: 0)
        queueNow(0)
    }

    private func takeQueued(_ order: Int) -> QueuedSend? {
        guard let current else { return nil }
        let mine = panelIndices(current.id)
        guard mine.indices.contains(order) else { return nil }
        return queue.remove(at: mine[order])
    }

    /// 입력칸이 비어 있을 때 ⌘엔터: 대기 중인 말의 맨 위 하나를 "지금 보내기". 누를 때마다 하나씩. 보낼 것이 없으면 false.
    private func sendFirstQueued() -> Bool {
        guard let current, pending.isEmpty, input.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !panelIndices(current.id).isEmpty else { return false }
        // 키를 누르고 있어서 되풀이된 것이면 보내지 않음(대기 중인 말이 한꺼번에 나가지 않게).
        if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return true }
        queueNow(0)
        return true
    }

    private func queueNow(_ order: Int) {
        guard let current, var item = takeQueued(order) else { return }
        // "/스킬" 은 답 중간에 끼워 넣으면 스킬로 돌지 않음. 지금 답을 멈추고 새 말로 보냄.
        let command = current.engine == .claude && assistantIsCommand(item.text)
        if !command, let run = runs[current.id], inject(item.text, items: item.items, conversation: current, run: run) { updateChrome(); return }
        // 앞 답을 멈추고 보낼 때는 대기 판 대신 대화에 바로 보임.
        item.now = runs[current.id] != nil
        if item.now { addNow(item) } else { queue.insert(item, at: 0) }
        held.remove(current.id)
        if let run = runs[current.id] {
            // 지금 답을 멈추고 이 말을 바로 이어서 보냄.
            run.keepQueue = true
            run.stoppedByUser = true
            run.runner.stop()
            run.state = "멈추고 바로 보내는 중"
            pushChat()
            pushLive()
            pushSideLive(current.id)
        } else if workspaceRestoring(current.id) {
            // 파일 되돌리기가 끝나면 보냄(판 안내에 표시).
        } else if runs.count >= Self.maxRuns {
            // 사람이 직접 누른 "지금 보내기"는 한꺼번에 도는 수를 넘어도 바로 시작.
            if let slot = queueIndices(current.id).first {
                let next = queue.remove(at: slot)
                startTurn(conversationId: next.conversationId, text: next.text, items: next.items)
            }
        } else {
            startNextQueued(preferring: current.id)
        }
        updateChrome()
    }

    private func queueEdit(_ order: Int) {
        guard let item = takeQueued(order) else { return }
        input.string = item.text
        pending = item.items + pending
        rebuildAttachRow()
        inputChanged()
        window.makeFirstResponder(input)
        updateChrome()
    }

    @objc private func haltRun() {
        guard let run = currentRun else { return }
        run.stoppedByUser = true
        run.runner.stop()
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

        // 작업 폴더, 브랜치
        let draftOwner = current == nil ? draftWorkspace.flatMap { workspaceMember($0) } : nil
        let folders = current.map { store.worktrees($0) } ?? draftOwner.map { store.worktrees($0) } ?? []
        if let first = folders.first {
            folderButton.title = first.lastPathComponent + (folders.count > 1 ? " 외 \(folders.count - 1)개" : "")
            folderButton.toolTip = "작업 폴더 열기\n" + folders.map(\.path).joined(separator: "\n")
        } else if let path = activeRepoPath {
            folderButton.title = repoTitle(path)
            folderButton.toolTip = "이 대화에서 고칠 레포. 눌러서 바꾸기\n" + path
        } else {
            folderButton.title = "레포 자동"
            folderButton.toolTip = "레토가 대화 내용을 보고 레포를 골라요. 눌러서 직접 고르기"
        }
        if let branch = current?.branch ?? draftOwner?.branch, !folders.isEmpty {
            branchButton.title = branch
            branchButton.toolTip = "브랜치: \(branch)"
            branchButton.isHidden = false
        } else if folders.isEmpty, let path = activeRepoPath {
            branchButton.title = (activeBaseRef.map(baseLabel) ?? defaultBranch(path) ?? "기본 브랜치") + "에서 시작"
            branchButton.toolTip = "새 브랜치가 갈라질 시작 브랜치. 눌러서 바꾸기"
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

    // MARK: 레포와 시작 브랜치 고르기

    private var activeRepoPath: String? { current != nil ? current?.repoPath : draftRepoPath }
    private var activeBaseRef: String? { current != nil ? current?.baseRef : draftBaseRef }
    private var hasWorktree: Bool { current.map { !store.worktrees($0).isEmpty } ?? false }
    /// 고른 레포 폴더를 옮기거나 지워서 더는 못 찾는 상태. 작업 폴더가 있어도 다시 고를 수 있게 한다.
    private var repoLost: Bool {
        guard contextLoaded, let path = activeRepoPath else { return false }
        return !repos.contains { $0.path == path }
    }
    /// 답을 만드는 중에는 이미 넘긴 값과 달라지지 않게 못 바꾼다.
    private var canPickRepo: Bool { (!hasWorktree || repoLost) && currentRun == nil }

    private func repoTitle(_ path: String) -> String {
        repos.first { $0.path == path }?.slug.split(separator: "/").last.map(String.init)
            ?? URL(fileURLWithPath: path).lastPathComponent
    }

    private func baseLabel(_ ref: String) -> String {
        ref.replacingOccurrences(of: "refs/heads/", with: "").replacingOccurrences(of: "refs/remotes/", with: "")
    }

    private func branches(_ path: String) -> (defaultName: String?, others: [AssistantBaseBranch]) {
        guard let git = assistantExecutable("git", searchPath: searchPath),
              let text = runOrcaProcess(git, ["-C", path] + assistantBranchListArguments, timeout: 3) else { return (nil, []) }
        return parseAssistantBranches(text)
    }

    private func defaultBranch(_ path: String) -> String? {
        if let cached = defaultBranchCache[path] { return cached.isEmpty ? nil : cached }
        let name = branches(path).defaultName
        defaultBranchCache[path] = name ?? ""
        return name
    }

    /// 작업 폴더가 생긴 뒤에는 Finder 로 열고, 그 전에는 레포를 고른다.
    @objc private func folderClicked() {
        if current == nil, let key = draftWorkspace, let member = workspaceMember(key) {
            NSWorkspace.shared.activateFileViewerSelecting(store.worktrees(member)); return
        }
        if hasWorktree && !repoLost { openCurrentFolder(); return }
        loadContext()
        popUp(buildRepoMenu(), from: folderButton)
    }

    @objc private func branchClicked() {
        if current == nil, draftWorkspace != nil { folderClicked(); return }
        guard !hasWorktree, let path = activeRepoPath else { openCurrentFolder(); return }
        popUp(buildBaseMenu(path), from: branchButton)
    }

    private func popUp(_ menu: NSMenu, from button: NSButton) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func pickItem(_ title: String, _ action: Selector, value: String?, on: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = value
        item.state = on ? .on : .off
        item.isEnabled = canPickRepo
        return item
    }

    private func buildRepoMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(pickItem("자동 (레토가 고름)", #selector(repoPicked(_:)), value: nil, on: activeRepoPath == nil))
        menu.addItem(.separator())
        let choices = assistantRepoChoices(repos)
        let names = Dictionary(grouping: choices, by: \.slug)
        for repo in choices {
            // 같은 레포를 두 곳에 받아 뒀으면 폴더 이름으로 구분한다.
            let twin = (names[repo.slug]?.count ?? 0) > 1
            let title = repo.slug + (twin ? " (\(URL(fileURLWithPath: repo.path).lastPathComponent))" : "")
            let item = pickItem(title, #selector(repoPicked(_:)), value: repo.path, on: repo.path == activeRepoPath)
            item.toolTip = repo.path
            menu.addItem(item)
        }
        if choices.isEmpty {
            let item = NSMenuItem(title: contextLoaded ? "찾은 개인 레포가 없어요"
                                    : contextFailed ? "GitHub 로그인을 확인하지 못했어요. 잠시 뒤 다시 눌러 주세요" : "레포 찾는 중", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let addItem = NSMenuItem(title: "레포 추가…", action: #selector(addRepo), keyEquivalent: "")
        addItem.target = self
        menu.addItem(addItem)
        let home = NSMenuItem(title: "레토 홈 폴더 열기", action: #selector(openCurrentFolder), keyEquivalent: "")
        home.target = self
        menu.addItem(home)
        return menu
    }

    private func buildBaseMenu(_ path: String) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let found = branches(path)
        let title = found.defaultName.map { "\($0) (기본 브랜치)" } ?? "기본 브랜치"
        menu.addItem(pickItem(title, #selector(basePicked(_:)), value: nil, on: activeBaseRef == nil))
        if !found.others.isEmpty { menu.addItem(.separator()) }
        // 최근에 커밋한 20개까지. 고른 브랜치는 그 밖에 있어도 보인다.
        for (index, branch) in found.others.enumerated() where index < 20 || branch.ref == activeBaseRef {
            menu.addItem(pickItem(branch.label, #selector(basePicked(_:)), value: branch.ref, on: branch.ref == activeBaseRef))
        }
        return menu
    }

    @objc private func repoPicked(_ sender: NSMenuItem) {
        let path = sender.representedObject as? String
        guard path != activeRepoPath else { return }
        applyRepo(path: path, base: nil)
    }

    @objc private func basePicked(_ sender: NSMenuItem) {
        applyRepo(path: activeRepoPath, base: sender.representedObject as? String)
    }

    private func applyRepo(path: String?, base: String?) {
        guard canPickRepo else { return }
        if var conversation = current {
            conversation.repoPath = path
            conversation.baseRef = base
            update(conversation)
            reloadConversations()
        } else {
            draftRepoPath = path
            draftBaseRef = base
        }
        updateChrome()
    }

    private var currentEngine: AssistantEngine { current?.engine ?? draftEngine }

    private func skills(for engine: AssistantEngine) -> [AssistantSkill] {
        if let cached = skillCache[engine], !asksSkills || Date().timeIntervalSince(skillReadAt[engine] ?? .distantPast) < 120 { return cached }
        skillReadAt[engine] = Date()
        if engine == .claude { askSkills() }
        if engine == .claude, skillLive, let cached = skillCache[engine] { return cached }
        let list = assistantSkillCatalog(engine: engine)
        skillCache[engine] = list
        return list
    }

    /// 터미널과 같은 목록(플러그인 스킬, 기본 명령 포함)을 claude 에게 물음. 못 받으면 쓰던 목록 그대로.
    private func askSkills() {
        guard asksSkills, !skillAsking, let executable = assistantExecutable(AssistantEngine.claude.executableName, searchPath: searchPath) else { return }
        skillAsking = true
        assistantLoadClaudeSkills(executable: executable, environment: assistantEnvironment(base: ProcessInfo.processInfo.environment, engine: .claude, apiKey: nil),
                                  folder: store.homeURL) { [weak self] found in
            guard let self else { return }
            self.skillAsking = false
            guard let found else { return }
            self.skillLive = true
            guard self.skillCache[.claude] != found else { return }
            self.skillCache[.claude] = found
            if self.completion.isVisible, self.mentionRange == nil { self.updateCompletion() }
        }
    }

    /// 최근에 부른 스킬 이름. 목록 맨 앞에 보임.
    private static let recentSkillsKey = "RettoRecentSkills"
    private var recentSkills: [String] { assistantDefaults.stringArray(forKey: Self.recentSkillsKey) ?? [] }
    private func noteSkill(_ name: String) {
        assistantDefaults.set(Array(([name] + recentSkills.filter { $0 != name }).prefix(8)), forKey: Self.recentSkillsKey)
    }

    /// 커서 앞이 /이름 (Codex 는 $이름) 이면 스킬 목록을 띄운다. 문장 가운데와 끝에서도 됨.
    /// 입력칸 "@" 파일 넣기 상태. 목록은 이 대화 작업 폴더(없으면 내 레포) 파일을 30초 동안 씀.
    private var mentionRange: NSRange?
    private var mentionPaths: [String: String] = [:]
    private var mentionFiles: (key: String, at: Date, items: [[String]])?
    private var mentionLoading = false

    private func mentionCandidates() -> [[String]]? {
        if let cached = mentionFiles, cached.key == toolKey, Date().timeIntervalSince(cached.at) < 30 { return cached.items }
        guard !mentionLoading else { return nil }
        mentionLoading = true
        let key = toolKey
        toolbox.fileItems(roots: toolSearchRoots) { [weak self] items in
            guard let self else { return }
            self.mentionLoading = false
            self.mentionFiles = (key, Date(), items)
            self.updateCompletion()
        }
        return nil
    }

    private func updateCompletion() {
        if !input.hasMarkedText(), let mention = assistantMentionQuery(input.string, cursor: input.selectedRange().location) {
            mentionRange = mention.range
            guard let files = mentionCandidates() else { completion.hide(); return }
            let hits = assistantFilterFiles(files, query: mention.query)
            mentionPaths = Dictionary(hits.map { ($0[1], $0[0]) }, uniquingKeysWith: { first, _ in first })
            if hits.isEmpty { completion.hide() } else { completion.show(hits.map { AssistantSkill(name: $0[1], summary: "") }) }
            return
        }
        mentionRange = nil
        skillRange = nil
        let before = completion.isVisible ? skillQuery : nil
        skillQuery = nil
        let trigger: Character = currentEngine == .claude ? "/" : "$"
        guard !input.hasMarkedText(), let found = assistantSkillQuery(input.string, cursor: input.selectedRange().location, trigger: trigger) else {
            completion.hide()
            return
        }
        skillRange = found.range
        let matches = assistantFilterSkills(skills(for: currentEngine), query: found.query, recent: recentSkills, startsOnly: found.range.location > 0)
        skillQuery = found.query
        if matches.isEmpty { completion.hide() } else { completion.show(matches, keeping: before == found.query) }
    }

    private func insertSkill(_ skill: AssistantSkill) {
        // "@" 파일 넣기: @글자를 실제 경로로 바꿈. AI 가 그 경로를 읽음.
        if let range = mentionRange, let path = mentionPaths[skill.name], NSMaxRange(range) <= (input.string as NSString).length {
            let text = path.contains(" ") ? "\"\(path)\" " : path + " "
            if input.shouldChangeText(in: range, replacementString: text) {
                input.replaceCharacters(in: range, with: text)
                input.didChangeText()
            }
            input.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
            mentionRange = nil
            completion.hide()
            saveDraft()
            inputChanged()
            window.makeFirstResponder(input)
            return
        }
        // 쓰던 "/글자" 만 바꾸고 나머지 글은 그대로 둠.
        let text = (currentEngine == .claude ? "/" : "$") + skill.name + " "
        guard let range = skillRange, NSMaxRange(range) <= (input.string as NSString).length else { completion.hide(); return }
        if input.shouldChangeText(in: range, replacementString: text) {
            input.replaceCharacters(in: range, with: text)
            input.didChangeText()
        }
        input.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
        noteSkill(skill.name)
        skillRange = nil
        completion.hide()
        saveDraft()
        inputChanged()
        window.makeFirstResponder(input)
    }

    private func buildModelMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        // 답하는 중에는 엔진을 바꾸지 않음. 끝난 뒤에는 대화 글을 넘겨 이어 감.
        let locked = currentRun != nil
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
                item.isEnabled = !(locked && candidate != engine)
                if candidate != engine { item.toolTip = locked ? "답이 끝나면 바꿀 수 있어요" : "지금까지 나눈 대화 글을 넘겨 이어 가요" }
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
            if conversation.engine != engine {
                guard !isRunning(conversation.id) else { NSSound.beep(); return }
                switchEngine(&conversation, to: engine)
            }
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

    /// 이어가던 대화의 엔진을 바꿈. 엔진끼리는 기억을 나눠 쓸 수 없어 대화 글을 넘기고, 작업 폴더와 브랜치는 그대로 씀.
    private func switchEngine(_ conversation: inout AssistantConversation, to engine: AssistantEngine) {
        let entries = store.entries(conversation)
        let talked = assistantVisible(entries).contains { entries[$0].role == .user }
        conversation.engine = engine
        conversation.engineSessionId = nil
        conversation.forkSession = nil
        conversation.carry = talked ? true : conversation.carry
        conversation.contextUsed = nil
        conversation.contextWindow = nil
        conversation.confirmedModel = nil
        conversation.toldInstructions = nil
        conversation.toldRepoPath = nil
        store.save(conversation)
        guard talked else { return }
        current = conversation
        notice("\(engine.displayName)(으)로 바꿨어요. 지금까지 나눈 대화 글을 이어받고, 읽었던 파일은 다시 읽어요.", role: .notice, conversation: conversation)
    }

    private func updatePlaceholder() {
        placeholder.isHidden = !input.string.isEmpty || input.hasMarkedText()
        guard let suggestion else {
            placeholder.stringValue = "무엇이든 물어보세요"
            return
        }
        placeholder.attributedStringValue = NSAttributedString(string: suggestion, attributes: [
            .font: roundedFont(13), .foregroundColor: clay(0x806A50)])
    }

    /// 흐리게 보이던 다음 말을 입력칸에 넣는다. 보내지는 않아서 고쳐 쓸 수 있고, 실행 취소도 된다.
    private func acceptSuggestion() -> Bool {
        guard let suggestion, input.string.isEmpty, !input.hasMarkedText() else { return false }
        input.insertText(suggestion, replacementRange: NSRange(location: 0, length: 0))
        return true
    }

    /// 입력칸은 글이 늘면 다섯 줄 남짓까지 자라고, 그 위로는 안에서 스크롤한다.
    private func updateInputHeight() {
        guard let manager = input.layoutManager, let container = input.textContainer else { return }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container).height + input.textContainerInset.height * 2
        let height = min(105, max(20, ceil(used)))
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

    /// 쓰던 글의 사본. 최적화 빌드에서는 `input.string` 을 담아 둔 값이 입력칸과 함께 바뀌어, 치웠다가 되돌릴 글은 새로 만들어 둠.
    private var typedText: String { String(decoding: Array(input.string.utf8), as: UTF8.self) }

    private func saveDraft() {
        let text = typedText
        if text.isEmpty { assistantDefaults.removeObject(forKey: draftKey) }
        else { assistantDefaults.set(text, forKey: draftKey) }
    }

    private func restoreDraft() {
        input.string = assistantDefaults.string(forKey: draftKey) ?? ""
        inputChanged()
        updateCompletion()
    }

    private var typedWholeSkill: Bool {
        guard mentionRange == nil, let range = skillRange, let skill = completion.selected, NSMaxRange(range) <= (input.string as NSString).length else { return false }
        return (input.string as NSString).substring(with: range).dropFirst() == skill.name
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === input else { return false }
        // 스킬 목록이 떠 있으면 위아래로 고르고, 엔터나 탭은 넣기만, Esc 는 닫기.
        if completion.isVisible, !textView.hasMarkedText() {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)): completion.move(-1); return true
            case #selector(NSResponder.moveDown(_:)): completion.move(1); return true
            // 이름을 끝까지 쳤으면 엔터로 바로 보냄(터미널처럼). 아래의 보내기로 이어짐.
            case #selector(NSResponder.insertNewline(_:)) where typedWholeSkill:
                completion.selected.map { noteSkill($0.name) }
                completion.hide()
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                if let skill = completion.selected { insertSkill(skill) }
                return true
            case #selector(NSResponder.cancelOperation(_:)): completion.hide(); return true
            default: break
            }
        }
        // 빈 입력칸에서 ↑: 이 대화의 마지막 내 말을 다시 불러옴(터미널처럼).
        if commandSelector == #selector(NSResponder.moveUp(_:)), textView.string.isEmpty, !textView.hasMarkedText(), let current,
           let last = store.entries(current).last(where: { $0.role == .user })?.text, !last.isEmpty {
            textView.string = last
            textView.setSelectedRange(NSRange(location: (last as NSString).length, length: 0))
            saveDraft()
            inputChanged()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            // Esc: 이 대화가 답하는 중이면 멈추고, 아니면 창을 닫음(저장 안 한 글이 있으면 물음).
            if AssistantPrefs.on("escStops"), let run = currentRun {
                run.stoppedByUser = true
                run.runner.stop()
                return true
            }
            guard !isAsking, !textView.hasMarkedText() else { return false }
            window.performClose(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.insertBacktab(_:)), !textView.hasMarkedText() {
            // ⇧Tab: 작업 방식을 차례로 바꿈(Claude Code 와 같은 키).
            let order = ["all", "edit", "plan", "read"], now = activeMode
            setMode(order[((order.firstIndex(of: now) ?? 0) + 1) % order.count])
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            // 다음 말이 아직 없어도 빈 입력칸에 안 보이는 탭 글자를 넣지 않는다.
            return acceptSuggestion() || (input.string.isEmpty && !input.hasMarkedText())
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
        if isStop, let run = currentRun {
            run.stoppedByUser = true
            run.runner.stop()
        } else { send() }
    }

    private func notice(_ text: String, role: AssistantEntry.Role = .error, conversation: AssistantConversation) {
        appendEntry(AssistantEntry(at: Date().timeIntervalSince1970, role: role, text: text, engine: conversation.engine),
                    conversation: conversation)
    }

    /// 기록에 한 줄 남기고, 지금 보는 대화면 화면을 다시 그린다.
    private func appendEntry(_ entry: AssistantEntry, conversation: AssistantConversation) {
        store.append(entry, to: conversation)
        if conversation.id == current?.id { pushChat() }
        pushSide(conversation.id)
    }

    /// 대답 고르기와 추천 질문. 입력칸에 쓰던 글과 첨부는 건드리지 않고 그 말만 보냄.
    private func sendQuick(_ text: String) {
        let draft = typedText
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

    /// 스킬이 하나를 물어보는 중이면 입력칸에 쓴 말이 그 답.
    private func answerFromComposer(_ text: String) -> Bool {
        guard pending.isEmpty, !text.isEmpty, !assistantIsCommand(text), let current, let run = runs[current.id], run.answersHere,
              let ask = run.ask, ask.questions.count == 1 else { return false }
        clearComposer()
        answerQuestion(ask.id, answers: [ask.questions[0].text: text])
        return true
    }

    private func send() {
        let text = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pending.isEmpty, current.map({ !restoring.contains($0.id) }) ?? true else { return }
        if answerFromComposer(text) { return }
        let items = pending
        clearComposer()
        deliver(text, items)
    }

    /// 지금 대화에 말 하나를 보냄. 답하는 중이면 줄을 세움. 입력칸은 건드리지 않음.
    private func deliver(_ text: String, _ items: [PendingAttachment]) {
        if currentRun != nil || runs.count >= Self.maxRuns || current.map({ workspaceRestoring($0.id) }) == true {
            // 이 대화가 답하는 중이면(또는 한꺼번에 돌 수 있는 수가 찼으면) 버리지 않고 이어서 보낼 말로 넣어 둠.
            var target: AssistantConversation
            if let current { target = current } else {
                target = createDraftConversation()
                target.title = assistantTitle(from: text.isEmpty ? "첨부한 파일을 봐 줘." : text)
                store.save(target)
                current = target
            }
            queue.append(QueuedSend(conversationId: target.id, text: text, items: items))
            held.remove(target.id)
            reloadConversations()
            pushChat()
            updateChrome()
            return
        }
        if AssistantPrefs.on("scrollOnSend") { callPage("bottom", true) }
        startTurn(conversationId: current?.id, text: text, items: items)
    }

    /// 답하는 중에 줄 서지 않고 보냄: 지금 답을 멈추고 이 말을 바로 이어서 보냄.
    private func sendNow() {
        guard let current, let run = runs[current.id] else { send(); return }
        let text = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pending.isEmpty else { return }
        if answerFromComposer(text) { return }
        // "/스킬" 은 답 중간에 끼워 넣을 수 없음. 터미널처럼 지금 답이 끝나면 바로 돌게 줄 세움.
        if current.engine == .claude, assistantIsCommand(text) { send(); return }
        // Claude 는 답을 멈추지 않고 지금 답에 말을 끼워 넣음(Orca 와 같음).
        if inject(text, items: pending, conversation: current, run: run) {
            clearComposer()
            return
        }
        // 끼워 넣지 못하면(Codex, 읽기만, 답이 끝나 가는 중) 지금 답을 멈추고 바로 보냄.
        addNow(QueuedSend(conversationId: current.id, text: text, items: pending, now: true))
        held.remove(current.id)
        clearComposer()
        run.keepQueue = true
        run.stoppedByUser = true
        run.runner.stop()
        // 멈추는 데 몇 초 걸릴 수 있어 바로 안내함. 다시 누르지 않아도 됨.
        run.state = "멈추고 바로 보내는 중"
        pushChat()
        pushLive()
        pushSideLive(current.id)
        updateChrome()
    }

    /// 입력칸, 첨부, 초안 비우기.
    private func clearComposer() {
        assistantDefaults.removeObject(forKey: draftKey)
        pending = []
        rebuildAttachRow()
        input.string = ""
        completion.hide()
        inputChanged()
    }

    /// 이어서 보낼 말 하나를 보냄. 방금 끝난 대화를 먼저 보고, 붙잡아 둔 대화는 건너뜀.
    /// 대화마다 답이 없으면 그 대화의 첫 말을 시작. 한꺼번에 maxRuns 개까지.
    private func startNextQueued(preferring preferred: String? = nil) {
        // 목록에서 지운 대화의 말은 버림.
        queue.removeAll { conversation($0.conversationId) == nil }
        let order = (preferred.map { [$0] } ?? []) + conversations.map(\.id)
        var started = Set<String>()
        for id in order where runs.count < Self.maxRuns && !started.contains(id) && !isRunning(id) && !held.contains(id) && !workspaceRestoring(id) {
            guard let index = queueIndices(id).first else { continue }
            started.insert(id)
            let next = queue.remove(at: index)
            startTurn(conversationId: next.conversationId, text: next.text, items: next.items)
        }
        updateChrome()
    }

    /// 한 턴 시작. conversationId 가 nil 이면 새 대화를 만듦. 보고 있지 않은 대화면 화면은 그대로 둠.
    private func startTurn(conversationId: String?, text: String, items: [PendingAttachment], promptPrefix: String = "") {
        // 같은 대화가 이미 답하는 중이면 겹쳐 돌리지 않고 줄 세움.
        if let conversationId, isRunning(conversationId) || workspaceRestoring(conversationId) {
            queue.append(QueuedSend(conversationId: conversationId, text: text, items: items))
            updateChrome()
            pushSide(conversationId)
            return
        }
        var conversation: AssistantConversation
        if let conversationId, let found = self.conversation(conversationId) { conversation = found } else {
            conversation = createDraftConversation()
        }
        let message = text.isEmpty ? "첨부한 파일을 봐 줘." : text
        if conversation.title == "새 대화" { conversation.title = assistantTitle(from: message) }
        conversation.updatedAt = Date().timeIntervalSince1970
        store.save(conversation)
        if conversationId == nil || conversation.id == current?.id { current = conversation }
        defer { pushSide(conversation.id) }
        conversations = sortedConversations()
        // 같은 작업 폴더에서 파일을 되돌리는 중이면 끝난 뒤 보냄.
        if workspaceRestoring(conversation.id) {
            queue.append(QueuedSend(conversationId: conversation.id, text: text, items: items))
            reloadConversations()
            pushChat()
            updateChrome()
            return
        }
        // 턴이 시작되면 남은 말은 모두 대기 판에 보임.
        for slot in queueIndices(conversation.id) { queue[slot].now = false }
        rowInfo[conversation.id] = nil
        userStopped.remove(conversation.id)
        seenFail.remove(conversation.id)

        // 첨부는 대화 폴더에 복사한 사본을 AI 에 넘긴다.
        var attachments: [String] = []
        for (index, item) in items.enumerated() {
            if let file = item.file, let copy = store.storeAttachment(file, conversation: conversation) {
                attachments.append(copy.path)
            } else if let data = item.imageData, let copy = store.storePastedImage(data, conversation: conversation, index: index) {
                attachments.append(copy.path)
            }
        }
        let line = store.entries(conversation).count
        let failedAttachments = items.count - attachments.count
        conversations = sortedConversations()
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
            if !queueIndices(conversation.id).isEmpty { held.insert(conversation.id) }
            pushList()
            pushChat()
            updateChrome()
            return
        }
        var apiKey: String?
        if AssistantSettings.auth(engine) == .apiKey {
            apiKey = AssistantKeychain.read(engine)
            if apiKey == nil {
                store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .error,
                                            text: "\(engine.displayName) API 키가 비어 있어요. 톱니바퀴의 \"연결 설정\"에서 넣거나 구독 로그인으로 바꿔 주세요.",
                                            engine: engine), to: conversation)
                if !queueIndices(conversation.id).isEmpty { held.insert(conversation.id) }
                pushList()
                pushChat()
                updateChrome()
                return
            }
        }

        runs[conversation.id] = AssistantActiveRun()
        pushList()
        pushChat()
        pushLive()
        updateChrome()
        loadContext { [weak self] in
            // AI 가 고치기 전에 파일 모습을 찍어 둠. 되감을 때 파일도 되돌리는 데 씀.
            self?.keepFiles(conversation, line: line) {
                self?.launch(conversation: conversation, prompt: assistantJoin(note: promptPrefix, prompt: message, engine: engine), attachments: attachments,
                             executable: executable, apiKey: apiKey)
            }
        }
    }

    /// 고칠 수 있는 레포. 같은 레포의 작업 폴더가 여럿이어도 한 번만.
    private var repoPlaces: [String] {
        Array(Dictionary(repos.map { ($0.gitDir ?? $0.path, $0.path) }) { first, _ in first }.values)
    }

    /// 이 대화가 쓰는 브랜치. 같은 작업 폴더를 쓰는 다른 대화가 정했으면 그것. 아직 없으면 nil.
    private func settledBranch(_ conversation: AssistantConversation) -> String? {
        let made = (try? String(contentsOf: store.worktreesURL(conversation).appendingPathComponent(".branches"), encoding: .utf8)) ?? ""
        let hasFolder = !store.worktrees(conversation).isEmpty
        func real(_ name: String) -> Bool {
            if hasFolder || assistantBranchFollowsRule(name) { return true }
            // retto/ 이름은 만든 기록을 남기지 않아 레포에서 찾는다. 레포 목록을 못 읽었으면 버리지 않는다.
            if name.hasPrefix("retto/") {
                return contextFailed || repos.isEmpty || repoPlaces.contains { !toolbox.runGit(URL(fileURLWithPath: $0), assistantBranchLookup(name)).1.isEmpty }
            }
            return made.split(separator: "\n").contains { $0.hasPrefix(name + "\t") }
        }
        if let own = conversation.branch, real(own) { return own }
        return store.list().first { $0.workspaceKey == conversation.workspaceKey && $0.branch.map(real) == true }?.branch
    }

    /// AI 가 지은 이름을 확인해 이 대화(같은 작업 폴더를 쓰는 대화 모두)의 브랜치로 적음. 이미 정해졌으면 그 이름.
    private func nameBranch(_ id: String, repo: String, proposed: String) throws -> String {
        guard let conversation = conversation(id) else { throw AssistantAskRefusal(message: "대화를 찾지 못했어요.") }
        let name: String
        if let settled = settledBranch(conversation) { name = settled } else {
            let used = Set(store.list().compactMap { $0.branch?.lowercased() })
            name = try assistantClaimBranch(proposed, repo: repo, places: repoPlaces, used: used) { folder, arguments in
                let found = toolbox.runGit(URL(fileURLWithPath: folder), arguments)
                return (found.0, found.1)
            }
        }
        for item in store.list() where item.workspaceKey == conversation.workspaceKey && item.branch != name {
            guard var member = self.conversation(item.id) else { continue }
            member.branch = name
            update(member)
        }
        updateFooter()
        return name
    }

    private func launch(conversation original: AssistantConversation, prompt: String, attachments: [String],
                        executable: URL, apiKey: String?) {
        var conversation = self.conversation(original.id) ?? original
        // 브랜치 이름은 AI 가 작업 폴더를 만들 때 지음(nameBranch). 예전에 제목으로 정해만 두고 만들지 않은 이름은 버림.
        let settled = settledBranch(conversation)
        if conversation.branch != settled {
            conversation.branch = settled
            update(conversation)
        }
        let engine = conversation.engine
        // 도는 동안 작업 방식을 바꿔도 이번 답은 시작할 때의 방식대로 끝냄.
        let mode = self.mode(conversation)
        // 레포를 골랐으면 그 레포만 알려 주고, 쓰기 자리도 그 레포만 연다.
        var repos = self.repos
        var picked: AssistantRepo?
        if let path = conversation.repoPath {
            guard let repo = repos.first(where: { $0.path == path }) else {
                store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .error,
                                            text: contextFailed
                                                ? "GitHub 로그인을 확인하지 못해서 고른 레포를 열지 못했어요. 터미널에서 `gh auth status` 를 확인한 뒤 다시 보내 주세요."
                                                : "고른 레포를 찾지 못했어요: \(path)\n입력칸 아래에서 레포를 다시 골라 주세요.",
                                            engine: engine), to: conversation)
                finishRun(conversationId: conversation.id)
                return
            }
            picked = repo
            repos = [repo]
        }
        let instructions = assistantInstructions(owner: owner, repos: repos, memoryPath: store.memoryURL.path,
                                                 options: AssistantPrefs.instructionOptions(mode: mode), pickedRepo: picked)
        // 이어가는 Codex 대화에는 지시문을 다시 붙이지 않으므로, 지시문이 바뀌었으면 다음 말 앞에 한 번 붙인다.
        var prompt = assistantJoin(note: carryPrefix(conversation), prompt: prompt, engine: engine)
        var toldAll = false
        if engine == .codex {
            if conversation.engineSessionId != nil, let note = assistantCodexInstructionNote(instructions: instructions, told: conversation.toldInstructions) {
                prompt = note + prompt
                toldAll = true
            }
            if conversation.toldInstructions != assistantInstructionStamp(instructions) {
                conversation.toldInstructions = assistantInstructionStamp(instructions)
                update(conversation)
            }
        }
        if conversation.toldRepoPath != picked?.path {
            if engine == .codex, conversation.engineSessionId != nil, !toldAll {
                let note = picked.map(assistantPickedRepoNote) ?? assistantAutoRepoNote(repos)
                prompt = "(레토 창 설정이 바뀜: \(note))\n\n\(prompt)"
            }
            conversation.toldRepoPath = picked?.path
            update(conversation)
        }
        // 샌드박스는 있는 폴더만 열어 주므로 이 대화의 작업 폴더 자리를 먼저 만든다.
        let worktreesPath = store.worktreesURL(conversation).path
        try? FileManager.default.createDirectory(atPath: worktreesPath, withIntermediateDirectories: true)
        let launch = assistantLaunch(engine: engine, prompt: prompt, sessionId: conversation.engineSessionId,
                                     repos: repos, store: store, instructions: instructions,
                                     model: conversation.model, effort: conversation.effort, attachments: attachments,
                                     worktreesPath: worktreesPath, readOnly: !assistantModeWrites(mode), forkSession: conversation.forkSession)
        var environment = assistantEnvironment(base: ProcessInfo.processInfo.environment, engine: engine, apiKey: apiKey,
                                               guardDirectory: installAssistantGuards(searchPath: searchPath)?.path)
        environment["RETTO_WORKTREES"] = store.worktreesURL(conversation).path
        environment["RETTO_BRANCH"] = conversation.branch
        environment["RETTO_REPO"] = picked?.path
        environment["RETTO_READONLY"] = assistantModeWrites(mode) ? nil : "1"
        environment["RETTO_PARENT"] = conversation.forkedFrom.flatMap { self.conversation($0)?.branch }
        environment["RETTO_BASE"] = picked == nil ? nil : conversation.baseRef
        // 시작하기 전에 멈췄거나 지운 대화면 돌리지 않음.
        guard let run = runs[conversation.id] else { return }
        if run.stoppedByUser {
            store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .error, text: "멈춤", engine: engine), to: conversation)
            finishRun(conversationId: conversation.id)
            return
        }
        // 앱 지우기 부탁을 받는 자리. 읽기만 설정이면 열지 않는다.
        let trash = !assistantModeWrites(mode) ? nil : AssistantTrashBroker(
            home: store.homeURL,
            isCancelled: { [weak run] in run?.runner.stopped ?? true },
            onLate: { [weak self] message in
                guard let self, let conversation = self.conversation(original.id) else { return }
                self.store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .assistant, text: message,
                                                 engine: engine), to: conversation)
                if self.current?.id == conversation.id { self.pushChat() }
                self.pushSide(conversation.id)
            })
        environment[assistantTrashVariable] = trash?.directory.path
        let conversationId = conversation.id
        if assistantModeWrites(mode) {
            var checker = AssistantAskChecker()
            checker.ownFolders = [store.homeURL.path, worktreesPath]
            checker.needsBranchName = { [weak self] in self.map { me in me.conversation(conversationId).flatMap(me.settledBranch) == nil } ?? true }
            let naming: (String, String) throws -> String = { [weak self] repo, name in
                guard let self else { throw AssistantAskRefusal(message: "대화 창이 닫혔어요.") }
                return try self.nameBranch(conversationId, repo: repo, proposed: name)
            }
            var ownGit = engine == .codex ? assistantOwnGit(codex: executable, repos: repos, store: store, worktreesPath: worktreesPath, searchPath: searchPath, branch: conversation.branch) : nil
            ownGit?.currentBranch = { [weak self] in self?.conversation(conversationId)?.branch }
            ownGit?.nameBranch = naming
            // 문지기 폴더는 빼고 넘긴다. 허락받은 명령은 진짜 git, gh 로 돈다.
            let open = assistantEnvironment(base: ProcessInfo.processInfo.environment, engine: engine, apiKey: nil)
                .merging(environment.filter { ["RETTO_WORKTREES", "RETTO_BRANCH", "RETTO_REPO", "RETTO_BASE", "RETTO_PARENT"].contains($0.key) }) { $1 }
            run.broker = AssistantAskBroker(
                home: store.homeURL, checker: checker,
                ownGit: ownGit,
                nameBranch: naming,
                environment: open,
                isCancelled: { [weak run] in run?.runner.stopped ?? true },
                isAlways: { [weak self] in self?.askAlways[conversationId]?.contains($0) == true },
                addAlways: { [weak self] in self?.askAlways[conversationId, default: []].insert($0) },
                // 턴 중에 작업 방식을 바꾸면 다음 부탁부터 따름.
                allowAll: { [weak self] in self.map { $0.mode($0.conversation(conversationId)) == "all" } ?? false },
                onChange: { [weak self] in self?.showAsk($0, conversationId: conversationId) },
                onNote: { [weak self] text in
                    guard let self, let conversation = self.conversation(conversationId) else { return }
                    self.notice(text, role: .notice, conversation: conversation)
                })
        }
        environment[assistantAskVariable] = run.broker?.directory.path
        // Codex 는 레포의 .git 에 쓸 수 없다. 작업 폴더의 git 쓰기는 문지기가 앱에 넘긴다.
        environment[assistantOwnGitVariable] = engine == .codex && run.broker != nil ? "1" : nil
        let asking = run.broker
        run.runner.run(executable: executable, launch: launch, environment: environment,
                   parse: engine == .claude ? parseClaudeStreamLine : parseCodexStreamLine,
                   onEvent: { [weak self] event in self?.handle(event, conversationId: conversationId) },
                   onExit: { [weak self] in
                       trash?.stop()
                       asking?.stop()
                       run.broker = nil
                       self?.finishRun(conversationId: conversationId)
                   })
    }

    /// 허락 카드가 뜨거나 없어질 때.
    // MARK: 허락 묻기(Claude)

    /// Claude 가 허용 목록 밖의 일을 묻으면 카드로 보임. 금지 명령은 카드 없이 거절.
    private func askPermission(_ id: String, tool: String, input: String, summary: String, conversationId: String) {
        guard let run = runs[conversationId] else { return }
        // 스킬이 띄우는 선택지. 허락이 아니라 답을 받아야 하므로 "다 허용"이어도 늘 물음.
        if tool == "AskUserQuestion", !assistantQuestions(input).isEmpty {
            run.permissions.append((id, tool, input, summary))
            if run.ask == nil { showNextPermission(conversationId) }
            return
        }
        if tool == "Bash", let data = input.data(using: .utf8),
           let command = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["command"] as? String {
            let parts = command.components(separatedBy: CharacterSet(charactersIn: ";&|\n")).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.contains(where: { part in assistantBlockedCommands.contains { part.hasPrefix($0) } }) {
                run.runner.respond(id, allow: false, input: input, message: "레토에서 막아 둔 명령이에요. retto-run 으로 허락을 받아 주세요.")
                return
            }
        }
        // 카드로도 열지 않는 자리(retto-run 과 같은 위치 규칙): 홈의 숨은 폴더와 파일, 라이브러리, 응용 프로그램, git 내부, 홈 밖.
        if let path = (input.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["file_path"] as? String
            ?? (input.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["notebook_path"] as? String {
            var checker = AssistantAskChecker()
            checker.ownFolders = [store.homeURL.path] + (conversation(conversationId).map { [store.worktreesURL($0).path] } ?? [])
            if !checker.allowsCardWrite(path) {
                run.runner.respond(id, allow: false, input: input, message: "열쇠, 설정, git 내부, 시스템 폴더는 레토에서 고치지 않아요. luxia 에게 직접 해 달라고 해 주세요.")
                return
            }
        }
        // "다 허용": 묻지 않고 허용하고 대화에 남김. 완전 삭제와 열쇠, 설정 자리는 거절. AI 가 고르라고 묻는 질문은 허락이 아니라서 카드로 보임.
        if let conversation = conversation(conversationId), mode(conversation) == "all", tool != "AskUserQuestion" {
            let (title, detail) = permissionText(tool: tool, input: input)
            if tool == "Bash", assistantCommandGuarded(detail, ownFolders: [store.homeURL.path, store.worktreesURL(conversation).path]) {
                run.runner.respond(id, allow: false, input: input, message: "완전 삭제와 열쇠, 설정, git 내부, 시스템 폴더를 건드리는 명령은 레토에서 하지 않아요. 지우기는 retto-run trash 로 휴지통에 옮겨 주세요.")
                notice("막음: " + detail.prefix(600), role: .notice, conversation: conversation)
                return
            }
            run.runner.respond(id, allow: true, input: input)
            notice("자동 허용함: " + (tool == "Bash" ? "" : title + "\n") + detail.prefix(600), role: .notice, conversation: conversation)
            return
        }
        run.permissions.append((id, tool, input, summary))
        if run.ask == nil { showNextPermission(conversationId) }
    }

    private func showNextPermission(_ conversationId: String) {
        guard let run = runs[conversationId], let first = run.permissions.first else { return }
        let (title, command) = permissionText(tool: first.tool, input: first.input)
        let questions = first.tool == "AskUserQuestion" ? assistantQuestions(first.input) : []
        let draft = conversationId == current?.id ? input.string : assistantDefaults.string(forKey: draftKeyPrefix + conversationId) ?? ""
        run.answersHere = questions.count == 1 && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let plan = AssistantAskPlan(title: title, command: command, details: [], alwaysScope: nil,
                                    action: .process(name: first.tool, arguments: [], directory: ""))
        showAsk(AssistantAsk(id: "perm:\(conversationId):" + first.id, why: first.summary, plan: plan,
                             questions: questions), conversationId: conversationId)
    }

    /// 고르거나 쓴 답을 스킬에 넘기고 대화에 남김.
    private func answerQuestion(_ askId: String, answers: [String: String]) {
        let parts = askId.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "perm", let run = runs[parts[1]], let index = run.permissions.firstIndex(where: { $0.id == parts[2] && $0.tool == "AskUserQuestion" }),
              let input = assistantAnswered(run.permissions[index].input, answers: answers) else { return }
        let item = run.permissions.remove(at: index)
        run.runner.respond(item.id, allow: true, input: input)
        if let conversation = conversation(parts[1]) {
            let lines = assistantQuestions(item.input).map { "\($0.text) 내 답: \(answers[$0.text] ?? "")" }
            notice(lines.joined(separator: "\n"), role: .notice, conversation: conversation)
        }
        showAsk(nil, conversationId: parts[1])
    }

    /// 카드 제목과 보일 내용. 명령은 그대로, 그 밖의 도구는 입력 전체를 보기 좋게.
    private func permissionText(tool: String, input: String) -> (String, String) {
        let object = input.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let pretty = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? input
        if tool == "Bash", let command = object["command"] as? String { return ("이 명령을 실행할까요?", command) }
        if tool.hasPrefix("mcp__") {
            let parts = tool.components(separatedBy: "__")
            let place = parts.count > 1 ? parts[1].replacingOccurrences(of: "claude_ai_", with: "") : tool
            return ("\(place) 에 이 일을 할까요?", (parts.last ?? tool) + "\n" + pretty)
        }
        if let path = object["file_path"] as? String { return ("\(tool) 로 이 파일을 바꿀까요?", path + "\n" + pretty) }
        return ("\(tool) 을 써도 될까요?", pretty)
    }

    private func answerPermission(_ id: String, conversationId: String, allow: Bool) {
        guard let run = runs[conversationId], let index = run.permissions.firstIndex(where: { $0.id == id }) else { return }
        let item = run.permissions.remove(at: index)
        if item.tool == "AskUserQuestion" {
            run.runner.respond(id, allow: false, input: item.input, message: "luxia 가 이 질문을 건너뛰었어요. 같은 질문을 다시 띄우지 말고, 정하지 못한 것이 있으면 답 글로 짧게 알려 주세요.")
            if let conversation = conversation(conversationId) { notice("질문을 건너뜀", role: .notice, conversation: conversation) }
            showAsk(nil, conversationId: conversationId)
            return
        }
        run.runner.respond(id, allow: allow, input: item.input)
        // 허용, 거절을 대화에 남김(retto-run 카드와 같이).
        if let conversation = conversation(conversationId) {
            notice((allow ? "허용함: " : "거절함: ") + permissionText(tool: item.tool, input: item.input).0, role: .notice, conversation: conversation)
        }
        showAsk(nil, conversationId: conversationId)
    }

    private func showAsk(_ next: AssistantAsk?, conversationId: String) {
        // 다른 카드가 닫혔는데 기다리는 허락 묻기가 있으면 그것을 보임.
        if next == nil, let run = runs[conversationId], !run.permissions.isEmpty {
            showNextPermission(conversationId)
            return
        }
        runs[conversationId]?.ask = next
        if next?.questions.isEmpty != false { runs[conversationId]?.answersHere = false }
        if conversationId == current?.id { updateChrome() }
        setLiveState(next == nil ? "명령 실행 중" : next?.questions.isEmpty == false ? "답 기다리는 중" : "허락 기다리는 중", conversationId: conversationId)
        pushList()
        if conversationId == current?.id { pushChat() }
        pushSide(conversationId)
        guard next != nil, conversationId != current?.id || !window.isKeyWindow else { return }
        notifyAway(conversationId, title: next?.questions.isEmpty == false ? "레토가 물어볼 게 있어요" : "레토가 허락을 기다려요")
    }

    /// 답이 끝났거나 허락을 기다리는데 보고 있지 않을 때. 설정에 따라 소리나 맥 알림.
    private func notifyAway(_ conversationId: String, title: String) {
        switch AssistantPrefs.get("notify") {
        case "sound":
            NSSound(named: "Glass")?.play()
        case "banner":
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = conversation(conversationId)?.title ?? "대화"
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "retto-\(conversationId)", content: content, trigger: nil))
        default:
            break
        }
    }

    private func finishRun(conversationId: String) {
        let wasCurrent = conversationId == current?.id
        // 열려 있는 변경 탭은 다시 불러옴(AI 가 파일을 고쳤을 수 있음).
        // 같은 작업 폴더를 쓰는 대화의 변경 탭도 다시 불러옴.
        let key = conversations.first { $0.id == conversationId }?.workspaceKey ?? conversationId
        callPage("toolStale", key)
        if let fresh = store.list().first(where: { $0.id == conversationId }), wasCurrent { current = fresh }
        let run = runs.removeValue(forKey: conversationId)
        let stoppedByUser = run?.stoppedByUser ?? false, keepQueue = run?.keepQueue ?? false
        // 써지던 조각이 남았으면(기록 사건 없이 끝남) 버리지 않고 남긴다.
        if let text = run?.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let conversation = conversation(conversationId) {
            store.append(AssistantEntry(at: Date().timeIntervalSince1970, role: .assistant, text: text,
                                        engine: conversation.engine), to: conversation)
        }
        if !(wasCurrent || conversationId == sideId) || !window.isKeyWindow {
            unread.insert(conversationId)
            notifyAway(conversationId, title: "레토 답이 끝났어요")
        }
        conversations = sortedConversations()
        pushList()
        if wasCurrent { pushChat() }
        pushSide(conversationId)
        updateChrome()
        // 멈춤이나 오류로 끝났으면 이 대화의 이어서 보낼 말을 붙잡아 둠("지금 보내기"로 멈춘 때는 빼고).
        let errored = conversation(conversationId).map { conversation -> Bool in
            let entries = store.entries(conversation)
            let lastUser = entries.lastIndex { $0.role == .user } ?? -1
            return entries.suffix(from: lastUser + 1).contains { $0.role == .error }
        } ?? false
        // 복사할 세션이 사라졌으면 다음에는 대화 글을 넘겨 이어 감.
        if errored, !stoppedByUser, var failed = conversation(conversationId), failed.engineSessionId == nil, failed.forkSession != nil {
            failed.forkSession = nil
            failed.carry = true
            update(failed)
        }
        if (stoppedByUser || errored) && !keepQueue && !queueIndices(conversationId).isEmpty { held.insert(conversationId) }
        if stoppedByUser { userStopped.insert(conversationId) } else { userStopped.remove(conversationId) }
        rowInfo[conversationId] = nil
        // 오류로 끝난 표시와 확인 필요를 바로 보이게 새 정보로 다시 그림.
        pushList()
        DispatchQueue.main.async { [weak self] in self?.startNextQueued(preferring: conversationId) }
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
        // "지금 보내기"로 멈추는 중이면 그 안내를 그대로 둠.
        guard let run = runs[conversationId], run.state != state, !run.keepQueue else { return }
        run.state = state
        if conversationId == current?.id { pushLive() }
        pushSideLive(conversationId)
    }

    private func handle(_ event: AssistantEvent, conversationId: String) {
        // 답 조각은 가장 자주 와서 디스크의 대화 목록을 읽지 않고 바로 처리(여러 대화가 동시에 받을 때 무거워지지 않게).
        if case .delta(let piece) = event {
            guard let run = runs[conversationId] else { return }
            run.text += piece
            if !run.keepQueue { run.state = "답 쓰는 중" }
            if conversationId == current?.id { pushLive() }
            pushSideLive(conversationId)
            return
        }
        guard var conversation = conversation(conversationId) else { return }
        let now = Date().timeIntervalSince1970
        let isCurrent = conversationId == current?.id
        switch event {
        case .session(let id):
            guard conversation.engineSessionId != id else { return }
            conversation.engineSessionId = id
            conversation.forkSession = nil
            conversation.carry = nil
            conversation.updatedAt = now
            update(conversation)
            updateChrome()
        case .delta(let piece):
            runs[conversationId]?.text += piece
            if runs[conversationId]?.keepQueue == false { runs[conversationId]?.state = "답 쓰는 중" }
            if isCurrent { pushLive() }
        case .text(let text):
            runs[conversationId]?.text = ""
            conversation.updatedAt = now
            update(conversation)
            appendEntry(AssistantEntry(at: now, role: .assistant, text: text, engine: conversation.engine),
                        conversation: conversation)
            if isCurrent { pushLive() }
        case .tool(let summary, let detail, let id):
            appendEntry(AssistantEntry(at: now, role: .tool, text: summary, engine: conversation.engine,
                                       detail: detail, toolId: id),
                        conversation: conversation)
            // Codex 는 고친 뒤에 알리고, Claude 는 결과가 올 때 고친 게 끝남.
            if conversation.engine == .codex { notifyFileChanges(summary, conversation) }
            else if let id { toolLabels[id] = summary }
            // Claude 는 도구를 시작할 때 알리고, Codex 는 끝난 뒤 알린다.
            setLiveState(conversation.engine == .claude ? assistantStatusLabel(summary) : "생각 중", conversationId: conversationId)
        case .toolOutput(let text, let id):
            appendEntry(AssistantEntry(at: now, role: .output, text: text, engine: conversation.engine, toolId: id),
                        conversation: conversation)
            if let id, let label = toolLabels.removeValue(forKey: id) { notifyFileChanges(label, conversation) }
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
            if let run = runs[conversationId], !run.text.isEmpty {
                let partial = run.text
                run.text = ""
                store.append(AssistantEntry(at: now, role: .assistant, text: partial, engine: conversation.engine),
                             to: conversation)
            }
            // 사람이 멈춘 답은 엔진이 붙인 오류 이름(error_during_execution) 대신 "멈춤".
            let message = runs[conversationId].map { $0.stoppedByUser && $0.runner.stopped } == true ? "멈춤" : message
            appendEntry(AssistantEntry(at: now, role: .error, text: message, engine: conversation.engine),
                        conversation: conversation)
        case .permission(let id, let tool, let input, let summary):
            askPermission(id, tool: tool, input: input, summary: summary, conversationId: conversationId)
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

    /// 연결 설정(로그인 방식과 API 키). 레토 모양 창에 칸을 넣어 물음. 키는 키체인에만 저장하고 화면과 기록에 남기지 않음.
    @objc private func showSettings() {
        guard pageReady else { return showSettingsNative() }
        let text = "기본은 각 프로그램에 로그인된 구독 계정이에요. API 키를 고르면 그 키로 돌아요. 키는 이 맥의 키체인에만 저장해요. 키 칸을 비워 두면 저장된 키를 그대로 둬요."
        let form: [[String: String]] = AssistantEngine.allCases.map { engine in
            let saved = AssistantKeychain.read(engine) != nil
            return ["e": engine.rawValue, "n": engine.displayName, "auth": AssistantSettings.auth(engine) == .apiKey ? "apiKey" : "subscription",
                    "ph": saved ? "저장된 키 있음" : (engine == .claude ? "sk-ant-..." : "sk-...")]
        }
        let id = UUID().uuidString
        askHandlers[id] = { [weak self] n, values in
            if n == 0 {
                let auths = values["auth"] as? [String: String] ?? [:]
                let keys = values["keys"] as? [String: String] ?? [:]
                for engine in AssistantEngine.allCases {
                    if let key = keys[engine.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty { AssistantKeychain.write(key, for: engine) }
                    if let auth = auths[engine.rawValue] { AssistantSettings.setAuth(auth == "apiKey" ? .apiKey : .subscription, for: engine) }
                }
            } else if n == 2 {
                for engine in AssistantEngine.allCases {
                    AssistantKeychain.delete(engine)
                    AssistantSettings.setAuth(.subscription, for: engine)
                }
            }
            self?.updateChrome()
        }
        shadeDock()
        if !window.isVisible { window.makeKeyAndOrderFront(nil) }
        window.makeFirstResponder(web)
        var payload: [String: Any] = ["id": id, "title": "연결 설정", "text": text, "form": form,
                                      "btns": [["저장", "go"], ["취소", ""], ["저장된 키 지우기", "lose"]]]
        if !dock.isHidden {
            let hole = web.convert(dock.bounds, from: dock)
            payload["hole"] = [hole.minX, web.bounds.width - hole.maxX, hole.height].map { Double($0 / assistantScale) }
        }
        callPage("ask", payload)
    }

    /// 화면이 아직 준비 전일 때만 쓰는 macOS 기본 창.
    private func showSettingsNative() {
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
        contextFailed = false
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
        if let index = arguments.firstIndex(of: "--width"), index + 1 < arguments.count, let width = Double(arguments[index + 1]) {
            size.width = CGFloat(width)
        }
        // 화면 밖 위치가 실제 창 위치로 저장되지 않게 자동 저장을 끔.
        window.setFrameAutosaveName("")
        window.setContentSize(size)
        // 웹 화면은 보이는 창에서만 그려져서, 화면 밖 구석에 거의 투명하게 띄운다.
        keepDrawing()
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true   // 안 보이는 시험 창이 아래 앱의 클릭과 스크롤을 가로채지 않게 함
        window.setFrameOrigin(NSPoint(x: -size.width + 40, y: 0))
        window.orderFrontRegardless()
        contextLoaded = true
        // --tasks: 작업 LP 예시. --taskroom: 전체 목록을 연 모습.
        taskDeck = AssistantTaskDeck(defaults: nil)
        repoFaces = AssistantRepoFaces(defaults: nil)
        taskShelf = AssistantTaskShelf(defaults: nil)
        if arguments.contains("--tasks") { tasks = previewAssistantTasks() }
        owner = "rehyundesign"
        repos = [AssistantRepo(slug: "rehyundesign/retto", path: "/Users/luxia/Documents/retto"),
                 AssistantRepo(slug: "rehyundesign/claude-set", path: "/Users/luxia/Documents/git-rehyundesign")]
        models[.claude] = [AssistantModelChoice(id: "claude-opus-5-6", label: "Opus 5.6", efforts: ["low", "medium", "high"],
                                                defaultEffort: "medium", isDefault: true)]
        if let index = arguments.firstIndex(of: "--time"), index + 1 < arguments.count { timeOverride = arguments[index + 1] }
        if arguments.contains("--home") { showEmpty() }
        // --repo <폴더> [--base <ref>]: 새 대화에서 레포를 고른 모습.
        if let index = arguments.firstIndex(of: "--repo"), index + 1 < arguments.count { draftRepoPath = arguments[index + 1] }
        if let index = arguments.firstIndex(of: "--base"), index + 1 < arguments.count { draftBaseRef = arguments[index + 1] }
        if arguments.contains("--attach") {
            pending = [PendingAttachment(file: URL(fileURLWithPath: "/tmp/회의록-1222.md"), imageData: nil, name: "회의록-1222.md")]
            rebuildAttachRow()
        }
        // --mention: 입력칸 "@" 파일 넣기 목록.
        if arguments.contains("--mention") {
            input.string = "이 파일 보면서 @rea"
            input.setSelectedRange(NSRange(location: (input.string as NSString).length, length: 0))
            inputChanged()
            updateCompletion()
            spin(until: { self.completion.isVisible }, timeout: 5)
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
            let run = AssistantActiveRun()
            runs[conversation.id] = run
            run.state = "명령 실행 중"
            if arguments.contains("--typing") {
                run.state = "답 쓰는 중"
                run.text = "다음 회의록은 product-manager 레포의 meetings 폴더에서 찾을게요."
            }
            // --queued: 답하는 중에 보낸 말이 대기열에 있는 모습.
            if arguments.contains("--queued") {
                queue.append(QueuedSend(conversationId: conversation.id, text: "그다음에 CHANGELOG 도 정리해 줘", items: []))
                if arguments.contains("--queued2") {
                    queue.append(QueuedSend(conversationId: conversation.id, text: "README 소개 문장도 같이 봐 줘", items: []))
                }
            }
        }
        // --ask: 허락 카드가 뜬 모습. --running 과 같이 쓴다.
        // --question: 스킬이 물은 선택지 카드(답하는 중 모습).
        if arguments.contains("--question"), let current {
            runs[current.id] = AssistantActiveRun()
            askPermission("q", tool: "AskUserQuestion", input: previewAssistantQuestion, summary: "", conversationId: current.id)
        }
        if arguments.contains("--ask") {
            runs[current?.id ?? ""]?.state = "허락 기다리는 중"
            runs[current?.id ?? ""]?.ask = AssistantAsk(id: "1", why: "내려받은 회의록을 문서 폴더로 모으려고 해요.", plan: AssistantAskPlan(
                title: "3개를 옮길까요?", command: "mv 회의록-1220.md 회의록-1221.md 회의록-1222.md ~/Documents/회의록/",
                details: ["놓을 곳: ~/Documents/회의록", "~/Downloads/회의록-1220.md", "~/Downloads/회의록-1221.md", "~/Downloads/회의록-1222.md"],
                alwaysScope: "~/Documents, ~/Downloads 안에서 옮기기", action: .move([])))
        }
        updateChrome()
        applyTimeColors()
        spin(until: { pageReady }, timeout: 15)
        // --tab: 입력칸에서 Tab 을 누른 모습. 실제 키 처리와 같은 길을 탄다.
        if arguments.contains("--tab") { input.doCommand(by: #selector(NSResponder.insertTab(_:))) }
        guard pageReady else { return 1 }
        if arguments.contains("--shut") {
            sideShut = true
            callPage("shut", true)
            dockLeading.constant = assistantSideShutWidth
        }
        // --pane <파일 경로>: 옆 보기에 그 파일을 연 모습(미리보기 전용).
        if let index = arguments.firstIndex(of: "--pane"), index + 1 < arguments.count {
            // "sample" 이면 예시 대화 작업 폴더의 README.md (고칠 수 있는 파일)
            let target = arguments[index + 1] == "sample"
                ? (current.flatMap { store.worktrees($0).first }?.appendingPathComponent("README.md").path ?? "")
                : arguments[index + 1]
            callPage("openSide", target)
            if arguments.contains("--pane-edit") {
                spin(until: { false }, timeout: 1.2)
                web.evaluateJavaScript("R.editPane('- 고치는 중인 줄\\n')")
            }
            spin(until: { false }, timeout: 0.8)
        }
        if arguments.contains("--settings") {
            // 미리보기에는 발바닥 메뉴가 없어 같은 모양의 예시 항목을 넣음.
            if rettoSettingsItems == nil { rettoSettingsItems = { previewRettoSettingsItems() } }
            openSettings()
            // --settings-at <묶음 id>: 그 묶음까지 내려서 찍음(미리보기 전용, 인자는 영문 id 만).
            if let index = arguments.firstIndex(of: "--settings-at"), index + 1 < arguments.count,
               arguments[index + 1].allSatisfy({ $0.isLetter || $0.isNumber }) {
                let id = arguments[index + 1]
                spin(until: { false }, timeout: 0.4)
                web.evaluateJavaScript("var e=document.getElementById('set-\(id)');if(e)document.getElementById('setc').scrollTop=e.offsetTop-12")
            }
        }
        if arguments.contains("--taskroom") {
            openTasks()
            web.evaluateJavaScript("document.querySelector('.lproom').getAnimations().forEach(a=>a.finish())")
        }
        if arguments.contains("--unread"), let other = conversations.first(where: { $0.id != current?.id }) {
            unread.insert(other.id)
            pushList()
        }
        window.contentView?.layoutSubtreeIfNeeded()
        dockMoved()
        // --ask: 레토 모양 확인 창. --usage: 사용량 창(서버 값은 예시, 네트워크 안 씀). --usage-bad: 못 불러온 모습.
        // --tool <term|git|find|quick|files>: 도구 탭. term 은 --term-cmd 명령을 실제로 돌림(예시 작업 폴더 안).
        if let index = arguments.firstIndex(of: "--tool"), index + 1 < arguments.count {
            let name = arguments[index + 1]
            callPage("tool", name)
            spin(until: { false }, timeout: 0.6)
            // --kakao-room: 카톡 첫 방을 연 모습(가짜 카톡).
            if name == "kakao", arguments.contains("--kakao-room") {
                web.evaluateJavaScript("document.querySelector('[data-kkr]').click()"); spin(until: { false }, timeout: 0.8)
            }
            if name == "term", let at = arguments.firstIndex(of: "--term-cmd"), at + 1 < arguments.count {
                // 사람마다 셸 설정이 달라 뜨는 데 몇 초 걸리기도 함. 첫 글이 나올 때까지 기다림.
                var told = false, asking = false
                spin(until: {
                    if !asking {
                        asking = true
                        self.web.evaluateJavaScript("!!(R.term()&&R.term().buffer.active.getLine(0).translateToString(true))") { value, _ in told = value as? Bool ?? false; asking = false }
                    }
                    return told
                }, timeout: 12)
                spin(until: { false }, timeout: 0.5)
                toolbox.write(toolKey, arguments[at + 1] + "\r")
                spin(until: { false }, timeout: 2.5)
            }
            if name == "find" {
                web.evaluateJavaScript("(()=>{document.getElementById('fqi').value='세션';document.getElementById('fq').requestSubmit()})()")
                spin(until: { false }, timeout: 1.5)
            }
            if name == "quick" {
                spin(until: { false }, timeout: 0.8)
                web.evaluateJavaScript("(()=>{const q=document.getElementById('palq');q.value='read';q.dispatchEvent(new Event('input'))})()")
                spin(until: { false }, timeout: 0.4)
            }
            if name == "git" { spin(until: { false }, timeout: 1.2) }
            if name == "files" { spin(until: { false }, timeout: 1.5) }
        }
        // --js <스크립트>: 화면에서 돌린 뒤 찍음(미리보기 전용, 상태 만들기용).
        if let index = arguments.firstIndex(of: "--js"), index + 1 < arguments.count {
            web.evaluateJavaScript(arguments[index + 1])
            spin(until: { false }, timeout: 0.8)
        }
        // --keys: 레토 모양 연결 설정 창.
        if arguments.contains("--keys") { showSettings() }
        // --dialog: 레토 모양 확인 창(--ask 는 허락 카드).
        if arguments.contains("--dialog") {
            ask("목록에서 지울까요?", "대화 1개와 작업 폴더 1개가 함께 사라져요. 대화 기록 파일은 남아요.", [("그래도 지우기", "lose"), ("취소", "")]) { _ in }
        }
        if arguments.contains("--usage") || arguments.contains("--usage-bad") {
            spin(until: { false }, timeout: 0.3)
            let rect = window.convertToScreen(ring.convert(ring.bounds, to: nil))
            var payload: [String: Any] = ["eng": "Claude", "seq": 1, "ctx": 34, "ctxSub": "68k / 200k. 꽉 차면 앞부분을 요약해요", "host": "relay.example.com"]
            if arguments.contains("--usage-bad") { payload["bad"] = "서버 사용량을 불러오지 못했어요. 대시보드에서 확인해 주세요." }
            else { payload["relay"] = assistantRelayUsageInfo(Data(#"{"subscription":{"daily_usage_usd":4.1,"daily_limit_usd":5},"usage":{"today":{"requests":40,"total_tokens":2500000,"actual_cost":1.25},"total":{"actual_cost":30}},"balance":12.5}"#.utf8)) ?? [:] }
            usagePanel.show(payload, in: window, anchor: NSPoint(x: rect.maxX, y: rect.maxY), kind: "ring")
            spin(until: { self.usagePanel.isOpen }, timeout: 5)
        }
        // 화면 밖 창에서는 웹 움직임이 멈춰 첫 장면(투명)에 걸린다. 미리보기는 움직임 없이 마지막 모습으로 찍는다.
        var styled = false
        web.evaluateJavaScript("""
            (()=>{const s=document.createElement('style');s.textContent='*,*:before{animation:none!important;transition:none!important}';document.head.append(s);return 1})()
            """) { _, _ in styled = true }
        spin(until: { styled }, timeout: 5)
        if currentRun != nil { pushLive() }
        // 글자가 다 써지고 들어오는 움직임이 끝날 때까지 기다린다.
        spin(until: { false }, timeout: arguments.contains("--typing") ? 4 : 1.6)
        // 옆 보기를 연 뒤 바뀐 입력칸 폭이 아래 줄까지 반영되게 배치를 끝냄.
        window.contentView?.layoutSubtreeIfNeeded()
        var shot: NSImage?
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        web.takeSnapshot(with: configuration) { image, _ in shot = image }
        spin(until: { shot != nil }, timeout: 10)
        guard let shot, let content = window.contentView else { return 1 }
        let output = NSImage(size: content.bounds.size)
        output.lockFocus()
        shot.draw(in: web.frame)
        var page: (NSImage?, NSRect)?
        browser.snapshot { image, frame in page = (image, frame) }
        output.unlockFocus()
        spin(until: { page != nil }, timeout: 5)
        output.lockFocus()
        if let (image, frame) = page, let image { image.draw(in: frame) }
        // 맥 부품(입력칸, 아래 줄, 스킬 목록)은 웹 화면 위에 따로 그려 합친다.
        for view in [dock, completion.view] where !view.isHidden {
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let piece = NSImage(size: view.bounds.size)
            piece.addRepresentation(bitmap)
            piece.draw(in: view.frame)
        }
        // 사용량 창은 붙은 창이라 따로 찍어 같은 자리에 합침.
        var usageShot: (NSImage?, NSRect)?
        usagePanel.snapshot { image, frame in usageShot = (image, frame) }
        spin(until: { usageShot != nil }, timeout: 5)
        if let (image, frame) = usageShot, let image { image.draw(in: frame) }
        output.unlockFocus()
        window.orderOut(nil)
        guard let tiff = output.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try data.write(to: URL(fileURLWithPath: path)) } catch { return 1 }
        print(path)
        return 0
    }
}

/// `--self-test-assistant-keys`: 실제 메뉴에 키를 보내 대화 창 단축키가 먹는지 확인함. 창은 투명하게 띄움.
/// `--self-test-assistant-fork` 는 되감기, 갈라 나가기, 나란히 보기, `--self-test-assistant-terminal` 은 터미널 탭을 확인함. 사람마다 다른 셸 설정은 빼고 띄움.
func runAssistantShortcutSelfTest(terminal: Bool = false, fork: Bool = false, workbench: Bool = false) -> Int32 {
    // 커밋 훅 안에서 돌면 git 이 진짜 레포를 가리키는 변수를 넘김. 임시 레포 대신 진짜 레포를 건드리지 않게 먼저 지움.
    assistantGitLocationVariables.forEach { unsetenv($0) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("retto-assistant-keys-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AssistantStore(root: root)
    for title in ["하나", "둘"] {
        var item = store.create(engine: .claude)
        item.title = title
        store.save(item)
    }
    if terminal {
        setenv("ZDOTDIR", root.path, 1)
        setenv("SHELL", "/bin/zsh", 1)
        return AssistantWindow(store: store).checkTerminal()
    }
    if fork { return AssistantWindow(store: store).checkFork() }
    if workbench { return AssistantWindow(store: store).checkWorkbench() }
    return AssistantWindow(store: store).checkShortcuts()
}

/// 예시 대화로 창을 그려 PNG 로 남긴다. 실제 기록은 건드리지 않는다.
/// `--assistant-preview <png> [--home] [--running] [--typing] [--shut] [--unread] [--slash] [--attach] [--tab] [--ask] [--time 밤] [--repo <폴더>] [--base <ref>]`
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
    // 옆 보기 미리보기용 작업 폴더 파일
    try? "# 레토\n\nAI가 일을 끝내면 알려 주는 고양이예요.\n\n## 할 수 있는 일\n\n- 화면 구석에서 세션 상태를 보여 줌\n- 더블클릭하면 레토와 대화 창이 열림\n"
        .write(to: store.worktreesURL(conversation).appendingPathComponent("retto/README.md"), atomically: true, encoding: .utf8)
    // --ws: 같은 작업 폴더(브랜치)를 함께 쓰는 대화 하나를 더 둠(목록 작업 폴더 묶음 미리보기).
    if CommandLine.arguments.contains("--ws") {
        var twin = store.create(engine: .codex)
        twin.title = "README 소개 문장 이어서"
        twin.workspace = conversation.id
        twin.branch = conversation.branch
        twin.updatedAt = conversation.updatedAt - 60
        store.save(twin)
    }
    // --tool: 도구 탭 미리보기용으로 예시 작업 폴더를 git 레포로 만들고 고친 파일 둘을 남김.
    if CommandLine.arguments.contains("--tool") {
        // 실제 앱처럼 원래 레포를 따로 두고, 대화 작업 폴더는 거기에 딸린 작업 폴더(git worktree)로 만듦.
        let folder = store.worktreesURL(conversation).appendingPathComponent("retto")
        let origin = store.homeURL.deletingLastPathComponent().appendingPathComponent("preview-origin/retto")
        try? FileManager.default.removeItem(at: origin)
        try? FileManager.default.createDirectory(at: origin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.moveItem(at: folder, to: origin)
        func git(_ args: [String]) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", origin.path, "-c", "user.name=retto", "-c", "user.email=retto@example.com"] + args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        git(["init", "-q", "-b", "main"])
        git(["add", "-A"])
        git(["commit", "-q", "-m", "처음"])
        git(["worktree", "add", "-q", "-b", "retto/readme-1a2b", folder.path])
        AssistantToolbox.previewGitDirs = [origin.appendingPathComponent(".git").path]
        try? "# 레토\n\nAI가 일을 끝내면 알려 주는 고양이예요.\n\n## 할 수 있는 일\n\n- 화면 구석에서 세션 상태를 보여 줌\n- 더블클릭하면 레토와 대화 창이 열림\n- 대화 창에서 터미널과 변경 탭을 씀\n"
            .write(to: folder.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try? "let greeting = \"레토 세션 안녕\"\nprint(greeting)\n".write(to: folder.appendingPathComponent("hello.swift"), atomically: true, encoding: .utf8)
    }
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
    // --md <파일>: 마지막 답을 그 파일의 글로 바꿈(표, 인용처럼 답 서식을 볼 때).
    if let index = CommandLine.arguments.firstIndex(of: "--md"), index + 1 < CommandLine.arguments.count,
       let text = try? String(contentsOfFile: CommandLine.arguments[index + 1], encoding: .utf8) {
        entries.append(AssistantEntry(at: now - 20, role: .user, text: "둘을 비교해 줘", engine: .claude))
        entries.append(AssistantEntry(at: now - 10, role: .assistant, text: text, engine: .claude))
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

extension AssistantWindow {
    /// 검사와 미리보기 전용. 창이 가려지거나 화면이 잠겨도 웹 화면이 그리기를 쉬지 않게 함.
    private func keepDrawing() {
        let selector = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard let method = web.method(for: selector), web.responds(to: selector) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method, to: Setter.self)(web, selector, false)
    }

    /// 터미널 탭에서 진짜 셸을 띄워 글쇠, 화면 전체 프로그램, 한글, 많은 출력, 끝내기를 확인함.
    fileprivate func checkTerminal() -> Int32 {
        var failed: [String] = []
        func wait(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        func js(_ code: String) -> String {
            var out: String?
            web.evaluateJavaScript("String(\(code))") { value, error in out = value as? String ?? "오류: \(error?.localizedDescription ?? "")" }
            wait(5, until: { out != nil })
            return out ?? "시간 초과"
        }
        func check(_ name: String, _ ok: Bool) {
            guard !ok else { return }
            failed.append(name)
            FileHandle.standardError.write(Data("실패: \(name)\n창 \(window.frame.size) 셸 \(String(describing: toolbox.shellPid(toolKey))) 키 \(toolKey)\n\(screen().suffix(600))\n----\n".utf8))
        }
        /// 사람이 친 것처럼 화면 쪽에서 넣음.
        func type(_ text: String) {
            guard let data = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed), let quoted = String(data: data, encoding: .utf8) else { return }
            _ = js("(R.term().input(\(quoted)),1)")
        }
        func screen() -> String {
            js("(()=>{const b=R.term().buffer.active,o=[];for(let i=0;i<b.length;i++)o.push(b.getLine(i).translateToString(true));return o.join('\\n')})()")
        }
        func see(_ text: String, _ seconds: TimeInterval = 6) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end { if screen().contains(text) { return true }; wait(0.1) }
            return false
        }
        let work = store.root.appendingPathComponent("work dir")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try? "hello:\n\techo hi\n".write(to: work.appendingPathComponent("Makefile"), atomically: true, encoding: .utf8)
        keepDrawing()
        window.alphaValue = 0.02
        window.setFrameAutosaveName("")
        window.setContentSize(NSSize(width: 1000, height: 700))
        window.ignoresMouseEvents = true
        window.orderFront(nil)
        wait(15, until: { pageReady }); wait(0.3)
        callPage("tool", "term")
        wait(8, until: { js("!!(R.term&&R.term()&&R.term().cols)") == "true" })
        type("echo 시작$((1+1))\r")
        check("명령과 한글", see("시작2"))
        check("쉴 때는 바쁘지 않음", !toolbox.isRunning(toolKey))
        type("cd '\(work.path)' && [ -t 0 ] && echo tty$((2+3))\r")
        check("진짜 터미널", see("tty5"))
        check("cd 한 폴더", URL(fileURLWithPath: toolbox.cwd(toolKey, start: toolStart)).lastPathComponent == "work dir")
        wait(0.8)
        check("cd 뒤 명령 단추", js("(document.querySelector('[data-tk]')||{}).textContent").contains("make"))
        type("clear; stty size | tr ' ' x\r")
        let size = js("R.term().rows+'x'+R.term().cols")
        check("크기 \(size)", see(size))
        window.setContentSize(NSSize(width: 1240, height: 560)); wait(0.6)
        let wide = js("R.term().rows+'x'+R.term().cols")
        type("clear; stty size | tr ' ' x\r")
        check("창 크기를 바꾸면 따라감 \(size) \(wide)", wide != size && see(wide))
        type("read -s 'x?비밀: '; echo; echo 길이${#x}\r")
        check("입력 기다림", see("비밀: "))
        type("abcd\r")
        check("비밀 입력은 화면에 안 보임", see("길이4") && !screen().contains("abcd"))
        type("sleep 30\r"); wait(0.5)
        check("도는 중", toolbox.isRunning(toolKey) && toolbox.busyCount == 1)
        _ = js("(document.querySelector('[data-tk]')||{click(){}}).click()"); wait(0.3)
        check("도는 중에는 명령 단추를 막음", js("(document.querySelector('.tnote')||{}).textContent").contains("끝난 다음"))
        type("\u{3}"); wait(0.5)
        check("Ctrl+C", !toolbox.isRunning(toolKey))
        let file = store.root.appendingPathComponent("vim.txt")
        type("vim -u NONE -N '\(file.path)'\r"); wait(1.2)
        check("vim 은 화면 전체", js("R.term().buffer.active.type") == "alternate")
        type("i한글 vim\u{1b}:wq\r"); wait(0.8)
        check("vim 저장", (try? String(contentsOf: file, encoding: .utf8)) == "한글 vim\n")
        check("vim 뒤 원래 화면", js("R.term().buffer.active.type") == "normal")
        // 많은 출력: 끝까지 오고, 그동안 앱이 멈추지 않음.
        var worst: TimeInterval = 0, last = Date()
        let ticker = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in worst = max(worst, Date().timeIntervalSince(last)); last = Date() }
        type("seq 1 400000 | tail -c 2500000; echo 다나옴$((3+4))\r")
        check("많은 출력", see("다나옴7", 25))
        ticker.invalidate()
        check("많은 출력 중 앱 멈춤 \(String(format: "%.2f", worst))초", worst < 0.7)
        _ = js("(R.findBar(true,'low'),document.getElementById('fbq').value='399999',document.getElementById('fbq').dispatchEvent(new Event('input')),1)"); wait(0.6)
        check("출력에서 찾기", js("document.getElementById('fbn').textContent") == "1/1")
        _ = js("(R.findBar(false),1)")
        // 탭을 닫았다 열어도 셸과 화면 글이 남음.
        let pidBefore = toolbox.shellPid(toolKey)
        _ = js("(R.key({n:'close'}),1)"); wait(0.3)
        callPage("tool", "term"); wait(0.4)
        check("다시 열어도 같은 셸", pidBefore != nil && toolbox.shellPid(toolKey) == pidBefore && screen().contains("다나옴7"))
        // 웹 화면이 다시 뜨면 같은 셸을 이어 쓰고 프롬프트를 다시 그림.
        webViewWebContentProcessDidTerminate(web); pageReady = false
        wait(15, until: { pageReady }); wait(0.5)
        callPage("tool", "term")
        check("화면이 다시 떠도 이어 씀", see("work dir") && toolbox.shellPid(toolKey) == pidBefore)
        type("read -s y; echo 글자${#y}\r"); wait(0.5); type("ab"); wait(0.2)
        webViewWebContentProcessDidTerminate(web); pageReady = false
        wait(15, until: { pageReady }); wait(0.5)
        callPage("tool", "term"); wait(1.2); type("cd\r")
        check("입력받는 중에 화면이 다시 떠도 글이 안 섞임", see("글자4"))
        // 읽지 않는 명령에 길게 붙여 넣어도 Ctrl+C 가 먹음.
        type("sleep 20\r"); wait(0.6)
        type(String(repeating: "가나다라 ", count: 1500)); wait(0.3); type("\u{3}"); wait(0.8)
        check("길게 붙여 넣은 뒤 Ctrl+C", !toolbox.isRunning(toolKey))
        type("env | cut -d= -f1 | grep -E 'CLAUDE|CODEX|ORCA|ANTHROPIC|TOKEN' | wc -l | tr -d ' ' | sed 's/^/남은것/'\r")
        check("띄운 앱의 환경 변수는 안 넘어감", see("남은것0"))
        // 열자마자 다른 대화로 옮겨 요청이 버려져도 돌아오면 다시 열림.
        if let here = current, let other = store.list().first(where: { $0.id != here.id }) {
            select(other); wait(0.4)
            callPage("tool", "term"); select(here); wait(0.8); select(other); wait(0.8)
            callPage("tool", "term")
            wait(5, until: { toolbox.shellPid(other.id) != nil })
            check("버려진 열기 요청 뒤 다시 열림", toolbox.shellPid(other.id) != nil)
            let marker = "7\(getpid())"
            toolbox.write(other.id, "trap '' HUP; true | sh -c 'trap \"\" HUP; sleep \(marker); :'\r"); wait(0.8)
            check("파이프 명령이 돎", toolbox.isRunning(other.id))
            let stubborn = toolbox.shellPid(other.id)
            toolbox.end(other.id); wait(2.8)
            check("HUP 을 무시해도 끝남", stubborn.map { kill($0, 0) != 0 } == true)
            let left = Process(); left.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); left.arguments = ["-f", "sleep \(marker)"]
            left.standardOutput = FileHandle.nullDevice
            try? left.run(); left.waitUntilExit()
            check("파이프로 이은 명령도 끝남", left.terminationStatus == 1)
            select(here); wait(0.4)
        } else { failed.append("둘째 대화 없음") }
        // 같은 작업 폴더(브랜치)를 쓰는 대화는 터미널과 옆 보기를 함께 씀. 다른 대화는 따로.
        if let here = current, let apart = store.list().first(where: { $0.workspaceKey != here.workspaceKey }) {
            var twin = store.create(engine: .claude)
            twin.title = "같은 브랜치"; twin.workspace = here.workspaceKey; twin.branch = here.branch
            store.save(twin); reloadConversations()
            let shell = toolbox.shellPid(toolKey), tabs = "R.where().tabs.join()", file = work.appendingPathComponent("Makefile").path
            _ = js("(R.openSide('\(file)'),R.openSide('retto:chat:\(twin.id)'),1)"); wait(0.4)
            select(twin); wait(0.6)
            check("같은 브랜치면 같은 터미널", shell != nil && toolbox.shellPid(toolKey) == shell && js("R.where().low") == "true" && see("남은것0"))
            check("파일 탭이 남고 나란히 보던 대화는 자리를 바꿈", js(tabs) == "\(file),retto:chat:\(here.id)")
            let note = "(R.where().notes)"
            check("메모는 대화마다", js(note) == "0" && noteKey == twin.id)
            select(apart); wait(0.4)
            check("다른 브랜치는 따로", toolKey != here.workspaceKey && !js(tabs).contains(file))
            receive(["a": "cmd", "c": "newIn", "ws": here.workspaceKey]); wait(0.6)
            check("같은 브랜치의 새 대화도 같은 터미널", current == nil && toolbox.shellPid(toolKey) == shell && js("R.where().low") == "true" && js(tabs).contains(file))
            let made = createDraftConversation()
            store.save(made); reloadConversations(); select(made); wait(0.4)
            check("새 대화를 만들어도 그대로", made.workspaceKey == here.workspaceKey && toolbox.shellPid(toolKey) == shell && js(tabs).contains(file))
            receive(["a": "cmd", "c": "new"]); wait(0.4)
            check("그냥 새 대화는 따로", toolKey == "new" && !js(tabs).contains(file))
            select(here); wait(0.4)
            removeFromList(twin); removeFromList(made); wait(0.3)
            check("대화 하나를 지워도 터미널이 남음", toolbox.shellPid(toolKey) == shell)
        } else { failed.append("브랜치가 다른 대화 없음") }
        // 새 대화가 id 를 받으면 터미널이 따라감.
        let old = toolKey
        toolbox.rekey(from: old, to: "moved"); toolbox.write("moved", "exit 3\r"); wait(0.8)
        check("옮긴 터미널도 끝남", toolbox.shellPid("moved") == nil && pidBefore.map { kill($0, 0) != 0 } == true)
        toolbox.killAll()
        let data = try? JSONSerialization.data(withJSONObject: ["ok": failed.isEmpty, "failed": failed] as [String: Any], options: .withoutEscapingSlashes)
        print(data.flatMap { String(data: $0, encoding: .utf8) } ?? "")
        return failed.isEmpty ? 0 : 1
    }

    /// 되감기와 갈라 나가기. 받은 인자를 적기만 하는 가짜 claude 로 돌림(네트워크와 토큰 안 씀).
    fileprivate func checkFork() -> Int32 {
        var failed: [String] = []
        func check(_ name: String, _ ok: Bool) { if !ok { failed.append(name) } }
        func wait(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        func js(_ code: String) -> String {
            var out: String?
            web.evaluateJavaScript("String(\(code))") { value, error in out = value as? String ?? "오류: \(error?.localizedDescription ?? "")" }
            wait(5, until: { out != nil })
            return out ?? "시간 초과"
        }
        let bin = store.root.appendingPathComponent("bin"), seen = store.root.appendingPathComponent("args.txt")
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let script = """
        #!/bin/sh
        # 말은 stream-json 첫 줄로도 옴(허락 묻기를 받으려고). 인자와 함께 적음.
        { printf '%s\\n' "$@"; head -n 1; } > '\(seen.path)'
        id="s-$$"
        # 진짜 claude 처럼 멈춤 신호를 받으면 실패 결과를 내고 끝남.
        trap 'echo "{\\"type\\":\\"result\\",\\"subtype\\":\\"error_during_execution\\",\\"is_error\\":true,\\"session_id\\":\\"$id\\"}"; exit 0' INT
        [ -e '\(store.root.path)/slow' ] && { sleep 20 & wait; }
        # 답하는 중에 끼워 넣은 말을 한 줄 더 읽어 적음.
        [ -e '\(store.root.path)/listen' ] && { read -r extra; printf '%s\n' "$extra" >> '\(seen.path)'; }
        [ -e '\(store.root.path)/broken' ] && { echo '{"type":"result","subtype":"error","is_error":true,"result":"No conversation found"}'; exit 1; }
        echo '{"type":"system","subtype":"init","session_id":"'$id'","model":"claude-opus-5-6"}'
        echo '{"type":"assistant","message":{"content":[{"type":"text","text":"답 '$id'"}]},"session_id":"'$id'"}'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"답","session_id":"'$id'"}'
        """
        try? script.write(to: bin.appendingPathComponent("claude"), atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("claude").path)
        try? "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(seen.path)'\necho '{\"type\":\"thread.started\",\"thread_id\":\"t-1\"}'\n".write(to: bin.appendingPathComponent("codex"), atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("codex").path)
        searchPath = bin.path + ":" + searchPath
        contextLoaded = true
        window.alphaValue = 0
        window.ignoresMouseEvents = true   // 안 보이는 시험 창이 아래 앱의 클릭과 스크롤을 가로채지 않게 함
        window.setFrameAutosaveName("")
        window.orderFront(nil)
        wait(15, until: { pageReady }); wait(0.3)
        func finish() -> String {
            wait(10, until: { runs.isEmpty }); wait(0.3)
            return (try? String(contentsOf: seen, encoding: .utf8)) ?? ""
        }
        guard let first = store.list().first(where: { $0.title == "하나" }) else { return 1 }
        select(first)
        for text in ["사과 질문", "포도 질문", "수박 질문"] { startTurn(conversationId: first.id, text: text, items: []); _ = finish() }
        let session = conversation(first.id)?.engineSessionId
        check("세 번 물음", store.entries(first).filter { $0.role == .user }.count == 3 && session != nil)
        check("내 말마다 연필", js("document.querySelectorAll('.me [data-edit]').length") == "3" && js("document.querySelectorAll('[data-back]').length") == "2")
        check("답마다 갈래 단추", js("document.querySelectorAll('[data-fork]').length") == "3")

        // 끝에서 갈라 나가기: 세션 복사.
        guard let whole = fork(first.id) else { return 1 }
        wait(0.4)
        check("갈래 대화가 열림", current?.id == whole.id && js("document.querySelectorAll('.me').length") == "3")
        startTurn(conversationId: whole.id, text: "이어서", items: [])
        var args = finish()
        check("세션을 복사해 이어 감", args.contains("--fork-session") && args.contains(session ?? "?") && args.contains("갈라져 나왔어") && !args.contains("<앞 대화>"))
        check("갈래는 새 세션", conversation(whole.id)?.forkSession == nil && conversation(whole.id)?.engineSessionId != session)
        startTurn(conversationId: whole.id, text: "한 번 더", items: [])
        args = finish()
        check("둘째 말부터는 보통", !args.contains("--fork-session") && !args.contains("갈라져 나왔어"))
        check("원래 대화는 그대로", conversation(first.id)?.engineSessionId == session && store.entries(first).filter { $0.role == .user }.count == 3)

        // 첫 답에서 갈라 나가기(화면 단추): 그때까지의 글만.
        select(first); wait(0.4)
        _ = js("(document.querySelector('[data-fork]').click(),1)"); wait(0.6)
        check("중간 갈래", current?.id != first.id && js("document.querySelectorAll('.me').length") == "1")
        if let part = current {
            startTurn(conversationId: part.id, text: "다른 길", items: [])
            args = finish()
            check("앞 글만 넘김", args.contains("사과 질문") && !args.contains("포도 질문") && !args.contains("--resume") && args.contains("다른 길"))
        }

        // 갈라 나간 뒤 Codex 로 바꿔도 앞 대화가 감. 첨부는 새 대화 폴더로 복사됨.
        let paper = store.root.appendingPathComponent("메모.txt")
        try? "메모".write(to: paper, atomically: true, encoding: .utf8)
        if let copy = store.storeAttachment(paper, conversation: first) {
            store.append(AssistantEntry(at: 0, role: .user, text: "첨부 질문", engine: .claude, attachments: [copy.path]), to: first)
            store.append(AssistantEntry(at: 0, role: .assistant, text: "첨부 답", engine: .claude), to: first)
        }
        if let other = fork(first.id) {
            let moved = store.entries(other).compactMap(\.attachments?.first).first ?? ""
            check("첨부 복사", moved.contains(other.id) && FileManager.default.fileExists(atPath: moved))
            apply(engine: .codex, model: nil, effort: nil)
            startTurn(conversationId: other.id, text: "코덱스로", items: [])
            args = finish()
            check("Codex 로 바꿔도 앞 대화가 감", args.contains("exec") && args.contains("수박 질문") && args.contains("코덱스로") && !args.contains("--fork-session"))
            AssistantSettings.defaultEngine = .claude
        }

        // 첫 답이 오기 전에 멈추기만 했으면 세션 복사를 그대로 이어 감.
        if let halted = fork(first.id) {
            let slow = store.root.appendingPathComponent("slow")
            try? Data().write(to: slow)
            startTurn(conversationId: halted.id, text: "멈출 말", items: []); wait(0.6)
            runs[halted.id]?.stoppedByUser = true
            runs[halted.id]?.runner.stop()
            _ = finish()
            try? FileManager.default.removeItem(at: slow)
            check("멈춰도 세션 복사 유지", conversation(halted.id)?.forkSession == session && conversation(halted.id)?.engineSessionId == nil)
            startTurn(conversationId: halted.id, text: "계속해", items: [])
            args = finish()
            check("멈춘 말도 전함", args.contains("--fork-session") && args.contains("멈출 말") && !args.contains("<앞 대화>"))
        }

        // 레포를 고르지 않은 대화도 원래 브랜치를 이어받음(작업 폴더 이름은 "주인-레포").
        if let git = assistantExecutable("git", searchPath: searchPath), var worked = store.list().first(where: { $0.title == "둘" }) {
            let repo = store.root.appendingPathComponent("myrepo")
            func run(_ list: [String]) { let p = Process(); p.executableURL = git; p.arguments = list; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try? p.run(); p.waitUntilExit() }
            run(["init", "-q", "-b", "main", repo.path])
            run(["-C", repo.path, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init"])
            worked.branch = "retto/둘-1234"
            store.save(worked)
            store.append(AssistantEntry(at: 0, role: .user, text: "고쳐 줘", engine: .claude), to: worked)
            run(["-C", repo.path, "worktree", "add", "-q", "-b", "retto/둘-1234", store.worktreesURL(worked).appendingPathComponent("someone-myrepo").path])
            repos = [AssistantRepo(slug: "someone/myrepo", path: repo.path, gitDir: repo.appendingPathComponent(".git").path)]
            let child = fork(worked.id)
            check("자동 레포도 원래 브랜치에서", child?.baseRef == "refs/heads/retto/둘-1234" && child?.repoPath == repo.path)
            repos = []
        }

        // 복사할 세션이 사라졌으면 다음 말에서 글로 이어 감.
        if let lost = fork(first.id) {
            let broken = store.root.appendingPathComponent("broken")
            try? Data().write(to: broken)
            startTurn(conversationId: lost.id, text: "실패할 말", items: []); _ = finish()
            try? FileManager.default.removeItem(at: broken)
            startTurn(conversationId: lost.id, text: "다시 말", items: [])
            args = finish()
            check("세션이 없으면 글로", !args.contains("--fork-session") && args.contains("수박 질문") && args.contains("다시 말"))
        }

        // 되감기(화면 연필): 둘째 말을 고침.
        select(first); wait(0.4)
        _ = js("(document.querySelectorAll('.me [data-edit]')[1].click(),1)"); wait(0.2)
        check("되감기 안내", js("document.querySelector('.redon').textContent").contains("되감아요"))
        _ = js("(document.querySelector('textarea.redo').value='딸기 질문',document.querySelector('[data-resend]').click(),1)"); wait(0.3)
        args = finish()
        check("되감아 새로 이어 감", args.contains("사과 질문") && !args.contains("포도 질문") && !args.contains("수박 질문") && args.contains("딸기 질문") && !args.contains("--resume"))
        check("화면에는 두 말만", js("[...document.querySelectorAll('.me .bub')].map(x=>x.dataset.raw).join()") == "사과 질문,딸기 질문")
        check("감춘 말은 내보내지 않음", !visibleEntries(first).contains { $0.text == "수박 질문" })
        check("기록은 남음", store.entries(first).contains { $0.text == "수박 질문" })
        startTurn(conversationId: first.id, text: "그다음", items: [])
        args = finish()
        check("되감은 뒤 이어 감", args.contains("--resume") && !args.contains("<앞 대화>"))
        // 되감은 대화에서 또 갈라 나가면 감춘 말은 안 따라감.
        if let again = fork(first.id) { check("감춘 말은 안 따라감", !store.entries(again).contains { $0.text == "수박 질문" }) }
        // 나란히 보기: ⌘D 로 고르는 화면, 새 대화를 옆에 만들어 바로 보냄. 왼쪽 대화는 그대로.
        select(first); wait(0.5)
        let box = "document.querySelector('.sbox textarea')", mainMe = "document.querySelectorAll('#col .me').length", sideMe = "document.querySelectorAll('.scol .me').length"
        let mainBefore = js(mainMe), countBefore = store.list().count
        _ = js("(R.key({n:'split'}),1)"); wait(0.4)
        check("⌘D 고르는 화면", js("!!document.querySelector('[data-sn]')") == "true" && js("document.querySelector('[data-tool=split]').classList.contains('on')") == "true")
        _ = js("(document.querySelector('[data-sn]').click(),1)"); wait(0.8)
        let beside = sideId ?? ""
        check("옆에 새 대화", !beside.isEmpty && current?.id == first.id && js("!!\(box)") == "true" && js("document.activeElement===\(box)") == "true")
        func sideType(_ text: String) { _ = js("(\(box).value='\(text)',\(box).dispatchEvent(new Event('input')),1)") }
        func sideEnter() { _ = js("(\(box).dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true})),1)") }
        sideType("쓰다 만 글"); wait(0.2)
        check("옆 초안 저장", assistantDefaults.string(forKey: draftKeyPrefix + beside) == "쓰다 만 글")
        sideType("옆 질문"); sideEnter(); wait(0.3); args = finish()
        check("옆에서 보냄", args.contains("옆 질문") && js(sideMe) == "1" && js("document.querySelectorAll('.scol .ai').length") == "1" && js(mainMe) == mainBefore && current?.id == first.id)
        check("보낸 뒤 초안 비움", js("\(box).value") == "" && assistantDefaults.string(forKey: draftKeyPrefix + beside) == nil)
        check("옆 대화 이름", js("document.querySelector('.ptab.on [data-tab]').textContent") == "옆 질문")
        // 답하는 중: 이어서 보낼 말로 줄 서고, 멈춤 단추가 듦. 다시 그려도 쓰던 글이 남음.
        try? Data().write(to: store.root.appendingPathComponent("slow"))
        sideType("오래 걸릴 말"); sideEnter(); wait(0.5)
        sideType("줄 설 말"); sideEnter(); wait(0.3)
        sideType("더 쓰는 중"); setLiveState("명령 실행 중", conversationId: beside); pushSide(beside); wait(0.3)
        check("옆에서 줄 서기", queueIndices(beside).count == 1 && js("document.querySelector('.sboxb span').textContent").contains("1개"))
        check("다시 그려도 쓰던 글", js("\(box).value") == "더 쓰는 중" && js("document.querySelector('.slive .wt').textContent") == "명령 실행 중")
        startTurn(conversationId: first.id, text: "왼쪽도 같이", items: []); wait(0.3)
        check("둘이 같이 돎", isRunning(first.id) && isRunning(beside))
        try? FileManager.default.removeItem(at: store.root.appendingPathComponent("slow"))
        _ = js("(document.querySelector('[data-sstop]').click(),1)")
        wait(5, until: { !isRunning(beside) })
        check("옆만 멈춤", !isRunning(beside) && isRunning(first.id) && js("document.querySelector('[data-sstop]').hidden") == "true")
        runs[first.id]?.stoppedByUser = true; runs[first.id]?.runner.stop(); _ = finish()
        // 큰 화면으로 옮기면 쓰던 글이 따라가고, 돌아오면 탭이 그대로.
        _ = js("(document.querySelector('[data-sbig]').click(),1)"); wait(0.6)
        check("큰 화면으로", current?.id == beside && input.string == "더 쓰는 중")
        input.string = "왼쪽에서 고친 글"
        select(first); wait(0.6)
        // 바쁜 맥에서는 화면이 늦게 돌아옴. 옛 글이 남는 잘못이면 기다려도 안 바뀌므로 그때 본 글을 이름에 적음.
        var back = ""
        wait(5, until: { back = js("(\(box)||{}).value"); return back == "왼쪽에서 고친 글" })
        check("돌아오면 고친 글: \(back)", back == "왼쪽에서 고친 글")
        // 화면이 다시 그려지기 전에 갔다가 돌아와도 옆 대화가 "불러오는 중"에 멈추지 않음.
        // 바쁜 맥처럼 다시 그리기를 0.3초 늦춤.
        _ = js("(window.realTimer=setTimeout,window.setTimeout=(f,t)=>realTimer(f,(t||0)+300),1)")
        if let other = conversation(beside) { select(other); select(first) }
        wait(1); _ = js("(window.setTimeout=realTimer,1)")
        wait(5, until: { js("!!\(box)") == "true" && js("!!document.querySelector('#pbody .pempty')") == "false" })
        check("빨리 오가도 옆 대화가 뜸", js("(\(box)||{}).value") == "왼쪽에서 고친 글")
        // 자기 자신은 옆에 못 엶. 닫으면 왼쪽 입력칸으로. 말 없이 닫은 새 대화는 목록에서 빠짐.
        _ = js("(R.openSide('retto:chat:\(first.id)'),1)"); wait(0.2)
        check("같은 대화는 옆에 안 엶", sideId == beside)
        _ = js("(R.key({n:'close'}),1)"); wait(0.4)
        check("⌘W 로 옆만 닫음", sideId == nil && current?.id == first.id && store.list().contains { $0.id == beside })
        _ = js("(R.key({n:'split'}),1)"); wait(0.3); _ = js("(document.querySelector('[data-sn]').click(),1)"); wait(0.6)
        let empty = sideId ?? ""
        _ = js("(R.key({n:'close'}),1)"); wait(0.4)
        check("빈 새 대화는 남지 않음", !empty.isEmpty && store.list().count == countBefore + 1)
        // 이름을 바꾼 새 대화는 닫아도 남음. 지난번에 못 치운 빈 새 대화는 다음에 켤 때 치움.
        _ = js("(R.key({n:'split'}),1)"); wait(0.3); _ = js("(document.querySelector('[data-sn]').click(),1)"); wait(0.6)
        let named = sideId ?? ""
        if var target = conversation(named) {
            check("새 대화는 기본 브랜치에서", target.baseRef == nil)
            target.title = "내일 할 일"; store.save(target); reloadConversations()
        }
        _ = js("(R.key({n:'close'}),1)"); wait(0.4)
        check("이름 바꾼 새 대화는 남음", !named.isEmpty && store.list().contains { $0.id == named })
        let left = store.create(engine: .claude)
        reloadConversations()
        assistantDefaults.set([left.id, named], forKey: sideFreshKey)
        dropLeftFresh()
        check("남은 빈 새 대화 치움", !store.list().contains { $0.id == left.id } && store.list().contains { $0.id == named } && assistantDefaults.stringArray(forKey: sideFreshKey) == [])
        // 옆에 연 대화를 지우면 탭도 닫힘.
        _ = js("(R.key({n:'split'}),1)"); wait(0.3); _ = js("(document.querySelector('[data-so=\"\(beside)\"]').click(),1)"); wait(0.5)
        check("있는 대화 옆에 열기", sideId == beside && js(sideMe) == "2")
        // 글을 친 순간 앱이 옛 초안을 보내도, 다른 탭에 다녀온 뒤 친 글이 남음.
        if let target = conversation(beside) {
            sideType("새로 친 글")
            var old = sidePayload(target); old["draft"] = "옛 글"
            callPage("sideChat", old)
            _ = js("(R.openSide('https://example.invalid/'),R.openSide('retto:chat:\(beside)'),1)"); wait(0.3)
            check("친 글이 옛 초안에 안 덮임", js("\(box).value") == "새로 친 글")
            _ = js("(R.openSide('https://example.invalid/'),R.key({n:'close'}),R.openSide('retto:chat:\(beside)'),1)"); wait(0.2)
        }
        // 보내기 키가 ⌘엔터면 옆에서도 엔터는 줄바꿈.
        let before = js(sideMe)
        AssistantPrefs.set("sendKey", "cmd"); pushPrefs(); wait(0.1)
        sideEnter(); wait(0.3)
        check("⌘엔터 설정이면 엔터로 안 보냄", js("\(box).value") == "새로 친 글" && js(sideMe) == before && runs.isEmpty)
        _ = js("(\(box).dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true,cancelable:true})),1)"); wait(0.3)
        check("⌘엔터로 보냄", finish().contains("새로 친 글"))
        AssistantPrefs.set("sendKey", "enter"); pushPrefs()
        // 옆 대화의 파일은 읽기만, 그 대화를 왼쪽에서 보면 고침. 옮길 때마다 다시 정함.
        if let target = conversation(beside) {
            let folder = store.worktreesURL(target).appendingPathComponent("시험"), file = folder.appendingPathComponent("a.txt")
            try? FileManager.default.createDirectory(at: folder.appendingPathComponent(".git"), withIntermediateDirectories: true)
            try? "글".write(to: file, atomically: true, encoding: .utf8)
            let editing = "!!document.querySelector('#pbody textarea[aria-label$=\"고치기\"]')", body = "document.getElementById('pbody').textContent"
            let open = "(R.openSide('\(file.path)'),1)"
            _ = js(open); wait(0.6)
            check("옆 대화 파일은 읽기만", js(editing) == "false" && js(body).contains("글"))
            select(target); wait(0.5); _ = js(open); wait(0.6)
            check("왼쪽으로 옮기면 고침", js(editing) == "true")
            select(first); wait(0.8)
            check("돌아오면 다시 읽기만", js(editing) == "false" && js(body).contains("글"))
            // 고치던 파일이 다른 대화를 보는 사이 바뀌어 저장이 막혀도, 돌아오면 쓰던 글과 알림이 남음.
            let editor = "document.querySelector('#pbody textarea')"
            select(target); wait(0.8)
            _ = js("(\(editor).value='내가 고친 글',\(editor).dispatchEvent(new Event('input')),1)"); wait(0.1)
            select(first); wait(0.5)
            try? "디스크에서 바뀐 글".write(to: file, atomically: true, encoding: .utf8)
            _ = js("(R.saveAll(),1)"); wait(0.5)
            select(target); wait(0.8)
            check("저장이 막힌 글이 남음", js("(\(editor)||{}).value") == "내가 고친 글" && js("document.getElementById('pban').hidden") == "false"
                && (try? String(contentsOf: file, encoding: .utf8)) == "디스크에서 바뀐 글")
            // 같은 브랜치의 "읽기만" 대화를 보는 사이 앞 대화가 파일을 거듭 고쳐도 쓰던 글이 남고, 안 쓰던 파일은 새 글로 바뀜.
            var mate = store.create(engine: .claude)
            mate.title = "읽기만 짝"; mate.workspace = target.workspaceKey; mate.mode = "read"
            store.save(mate); reloadConversations(); select(mate); wait(0.8)
            func rewrite(_ text: String) {
                try? text.write(to: file, atomically: true, encoding: .utf8)
                notifyFileChanges("파일 고치기: \(file.path)", target); wait(0.4)
            }
            let kept = { js("(\(editor)||{}).value") == "내가 고친 글" && js("document.getElementById('pban').hidden") == "false" && self.hasUnsavedFiles }
            rewrite("레토 글 하나"); rewrite("레토 글 둘")
            check("읽기만 대화로 옮겨도 쓰던 글이 남음", kept())
            _ = js("(R.saveAll(),1)"); wait(0.5)
            check("막힌 저장은 직접 고르라고 알림", js("!document.getElementById('dlg').hidden") == "true")
            _ = js("(document.querySelector('#dlg button').click(),1)"); wait(0.3)
            check("막힌 저장 뒤에도 남음", kept() && (try? String(contentsOf: file, encoding: .utf8)) == "레토 글 둘")
            _ = js("(\(editor).value='레토 글 둘',\(editor).dispatchEvent(new Event('input')),1)"); wait(0.1)
            rewrite("디스크에서 바뀐 글")
            check("같은 브랜치의 다른 대화가 고친 글이 보임", js(body).contains("디스크에서 바뀐 글"))
            select(target); wait(0.8); removeFromList(mate)
            // 고치던 글이 남아 있으면 탭을 닫을 때 묻는 창이 떠서 디스크 글과 맞춤.
            _ = js("(\(editor).value='디스크에서 바뀐 글',\(editor).dispatchEvent(new Event('input')),1)"); wait(0.1)
            select(first); wait(0.5)
            _ = js("(R.key({n:'close'}),1)"); wait(0.2)
        }
        if let target = conversation(beside) { removeFromList(target) }
        wait(0.4)
        check("지우면 탭도 닫힘", sideId == nil && js("document.getElementById('pane').hidden") == "true")
        // 추천 말을 눌러 보내도 쓰던 글은 입력칸에 남음(최적화 빌드에서만 사라지던 잘못).
        input.string = "쓰던 글"
        sendQuick("추천 말")
        let quick = finish()
        check("추천 말을 보내도 쓰던 글", quick.contains("추천 말") && input.string == "쓰던 글")
        input.string = ""
        // 답하는 중 ⌘엔터(Claude): 답을 멈추지 않고 지금 답에 말을 끼워 넣음. 기록과 대화에 바로 보임.
        let listen = store.root.appendingPathComponent("listen")
        FileManager.default.createFile(atPath: listen.path, contents: Data())
        select(first); wait(0.4)
        startTurn(conversationId: first.id, text: "듣는 질문", items: []); wait(1)
        window.makeFirstResponder(input)
        input.string = "끼운 질문"; inputChanged()
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
            input.keyDown(with: event)
        }
        let injectedNow = input.string.isEmpty && queue.isEmpty && queuePanel.isHidden && runs[first.id]?.stoppedByUser == false
            && store.entries(first).last.map { $0.role == .user && $0.text == "끼운 질문" } == true
            && js("[...document.querySelectorAll('.msg.me .bub')].pop().textContent") == "끼운 질문"
        try? FileManager.default.removeItem(at: listen)
        let heard = finish()
        check("답하는 중 ⌘엔터는 멈추지 않고 끼워 넣음", injectedNow && heard.contains("끼운 질문")
            && !store.entries(first).suffix(4).contains { $0.role == .error })

        // 끼워 넣지 못할 때(입력이 닫힘): 지금 답을 멈추고 입력칸 말을 바로 보냄.
        let slow = store.root.appendingPathComponent("slow")
        FileManager.default.createFile(atPath: slow.path, contents: Data())
        select(first); wait(0.4)
        startTurn(conversationId: first.id, text: "느린 질문", items: []); wait(1.5)
        window.makeFirstResponder(input)
        runs[first.id]?.runner.closeInput()
        input.string = "지금 질문"; inputChanged()
        try? FileManager.default.removeItem(at: slow)
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
            input.keyDown(with: event)
        }
        // 멈추는 동안 답 조각이나 상태가 와도 안내가 그대로.
        let stoppingSaid = runs[first.id]?.state == "멈추고 바로 보내는 중" && queuePanel.isHidden
            && js("[...document.querySelectorAll('.msg.me .bub')].pop().textContent") == "지금 질문"
        handle(.delta("조각"), conversationId: first.id)
        setLiveState("명령 실행 중", conversationId: first.id)
        let stillSaid = runs[first.id].map { $0.state == "멈추고 바로 보내는 중" } ?? false
        input.string = "하나 더"; inputChanged()
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { input.keyDown(with: event) }
        let joined = queue.count == 1 && queue[0].text == "지금 질문\n\n하나 더"
            && js("[...document.querySelectorAll('#log .msg')].pop().textContent").contains("하나 더")
        wait(1, until: { input.string.isEmpty })
        let sentNow = input.string.isEmpty && stoppingSaid && stillSaid && joined
        wait(8, until: { store.entries(first).contains { $0.role == .user && $0.text == "지금 질문\n\n하나 더" } })
        let nowArgs = finish()
        check("답하는 중 ⌘엔터는 바로 보냄", sentNow && nowArgs.contains("지금 질문") && nowArgs.contains("하나 더") && queue.isEmpty
            && store.entries(first).contains { $0.role == .user && $0.text == "지금 질문\n\n하나 더" }
            && store.entries(first).contains { $0.role == .error && $0.text == "멈춤" } && !store.entries(first).contains { $0.text == "error_during_execution" })
        try? FileManager.default.removeItem(at: assistantGuardURL)
        toolbox.killAll()
        let data = try? JSONSerialization.data(withJSONObject: ["ok": failed.isEmpty, "failed": failed] as [String: Any], options: .withoutEscapingSlashes)
        print(data.flatMap { String(data: $0, encoding: .utf8) } ?? "")
        return failed.isEmpty ? 0 : 1
    }

    /// 작업대: 자리 나누기, 웹 화면에서 찍기, 메모 보내기, 파일 되돌리기, 작업 방식, 엔진 바꾸기. 파일을 고치는 가짜 claude 로 돌림.
    fileprivate func checkWorkbench() -> Int32 {
        var failed: [String] = []
        func check(_ name: String, _ ok: Bool) { if !ok { failed.append(name) } }
        func wait(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        func js(_ code: String) -> String {
            var out: String?
            web.evaluateJavaScript("String(\(code))") { value, error in out = value as? String ?? "오류: \(error?.localizedDescription ?? "")" }
            wait(5, until: { out != nil })
            return out ?? "시간 초과"
        }
        func see(_ name: String, _ code: String, _ value: String, _ seconds: TimeInterval = 6) {
            var got = ""
            let end = Date().addingTimeInterval(seconds)
            repeat { got = js(code); if got == value { return }; wait(0.1) } while Date() < end
            failed.append(name + " (" + got.prefix(120) + ")")
        }
        guard let first = store.list().first(where: { $0.title == "하나" }) else { return 1 }
        // 원래 레포와 거기 딸린 대화 작업 폴더.
        let origin = store.root.appendingPathComponent("origin/app"), folder = store.worktreesURL(first).appendingPathComponent("app")
        func git(_ place: URL, _ args: [String]) -> String {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", place.path, "-c", "user.name=retto", "-c", "user.email=retto@example.com"] + args
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try? process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }
        func text(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
        try? FileManager.default.createDirectory(at: origin, withIntermediateDirectories: true)
        try? "첫 줄\n둘째 줄\n셋째 줄\n".write(to: origin.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try? "<!doctype html><meta charset=utf-8><title>가게</title><body style='margin:0'><button id=go style='width:200px;height:60px'>담기</button><script>document.title='스크립트 돎'</script>"
            .write(to: origin.appendingPathComponent("shop.html"), atomically: true, encoding: .utf8)
        _ = git(origin, ["init", "-q", "-b", "main"]); _ = git(origin, ["add", "-A"]); _ = git(origin, ["commit", "-q", "--date=2020-01-01T00:00:00", "-m", "처음"])
        // 레포가 작업 폴더 안의 훅을 쓰게 해 둠. 찍기와 되돌리기가 그 훅을 돌리면 안 됨.
        _ = git(origin, ["config", "core.hooksPath", ".githooks"])
        let started = Date().timeIntervalSince1970
        _ = git(origin, ["worktree", "add", "-q", "-b", "retto/test", folder.path])
        AssistantToolbox.previewGitDirs = [origin.appendingPathComponent(".git").path]
        let bin = store.root.appendingPathComponent("bin"), seen = store.root.appendingPathComponent("args.txt")
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        // 고칠 수 있을 때만 파일을 고침: 한 줄 더하기, 새 파일, 있던 파일 지우기.
        let script = """
        #!/bin/sh
        { printf '%s\\n' "$@"; [ -n "$RETTO_READONLY" ] || head -n 1; } > '\(seen.path)'
        if [ -z "$RETTO_READONLY" ]; then echo "AI $$" >> "$RETTO_WORKTREES/app/a.txt"; echo new > "$RETTO_WORKTREES/app/새 파일.txt"; fi
        echo '{"type":"system","subtype":"init","session_id":"s-'$$'","model":"claude-opus-5-6"}'
        echo '{"type":"assistant","message":{"content":[{"type":"text","text":"답"}]},"session_id":"s-'$$'"}'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"답","session_id":"s-'$$'"}'
        """
        for (name, body) in [("claude", script), ("codex", "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(seen.path)'\necho '{\"type\":\"thread.started\",\"thread_id\":\"t-1\"}'\n")] {
            try? body.write(to: bin.appendingPathComponent(name), atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent(name).path)
        }
        searchPath = bin.path + ":" + searchPath
        contextLoaded = true
        window.alphaValue = 0
        window.ignoresMouseEvents = true   // 안 보이는 시험 창이 아래 앱의 클릭과 스크롤을 가로채지 않게 함
        window.setFrameAutosaveName("")
        window.setContentSize(NSSize(width: 1280, height: 760))
        window.orderFront(nil)
        wait(15, until: { pageReady }); wait(0.3)
        for (name, code, value) in assistantMarkdownChecks { see("답 서식: " + name, code, value, 0.5) }
        func finish() -> String {
            wait(15, until: { runs.isEmpty }); wait(0.3)
            return (try? String(contentsOf: seen, encoding: .utf8)) ?? ""
        }
        // 안 보이는 창에서는 목록 접는 움직임이 멈춰 폭이 안 바뀜. 움직임을 끔.
        _ = js("(()=>{const s=document.createElement('style');s.textContent='*{transition:none!important}';document.head.append(s);return 1})()")
        select(first); wait(0.4)

        // 자리 나누기: 문서, 도구, 터미널이 함께 보임.
        let page = folder.appendingPathComponent("shop.html").path, note = folder.appendingPathComponent("a.txt").path
        callPage("openSide", page); callPage("tool", "git"); callPage("tool", "term")
        see("세 자리가 함께 보임", "R.where().shown.join()", "pmain,pside,plow")
        see("막대 켜짐 표시", "[...document.querySelectorAll('#rail .on')].map(b=>b.dataset.tool).join()", "git,term")
        _ = js("(document.querySelector('#rail [data-tool=term]').click(),1)")
        see("막대를 다시 누르면 접힘", "R.where().low", "false")

        // html 파일은 겹친 웹 화면에, 페이지의 스크립트 없이 뜸. 위에 창이 뜨면 비킴.
        wait(6, until: { browser.pageTitle == "가게" })
        check("html 미리보기 (\(browser.pageTitle ?? "없음"))", browser.pageTitle == "가게" && !browser.host.isHidden)
        _ = js("(R.pal(true),1)"); wait(1, until: { browser.host.isHidden })
        check("찾기 창이 뜨면 웹 화면이 비킴", browser.host.isHidden)
        _ = js("(R.pal(false),1)"); wait(1, until: { !browser.host.isHidden })
        check("닫으면 웹 화면이 다시 보임", !browser.host.isHidden)

        // 요소 찍기에서 메모까지.
        _ = js("(document.querySelector('[data-wb=pick]').click(),1)"); wait(2, until: { browser.picking }); wait(0.3)
        browser.press("#go")
        see("찍으면 메모 칸", "!!document.getElementById('npt')", "true")
        check("찍기가 끝남", !browser.picking)
        _ = js("(()=>{const x=document.getElementById('npt');x.value='더 크게';x.oninput();document.querySelector('[data-np=add]').click();return 1})()")
        see("요소 메모 담김", "R.where().notes", "1")

        // 바뀐 줄에 메모.
        try? "첫 줄\n고친 줄\n셋째 줄\n".write(toFile: note, atomically: true, encoding: .utf8)
        callPage("openSide", note); see("바뀐 점 단추", "!!document.querySelector('[data-pv=diff]')", "true")
        _ = js("(document.querySelector('[data-pv=diff]').click(),1)")
        see("줄 번호", "[...document.querySelectorAll('.pcode.dn .new i')].map(x=>x.textContent).join()", "2")
        _ = js("(document.querySelector('.pcode.dn .new .nadd').click(),1)")
        _ = js("(()=>{const x=document.getElementById('nlt');x.value='말투 바꿔 줘';x.oninput();document.querySelector('[data-nl=add]').click();return 1})()")
        see("줄 메모 담김", "R.where().notes+','+document.querySelectorAll('.pcode .ncard').length", "2,1")
        wait(0.2)
        check("메모 저장", store.notes(first.id).count == 2)
        _ = js("(document.querySelector('[data-nt=send]').click(),1)")
        var args = finish()
        check("메모를 한 말로 보냄", args.contains("메모 2개") && args.contains("더 크게") && args.contains("말투 바꿔 줘") && store.entries(first).last { $0.role == .user }?.text.contains("`app/a.txt` 2줄") == true)
        let sent = store.entries(first).last { $0.role == .user }?.attachments ?? []
        check("요소 정보와 그림 첨부", sent.contains { $0.hasSuffix(".md") } && sent.contains { $0.hasSuffix(".png") })
        see("보낸 메모는 비움", "R.where().notes", "0")
        check("저장한 메모도 비움", store.notes(first.id).isEmpty)

        // 파일도 되감기: 둘째 말 뒤의 변경만 되돌리고 커밋은 남김. 스테이징도 그대로.
        let after = text("a.txt")
        _ = git(folder, ["add", "a.txt"])
        let staged = git(folder, ["diff", "--cached"])
        startTurn(conversationId: first.id, text: "둘째 말", items: []); _ = finish()
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("shop.html"))
        _ = git(folder, ["commit", "-q", "-am", "AI 커밋"])
        let head = git(folder, ["rev-parse", "HEAD"]), broken = text("a.txt")
        check("가짜 AI 가 고침", broken != after && staged != "")
        _ = js("([...document.querySelectorAll('.me [data-edit]')].pop().click(),1)")
        see("되돌릴 파일 보임", "(document.querySelector('.cpl')||{textContent:''}).textContent.includes('shop.html')", "true")
        _ = js("(document.querySelector('[data-resend]').click(),1)")
        wait(6, until: { !runs.isEmpty })
        args = finish()
        check("지운 파일이 살아남", text("shop.html") != nil)
        check("그때 글에서 새로 고침", text("a.txt")?.hasPrefix(after ?? "?") == true && text("a.txt")?.split(separator: "\n").count == (after ?? "").split(separator: "\n").count + 1)
        check("커밋은 그대로", git(folder, ["rev-parse", "HEAD"]) == head)
        check("AI 에게 알림", args.contains("파일 내용도 그때로 되돌렸어"))
        see("되돌리기 취소 단추", "document.querySelectorAll('[data-undo-files]').length", "1")
        _ = js("(document.querySelector('[data-undo-files]').click(),1)")
        wait(6, until: { text("shop.html") == nil && text("a.txt") == broken })
        check("되돌리기 취소", text("shop.html") == nil && text("a.txt") == broken)
        check("브랜치 목록은 깨끗함", git(folder, ["branch", "-a"]).split(separator: "\n").count == 2)

        // 되살릴 수 없는 것은 건드리지 않음: 무시 목록 파일, 작업 폴더 안의 훅, 담을 수 없는 안쪽 git 폴더.
        func put(_ name: String, _ body: String) {
            let url = folder.appendingPathComponent(name)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? body.write(to: url, atomically: true, encoding: .utf8)
        }
        let hookMark = store.root.appendingPathComponent("hook-ran").path
        for hook in ["reference-transaction", "post-index-change"] {
            put(".githooks/" + hook, "#!/bin/sh\ntouch '\(hookMark)'\n")
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appendingPathComponent(".githooks/" + hook).path)
        }
        put("conf.env", "옛 값"); put("out", "파일이던 것")
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("inner"), withIntermediateDirectories: true)
        _ = git(folder.appendingPathComponent("inner"), ["init", "-q"])
        try? FileManager.default.removeItem(atPath: hookMark)
        var point: AssistantCheckpoint?, undo: AssistantCheckpoint?, over = false
        toolbox.checkpoint(id: first.id, line: 900, roots: [folder]) { point = $0 }
        wait(5, until: { point != nil })
        check("안쪽 git 폴더가 있어도 찍힘", point?.folders.count == 1)
        put(".gitignore", "conf.env\nout/\n"); put("conf.env", "새 비밀 값")
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("out")); put("out/run.log", "기록"); put("a.txt", "바뀜")
        // 말을 보낸 뒤 안쪽에 받은 다른 레포(커밋이 있음).
        put("clone/keep.txt", "받은 것")
        let clone = folder.appendingPathComponent("clone")
        _ = git(clone, ["init", "-q"]); _ = git(clone, ["add", "-A"]); _ = git(clone, ["commit", "-q", "-m", "안쪽"])
        if let point { toolbox.restoreCheckpoint(id: first.id, point: point, roots: [folder], undoName: "undo-test") { undo = $0; _ = $1; over = true } }
        wait(5, until: { over })
        check("무시 목록 파일은 그대로", undo != nil && text("conf.env") == "새 비밀 값" && text("out/run.log") == "기록" && text("a.txt") != "바뀜")
        check("안쪽에 받은 레포는 그대로", text("clone/keep.txt") == "받은 것" && FileManager.default.fileExists(atPath: clone.appendingPathComponent(".git").path))
        check("작업 폴더의 훅이 안 돎", !FileManager.default.fileExists(atPath: hookMark))
        // 이름의 대소문자만 바뀐 파일도 돌아오고, 폴더가 링크로 바뀌어도 찍힘.
        put("Foo.md", "큰 이름"); put("dir/x.md", "안쪽"); _ = git(folder, ["add", "Foo.md", "dir"]); _ = git(folder, ["-c", "core.hooksPath=/dev/null", "commit", "-qm", "이름"])
        point = nil; toolbox.checkpoint(id: first.id, line: 901, roots: [folder]) { point = $0 }
        wait(5, until: { point != nil })
        _ = git(folder, ["-c", "core.hooksPath=/dev/null", "mv", "Foo.md", "foo.md"])
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("dir"))
        try? FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("dir").path, withDestinationPath: store.homeURL.path)
        over = false; undo = nil
        if let point { toolbox.restoreCheckpoint(id: first.id, point: point, roots: [folder], undoName: "undo-name") { undo = $0; _ = $1; over = true } }
        wait(5, until: { over })
        let there = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        check("대소문자만 바뀐 이름", undo != nil && there.contains("Foo.md") && text("Foo.md") == "큰 이름")
        check("링크로 바뀐 폴더", text("dir/x.md") == "안쪽" && !FileManager.default.fileExists(atPath: store.homeURL.appendingPathComponent("x.md").path))
        // 작업 폴더가 생기기 전의 말: 시작 커밋이 오래됐어도 처음 모습으로 되돌림.
        var early: (files: [String], known: Bool)?
        toolbox.checkpointChanges(id: first.id, point: AssistantCheckpoint(line: 0, at: started, folders: []), roots: [folder]) { early = ($0, $1) }
        wait(5, until: { early != nil })
        check("작업 폴더가 생기기 전 말", early?.known == true && early?.files.contains("app/a.txt") == true)
        for name in [".githooks", "conf.env", "out", "inner", "clone", ".gitignore"] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }

        // 작업 방식: 계획 먼저는 고치지 않고, 단추를 누르면 고침.
        wait(0.3); setMode("plan")
        let still = text("a.txt")
        startTurn(conversationId: first.id, text: "계획 세워 줘", items: [])
        args = finish()
        check("계획 먼저", args.contains("--permission-mode\nplan") && args.contains("계획을 답으로 써") && text("a.txt") == still)
        see("계획대로 하기 단추", "!!document.querySelector('[data-plan]')", "true")
        _ = js("(document.querySelector('[data-plan]').click(),1)"); wait(4, until: { !runs.isEmpty })
        args = finish()
        check("계획대로 하면 고침", args.contains("acceptEdits") && args.contains("이 계획대로") && assistantModeWrites(mode(current)) && text("a.txt") != still)

        // 엔진 바꾸기: 대화 글을 넘기고 작업 폴더는 그대로.
        apply(engine: .codex, model: nil, effort: nil)
        check("엔진이 바뀜", current?.engine == .codex && current?.engineSessionId == nil)
        startTurn(conversationId: first.id, text: "이어서 부탁해", items: [])
        args = finish()
        check("바꾼 엔진에 앞 대화가 감", args.contains("exec") && args.contains("계획 세워 줘") && args.contains("이어서 부탁해") && !args.contains("고치지 마. 고칠 일이"))
        AssistantSettings.defaultEngine = .claude

        // Orca, VS Code 에서 가져온 기능.
        _ = js("(R.key({n:'closeAll'}),1)"); wait(0.3)
        func clickDialog() {
            see("확인 창", "!document.getElementById('dlg').hidden", "true"); wait(0.8)
            _ = js("(document.querySelector('#dlg .bt button').click(),1)")
        }
        // 바꾸기: 찾은 글을 작업 폴더 안에서 바꿈.
        put("r.txt", "고양이 한 마리\n고양이 두 마리\n")
        callPage("tool", "find"); wait(0.3)
        _ = js("(()=>{document.getElementById('fqi').value='고양이';document.getElementById('fq').requestSubmit();return 1})()")
        see("찾은 곳", "document.querySelectorAll('#sbody .fhit').length>=2", "true")
        _ = js("(()=>{const i=document.getElementById('fri');i.value='강아지';i.oninput();document.getElementById('frep').requestSubmit();return 1})()")
        clickDialog()
        wait(5, until: { text("r.txt") == "강아지 한 마리\n강아지 두 마리\n" })
        check("모두 바꾸기", text("r.txt") == "강아지 한 마리\n강아지 두 마리\n")
        see("바꾼 알림", "(document.querySelector('#sbody .fnote')||{textContent:''}).textContent", "파일 1개를 바꿨어요")

        // 기호로 가기.
        put("sym.ts", "export function alpha(){}\nclass Beta {\n  gamma(x) {\n  }\n}\nconst delta = (a) => a\n")
        callPage("openSide", folder.appendingPathComponent("sym.ts").path)
        see("기호 파일 열림", "!!document.querySelector('#pbody .ped textarea')", "true")
        _ = js("(R.key({n:'symbols'}),1)")
        see("기호 목록", "[...document.querySelectorAll('#pall button span')].map(x=>x.firstChild.textContent).join()", "alpha,Beta,gamma,delta")
        _ = js("(document.querySelectorAll('#pall button')[2].click(),1)")
        see("기호를 고르면 닫힘", "document.getElementById('pal').hidden", "true")

        // 덩어리 담기: 떨어진 두 곳을 고친 파일에서 하나만 담아 커밋.
        put("h.txt", (1...30).map { "줄 \($0)" }.joined(separator: "\n") + "\n")
        _ = git(folder, ["add", "h.txt"]); _ = git(folder, ["commit", "-q", "-m", "덩어리 시험"])
        put("h.txt", (1...30).map { $0 == 2 ? "둘째 고침" : $0 == 28 ? "스물여덟 고침" : "줄 \($0)" }.joined(separator: "\n") + "\n")
        _ = git(folder, ["reset", "-q"])
        callPage("openSide", folder.appendingPathComponent("h.txt").path)
        see("덩어리 단추", "!!document.querySelector('[data-pv=stage]')", "true")
        _ = js("(document.querySelector('[data-pv=stage]').click(),1)")
        see("덩어리 둘", "document.querySelectorAll('#pbody [data-hk^=s]').length", "2")
        _ = js("(document.querySelector('#pbody [data-hk^=s]').click(),1)")
        see("하나 담음", "document.querySelectorAll('#pbody [data-hk^=s]').length+','+document.querySelectorAll('#pbody [data-hk^=u]').length", "1,1")
        check("담은 것만 스테이징", git(folder, ["diff", "--cached"]).contains("둘째 고침") && !git(folder, ["diff", "--cached"]).contains("스물여덟"))
        callPage("tool", "git")
        see("담은 것만 커밋 단추", "document.querySelectorAll('#sbody [data-gcs]').length", "1")
        _ = js("(()=>{const x=document.querySelector('#sbody [data-gm]');x.value='덩어리 하나';x.oninput();document.querySelector('#sbody [data-gcs]').click();return 1})()")
        wait(6, until: { git(folder, ["log", "-1", "--format=%s"]).contains("덩어리 하나") })
        check("담은 것만 커밋", git(folder, ["show", "HEAD"]).contains("둘째 고침") && !git(folder, ["show", "HEAD"]).contains("스물여덟") && git(folder, ["diff"]).contains("스물여덟"))

        // 파일 기록.
        callPage("openSide", "retto:hist:" + folder.appendingPathComponent("h.txt").path)
        see("기록 목록", "[...document.querySelectorAll('#pbody .hrow span')].map(x=>x.textContent).join()", "덩어리 하나,덩어리 시험")
        _ = js("(document.querySelector('#pbody .hrow').click(),1)")
        see("커밋에서 바뀐 점", "[...document.querySelectorAll('#pbody .hdiff .new span')].map(x=>x.textContent).join()", "+둘째 고침")
        callPage("openSide", "retto:hist:" + store.root.appendingPathComponent("args.txt").path)
        see("레포 밖 파일은 기록 없음", "!!document.querySelector('#pbody .tnote.bad')", "true")

        // 열린 포트와 문제 목록(터미널 위).
        callPage("tool", "term"); wait(0.5)
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = ["-m", "http.server", "38127", "--bind", "127.0.0.1"]
        server.currentDirectoryURL = folder
        server.standardOutput = FileHandle.nullDevice; server.standardError = FileHandle.nullDevice
        try? server.run()
        var portSeen = false
        let portEnd = Date().addingTimeInterval(8)
        while !portSeen, Date() < portEnd { receiveExtra("ports", [:]); wait(0.8); portSeen = js("!!document.querySelector('[data-port=\"38127\"]')") == "true" }
        check("열린 포트", portSeen)
        server.terminate()
        receiveExtra("problems", ["k": toolKey, "t": "\u{1B}[1ma.txt:2:3: error: 이상해요\u{1B}[0m\nsym.ts(1,5): warning TS1: 조심\n"])
        see("문제 단추", "(document.querySelector('[data-tpo]')||{textContent:''}).textContent", "오류 1개, 경고 1개")
        _ = js("(document.querySelector('[data-tpo]').click(),1)")
        see("문제 목록", "document.querySelectorAll('[data-pq]').length", "2")
        _ = js("(document.querySelector('[data-pq]').click(),1)")
        see("문제를 누르면 파일이 열림", "R.where().on", folder.appendingPathComponent("a.txt").path)

        // 카톡: 가짜 카톡으로 목록, 방, 보내기, 실패를 봄.
        // 시험 창은 화면에 없어 "안 보임"으로 나옴. 보는 중에만 새로 읽는 동작까지 시험하려고 보이는 것으로 둠.
        _ = js("(Object.defineProperty(document,'visibilityState',{configurable:true,get:()=>'visible'}),1)")
        // 처음 불러오다 잠깐 실패하면 오류 대신 스피너. 곧 저절로 다시 읽음.
        (kakaoSource as? KakaoFake)?.problem = .list
        callPage("tool", "kakao"); wait(0.8)
        let trouble = "document.getElementById('kkl').textContent.includes('보여 줄 수 없어요')"
        check("카톡 처음에는 스피너", js("!!document.querySelector('.kkspin .kkbr')&&!\(trouble)") == "true")
        check("카톡 탭에는 × 없음", js("!!document.querySelector('.ptab.on [data-tab]')&&!document.querySelector('.ptab.on [data-tx]')") == "true")
        wait(8, until: { js("R.kkLook().KK.since>0") == "true" })
        _ = js("(R.kkLook().KK.since=Date.now()-21000,1)")
        wait(12, until: { js(trouble) == "true" })
        check("카톡 오래 안 되면 오류", js(trouble) == "true")
        _ = js("(document.querySelector('[data-kk=again]').click(),1)"); wait(0.4)
        check("카톡 다시 읽기는 스피너부터", js("!!document.querySelector('.kkspin')&&!\(trouble)") == "true")
        (kakaoSource as? KakaoFake)?.problem = nil
        wait(8, until: { js("document.querySelectorAll('[data-kkr]').length") == "4" })
        see("카톡 방 목록", "document.querySelectorAll('[data-kkr]').length", "4")
        // 탭 줄: 목록에서는 쪽지 보기, 방에서는 뒤로 가기와 이름, 다른 탭을 보는 동안은 "카톡".
        see("카톡 탭 자리 목록", "document.querySelector('.kktab').textContent+document.querySelector('.kkout').hidden+document.querySelectorAll('.kktab [data-kk=back]').length", "~/마을 $ 쪽지 보기true0")
        // 20초는 이어서 못 읽을 때만 셈.
        check("카톡 꺼졌다 켜지면 다시 스피너부터", js("(()=>{const{KK,kkAsk,kkRows}=R.kkLook();R.kakaoInfo({op:'rooms',ask:KK.ask,err:'off',why:'꺼짐'});const off=!!KK.err&&KK.since===0;R.kakaoInfo({op:'rooms',ask:KK.ask,err:'list',why:'켜지는 중'});return off&&!KK.err})()") == "true")
        check("카톡 떠나 있던 시간은 뺌", js("(()=>{const{KK,kkAsk,kkRows}=R.kkLook();KK.since=KK.tried=Date.now()-300000;KK.pend=0;kkAsk(true);return Date.now()-KK.since<2000})()") == "true")
        check("카톡 한 번 읽히면 새로 셈", js("(()=>{const{KK,kkAsk,kkRows}=R.kkLook();KK.since=Date.now()-15000;R.kakaoInfo({op:'same',ask:KK.ask});return KK.since===0})()") == "true")
        check("카톡 5초 넘으면 문구", js("(()=>{const{KK,kkAsk,kkRows}=R.kkLook();const r=KK.rooms,s=KK.since;KK.rooms=null;KK.since=Date.now()-6000;const a=kkRows().includes('카톡 창을 여는 중');KK.rooms=r;KK.since=s;return a})()") == "true")
        // 얼굴 폴더가 있으면 그림, 없으면 첫 글자.
        see("카톡 방 얼굴", "[...document.querySelectorAll('.kkp')].filter(x=>x.textContent||getComputedStyle(x).backgroundImage.startsWith('url')).length", "4")
        _ = js("(document.querySelector('[data-kkr]').click(),1)")
        see("카톡 탭 자리 방", "document.querySelector('.kktab').textContent+document.querySelector('.kkout').hidden+document.querySelectorAll('.kktab [data-kk=back]').length", "주말 등산 모임5명false1")
        // 파일 탭과 함께 열어도 뒤로 가기가 보이고 눌림.
        callPage("openSide", folder.appendingPathComponent("a.txt").path); wait(0.4); callPage("openSide", folder.appendingPathComponent("h.txt").path); wait(0.4)
        check("카톡 다른 탭을 보면 이름은 카톡", js("[...document.querySelectorAll('.ptab [data-tab]')].filter(x=>x.textContent==='카톡').length") == "1")
        _ = js("([...document.querySelectorAll('.ptab [data-tab]')].find(x=>x.textContent==='카톡').click(),1)"); wait(0.8)
        see("카톡 탭이 여럿이어도 뒤로 가기", "(()=>{const b=document.querySelector('.kktab [data-kk=back]');if(!b)return 'x';const r=b.getBoundingClientRect(),e=document.elementFromPoint(r.left+r.width/2,r.top+r.height/2);return !!e&&e===b&&r.width>=30})()", "true")
        // 이름이 짧은 방을 목록에서 바로 눌러도.
        _ = js("(document.querySelector('.kktab [data-kk=back]').click(),1)"); wait(0.4)
        _ = js("(document.querySelectorAll('[data-kkr]')[1].click(),1)"); wait(0.5)
        see("카톡 짧은 이름도 뒤로 가기", "(()=>{const b=document.querySelector('.kktab [data-kk=back]');if(!b)return 'x';const r=b.getBoundingClientRect(),e=document.elementFromPoint(r.left+r.width/2,r.top+r.height/2);return !!e&&e===b&&r.width>=30})()", "true")
        _ = js("(document.querySelector('.kktab [data-kk=back]').click(),1)"); wait(0.4)
        _ = js("(document.querySelector('[data-kkr]').click(),1)"); wait(0.5)
        see("카톡 방 열기", "document.querySelectorAll('.kkb').length+','+document.querySelectorAll('.kkw').length", "5,3")
        see("카톡 보내기 단추는 빈 글이면 꺼짐", "document.querySelector('#kkf [type=submit]').disabled", "true")
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='<b>안녕</b>\\n둘째 줄';t.oninput();document.getElementById('kkf').requestSubmit();return 1})()")
        see("카톡 보낸 글", "(()=>{const l=document.querySelectorAll('.kkb.me p');return l[l.length-1].textContent})()", "<b>안녕</b>\n둘째 줄")
        see("카톡 보낸 뒤 입력칸 비움", "document.getElementById('kkt').value+'.'", ".")
        _ = js("(()=>{const t=document.getElementById('kkt'),f=document.getElementById('kkf');for(const x of ['하나','둘','셋']){t.value=x;t.oninput();f.requestSubmit()}return 1})()")
        see("카톡 잇달아 보내면 차례로", "[...document.querySelectorAll('.kkb.me:not(.wait) p')].slice(-3).map(x=>x.textContent).join()+document.querySelectorAll('.kkb.wait').length", "하나,둘,셋0")
        // 안 보이는 시험 창에서는 맥이 화면 타이머를 늦춰서, 새로 읽기를 직접 부름.
        func ticks(_ seconds: TimeInterval, until done: () -> Bool) {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { _ = js("(R.kkTick(),1)"); wait(0.4, until: done) }
        }
        // 사진, 파일: 고른 것을 빼고, 파일 다음에 글이 이어서 나가고, 받은 것을 보여 줌.
        let fake = kakaoSource as? KakaoFake
        let photo = store.root.appendingPathComponent("시험 사진.png"), paper = store.root.appendingPathComponent("시험 문서.txt")
        try? NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:])?.write(to: photo)
        try? Data("글".utf8).write(to: paper)
        let roomKey = "r:주말 등산 모임\n5"
        kakao.pick([photo, paper, store.root], room: roomKey)
        see("카톡 보낼 파일", "document.querySelectorAll('.kkc span').length+','+document.querySelector('#kkf [type=submit]').textContent", "2,2개 보내기")
        see("카톡 폴더는 뺌", "document.querySelector('.kkn span').textContent.includes('폴더')", "true")
        _ = js("(document.querySelectorAll('[data-kkx]')[1].click(),1)")
        see("카톡 파일 빼기", "document.querySelectorAll('.kkc span').length", "1")
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='사진 다음 글';t.oninput();document.getElementById('kkf').requestSubmit();return 1})()")
        see("카톡 파일 뒤에 글", "[...document.querySelectorAll('.kkb.me')].slice(-2).map(x=>x.querySelector('.kkg')?'사진':x.querySelector('p').textContent).join()", "사진,사진 다음 글")
        check("카톡 보낸 파일", fake?.sentFiles == ["시험 사진.png"])
        see("카톡 보낸 뒤 고른 파일 비움", "document.querySelectorAll('.kkc').length+document.getElementById('kkt').value", "0")
        // 카톡에 넘어간 뒤 실패하면 다시 눌러도 두 번 안 가게 목록에서 빠지고, 그사이 고른 것은 남음.
        kakao.pick([photo], room: roomKey)
        fake?.problem = .upload
        _ = js("(document.getElementById('kkf').requestSubmit(),1)")
        kakao.pick([paper], room: roomKey)
        see("카톡 올리기 실패 뒤 목록", "[...document.querySelectorAll('.kkc b')].map(x=>x.textContent).join()+!!document.querySelector('.kkn')", "시험 문서.txttrue")
        fake?.problem = nil
        kakao.pick([photo], room: "r:다른 방\n0"); wait(0.2)
        see("카톡 다른 방에 고른 파일은 안 섞임", "document.querySelectorAll('.kkc span').length", "1")
        _ = js("(document.querySelector('[data-kkx]').click(),1)")
        ticks(12) { js("!!document.querySelector('.kkb:not(.me) [data-kkm=save]')") == "true" }
        let inbox = store.root.appendingPathComponent("inbox")
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        kakao.downloads = inbox
        _ = js("(document.querySelector('.kkb:not(.me) [data-kkm=save]').click(),1)")
        see("카톡 받는 중", "document.querySelector('.kkb:not(.me) [data-kkm=save]').textContent", "받는 중")
        wait(2, until: { fake?.saved.isEmpty == false })
        try? FileManager.default.copyItem(at: photo, to: inbox.appendingPathComponent("KakaoTalk_Photo_2026.png"))
        see("카톡 받은 사진", "document.querySelector('.kkb:not(.me) .kkg img').src.startsWith('data:image/jpeg')", "true")
        // 받은 뒤 지운 사진은 그 자리에 까닭과 다시 받기, 카톡에서 열기가 나옴.
        try? FileManager.default.removeItem(at: inbox.appendingPathComponent("KakaoTalk_Photo_2026.png"))
        _ = js("(document.querySelector('.kkb:not(.me) [data-kkm=look]').click(),1)")
        see("카톡 지운 사진", "[...document.querySelectorAll('.kkb:not(.me) .kkg [role=alert],.kkb:not(.me) .kkg button')].map(x=>x.textContent).join('|')", "받은 파일을 찾지 못했어요. 지웠거나 옮겼으면 다시 받을 수 있어요.|다시 받기|카톡에서 열기")
        // 카톡이 이미 받아 둔 사진은 가리키는 파일을 찾아 그 자리에 보여 줌.
        fake?.found = [photo]
        _ = js("(document.querySelector('.kkb:not(.me) [data-kkm=save]').click(),1)")
        see("카톡 전에 받은 사진", "document.querySelector('.kkb:not(.me) .kkg img').src.startsWith('data:image/jpeg')+','+!!document.querySelector('.kkb:not(.me) [role=alert]')", "true,false")
        fake?.found = []
        _ = js("(document.querySelector('.kkout').click(),1)")
        wait(2, until: { fake?.shown == true })
        check("카톡에서 열기", fake?.shown == true)
        // 카톡에서 연 뒤에도, 한 번 끊긴 뒤에도 새 글이 저절로 보임.
        fake?.log.append(KakaoMessage(kind: .text, who: "바다", text: "열어 둔 채 온 글", time: "오후 2:30"))
        ticks(3) { js("document.querySelector('.kkm').textContent.includes('열어 둔 채 온 글')") == "true" }
        see("카톡 연 뒤 새 글", "document.querySelector('.kkm').textContent.includes('열어 둔 채 온 글')", "true")
        fake?.problem = .room
        ticks(1.5) { false }
        fake?.log.append(KakaoMessage(kind: .text, who: "바다", text: "끊긴 뒤 온 글", time: "오후 2:31"))
        fake?.problem = nil
        ticks(15) { js("document.querySelector('.kkm').textContent.includes('끊긴 뒤 온 글')") == "true" }
        see("카톡 끊긴 뒤 새 글", "document.querySelector('.kkm').textContent.includes('끊긴 뒤 온 글')+','+!!document.querySelector('.kkn')", "true,false")
        _ = js("(document.querySelector('[data-kk=back]').click(),1)")
        see("카톡 넘긴 뒤 목록", "document.querySelectorAll('[data-kkr]').length", "4")
        _ = js("(document.querySelector('[data-kkr]').click(),1)")
        _ = js("(document.querySelector('[data-kk=back]').click(),1)")
        see("카톡 목록 다시", "document.querySelectorAll('[data-kkr]').length", "4")
        fake?.list[0].preview = "목록에 온 새 글"
        ticks(10) { js("document.querySelector('.kkl').textContent.includes('목록에 온 새 글')") == "true" }
        see("카톡 목록이 저절로 바뀜", "document.querySelector('.kkl').textContent.includes('목록에 온 새 글')", "true")
        _ = js("(document.querySelector('[data-kkr]').click(),1)")
        see("카톡 다시 열면 받은 사진이 남음", "!!document.querySelector('.kkb:not(.me) .kkg img')", "true")
        (kakaoSource as? KakaoFake)?.problem = .draft
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='남을 글';t.oninput();document.getElementById('kkf').requestSubmit();return 1})()")
        see("카톡 못 보내면 알림", "!!document.querySelector('.kkn')", "true")
        see("카톡 못 보낸 글은 남음", "document.getElementById('kkt').value", "남을 글")
        // 기다리지 않는 보내기: 누르자마자 입력칸이 비고 이어서 쓸 수 있음. 실패하면 쓰던 글 앞에 돌아옴.
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='먼저 쓴 글';t.oninput();document.getElementById('kkf').requestSubmit();window.kkSeen=[t.value,t.readOnly,!!document.querySelector('.kkb.wait')].join();t.value='이어 쓴 글';t.oninput();return 1})()")
        check("카톡 보내는 중에도 씀", js("window.kkSeen") == ",false,true")
        see("카톡 실패하면 앞에 돌아옴", "document.getElementById('kkt').value+'|'+document.querySelectorAll('.kkb.wait').length", "먼저 쓴 글\n이어 쓴 글|0")
        // 보냈는지 모르는 글은 입력칸에 섞지 않고 따로 보임. 실수로 두 번 보내지 않게.
        (kakaoSource as? KakaoFake)?.problem = .unsure
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='갔을 수도 있는 글';t.oninput();document.getElementById('kkf').requestSubmit();t.value='쓰는 중';t.oninput();return 1})()")
        see("카톡 모르는 글은 따로", "document.getElementById('kkt').value+'|'+[...document.querySelectorAll('.kkb.held p')].map(x=>x.textContent).join()", "쓰는 중|갔을 수도 있는 글")
        _ = js("(document.querySelector('[data-kkh=back]').click(),1)")
        see("카톡 직접 고르면 입력칸으로", "document.getElementById('kkt').value+'|'+document.querySelectorAll('.kkb.held').length", "쓰는 중\n갔을 수도 있는 글|0")
        // 카톡에 못 돌려놓은 글도 잃지 않고 보여 줌.
        (kakaoSource as? KakaoFake)?.problem = nil
        (kakaoSource as? KakaoFake)?.leftover = "카톡에 쓰던 글"
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='보낼 글';t.oninput();document.getElementById('kkf').requestSubmit();return 1})()")
        see("카톡 못 돌려놓은 글", "(document.querySelector('.kkb.held p')||{textContent:''}).textContent", "카톡에 쓰던 글")
        _ = js("(document.querySelector('[data-kkh=drop]').click(),1)")
        see("카톡 따로 둔 글 지우기", "document.querySelectorAll('.kkb.held').length", "0")
        (kakaoSource as? KakaoFake)?.problem = nil
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='가'.repeat(5001);t.oninput();document.getElementById('kkf').requestSubmit();return 1})()")
        see("카톡 너무 긴 글은 알리고 풀림", "document.querySelector('.kkn span').textContent.includes('5,000자')&&!document.getElementById('kkt').readOnly", "true")
        _ = js("(()=>{const t=document.getElementById('kkt');t.focus();t.value='자리 시험';t.oninput();document.getElementById('kkf').requestSubmit();t.blur();document.querySelector('[data-kk=back]').focus();return 1})()")
        see("카톡 자리 시험 보냄", "document.getElementById('kkt').value+'.'", ".")
        see("카톡 보낸 뒤 커서를 가져가지 않음", "document.activeElement.dataset.kk", "back")
        kakao.leave()
        wait(1, until: { (kakaoSource as? KakaoFake)?.opened == nil })
        check("카톡 방 닫힘", (kakaoSource as? KakaoFake)?.opened == nil)
        ticks(12) { (kakaoSource as? KakaoFake)?.opened != nil }
        see("카톡 방이 닫히면 다시 엶", "document.querySelectorAll('.kkb').length>5&&!document.querySelector('.kkn')", "true")
        check("카톡 가짜 방이 다시 열림", (kakaoSource as? KakaoFake)?.opened == "주말 등산 모임")
        _ = js("(document.querySelector('[data-kk=back]').click(),1)")
        see("카톡 목록으로", "document.querySelectorAll('[data-kkr]').length", "4")
        // 보내자마자 목록으로 나가면, 아직 안 넘긴 글은 그 방 입력칸에 남기고 알림. 다른 방에는 섞이지 않음.
        _ = js("(document.querySelector('[data-kkr]').click(),1)"); wait(0.5)
        _ = js("(()=>{const t=document.getElementById('kkt'),f=document.getElementById('kkf');for(const x of ['첫 글','남은 글']){t.value=x;t.oninput();f.requestSubmit()}document.querySelector('[data-kk=back]').click();return 1})()")
        see("카톡 나가면 남은 글을 알림", "(document.querySelector('.kkn span')||{textContent:''}).textContent.includes('안 보낸 글 1개')", "true")
        _ = js("(document.querySelectorAll('[data-kkr]')[1].click(),1)"); see("카톡 다른 방 입력칸은 빔", "document.getElementById('kkt').value+document.querySelectorAll('.kkb.wait').length", "0")
        _ = js("(document.querySelector('[data-kk=back]').click(),1)"); wait(0.3)
        _ = js("(document.querySelector('[data-kkr]').click(),1)"); see("카톡 남은 글은 그 방에", "document.getElementById('kkt').value", "남은 글")
        _ = js("(()=>{const t=document.getElementById('kkt');t.value='';t.oninput();document.querySelector('[data-kk=back]').click();return 1})()")
        see("카톡 다시 목록으로", "document.querySelectorAll('[data-kkr]').length", "4")
        // 읽씹 막기: 방을 연 채 닫았다 다시 열면 목록부터. 방은 다시 열리지 않고, 쓰던 글은 남음.
        for (name, shut) in [("막대 단추", "document.querySelector('#rail [data-tool=kakao]').click()"), ("창 숨김", "R.kakaoInfo({op:'shut'})")] {
            _ = js("(document.querySelector('[data-kkr]').click(),1)"); wait(0.5)
            _ = js("(()=>{const t=document.getElementById('kkt');t.value='쓰던 말';t.oninput();\(shut);return 1})()"); wait(0.5)
            check("카톡 \(name) 뒤 방에서 나옴", (kakaoSource as? KakaoFake)?.opened == nil)
            if name == "막대 단추" { _ = js("(\(shut),1)") }
            see("카톡 \(name) 뒤 다시 열면 목록", "document.querySelectorAll('[data-kkr]').length+'|'+document.querySelectorAll('#kkt').length", "4|0")
            wait(3.5); check("카톡 \(name) 뒤 방이 저절로 안 열림", (kakaoSource as? KakaoFake)?.opened == nil)
            _ = js("(document.querySelector('[data-kkr]').click(),1)"); see("카톡 \(name) 뒤 쓰던 글", "document.getElementById('kkt').value", "쓰던 말")
            _ = js("(()=>{const t=document.getElementById('kkt');t.value='';t.oninput();document.querySelector('[data-kk=back]').click();return 1})()"); wait(0.4)
        }
        // 앞 방에 못 돌려놓은 글은, 그사이 다른 방에서 보내고 있어도 앞 방에 남음.
        (kakaoSource as? KakaoFake)?.leftover = "앞 방에 쓰던 글"
        _ = js("(document.querySelector('[data-kkr]').click(),1)"); wait(0.5)
        _ = js("(()=>{const say=x=>{const t=document.getElementById('kkt');t.value=x;t.oninput();document.getElementById('kkf').requestSubmit()};say('앞 방 글');document.querySelector('[data-kk=back]').click();document.querySelectorAll('[data-kkr]')[1].click();say('뒷 방 글');return 1})()")
        see("카톡 앞 방에 쓰던 글을 알림", "(document.querySelector('.kkn span')||{textContent:''}).textContent.includes('주말 등산 모임')+'|'+document.querySelectorAll('.kkb.held').length", "true|0")
        _ = js("(document.querySelector('[data-kk=back]').click(),1)"); wait(0.3)
        _ = js("(document.querySelector('[data-kkr]').click(),1)"); see("카톡 앞 방에 남음", "(document.querySelector('.kkb.held p')||{textContent:''}).textContent", "앞 방에 쓰던 글")
        _ = js("(document.querySelector('[data-kkh=drop]').click(),document.querySelector('[data-kk=back]').click(),1)"); wait(0.3)
        // 목록 방향키: 찾기 칸에서 내려가고 올라오며, 목록이 바뀌어도 고르던 방을 따라감.
        func press(_ key: String) { _ = js("(document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'\(key)',bubbles:true,cancelable:true})),1)") }
        let picked = "document.activeElement.dataset.kkr||document.activeElement.id"
        _ = js("(document.getElementById('kkq').focus(),1)"); press("ArrowDown")
        see("카톡 방향키 아래", picked, "1")
        (kakaoSource as? KakaoFake)?.list.swapAt(0, 1)
        wait(10, until: { js("document.querySelector('[data-kkr] b').textContent.startsWith('엄마')") == "true" })
        see("카톡 목록이 바뀌어도 고르던 방", picked, "0")
        press("ArrowUp")
        see("카톡 방향키 위", picked, "kkq")
        _ = js("(document.getElementById('kkq').value='없는 방',1)"); press("Enter")
        see("카톡 찾는 중 Enter 는 방을 안 엶", "!!document.getElementById('kkq')", "true")
        _ = js("(document.getElementById('kkq').value='',1)"); press("Enter")
        see("카톡 Enter 로 맨 위 방", "(document.querySelector('.kktab b')||{textContent:''}).textContent.trim()", "엄마")
        _ = js("(document.querySelector('[data-kk=back]').click(),1)")
        see("카톡 다시 목록", "document.querySelectorAll('[data-kkr]').length", "4")
        // 이름이 같은 방 둘: 목록이 바뀌어도 다른 사람 방으로 옮겨가지 않고, 고르던 방이 빠지면 Enter 를 눌러도 안 열림.
        let kakaoList = (kakaoSource as? KakaoFake)?.list ?? []
        func twin(_ text: String) -> KakaoRoom { KakaoRoom(name: "김민수", people: 0, time: "어제", preview: text, unread: 0) }
        func rooms(_ list: [KakaoRoom]) {
            (kakaoSource as? KakaoFake)?.list = list
            wait(14, until: { js("[...document.querySelectorAll('[data-kkr] span')].map(x=>x.textContent).join()") == list.map(\.preview).joined(separator: ",") })
        }
        rooms([twin("첫째"), kakaoList[1], twin("둘째")])
        _ = js("(document.querySelectorAll('[data-kkr]')[2].focus(),1)")
        rooms([kakaoList[0], twin("첫째"), kakaoList[1], twin("둘째")])
        see("카톡 이름이 같은 방을 구분함", picked, "3")
        rooms([kakaoList[0], twin("첫째"), kakaoList[1]])
        see("카톡 고르던 방이 빠지면 안 고름", picked, "kkl")
        press("Enter")
        see("카톡 빠진 뒤 Enter 는 방을 안 엶", "!!document.getElementById('kkq')", "true")
        rooms(kakaoList)

        // 예약 실행: 지금 대화에 넣고, 때가 되면 보냄.
        callPage("openSide", "retto:sched")
        see("예약 화면", "!!document.getElementById('schf')", "true")
        _ = js("(()=>{document.getElementById('scht').value='예약한 말';document.getElementById('schc').value='00:00';document.getElementById('schf').requestSubmit();return 1})()")
        see("예약 목록", "document.querySelectorAll('#pbody .schi').length", "1")
        var plan = scheduleStore.load() ?? []
        check("지난 시각이면 오늘은 건너뜀", plan.count == 1 && plan[0].lastRun != nil && !plan[0].isDue(now: Date()))
        let soon = Date().addingTimeInterval(-60)
        if !plan.isEmpty {
            plan[0].hour = Calendar.current.component(.hour, from: soon); plan[0].minute = Calendar.current.component(.minute, from: soon); plan[0].lastRun = nil
            scheduleStore.save(plan)
        }
        runDueSchedules()
        args = finish()
        check("예약한 말을 보냄", args.contains("예약한 말"))
        check("한 번만 보냄", scheduleStore.load()?.first?.isDue(now: Date()) == false)
        _ = js("(document.querySelector('#pbody [data-sch^=d]').click(),1)")
        clickDialog()
        see("예약 지움", "document.querySelectorAll('#pbody .schi').length", "0")

        // 왼쪽 레포 막대: 누르면 그 레포만, 한 번 더 누르면 동물 고르기, 답하는 중이면 고리가 돎.
        let faceFolder = store.root.appendingPathComponent("faces")
        try? FileManager.default.createDirectory(at: faceFolder, withIntermediateDirectories: true)
        for name in ["bear", "cat"] {
            try? "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 8 8'><circle cx='4' cy='4' r='4'/></svg>".write(to: faceFolder.appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8)
        }
        repoFaces = AssistantRepoFaces(folder: faceFolder, defaults: nil)
        pushList()
        let tile = "document.querySelector('#rrl [data-r=app]')"
        see("막대에 레포와 얼굴", "!!\(tile)&&!!\(tile).querySelector('img')", "true")
        _ = js("(\(tile).click(),1)"); wait(3, until: { self.listScope == "app" })
        check("막대로 레포 고르기", listScope == "app")
        see("고른 표시", "\(tile).classList.contains('on')", "true")
        see("고른 레포의 대화가 보임", "!!document.querySelector('#list [data-id=\"\(first.id)\"]')&&!document.querySelector('#list [data-g=app]')", "true")
        _ = js("(\(tile).click(),1)")
        see("한 번 더 누르면 동물 고르기", "document.querySelectorAll('#rpick:not([hidden]) .rface').length", "2")
        let nextFace = repoFaces.faces(for: ["app"])["app"] == "cat" ? "bear" : "cat"
        _ = js("(document.querySelector('#rpick [data-face=\(nextFace)]').click(),1)")
        wait(3, until: { self.repoFaces.faces(for: ["app"])["app"] == nextFace })
        check("동물 바꾸기", repoFaces.faces(for: ["app"])["app"] == nextFace && js("document.getElementById('rpick').hidden") == "true")
        // 우클릭으로 열어도 Esc 는 고르는 창만 닫음. 찾기를 열면 고르는 창이 비켜 줌.
        window.makeFirstResponder(input)
        _ = js("(\(tile).dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true})),1)")
        wait(3, until: { self.window.firstResponder !== self.input })
        check("고르는 창이 글쇠를 받음", window.firstResponder !== input)
        _ = js("(document.getElementById('mfind').click(),1)")
        see("다른 칸으로 가면 닫힘", "document.getElementById('rpick').hidden&&!document.getElementById('pal').hidden", "true")
        _ = js("(document.body.dispatchEvent(new MouseEvent('mousedown',{bubbles:true})),1)")
        // 이름을 바꾸는 중에 온 그림도 잃지 않음.
        _ = js("(document.querySelector('#list .rowb').dispatchEvent(new MouseEvent('dblclick',{bubbles:true})),1)")
        repoFaces.reset(); _ = js("(R.list({items:[],cur:null,rail:{names:['x'],map:{x:'new'},art:{new:'data:,'}}}),1)")
        pushList(); wait(0.2)
        _ = js("(document.querySelector('.nmin')&&document.querySelector('.nmin').dispatchEvent(new Event('blur')),1)")
        _ = js("(R.list({items:[],cur:null,rail:{names:['x'],map:{x:'new'},art:{}}}),1)")
        see("이름 바꾸는 중에 온 그림", "!!document.querySelector('#rrl [data-r=x] img')", "true")
        pushList()
        runs[first.id] = AssistantActiveRun(); pushList()
        see("답하는 중이면 고리", "\(tile).classList.contains('run')&&getComputedStyle(\(tile),':before').animationName", "rkspin")
        // 동물에 올리면 레포 이름과 브랜치별 대화 묶음. 누르면 그 대화로 감.
        let hoverTile = "(\(tile).dispatchEvent(new MouseEvent('mouseover',{bubbles:true})),1)"
        _ = js(hoverTile); wait(0.6)
        check("누른 직후에는 카드가 안 뜸", js("document.getElementById('rhov').hidden") == "true")
        _ = js("(document.body.dispatchEvent(new MouseEvent('mouseover',{bubbles:true})),1)"); _ = js(hoverTile)
        see("올리면 레포 이름과 브랜치 묶음", "(()=>{const h=document.getElementById('rhov');return !h.hidden&&h.querySelector('h2').textContent==='app'&&h.querySelectorAll('.rhg .rhr').length>0&&!!h.querySelector('.rhb')})()", "true")
        _ = js("(document.querySelector('#rhov [data-hid=\"\(first.id)\"]').click(),1)"); wait(3, until: { self.current?.id == first.id })
        check("묶음에서 대화 열기", current?.id == first.id && js("document.getElementById('rhov').hidden") == "true")
        // 목록을 다른 레포로 좁혀 둔 채 카드에서 고르면 전체로 돌아가 그 대화가 보임.
        showEmpty(); applyScope(""); wait(0.3)
        _ = js("(document.body.dispatchEvent(new MouseEvent('mouseover',{bubbles:true})),1)"); _ = js(hoverTile)
        see("좁힌 채로도 카드", "!document.getElementById('rhov').hidden", "true")
        _ = js("(document.querySelector('#rhov [data-hid=\"\(first.id)\"]').click(),1)"); wait(3, until: { self.current?.id == first.id })
        check("다른 레포 대화를 고르면 전체로", current?.id == first.id && listScope == nil)
        // 레포만 고르고 작업 폴더가 아직 없는 대화도 같음. 같은 레포로 좁혀 두었으면 그대로.
        if let index = conversations.firstIndex(where: { $0.id != first.id && store.worktrees($0).isEmpty }) {
            let bare = conversations[index]
            for (scope, after) in [("", nil), ("app", "app")] as [(String, String?)] {
                showEmpty(); applyScope(scope)
                guard let at = conversations.firstIndex(where: { $0.id == bare.id }) else { check("작업 폴더 없는 대화가 남아 있음", false); break }
                conversations[at].repoPath = "/없는폴더/app"
                receive(["a": "select", "id": bare.id, "all": true])
                check("작업 폴더 없는 대화를 고르면 범위 \(scope)", current?.id == bare.id && listScope == after)
            }
            if let at = conversations.firstIndex(where: { $0.id == bare.id }) { conversations[at] = bare }
            applyScope(nil); select(first)
        } else { check("작업 폴더 없는 대화가 있음", false) }
        runs[first.id] = nil; pushList()
        see("끝나면 멈춤", "\(tile).classList.contains('run')", "false")
        _ = js("(document.querySelector('#rrl [data-rall]').click(),1)"); wait(3, until: { self.listScope == nil })
        check("전체로 돌아가기", listScope == nil)

        // 작업 모아보기: 웹 화면과 입력칸을 덮고, 앱으로 골라 보고, 가기를 누르면 그 작업을 엶. ⌘W 는 목록만 닫음.
        taskDeck = AssistantTaskDeck(defaults: nil)
        repoFaces = AssistantRepoFaces(defaults: nil)
        taskShelf = AssistantTaskShelf(defaults: nil)
        var went = ""
        onOpenTask = { went = $0 }
        // 앞 검사(되돌리기 취소)에서 지워진 파일을 다시 만듦.
        try? "<!doctype html><title>가게</title>".write(toFile: page, atomically: true, encoding: .utf8)
        callPage("openSide", page); wait(3, until: { !browser.host.isHidden })
        check("모아보기 전 웹 화면이 보임", !browser.host.isHidden)
        updateTasks(previewAssistantTasks()); wait(0.2)
        // 오른쪽 막대의 문(터미널 아래, 카톡 위)에 확인해 볼 것의 수만 보임. 왼쪽에는 문이 없음.
        let checks = tasks.filter { [.ask, .fail, .slack, .done].contains($0.kind) }
        see("막대 문 숫자", "document.querySelector('#rail .lpdoor em').textContent", "\(checks.count)")
        see("문은 터미널과 카톡 사이", "(()=>{const b=[...document.querySelectorAll('#rail>button')].map(x=>x.dataset.tool||(x.classList.contains('lpdoor')?'door':''));return b.join(',')})()", "files,find,git,term,door,kakao")
        see("왼쪽에는 문이 없음", "!!document.querySelector('.side .lpdoor')", "false")
        updateTasks(tasks.filter { $0.kind == .idle || $0.kind == .run }); wait(0.2)
        see("작업 중과 쉬는 중만 있으면 숫자 없음", "!!document.querySelector('.lpdoor em')", "false")
        updateTasks(previewAssistantTasks()); wait(0.2)
        let tabCount = js("R.where().tabs.length")
        _ = js("(document.querySelector('.lpdoor').click(),1)"); wait(2, until: { tasksOpen && browser.host.isHidden })
        check("모아보기가 웹 화면과 입력칸을 덮음", tasksOpen && browser.host.isHidden && dock.isHidden)
        see("확인해 볼 것이 맨 위 한 칸", "(()=>{const h=document.querySelector('.songs h4'),r=[];for(let e=h.nextElementSibling;e&&e.matches('.song');e=e.nextElementSibling)r.push(e.querySelector('[data-job]').dataset.job);return h.textContent+' '+r.join(',')})()", "확인해 볼 것\(checks.count) " + checks.map(\.id).joined(separator: ","))
        see("줄마다 상태 이름표", "[...document.querySelectorAll('.lproom .song .st .lptag')].map(x=>x.textContent).join(',')", "답 필요,답 필요,실패,새 메시지,새로 끝남")
        see("쉬는 중은 접혀 있음", "document.querySelectorAll('.lproom .song').length+' '+document.querySelector('[data-rest]').parentNode.textContent", "\(tasks.filter { $0.kind != .idle }.count) 쉬는 중\(tasks.filter { $0.kind == .idle }.count)펼치기")
        _ = js("(document.querySelector('[data-rest]').click(),1)")
        see("물음으로 끝난 작업에 표시", "document.querySelector('[data-job=\"\(tasks.first { $0.asks }?.id ?? "")\"] .lptag').textContent", "물음으로 끝남")
        see("종료됨은 접혀 있음", "document.querySelectorAll('.lproom .song').length", String(tasks.filter { !taskShelf.canSweep($0) }.count))
        _ = js("(document.querySelector('[data-ended]').click(),1)")
        see("작업마다 한 줄", "document.querySelectorAll('.lproom .song').length", String(tasks.count))
        _ = js("(document.querySelector('.lpapps [data-app=Orca]').click(),1)")
        see("앱으로 골라 보기", "document.querySelectorAll('.lproom .song').length", String(tasks.filter { $0.app == "Orca" }.count))
        _ = js("(document.querySelector('.lproom .lpgo').click(),1)"); wait(1, until: { went != "" })
        check("가기가 그 작업을 엶", tasks.first { $0.app == "Orca" }?.id == went)
        // 정리함: 사흘 넘게 조용한 것만 한 번에. 답을 기다렸던 것과 고정한 것은 남음.
        _ = js("(document.querySelector('.lpapps [data-app=\"\"]').click(),1)")
        let quiet = tasks.filter { taskShelf.canSweep($0) }, asked = tasks.first { $0.asks }
        check("정리할 예시가 있음", quiet.count == 3 && asked != nil)
        _ = js("(document.querySelector('.lproom [data-pinj=\"\(quiet[0].id)\"]').click(),1)")
        see("고정하면 종료됨에서 빠짐", "document.querySelector('[data-ended]').parentNode.textContent", "종료됨2접기모두 정리함으로")
        _ = js("(document.querySelector('[data-sweep]').click(),1)")
        see("한 번에 정리", "document.querySelectorAll('.lproom .song').length+' '+document.querySelector('[data-openbox]').textContent", "\(tasks.count - 2) 정리함 2")
        check("답을 기다렸던 것과 고정은 남음", js("!!document.querySelector('[data-job=\"\(asked?.id ?? "")\"]')&&!!document.querySelector('[data-job=\"\(quiet[0].id)\"]')") == "true")
        _ = js("(document.querySelector('[data-undo]').click(),1)")
        see("되돌리기", "document.querySelectorAll('.lproom .song').length+' '+!!document.querySelector('[data-openbox]')", "\(tasks.count) false")
        _ = js("(document.querySelector('[data-sweep]').click(),1)"); wait(0.3)
        _ = js("(document.querySelector('[data-openbox]').click(),1)")
        // 정리함에서 고른 LP 는 닫은 뒤 첫 화면의 "가기"에 남지 않음.
        _ = js("(document.querySelector('.lproom .song').click(),1)")
        see("정리함 보기", "document.querySelector('.lphead h2').textContent+document.querySelectorAll('.lproom .song').length", "정리함2")
        _ = js("(document.querySelector('[data-out]').click(),1)")
        see("하나 꺼내기", "document.querySelectorAll('.lproom .song').length", "1")
        // 정리한 작업이 다시 움직이면 저절로 돌아옴.
        let hidden = tasks.first { taskShelf.isTidied($0) }
        updateTasks(tasks.map { $0.id != hidden?.id ? $0 : AssistantTask(id: $0.id, kind: .run, title: $0.title, place: $0.place, app: $0.app,
                                                                       updatedAtMs: Date().timeIntervalSince1970 * 1000, message: "다시") })
        see("다시 움직이면 돌아옴", "document.querySelector('.lproom').textContent.includes('정리함이 비었어요')", "true")
        _ = js("(document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true})),1)")
        see("정리함에서 Esc 는 목록으로", "document.querySelector('.lphead h2').textContent+R.tasksOpen()", "작업 모아보기true")
        see("고른 LP 는 목록에 있는 것", "[...document.querySelectorAll('.lproom .song.on')].length", "1")

        // 가려진 입력칸의 글은 보내지 않고, Esc 는 창이 아니라 목록만 닫음.
        input.string = "쓰다 만 글"
        let before = store.entries(first).count
        _ = js("(document.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',metaKey:true,bubbles:true,cancelable:true})),1)")
        receive(["a": "cmd", "c": "sendNow"]); wait(0.3)
        check("목록이 열려 있으면 ⌘Enter 로 안 보냄", input.string == "쓰다 만 글" && store.entries(first).count == before && runs.isEmpty)
        _ = js("(window.__go=document.querySelector('.lproom .lpgo'),1)"); pushTasks(); wait(0.2)
        check("바뀐 것이 없으면 단추가 그대로", js("window.__go.isConnected") == "true")
        _ = js("(document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true})),1)"); wait(1, until: { !tasksOpen })
        check("Esc 는 목록만 닫음", !tasksOpen && window.isVisible)
        input.string = ""; inputChanged()
        openTasks(); wait(1, until: { browser.host.isHidden })
        _ = js("(R.key({n:'close'}),1)"); wait(2, until: { !tasksOpen && !browser.host.isHidden })
        check("⌘W 는 목록만 닫음", !tasksOpen && !dock.isHidden && !browser.host.isHidden && js("R.where().tabs.length") == tabCount)
        updateTasks([])

        // 스킬: 문장 끝에서도 목록이 뜨고 쓰던 글은 남음. 이름을 끝까지 치면 엔터가 바로 보내기로 이어짐.
        let was = current
        for engine in AssistantEngine.allCases {
            current?.engine = engine
            let mark = engine == .claude ? "/" : "$"
            skillCache[engine] = ["code-reviewer", "git-master", "code-review", "slack:slack-docs"].map { AssistantSkill(name: $0, summary: "설명") }
            // 한 글자씩 침. 앞서 고른 줄이 남아 다른 스킬이 들어가지 않는지 봄.
            func type(_ before: String, _ word: String) {
                for end in 0...word.count {
                    input.string = before + String(word.prefix(end))
                    input.setSelectedRange(NSRange(location: (input.string as NSString).length, length: 0))
                    updateCompletion()
                }
            }
            check("검사하는 엔진 \(engine)", currentEngine == engine)
            type("이거 커밋해 줘 ", mark + "git")
            check("문장 끝에서 스킬 목록 \(engine)", completion.isVisible && completion.selected?.name == "git-master" && !typedWholeSkill)
            if let skill = completion.selected { insertSkill(skill) }
            check("쓰던 글을 남기고 스킬만 넣음 \(engine)", input.string == "이거 커밋해 줘 \(mark)git-master " && !completion.isVisible)
            type("", mark + "code-review")
            check("다 친 이름 \(engine)", completion.isVisible && typedWholeSkill && completion.selected?.name == "code-review")
            type("문서는 ", mark + "docs")
            check("보통 말에는 목록이 안 뜸 \(engine)", !completion.isVisible)
            type("", "/Users/luxia")
            check("경로에는 목록이 안 뜸 \(engine)", !completion.isVisible)
        }
        current = was
        assistantDefaults.removeObject(forKey: Self.recentSkillsKey)
        input.string = ""; inputChanged()

        // 스킬이 물은 선택지: 하나만 묻고 하나만 고르면 누르는 즉시 답함. 여럿이면 다 골라야 보냄.
        let asking = AssistantActiveRun(), asked1 = store.entries(first).count
        runs[first.id] = asking
        askPermission("q1", tool: "AskUserQuestion", input: #"{"questions":[{"question":"점심?","header":"메뉴","multiSelect":false,"options":[{"label":"김밥"},{"label":"라면"}]}]}"#, summary: "", conversationId: first.id)
        wait(0.8)
        see("질문 카드", "document.querySelectorAll('#col .qst [data-qo]').length+' '+!!document.querySelector('#col [data-ask]')", "2 false")
        _ = js("(document.querySelectorAll('#col .qst [data-qo]')[1].click(),1)"); wait(1, until: { asking.permissions.isEmpty })
        check("고르면 바로 답함", asking.permissions.isEmpty && asking.ask == nil && store.entries(first).last?.text == "점심? 내 답: 라면")
        askPermission("q2", tool: "AskUserQuestion", input: previewAssistantQuestion, summary: "", conversationId: first.id)
        wait(0.8)
        _ = js("(document.querySelector('#col .qst [data-qo]').click(),1)")
        see("다 고르기 전에는 못 보냄", "document.querySelector('#col [data-qsend]').disabled", "true")
        _ = js("(()=>{const x=document.querySelectorAll('#col .qt')[1];x.value='직접 쓴 답';x.dispatchEvent(new Event('input',{bubbles:true}));return 1})()")
        pushChat(); wait(0.2)
        see("다시 그려도 고른 것이 남음", "document.querySelectorAll('#col .qt')[1].value+document.querySelectorAll('#col .qst [aria-pressed=true]').length+document.querySelector('#col [data-qsend]').disabled", "직접 쓴 답1false")
        _ = js("(document.querySelector('#col [data-qsend]').click(),1)"); wait(1, until: { asking.permissions.isEmpty })
        check("여러 질문에 답함", store.entries(first).last?.text.contains("내 답: 직접 쓴 답") == true)
        askPermission("q3", tool: "AskUserQuestion", input: #"{"questions":[{"question":"이름?","options":[]}]}"#, summary: "", conversationId: first.id)
        input.string = "레토"; send()
        check("입력칸에 쓴 말이 답", asking.permissions.isEmpty && store.entries(first).last?.text == "이름? 내 답: 레토" && queue.isEmpty)
        // 다른 말을 쓰던 중에 질문이 뜨면 그 말은 답이 아니라 이어서 보낼 말. 허락 카드에는 답이 통하지 않음.
        input.string = "쓰던 말"
        askPermission("q5", tool: "AskUserQuestion", input: #"{"questions":[{"question":"색?","options":[]}]}"#, summary: "", conversationId: first.id)
        send()
        check("쓰던 말은 답이 아님", asking.permissions.count == 1 && queue.count == 1)
        queue.removeAll()
        // 빈 입력칸에서 ⌘엔터: 대기 중인 말의 맨 위 하나만. 쓰던 글이 있으면 대기 중인 말은 그대로.
        input.string = ""
        check("보낼 것이 없으면 ⌘Enter 그대로", !sendFirstQueued())
        queue = ["첫째", "둘째"].map { QueuedSend(conversationId: first.id, text: $0, items: []) }
        input.string = "쓰던 글"
        check("쓰던 글이 있으면 대기 중인 말은 그대로", !sendFirstQueued() && queue.count == 2)
        input.string = " \n"
        check("빈 입력칸 ⌘Enter 는 맨 위부터", input.onCommandReturn?() == true && queue.filter(\.now).map(\.text) == ["첫째"] && queue.filter { !$0.now }.map(\.text) == ["둘째"])
        queue.removeAll(); asking.stoppedByUser = false; asking.keepQueue = false
        input.string = "파랑"; asking.answersHere = true; sendNow()
        check("지금 보내기도 답", asking.permissions.isEmpty && store.entries(first).last?.text == "색? 내 답: 파랑")
        asking.permissions = [("p1", "Write", #"{"questions":[{"question":"색?","options":[]}]}"#, "")]
        answerQuestion("perm:\(first.id):p1", answers: ["색?": "파랑"])
        check("다른 도구는 답으로 허용되지 않음", asking.permissions.count == 1)
        asking.permissions = []
        askPermission("q4", tool: "AskUserQuestion", input: previewAssistantQuestion, summary: "", conversationId: first.id)
        wait(0.8)
        _ = js("(document.querySelector('#col [data-qskip]').click(),1)"); wait(1, until: { asking.permissions.isEmpty })
        check("건너뛰기", asking.permissions.isEmpty && store.entries(first).last?.text == "질문을 건너뜀" && store.entries(first).count == asked1 + 5)
        runs[first.id] = nil
        pushChat(); updateChrome()

        // 카톡은 창이 넓어도 좁게 열리고, 다른 탭으로 가면 원래 폭.
        let wide = Double(js("document.getElementById('pane').getBoundingClientRect().width")) ?? 0
        callPage("openSide", "retto:kakao"); wait(0.3)
        see("카톡 폭", "Math.abs(document.getElementById('pmain').getBoundingClientRect().width*.75-380)<3", "true")
        _ = js("(document.querySelector('#rail [data-tool=kakao]').click(),1)")
        see("카톡 단추를 다시 누르면 닫힘", "R.where().tabs.includes('retto:kakao')", "false")
        for name in ["files", "find", "git", "term", "kakao"] {
            let press = "(document.querySelector('#rail [data-tool=\(name)]').click(),1)", on = "document.querySelector('#rail [data-tool=\(name)]').classList.contains('on')"
            if js(on) == "true" { _ = js(press); wait(0.1) }
            _ = js(press); see("막대 \(name) 열림", on, "true")
            _ = js(press); see("막대 \(name) 닫힘", on, "false")
        }
        // 새 카톡 수: 있을 때만 숫자가 뜨고, 카톡 탭을 열면 사라짐. 예전부터 안 읽은 681개는 세지 않음.
        let badge = "document.getElementById('kknew').hidden+' '+document.getElementById('kknew').textContent"
        kakaoIcon = 681; checkKakaoNews(seen: true); wait(0.2)
        see("새 카톡 없으면 숫자 없음", "document.getElementById('kknew').hidden", "true")
        kakaoIcon = 683; checkKakaoNews()
        see("새 카톡 2개", badge, "false 2")
        _ = js("(document.querySelector('#rail [data-tool=kakao]').click(),1)")
        see("카톡을 열면 숫자가 사라짐", "document.getElementById('kknew').hidden", "true")
        wait(0.2); kakaoIcon = 684; checkKakaoNews(); wait(0.3); checkKakaoNews()
        see("보는 중에 온 것은 안 셈", "document.getElementById('kknew').hidden", "true")
        _ = js("(document.querySelector('#rail [data-tool=kakao]').click(),1)"); wait(0.2)
        kakaoIcon = 685; checkKakaoNews()
        see("닫은 뒤 새로 온 것", badge, "false 1")
        see("카톡 단추가 작업 모아보기 바로 아래", "(()=>{const t=(document.querySelector('#rail .lpdoor')||document.querySelector('#rail [data-tool=term]')).getBoundingClientRect(),k=document.querySelector('#rail [data-tool=kakao]').getBoundingClientRect();return k.top>=t.bottom&&k.top-t.bottom<12})()", "true")
        callPage("tool", "find"); callPage("tool", "term"); wait(0.2)
        callPage("openSide", page); wait(0.3)
        check("다른 탭은 원래 폭", abs((Double(js("document.getElementById('pane').getBoundingClientRect().width")) ?? -9) - wide) < 1.5)

        // 좁은 창: 도구가 문서 위에 겹치고, 문서를 누르면 닫힘.
        _ = js("(R.key({n:'closeAll'}),1)"); wait(0.3)
        window.setContentSize(NSSize(width: 760, height: 570)); wait(0.6)
        callPage("openSide", note); callPage("tool", "find"); wait(0.3)
        see("좁은 창에서 겹쳐 보임", "document.getElementById('pgrid').classList.contains('over')+','+R.where().shown.join()", "true,pmain,pside")
        _ = js("(document.getElementById('pmain').dispatchEvent(new MouseEvent('mousedown',{bubbles:true})),1)")
        see("문서를 누르면 도구가 닫힘", "R.where().shown.join()", "pmain")
        // 목록을 접는 움직임이 끝난 뒤에 잼. 맥이 바쁘면 움직임이 늦어 중간 폭을 재던 것(2026-12-28).
        wait(3, until: { abs(self.dock.frame.minX - self.dockLeading.constant) < 1 })
        let edges = [modeButton, modelButton, sendButton].map { $0.convert($0.bounds, to: card) }
        check("좁은 창에서 입력칸이 안 잘림", edges.allSatisfy { $0.minX >= 0 && $0.maxX <= card.bounds.width } && card.frame.minX >= 0)
        window.orderOut(nil)
        browser.closeAll()
        let data = try? JSONSerialization.data(withJSONObject: ["ok": failed.isEmpty, "failed": failed] as [String: Any], options: .withoutEscapingSlashes)
        print(data.flatMap { String(data: $0, encoding: .utf8) } ?? "")
        return failed.isEmpty ? 0 : 1
    }

    fileprivate func checkShortcuts() -> Int32 {
        var failed: [String] = []
        func wait(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        func js(_ code: String) -> String {
            var out: String?
            web.evaluateJavaScript("String(\(code))") { value, error in out = value as? String ?? "오류: \(error?.localizedDescription ?? "")" }
            wait(5, until: { out != nil })
            return out ?? "시간 초과"
        }
        func check(_ name: String, _ ok: Bool) { if !ok { failed.append(name) } }
        /// 실제 키 입력과 같은 이벤트를 메뉴에 보냄.
        func press(_ characters: String, _ mods: NSEvent.ModifierFlags, code: UInt16 = 0) {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
            check("메뉴가 받음 \(characters.debugDescription)", NSApp.mainMenu?.performKeyEquivalent(with: event) == true)
            wait(0.25)
        }
        let tabs = "[...document.querySelectorAll('.ptab')].length"
        let on = "(document.querySelector('.ptab.on [data-tab]')||{title:''}).title"

        window.alphaValue = 0
        window.setFrameAutosaveName("")
        window.ignoresMouseEvents = true
        window.orderFront(nil)
        installEditMenuIfNeeded()
        wait(15, until: { pageReady })
        guard pageReady else { print("{\"ok\":false,\"failed\":[\"화면이 안 뜸\"]}"); return 1 }
        wait(0.3)

        var dictated = 0
        beginDictation = { dictated += 1 }
        check("맥 받아쓰기를 부를 수 있음", NSApp.responds(to: Selector(("startDictation:"))))
        window.makeFirstResponder(web)
        press("e", .command, code: 14)
        check("⌘E 왼쪽 입력칸에 받아쓰기", dictated == 1 && window.firstResponder === input)
        press("e", .command, code: 14)
        check("⌘E 한 번 더", dictated == 2 && window.firstResponder === input)
        window.makeFirstResponder(web)
        _ = js("(()=>{const t=document.createElement('textarea');t.id='voicebox';document.body.append(t);t.focus();return 1})()")
        press("e", .command, code: 14)
        check("⌘E 웹에서 쓰던 칸에 받아쓰기", dictated == 3 && window.firstResponder !== input)
        _ = js("(()=>{document.getElementById('voicebox').remove();return 1})()")

        press("t", .command, code: 17)
        check("⌘T 터미널", js("R.where().low") == "true" && js(tabs) == "0")
        let a = "https://a.invalid/", b = "https://b.invalid/", c = "https://c.invalid/"
        [a, b, c].forEach { callPage("openSide", $0) }; wait(0.2)
        check("탭 셋", js(tabs) == "3")
        window.makeFirstResponder(web)
        _ = js("document.getElementById('pbody').dispatchEvent(new MouseEvent('mousedown',{bubbles:true}))")
        press("{", [.command, .shift], code: 33)
        check("⌘⇧[ 이전 탭", js(on) == b)
        press("{", [.command, .shift], code: 33)
        check("⌘⇧[ 한 번 더", js(on) == a)
        press("\t", .control, code: 48)
        check("⌃Tab 다음 탭", js(on) == b)
        press("3", .control, code: 20)
        check("⌃3 셋째 탭", js(on) == c)
        press("w", .command, code: 13)
        check("⌘W 는 옆 보기 탭만", js(tabs) == "2" && window.isVisible)
        press("T", [.command, .shift], code: 17)
        check("⌘⇧T 다시 열기", js(tabs) == "3" && js(on) == c)
        press("l", .command, code: 37)
        check("⌘L 접기", js(tabs) == "0" && js("document.getElementById('pane').hidden") == "true")
        press("l", .command, code: 37)
        check("⌘L 펴기", js(tabs) == "3" && js(on) == c)
        press("w", [.command, .option], code: 13)
        check("⌘⌥W 모두 닫기", js(tabs) == "0" && window.isVisible)
        check("닫은 뒤 입력칸", window.firstResponder === input)

        // 접은 채 다른 탭을 열고 다시 접어도 앞 묶음이 남음.
        callPage("openSide", a); callPage("openSide", b); wait(0.2)
        press("l", .command, code: 37)
        callPage("openSide", c); wait(0.2)
        press("l", .command, code: 37)
        press("l", .command, code: 37)
        check("⌘L 두 번 접어도 탭 유지", js(tabs) == "3")
        press("w", [.command, .option], code: 13)

        // 저장 안 한 글: 저장에 실패하면 탭과 글이 남고, 성공하면 닫힘.
        if let conversation = current {
            let folder = store.worktreesURL(conversation).appendingPathComponent("sample")
            let file = folder.appendingPathComponent("a.txt")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? "처음".write(to: file, atomically: true, encoding: .utf8)
            let area = "(document.querySelector('.ped textarea')||{}).value"
            func pick(_ label: String) {
                _ = js("[...document.querySelectorAll('#dlg [data-b]')].find(b=>b.textContent==='\(label)').click()")
                wait(0.6)
            }
            callPage("openSide", file.path); wait(0.8)
            check("고치기", js("R.editPane('내 글')") == "ok")
            press("w", .command, code: 13)
            check("⌘W 는 저장 안 한 글을 물음", js("!document.getElementById('dlg').hidden") == "true")
            let quit = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first { $0.representedObject as? String == "quit" }
            check("묻는 동안 ⌘Q 막음", quit.map { !validateMenuItem($0) } == true)
            let before = current?.id
            press("2", .command, code: 19)
            check("묻는 동안 ⌘2 막음", current?.id == before)
            try? "다른 앱이 바꿈".write(to: file, atomically: true, encoding: .utf8)
            pick("저장")
            check("저장 실패면 탭과 글이 남음", js(tabs) == "1" && js(area) == "처음내 글" && !dirtyFiles.isEmpty)
            callPage("openSide", a); callPage("openSide", file.path); wait(0.3)
            _ = js("document.getElementById('pbody').dispatchEvent(new MouseEvent('mousedown',{bubbles:true}))")
            _ = js("document.querySelector('.ped textarea').dispatchEvent(new KeyboardEvent('keydown',{key:'Tab',ctrlKey:true,bubbles:true,cancelable:true}))")
            wait(0.2)
            check("글칸에서 ⌃Tab", js(on) == a)
            press("w", .command, code: 13)
            // 묻는 사이 저장이 먼저 끝나도 닫히고, 묻는 동안 화면 쪽 단축키는 안 먹음.
            press("w", .command, code: 13)
            _ = js("document.dispatchEvent(new KeyboardEvent('keydown',{key:'p',metaKey:true,bubbles:true}))")
            check("묻는 동안 ⌘P 막음", js("document.getElementById('pal').hidden") == "true")
            pick("취소")
            check("취소하면 남음", js(tabs) == "1" && !dialogOpen)
            press("w", .command, code: 13)
            pick("저장 안 함")
            check("저장 안 함은 닫힘", js(tabs) == "0" && dirtyFiles.isEmpty)
            // 묻는 사이 ⌘S 저장이 먼저 끝난 뒤 "저장"을 골라도 바로 닫힘.
            callPage("openSide", file.path); wait(0.8)
            _ = js("R.editPane('+먼저')")
            press("w", .command, code: 13)
            saveFromPane(file.path, "먼저 저장", expected: signature(file.standardizedFileURL), force: true)
            _ = js("(()=>{const x=document.querySelector('.ped textarea');x.value='먼저 저장';x.oninput()})()")
            wait(0.3)
            pick("저장")
            check("먼저 저장된 파일도 닫힘", js(tabs) == "0" && dirtyFiles.isEmpty)
            callPage("openSide", file.path); wait(0.8)
            check("다시 고치기", js("R.editPane('+새 글')") == "ok")
            press("w", .command, code: 13)
            pick("저장")
            check("저장하고 닫음", js(tabs) == "0" && (try? String(contentsOf: file, encoding: .utf8))?.hasSuffix("+새 글") == true)
        }

        let size = AssistantPrefs.get("textSize")
        AssistantPrefs.set("textSize", "normal")
        press("=", .command, code: 24); check("⌘= 크게", AssistantPrefs.get("textSize") == "large")
        press("-", .command, code: 27); check("⌘- 작게", AssistantPrefs.get("textSize") == "normal")
        press("+", .command, code: 24); press("0", .command, code: 29); check("⌘0 원래대로", AssistantPrefs.get("textSize") == "normal")
        AssistantPrefs.set("textSize", size)

        // 위 대화 탭 줄이 있는 화면에서만 확인함.
        if js("!!document.getElementById('ctabs')") == "true" {
            let chats = "document.querySelectorAll('[data-ctx]').length"
            let first = current?.id
            if let other = conversations.first(where: { $0.id != first }) { select(other); wait(0.4) }
            let second = current?.id
            check("대화 탭 둘", js(chats) == "2")
            press("{", [.command, .shift], code: 33)
            check("⌘⇧[ 이전 대화 탭", current?.id == first)
            press("2", .control, code: 19)
            check("⌃2 둘째 대화 탭", current?.id == second)
            press("w", .command, code: 13)
            check("⌘W 는 대화 탭만", js(chats) == "1" && window.isVisible && current?.id == first)
            press("T", [.command, .shift], code: 17)
            check("⌘⇧T 대화 다시 열기", js(chats) == "2" && current?.id == second)
            // 왼쪽 목록이 펼쳐져 있어도, 보고 있지 않던 탭이어도 두 번 누르면 그 탭 자리에서 이름을 고침.
            if let first, let was = conversation(first)?.title {
                let hit = "(document.querySelector('[data-ctab=\"\(first)\"]').click(),1)", field = "document.querySelector('#ctabs input')"
                _ = js(hit); wait(0.7)
                check("탭 한 번은 옮기기만", current?.id == first && js("!!\(field)") == "false")
                if let second, let back = conversation(second) { select(back); wait(0.6) }
                _ = js(hit); wait(0.15); _ = js(hit); wait(0.5)
                check("탭 두 번 누르면 그 자리에 이름 칸", js("!!\(field)&&!document.querySelector('#list .nmin')&&document.activeElement===\(field)") == "true" && js("\(field).value") == was)
                func enter(_ key: String, _ text: String) { _ = js("(()=>{const x=\(field);x.value='\(text)';x.dispatchEvent(new KeyboardEvent('keydown',{key:'\(key)',bubbles:true,cancelable:true}));return 1})()"); wait(0.4) }
                enter("Escape", "버릴 이름")
                check("Esc 는 이름 그대로", conversation(first)?.title == was && js("!!\(field)") == "false")
                _ = js(hit); _ = js(hit); wait(0.2); enter("Enter", "새 탭 이름")
                check("탭에서 이름 바꿈", conversation(first)?.title == "새 탭 이름" && js("document.querySelector('.ctab.on .ctn').textContent") == "새 탭 이름")
                // 늦게 온 커서 옮기기에도 이름 칸이 남고, 고치다 다른 탭을 누르면 저장하고 옮겨감.
                _ = js(hit); _ = js(hit); window.makeFirstResponder(input); wait(0.3)
                check("커서를 뺏겨도 이름 칸이 남음", js("!!\(field)&&document.activeElement===\(field)") == "true")
                wait(0.6)
                if let second {
                    _ = js("(()=>{\(field).value='저장할 이름';const t=document.querySelector('[data-ctab=\"\(second)\"]');t.dispatchEvent(new MouseEvent('mousedown',{bubbles:true,cancelable:true}));t.click();return 1})()"); wait(0.6)
                    check("고치다 다른 탭을 누르면 저장하고 옮김", conversation(first)?.title == "저장할 이름" && current?.id == second)
                }
                applyRename(first, was)
                if let second, let back = conversation(second) { select(back); wait(0.4) }
            }
            // 창 끌기 띠 아래에 깔린 + 와 탭 윗부분도 클릭이 화면으로 감. 빈 곳은 띠가 받음.
            wait(1)
            func stripHit(_ selector: String, dy: Double) -> NSView? {
                let r = js("(b=>[b.left+b.width/2,b.top].join(','))(document.querySelector('\(selector)').getBoundingClientRect())").split(separator: ",").compactMap { Double($0) }
                guard r.count == 2, let host = dragStrip.superview else { return nil }
                let css = NSPoint(x: r[0] * assistantScale, y: (r[1] + dy) * assistantScale)
                let inWeb = web.isFlipped ? css : NSPoint(x: css.x, y: web.bounds.height - css.y)
                return dragStrip.hitTest(host.convert(inWeb, from: web))
            }
            check("끌기 띠 아래 + 와 탭 윗부분은 클릭됨", stripHit("#ctadd", dy: 2) !== dragStrip && stripHit(".ctab:not(.on)", dy: 2) !== dragStrip
                && stripHit("#ctadd", dy: -10) === dragStrip)
            // 대화 화면 빈 곳을 두 번 누르면 창이 숨겨지고, 말풍선 위는 그대로.
            func dbl(_ selector: String) { _ = js("(document.querySelector('\(selector)').dispatchEvent(new MouseEvent('dblclick',{bubbles:true,cancelable:true})),1)"); wait(0.4) }
            if js("!!document.querySelector('#col .bub')") == "true" {
                dbl("#col .bub")
                check("말풍선 두 번 누름은 창 그대로", window.isVisible)
            }
            dbl("#log")
            check("빈 곳 두 번 누르면 창 숨기기", !window.isVisible)
            window.orderFront(nil); wait(0.4)
            _ = js("(document.getElementById('ctadd').click(),1)"); wait(0.4)
            check("+ 를 누르면 새 대화", current == nil)
            if let second, let conversation = conversation(second) { select(conversation); wait(0.4) }
            // 진짜 마우스 이벤트로 누름. 마우스 포인터는 안 움직임. 뒤에 있는 창은 첫 클릭을 걸러서, 창이 고른 받는 곳에 바로 넣음.
            var serial = 1000
            func mouse(_ selector: String, clicks: Int = 1) {
                // 안 보이는 시험 창은 단추 자리를 0.7초마다만 앱에 알림.
                wait(0.9)
                let r = js("(x=>{if(!x)return '';const b=x.getBoundingClientRect();return [b.left+b.width/2,b.top+b.height/2].join(',')})(document.querySelector('\(selector)'))").split(separator: ",").compactMap { Double($0) }
                guard r.count == 2 else { check("누를 곳 있음 " + selector, false); return }
                let css = NSPoint(x: r[0] * assistantScale, y: r[1] * assistantScale)
                let at = web.convert(web.isFlipped ? css : NSPoint(x: css.x, y: web.bounds.height - css.y), to: nil)
                // 창이 고른 받는 곳(끌기 띠인지 화면인지)을 그대로 따름.
                guard let frame = window.contentView?.superview, let target = frame.hitTest(frame.convert(at, from: nil)) else { check("클릭 받는 곳 " + selector, false); return }
                for n in 1...clicks {
                    serial += 1
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        if let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: serial, clickCount: n, pressure: type == .leftMouseDown ? 1 : 0) { type == .leftMouseDown ? target.mouseDown(with: event) : target.mouseUp(with: event) }
                        wait(0.03)
                    }
                    wait(0.08)
                }
                wait(0.6)
            }
            if let first, let second, let was = conversation(first)?.title {
                let tab = { (id: String) in "[data-ctab=\"\(id)\"]" }, field = "document.querySelector('#ctabs input')"
                mouse(tab(first)); check("마우스: 다른 탭으로", current?.id == first)
                mouse(tab(second), clicks: 2); check("마우스: 두 번 누르면 이름 칸", js("!!\(field)") == "true" && current?.id == second && window.isVisible)
                if js("!!\(field)") == "true" {
                    check("마우스: 이름 칸이 글쇠를 받음", js("document.activeElement===\(field)") == "true" && (window.firstResponder as? NSView)?.isDescendant(of: web) == true)
                    mouse(tab(first)); check("마우스: 고치다 다른 탭", current?.id == first && js("!!\(field)") == "false")
                }
                mouse("[data-ctx=\"\(second)\"]"); check("마우스: × 로 닫기", js(chats) == "1" && current?.id == first && window.isVisible)
                press("T", [.command, .shift], code: 17); check("마우스 시험 뒤 다시 열기", js(chats) == "2" && conversation(first)?.title == was)
                mouse("#ctadd"); check("마우스: + 새 대화", current == nil)
                if let back = conversation(second) { select(back); wait(0.4) }
            }
        }

        if js("!!document.getElementById('ctabs')") == "true" {
            // 목록을 접고 위 탭에서 이름을 바꾸는 중에도 창이 아니라 탭이 닫힘.
            callPage("shut", true); wait(0.2)
            press("r", .command, code: 15)
            check("⌘R 위 탭 이름 칸", js("!!document.querySelector('#ctabs input')") == "true")
            press("w", .command, code: 13)
            check("이름 바꾸는 중 ⌘W", window.isVisible && js("document.querySelectorAll('[data-ctx]').length") == "1")
            press("T", [.command, .shift], code: 17)
            _ = js("(R.key({n:'close'}),R.key({n:'close'}),1)")
            wait(0.4)
            check("⌘W 를 빨리 두 번", window.isVisible && js("document.querySelectorAll('[data-ctx]').length") == "1")
            callPage("shut", false); wait(0.2)
        }
        openSettings(); wait(0.3)
        press("w", .command, code: 13)
        check("⌘W 는 설정부터", !settingsOpen && window.isVisible)
        // 위 대화 탭이 있으면 탭을 다 닫은 다음에 창이 닫힘.
        for _ in 0..<4 where window.isVisible { press("w", .command, code: 13) }
        check("⌘W 끝에는 창", !window.isVisible)
        window.orderFront(nil)
        press("h", .command, code: 4)
        check("⌘H 창 숨기기", !window.isVisible)
        callPage("openSide", a); wait(0.2)
        let hiddenTabs = js(tabs)
        press("w", .command, code: 13)
        check("숨긴 창의 탭은 그대로", js(tabs) == hiddenTabs && hiddenTabs != "0")

        window.orderFront(nil)
        press("f", .command, code: 3)
        check("⌘F 는 이 대화 찾기", js("!!document.getElementById('fbar')") == "true")
        press("F", [.command, .shift], code: 3)
        check("⌘⇧F 는 파일 안 글 찾기", js("R.where().side") == "retto:find")
        window.orderOut(nil)

        // 같은 키가 메뉴 두 곳에 있으면 앞의 것만 먹음.
        var seen: Set<String> = []
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
            for item in menu.items where !item.keyEquivalent.isEmpty {
                let key = "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent)"
                check("겹친 키 \(item.title)", seen.insert(key).inserted)
            }
        }
        let data = try? JSONSerialization.data(withJSONObject: ["ok": failed.isEmpty, "failed": failed] as [String: Any], options: .withoutEscapingSlashes)
        print(data.flatMap { String(data: $0, encoding: .utf8) } ?? "")
        return failed.isEmpty ? 0 : 1
    }
}
