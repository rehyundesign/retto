import AppKit
import ApplicationServices
// 이 맥에 켜진 카카오톡 앱을 손쉬운 사용으로 읽고, 직접 쓴 글을 대신 넣어 보냄.
// 카톡을 앞으로 가져오지 않음. 읽은 글은 화면에만 보내고 파일, 기록, AI 에는 넘기지 않음.
// 카톡이 다른 데스크톱에 있으면 창 목록(AXWindows)이 비므로 주 창과 초점 창도 같이 보고, 찾은 창은 기억해 둠.

struct KakaoRoom: Equatable {
    var name: String
    var people: Int
    var time: String
    var preview: String
    var unread: Int
    var json: [String: Any] { ["n": name, "p": people, "t": time, "v": preview, "u": unread] }
}

struct KakaoMessage: Equatable {
    enum Kind: String { case text, image, file, day, notice }
    var kind: Kind
    var mine = false
    var who = ""
    var text = ""
    var time = ""
    var unread = 0
    var json: [String: Any] { ["k": kind.rawValue, "m": mine, "w": who, "x": text, "t": time, "u": unread] }
}

/// 화면 조각 하나. left 는 목록 왼쪽 끝에서 떨어진 거리.
struct KakaoPiece {
    var role: String
    var id = ""
    var text = ""
    var label = ""
    var left: Double = 0
    var children: [KakaoPiece] = []
}

enum KakaoProblem: String, Error {
    case permission, off, list, room, twins, opened, draft, focus, send, unsure, long, gone, elsewhere
    var message: String {
        switch self {
        case .permission: return "레토가 카톡 창을 읽으려면 손쉬운 사용 권한이 필요해요."
        case .off: return "카카오톡 앱이 꺼져 있어요."
        case .list: return "카톡의 채팅 목록을 찾지 못했어요. 카톡을 열어 로그인과 잠금을 확인해 주세요."
        case .room: return "방을 열지 못했어요. 목록에서 다시 골라 주세요."
        case .twins: return "이름이 같은 방이 여럿이라 열지 않았어요. 카톡에서 직접 열어 주세요."
        case .opened: return "이 방이 카톡에 이미 열려 있어서 맞는 방인지 확인하지 못했어요. 카톡에서 그 창을 닫고 다시 눌러 주세요."
        case .long: return "한 번에 5,000자까지 보낼 수 있어요. 나눠서 보내 주세요."
        case .elsewhere: return "카톡이 채팅 탭이 아니에요."
        case .gone: return "방을 다시 여는 중이에요."
        case .draft: return "카톡 입력칸에 쓰던 글이 있어서 보내지 않았어요. 카톡에서 먼저 정리해 주세요."
        case .focus: return "카톡에서 다른 칸을 쓰는 중이라 멈췄어요. 잠시 뒤 다시 해 주세요."
        case .send: return "보내지 못했어요. 쓴 글은 그대로 남겨 뒀어요."
        case .unsure: return "보냈는지 확인하지 못했어요. 두 번 보내지 않게 카톡에서 먼저 확인해 주세요."
        }
    }
}

// MARK: 읽은 조각을 뜻으로 바꾸기

func kakaoDigits(_ text: String) -> Int { Int(text.filter { $0.isASCII && $0.isNumber }) ?? 0 }

/// 보낸 글과 화면의 글을 견줄 때 줄바꿈과 빈칸 차이는 무시함.
func kakaoSame(_ a: String, _ b: String) -> Bool {
    func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "\u{FFFC}" && $0 != "\u{200B}" })) }
    return plain(a) == plain(b)
}

/// 대화에 보이는 글이 보낸 글인지. 긴 글은 카톡이 접어서 앞부분만 보일 수 있음.
func kakaoSent(_ shown: String, _ message: String) -> Bool {
    if kakaoSame(shown, message) { return true }
    let head = String(message.filter { !$0.isWhitespace }.prefix(100))
    return head.count == 100 && message.count > 300 && shown.filter { !$0.isWhitespace }.hasPrefix(head)
}

/// 방 창 제목이 목록의 이름과 맞는지. 이름을 안 정한 단체방은 제목에 사람 이름이 일부만 나옴.
func kakaoTitleFits(_ title: String, _ name: String) -> Bool {
    if title == name { return !title.isEmpty }
    let people = Set(name.components(separatedBy: ", ")), shown = title.components(separatedBy: ", ")
    return people.count > 1 && shown.allSatisfy { !$0.isEmpty && people.contains($0) }
}

/// 채팅 목록 한 줄: 이름, 인원(Count Label), 시간, 미리보기, 안 읽은 수.
func kakaoRoom(_ cell: [KakaoPiece]) -> KakaoRoom? {
    let words = cell.filter { $0.role == "AXStaticText" && $0.id != "Count Label" }
    guard words.count >= 2, !words[0].text.isEmpty, let area = cell.first(where: { $0.role == "AXScrollArea" }) else { return nil }
    return KakaoRoom(name: words[0].text,
                     people: cell.first { $0.id == "Count Label" }.map { kakaoDigits($0.text) } ?? 0,
                     time: words[1].text.components(separatedBy: ",")[0],
                     preview: area.children.first { $0.role == "AXTextArea" }?.text ?? "",
                     unread: words.count > 2 ? kakaoDigits(words[2].text) : 0)
}

private let kakaoClock = try! NSRegularExpression(pattern: "(오전|오후) \\d{1,2}:\\d{2}")
private let kakaoUnread = try! NSRegularExpression(pattern: "^(?:(?:오전|오후) \\d{1,2}:\\d{2}, )?\\S{2,4} (\\d+)$")

/// 대화 한 줄. who 는 앞 줄의 보낸 사람(이름은 이어진 말의 첫 줄에만 있음).
func kakaoMessage(_ cell: [KakaoPiece], who: inout String) -> KakaoMessage? {
    let body = cell.filter { ["AXTextArea", "AXImage", "AXGroup"].contains($0.role) }
    var time = "", unread = 0, names: [String] = []
    for word in cell where word.role == "AXStaticText" {
        let range = NSRange(word.text.startIndex..., in: word.text)
        let clock = kakaoClock.firstMatch(in: word.text, range: range)
        let count = kakaoUnread.firstMatch(in: word.text, range: range)
        if let clock, let r = Range(clock.range, in: word.text), r.lowerBound == word.text.startIndex { time = String(word.text[r]) }
        if let count, !body.isEmpty, let r = Range(count.range(at: 1), in: word.text), clock != nil || word.left > 65 { unread = Int(word.text[r]) ?? 0 }
        if clock == nil, count == nil || word.left <= 65 { names.append(word.text) }
    }
    guard let first = body.min(by: { $0.left < $1.left }) else {
        let label = cell.first { $0.role == "AXButton" }?.label ?? ""
        if label.range(of: "^\\d{4}년 ", options: .regularExpression) != nil { who = ""; return KakaoMessage(kind: .day, text: label) }
        let text = names.joined(separator: " ")
        return text.isEmpty ? nil : KakaoMessage(kind: .notice, text: text)
    }
    // 상대 말풍선은 프로필 사진 자리 바로 옆(55에서 61)에서, 내 말풍선은 80 넘어서 시작함.
    let mine = first.left > 70
    if mine { who = "" } else if let name = names.first(where: { !$0.isEmpty }) { who = name }
    var message = KakaoMessage(kind: .text, mine: mine, who: mine ? "" : who, time: time, unread: unread)
    let texts = body.filter { $0.role == "AXTextArea" && !$0.text.isEmpty }.map(\.text)
    if !texts.isEmpty { message.text = texts.joined(separator: "\n") }
    else if let file = body.first(where: { $0.role == "AXGroup" }) {
        message.kind = .file
        message.text = file.children.first { $0.role == "AXStaticText" && !$0.text.isEmpty }?.text ?? "파일"
    } else { message.kind = .image; message.text = "사진" }
    return message
}

// MARK: 카톡 앱 다루기

protocol KakaoSource: AnyObject {
    func rooms(limit: Int, query: String, auto: Bool) throws -> (rooms: [KakaoRoom], total: Int)
    func open(_ room: KakaoRoom, at hint: Int?) throws
    func messages(limit: Int) throws -> [KakaoMessage]
    func send(_ text: String) throws
    func leave()
}

/// 모든 함수는 한 줄로 된 뒤쪽 큐에서만 부름.
final class KakaoApp: KakaoSource {
    static let bundle = "com.kakao.KakaoTalkMac"
    private var pid: pid_t = 0
    private var mainWindow: AXUIElement?
    private var roomWindow: AXUIElement?
    private var roomName = ""
    private var openedHere = false

    private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }
    private func element(_ parent: AXUIElement, _ name: String) -> AXUIElement? {
        guard let raw = value(parent, name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }
    private func text(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }
    private func children(_ element: AXUIElement) -> [AXUIElement] { value(element, "AXChildren") as? [AXUIElement] ?? [] }
    private func press(_ element: AXUIElement) { AXUIElementPerformAction(element, "AXPress" as CFString) }
    private func waitFor(_ seconds: Double, _ ready: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if ready() { return true }; usleep(50_000) }
        return ready()
    }

    private func root() throws -> AXUIElement {
        guard AXIsProcessTrusted() else { throw KakaoProblem.permission }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundle).first(where: { !$0.isTerminated }) else {
            forget(); throw KakaoProblem.off
        }
        if app.processIdentifier != pid { forget(); pid = app.processIdentifier }
        return AXUIElementCreateApplication(pid)
    }
    private func forget() { mainWindow = nil; roomWindow = nil; roomName = ""; openedHere = false; pid = 0 }

    private func windows(_ root: AXUIElement) -> [AXUIElement] {
        var list = value(root, "AXWindows") as? [AXUIElement] ?? []
        for name in ["AXMainWindow", "AXFocusedWindow"] {
            if let window = element(root, name), !list.contains(where: { CFEqual($0, window) }) { list.append(window) }
        }
        return list
    }

    /// 다른 데스크톱에 있는 창은 공개 기능으로 안 나올 때가 있음. 창 번호를 차례로 물어 찾음(화면을 넘기지 않음).
    /// 비공개 함수라 macOS 가 바뀌어 없어지면 nil 이고, 그때는 카톡을 직접 열라고 알림.
    private func hiddenWindow(_ ok: (AXUIElement) -> Bool) -> AXUIElement? {
        typealias Make = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementCreateWithRemoteToken") else { return nil }
        let make = unsafeBitCast(symbol, to: Make.self), end = Date().addingTimeInterval(3)
        for id in UInt64(0)..<4000 {
            if Date() > end { return nil }
            var token = Data()
            withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: id) { token.append(contentsOf: $0) }
            guard let element = make(token as CFData)?.takeRetainedValue(), text(element, "AXRole") == "AXWindow", ok(element) else { continue }
            return element
        }
        return nil
    }

    private func child(_ parent: AXUIElement, depth: Int = 3, where ok: (AXUIElement) -> Bool) -> AXUIElement? {
        let kids = children(parent)
        if let hit = kids.first(where: ok) { return hit }
        guard depth > 1 else { return nil }
        for kid in kids where text(kid, "AXRole") == "AXScrollArea" { if let hit = child(kid, depth: depth - 1, where: ok) { return hit } }
        return nil
    }

    private func piece(_ element: AXUIElement, origin: Double, depth: Int = 0) -> KakaoPiece {
        let names = ["AXRole", "AXIdentifier", "AXValue", "AXDescription", "AXPosition"] as CFArray
        var raw: CFArray?
        AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
        let got = raw as? [Any] ?? []
        func word(_ i: Int) -> String { i < got.count ? got[i] as? String ?? "" : "" }
        var piece = KakaoPiece(role: word(0), id: word(1), text: word(2), label: word(3))
        if got.count > 4, CFGetTypeID(got[4] as CFTypeRef) == AXValueGetTypeID() {
            var point = CGPoint.zero
            if AXValueGetValue(got[4] as! AXValue, .cgPoint, &point) { piece.left = point.x - origin }
        }
        if depth < 1, ["AXScrollArea", "AXGroup"].contains(piece.role) {
            piece.children = children(element).map { self.piece($0, origin: origin, depth: depth + 1) }
        }
        return piece
    }
    private func cell(_ row: AXUIElement, origin: Double = 0) -> [KakaoPiece] {
        children(row).first.map { children($0).map { piece($0, origin: origin) } } ?? []
    }
    private func left(_ element: AXUIElement) -> Double {
        var point = CGPoint.zero
        if let raw = value(element, "AXPosition"), CFGetTypeID(raw) == AXValueGetTypeID() { AXValueGetValue(raw as! AXValue, .cgPoint, &point) }
        return point.x
    }

    private func roomTable(switchTab: Bool = true) throws -> (window: AXUIElement, table: AXUIElement) {
        let root = try root()
        if let known = mainWindow, text(known, "AXIdentifier") != "Main Window" { mainWindow = nil }
        if mainWindow == nil { mainWindow = windows(root).first { text($0, "AXIdentifier") == "Main Window" } }
        if mainWindow == nil { mainWindow = hiddenWindow { text($0, "AXIdentifier") == "Main Window" } }
        guard let window = mainWindow else { throw KakaoProblem.list }
        func ready() -> AXUIElement? {
            guard let table = child(window, where: { text($0, "AXRole") == "AXTable" }) else { return nil }
            return children(table).prefix(3).contains { kakaoRoom(cell($0)) != nil } ? table : nil
        }
        if let table = ready() { return (window, table) }
        // 친구나 더보기 탭이면 채팅 탭으로 바꿈. 저절로 새로 읽을 때는 카톡을 쓰는 중일 수 있어 바꾸지 않음.
        guard let tab = children(window).first(where: { text($0, "AXIdentifier") == "chatrooms" }) else { throw KakaoProblem.list }
        guard switchTab else { throw KakaoProblem.elsewhere }
        press(tab)
        var table: AXUIElement?
        _ = waitFor(2) { table = ready(); return table != nil }
        guard let table else { throw KakaoProblem.list }
        return (window, table)
    }

    /// 줄의 방 이름만 빨리 읽음. 프로필 사진 다음 칸이 이름이고, 아니면 첫 글자 칸을 찾음.
    private func name(_ row: AXUIElement) -> String {
        guard let box = children(row).first else { return "" }
        let parts = children(box)
        if parts.count > 1 { let quick = text(parts[1], "AXValue"); if !quick.isEmpty { return quick } }
        return parts.first { text($0, "AXRole") == "AXStaticText" }.map { text($0, "AXValue") } ?? ""
    }

    func rooms(limit: Int, query: String, auto: Bool = false) throws -> (rooms: [KakaoRoom], total: Int) {
        let rows = children(try roomTable(switchTab: !auto).table)
        if query.isEmpty { return (rows.prefix(limit).compactMap { kakaoRoom(cell($0)) }, rows.count) }
        var found: [KakaoRoom] = []
        for row in rows {
            // 찾기는 이름만 먼저 읽어서 빠르게 거름.
            guard name(row).localizedCaseInsensitiveContains(query), let room = kakaoRoom(cell(row)) else { continue }
            found.append(room)
            if found.count >= 60 { break }
        }
        return (found, found.count)
    }

    func open(_ room: KakaoRoom, at hint: Int? = nil) throws {
        leave()
        let (window, table) = try roomTable()
        let root = try root()
        let rows = children(table)
        // 누른 줄이 그대로면(이름, 인원, 미리보기까지 같음) 바로 씀. 그사이 순서가 바뀌었으면 전체에서 찾고, 둘 이상이면 열지 않음.
        func same(_ row: AXUIElement) -> Bool { kakaoRoom(cell(row)).map { $0.name == room.name && $0.people == room.people && $0.preview == room.preview } ?? false }
        var row: AXUIElement?
        if let hint, rows.indices.contains(hint), same(rows[hint]) {
            // 순서가 조금 밀려 똑같이 생긴 다른 방이 그 자리에 왔을 수 있어, 가까운 줄에 같은 방이 또 있으면 열지 않음.
            let near = rows[max(0, hint - 15)..<min(rows.count, hint + 16)]
            guard near.filter({ name($0) == room.name && same($0) }).count == 1 else { throw KakaoProblem.twins }
            row = rows[hint]
        }
        if row == nil {
            let hits = rows.filter { name($0) == room.name && kakaoRoom(cell($0))?.people == room.people }
            guard hits.count < 2 else { throw KakaoProblem.twins }
            row = hits.first
        }
        guard let row, let seen = kakaoRoom(cell(row)) else { throw KakaoProblem.room }
        let before = windows(root)
        // 엔터가 다른 방의 쓰던 글을 보내지 않게, 초점이 목록에 있고 고른 줄이 맞을 때만 누름.
        let safe = waitFor(2) {
            AXUIElementSetAttributeValue(window, "AXMain" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(row, "AXSelected" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(table, "AXFocused" as CFString, kCFBooleanTrue)
            guard let focus = element(root, "AXFocusedUIElement"), CFEqual(focus, table),
                  let focused = element(root, "AXFocusedWindow"), CFEqual(focused, window),
                  let chosen = value(table, "AXSelectedRows") as? [AXUIElement], chosen.count == 1 else { return false }
            return CFEqual(chosen[0], row)
        }
        guard safe else { throw KakaoProblem.focus }
        // 기다리는 사이 순서가 바뀌었으면 다른 방이 열리므로, 누르기 직전에 줄을 다시 읽음.
        guard let last = kakaoRoom(cell(row)), last.name == seen.name, last.people == seen.people, last.preview == seen.preview else { throw KakaoProblem.room }
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.postToPid(pid) }
        var opened: AXUIElement?
        _ = waitFor(4) {
            // 고른 줄에서 엔터를 누른 뒤 초점을 받은 창만 그 방으로 봄. 제목도 맞아야 함.
            guard let now = element(root, "AXFocusedWindow"), !CFEqual(now, window), input(now) != nil, !text(now, "AXTitle").isEmpty else { return false }
            opened = now
            return kakaoTitleFits(text(now, "AXTitle"), room.name)
        }
        guard let opened else { throw KakaoProblem.room }
        let title = text(opened, "AXTitle"), fresh = !before.contains { CFEqual($0, opened) }
        guard kakaoTitleFits(title, room.name), title == room.name || fresh else {
            // 잘못 열린 방은 바로 닫음. 원래 열려 있던 창은 그대로 둠.
            if fresh, input(opened).flatMap(typed)?.isEmpty == true, let close = element(opened, "AXCloseButton") { press(close) }
            throw fresh ? KakaoProblem.room : KakaoProblem.opened
        }
        roomWindow = opened
        roomName = title
        openedHere = fresh
    }

    /// 입력칸의 글. 읽지 못했으면 nil(빈 글로 보지 않음).
    private func typed(_ box: AXUIElement) -> String? { value(box, "AXValue") as? String }

    private func input(_ window: AXUIElement) -> AXUIElement? {
        for area in children(window) where text(area, "AXRole") == "AXScrollArea" {
            if let box = children(area).first(where: { text($0, "AXRole") == "AXTextArea" }) { return box }
        }
        return nil
    }

    private func currentRoom() throws -> AXUIElement {
        _ = try root()
        guard let window = roomWindow, !roomName.isEmpty, text(window, "AXTitle") == roomName else { throw KakaoProblem.room }
        return window
    }

    func messages(limit: Int) throws -> [KakaoMessage] {
        let window = try currentRoom()
        guard let table = child(window, where: { text($0, "AXRole") == "AXTable" }) else { throw KakaoProblem.room }
        let origin = left(table)
        var who = ""
        return children(table).suffix(limit).compactMap { kakaoMessage(cell($0, origin: origin), who: &who) }
    }

    func send(_ message: String) throws {
        let window = try currentRoom()
        guard let box = input(window), let button = children(window).first(where: { text($0, "AXRole") == "AXButton" && text($0, "AXTitle") == "전송" }) else { throw KakaoProblem.send }
        guard let table = child(window, where: { text($0, "AXRole") == "AXTable" }), let draft = typed(box) else { throw KakaoProblem.send }
        guard draft.isEmpty else { throw KakaoProblem.draft }
        let before = children(table).count
        // 대화 끝 쪽에 새 줄로 생긴 내 글만 보낸 것으로 봄.
        func landed() -> Bool {
            // 넣은 글이 입력칸에 남아 있으면, 대화에 같은 옛 글이 있어도 보낸 것이 아님.
            guard let now = typed(box), !kakaoSame(now, message) else { return false }
            return children(table).count > before && ((try? messages(limit: 8)) ?? []).contains { $0.mine && kakaoSent($0.text, message) }
        }
        // 레토가 넣은 글일 때만 비움. 그사이 카톡에 직접 쓴 글은 지우지 않음.
        func clear() { if let now = typed(box), kakaoSame(now, message) { AXUIElementSetAttributeValue(box, "AXValue" as CFString, "" as CFString) } }
        AXUIElementSetAttributeValue(box, "AXValue" as CFString, message as CFString)
        let ready = waitFor(1) { typed(box).map { kakaoSame($0, message) } == true && (value(button, "AXEnabled") as? Bool ?? false) }
        guard ready, text(window, "AXTitle") == roomName else { clear(); throw KakaoProblem.send }
        // 카톡은 보내고도 오류를 돌려줌(26.11.0). 돌려준 값 대신 대화에 생긴 글로 판단하고, 다시 누르지 않음.
        press(button)
        if waitFor(5, landed) { return }
        guard let left = typed(box), kakaoSame(left, message) else { throw KakaoProblem.unsure }
        clear()
        throw landed() ? KakaoProblem.unsure : KakaoProblem.send
    }

    /// 레토가 연 방만 닫음. 쓰던 글이 있으면 그대로 둠.
    func leave() {
        defer { roomWindow = nil; roomName = ""; openedHere = false }
        guard openedHere, let window = roomWindow, text(window, "AXTitle") == roomName,
              input(window).flatMap(typed)?.isEmpty == true, let close = element(window, "AXCloseButton") else { return }
        press(close)
    }
}

/// 미리보기와 자체 시험에 쓰는 가짜 카톡. 실제 앱은 건드리지 않음.
final class KakaoFake: KakaoSource {
    var list = [KakaoRoom(name: "주말 등산 모임", people: 5, time: "오후 2:14", preview: "토요일 9시에 입구에서 봐요", unread: 3),
                KakaoRoom(name: "엄마", people: 0, time: "오후 1:02", preview: "저녁 먹고 오니?", unread: 1),
                KakaoRoom(name: "디자인 스터디", people: 12, time: "오전 11:40", preview: "사진", unread: 0),
                KakaoRoom(name: "동네 빵집", people: 0, time: "어제", preview: "예약하신 식빵 나왔습니다", unread: 0)]
    var log = [KakaoMessage(kind: .day, text: "2026년 12월 28일 월요일"),
               KakaoMessage(kind: .text, who: "하늘", text: "이번 주 토요일 날씨 좋대요", time: "오후 2:10"),
               KakaoMessage(kind: .text, who: "하늘", text: "다들 시간 괜찮아요?", time: "오후 2:10"),
               KakaoMessage(kind: .text, mine: true, text: "저는 좋아요. 몇 시에 볼까요?", time: "오후 2:12", unread: 1),
               KakaoMessage(kind: .image, who: "바다", text: "사진", time: "오후 2:13"),
               KakaoMessage(kind: .text, who: "하늘", text: "토요일 9시에 입구에서 봐요\n지도는 https://example.com/map", time: "오후 2:14", unread: 2)]
    var problem: KakaoProblem?
    var opened: String?
    private func check() throws { if let problem { throw problem } }
    func rooms(limit: Int, query: String, auto: Bool) throws -> (rooms: [KakaoRoom], total: Int) {
        try check()
        let found = query.isEmpty ? list : list.filter { $0.name.contains(query) }
        return (Array(found.prefix(limit)), found.count)
    }
    func open(_ room: KakaoRoom, at hint: Int?) throws { try check(); opened = room.name }
    func messages(limit: Int) throws -> [KakaoMessage] { try check(); return log }
    func send(_ text: String) throws { try check(); log.append(KakaoMessage(kind: .text, mine: true, text: text, time: "오후 2:20", unread: 4)) }
    func leave() { opened = nil }
}

// MARK: 화면과 잇기

/// 방마다 주민 얼굴 하나. 카톡은 프로필 사진을 넘겨주지 않아 대신 씀. 작업 모아보기와 같은 그림 폴더를 읽음.
/// 방 이름으로 계산해서, 저장하지 않아도 같은 방은 늘 같은 얼굴이 나옴. 방이 많으면 얼굴이 겹칠 수 있음.
struct KakaoFaces {
    let folder: URL
    let names: [String]
    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Retto/task-faces")) {
        self.folder = folder
        // dj-kk 는 작업 모아보기 문에 쓰는 얼굴이라 뺌.
        names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.range(of: "^[a-z0-9-]+\\.svg$", options: .regularExpression) != nil && $0 != "dj-kk.svg" }
            .map { String($0.dropLast(4)) }.sorted()
    }
    func pick(_ room: String) -> String {
        assistantAssignFaces([room], names: names, previous: [:])[room] ?? ""
    }
    func art(_ wanted: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for name in Set(wanted) where names.contains(name) {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".svg")) { out[name] = "data:image/svg+xml;base64," + data.base64EncodedString() }
        }
        return out
    }
}

/// `lsappinfo info -only StatusLabel` 의 답에서 카톡 앱 아이콘 숫자. 숫자가 없으면 0, 앱이 꺼졌거나 모르는 답이면 nil.
func kakaoIconCount(_ text: String) -> Int? {
    guard text.contains("StatusLabel") else { return nil }
    guard let label = text.range(of: #""label"\s*=\s*"[^"]*""#, options: .regularExpression) else { return 0 }
    return kakaoDigits(String(text[label].drop { $0 != "=" }))
}

/// 마지막으로 카톡을 본 뒤 새로 온 메시지 수. 앱 아이콘 숫자는 안 읽은 것 전부(몇백 개일 수 있음)라, 봤을 때의 숫자를 빼서 셈.
/// 방을 열거나 읽지 않고 숫자만 봄. 카톡에서 다른 방을 읽어 숫자가 줄면 그 숫자부터 다시 셈.
final class KakaoNews {
    private let defaults: UserDefaults?
    private let read: () -> Int?
    private var base: Int?
    /// 숫자 없음이 이어진 횟수. 카톡이 켜지거나 로그아웃된 사이에도 숫자가 비어서, 한동안 이어질 때만 다 읽은 것으로 봄.
    private var blanks = 0
    static let blankLimit = 12
    private static let key = "RettoKakaoSeenCount"

    init(defaults: UserDefaults? = .standard, read: @escaping () -> Int? = KakaoNews.iconCount) {
        self.defaults = defaults
        self.read = read
        base = defaults?.object(forKey: Self.key) as? Int
    }

    /// 뒤쪽 큐에서 부름. seen 이면 지금까지 온 것을 본 것으로 함.
    func count(seen: Bool) -> Int {
        guard let now = read() else { blanks = 0; return 0 }
        blanks = now == 0 ? blanks + 1 : 0
        if now == 0, let base, base > 0, blanks < Self.blankLimit { return 0 }
        if seen || base == nil || now < base! { setBase(now) }
        return now - (base ?? now)
    }
    private func setBase(_ value: Int) {
        guard base != value else { return }
        base = value
        defaults?.set(value, forKey: Self.key)
    }

    static func iconCount() -> Int? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: KakaoApp.bundle).first(where: { !$0.isTerminated }) else { return nil }
        // 막 켜진 카톡은 숫자를 채우는 중일 수 있어 1분은 세지 않음.
        if let start = app.launchDate, Date().timeIntervalSince(start) < 60 { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        process.arguments = ["info", "-only", "StatusLabel", KakaoApp.bundle]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return kakaoIconCount(String(decoding: data, as: UTF8.self))
    }
}

func kakaoNewsSelfTest() -> Bool {
    let suite = "retto-kakao-news-\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { return false }
    defer { defaults.removePersistentDomain(forName: suite) }
    var icon: Int? = 681
    let news = KakaoNews(defaults: defaults) { icon }
    var got = [news.count(seen: false)]
    for next in [682, 684, nil, 684, 500, 501] as [Int?] { icon = next; got.append(news.count(seen: false)) }
    // 레토를 껐다 켜도 이어서 셈.
    icon = 503
    let again = KakaoNews(defaults: defaults) { icon }
    got += [again.count(seen: false), again.count(seen: true), again.count(seen: false)]
    // 숫자가 잠깐 비었다 돌아와도 기준은 그대로. 한동안 비면 다 읽은 것.
    icon = 0; got.append(again.count(seen: true)); icon = 505; got.append(again.count(seen: false))
    icon = 0; for _ in 0..<KakaoNews.blankLimit { _ = again.count(seen: false) }
    icon = 2; got.append(again.count(seen: false))
    let read = kakaoIconCount(#""StatusLabel"={ "label"="681" }"#) == 681 && kakaoIconCount(#""StatusLabel"=[ NULL ]"#) == 0
        && kakaoIconCount("") == nil && kakaoIconCount(#""StatusLabel"={ "label"="1,204" }"#) == 1204
    print("kakao news: \(got), read \(read)")
    return got == [0, 1, 3, 0, 3, 0, 1, 3, 0, 0, 0, 2, 2] && read
}

/// 화면이 보낸 일을 뒤쪽 큐에서 차례로 하고 결과를 돌려줌. 방마다 표(token)를 붙여, 옛 화면의 보내기가 새 방으로 가지 않게 함.
final class KakaoDesk {
    private let queue = DispatchQueue(label: "com.luxia.retto.kakao", qos: .userInitiated)
    private let source: KakaoSource
    private let reply: ([String: Any]) -> Void
    private var token = 0
    private var beat = Date()
    private var busyPoll = false
    private lazy var faces = KakaoFaces()

    init(source: KakaoSource, reply: @escaping ([String: Any]) -> Void) { self.source = source; self.reply = reply }

    private func say(_ payload: [String: Any]) { DispatchQueue.main.async { self.reply(payload) } }
    private func fail(_ op: String, _ error: Error, _ extra: [String: Any] = [:]) {
        let problem = error as? KakaoProblem ?? .room
        say(extra.merging(["op": op, "err": problem.rawValue, "why": problem.message]) { $1 })
    }

    func receive(_ message: [String: Any]) {
        let op = message["op"] as? String ?? ""
        // 앞 읽기가 밀려 있으면 새로 줄 세우지 않음.
        if op == "tick" { if busyPoll { return }; busyPoll = true }
        queue.async { [self] in
            defer { if op == "tick" { DispatchQueue.main.async { self.busyPoll = false } } }
            beat = Date()
            switch op {
            case "rooms":
                let query = String((message["q"] as? String ?? "").prefix(80)), ask = message["ask"] as? Int ?? 0, auto = message["auto"] as? Bool ?? false
                do {
                    let got = try source.rooms(limit: min(600, max(20, message["n"] as? Int ?? 40)), query: query, auto: auto)
                    say(["op": "rooms", "ask": ask, "rooms": got.rooms.map { $0.json.merging(["f": faces.pick($0.name)]) { $1 } }, "total": got.total])
                } catch { if (error as? KakaoProblem) != .elsewhere { fail("rooms", error, ["ask": ask]) } }
            case "faces": say(["op": "faces", "art": faces.art(message["names"] as? [String] ?? [])])
            case "open":
                guard let name = message["n"] as? String, !name.isEmpty else { return }
                token += 1
                let ask = message["ask"] as? Int ?? 0
                do {
                    try source.open(KakaoRoom(name: name, people: message["p"] as? Int ?? 0, time: "", preview: message["v"] as? String ?? "", unread: 0),
                                    at: message["i"] as? Int)
                    say(["op": "room", "ask": ask, "token": token, "msgs": try source.messages(limit: 50).map(\.json)])
                    watch(token)
                } catch { source.leave(); fail("open", error, ["ask": ask]) }
            case "tick":
                guard message["token"] as? Int == token else { fail("tick", KakaoProblem.gone, ["token": message["token"] as? Int ?? 0]); return }
                do { say(["op": "room", "token": token, "msgs": try source.messages(limit: 50).map(\.json)]) }
                catch { fail("tick", error, ["token": token]) }
            case "send":
                // 화면이 "보내는 중"에 멈추지 않게, 안 보낼 때도 꼭 답함.
                let text = message["t"] as? String ?? ""
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 5000 else {
                    fail("sent", text.count > 5000 ? KakaoProblem.long : .send, ["token": token]); return
                }
                guard message["token"] as? Int == token else { fail("sent", KakaoProblem.room, ["token": message["token"] as? Int ?? 0]); return }
                // 카톡이 느려 오래 걸려도, 끝나자마자 방을 닫지 않게 함.
                defer { beat = Date() }
                do {
                    try source.send(text)
                    say(["op": "sent", "token": token])
                    if let list = try? source.messages(limit: 50) { say(["op": "room", "token": token, "msgs": list.map(\.json)]) }
                } catch { fail("sent", error, ["token": token]) }
            case "leave": token += 1; source.leave()
            default: break
            }
        }
    }

    /// 화면이 15초 넘게 안 부르면(탭을 옮기거나 창을 닫음) 방을 닫음. 안 보는 방이 읽음으로 남지 않게.
    private func watch(_ mine: Int) {
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.token == mine else { return }
            if Date().timeIntervalSince(self.beat) > 15 { self.token += 1; self.source.leave() } else { self.watch(mine) }
        }
    }

    func leave() { receive(["op": "leave"]) }

    /// 앱을 끌 때. 카톡이 답하지 않아도 1초 넘게 붙잡지 않음.
    func leaveNow() {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in token += 1; source.leave(); done.signal() }
        _ = done.wait(timeout: .now() + 1)
    }
}

// MARK: 화면

let kakaoCSS = #"""
/* 카톡 */
.kk{display:flex;flex-direction:column;height:100%;background:#FFFDF6;font-size:15px;color:#4A3827}
.kkh{flex:none;display:flex;align-items:center;gap:8px;padding:10px 14px;border-bottom:1.5px solid #EFE5CC}.kkh b{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:16px}.kkh small{color:#75604B;font-weight:400;font-size:13.5px}
.kkh input{flex:1;min-width:0;height:34px;padding:0 12px;border:1.5px solid #E3D8BC;border-radius:11px;background:#fff;font:inherit;color:#4A3827}.kkh input:focus,.kkf textarea:focus{outline:2px solid #8FB573;border-color:transparent}
.kkh button,.kkn button,.kkmore{flex:none;min-height:32px;padding:0 12px;border-radius:10px;background:#F3E4BF;font-size:14px;font-weight:600;color:#4A3827}.kkh button:hover,.kkn button:hover,.kkmore:hover{background:#EBD8A8}
.kkl{flex:1;min-height:0;overflow:auto;padding:6px 8px 14px}
.kkr{display:grid;grid-template-columns:44px minmax(0,1fr) auto;align-items:center;gap:2px 10px;width:100%;padding:9px 10px;border-radius:12px;text-align:left}.kkr:hover,.kkr:focus-visible{background:#F5EEDC}
.kkr b{overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-weight:600}.kkr b small{margin-left:5px;color:#75604B;font-weight:400}.kkr time{color:#75604B;font-size:13px;text-align:right}
.kkr span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:#75604B;font-size:14px}.kkr em{justify-self:end;min-width:20px;padding:1px 6px;border-radius:10px;background:#A5C77F;color:#263D15;font-style:normal;font-size:12.5px;font-weight:700;text-align:center}
.kkr .kkp{grid-row:1/3;display:grid;place-items:center;width:44px;height:44px;border-radius:50%;background:center/84% no-repeat #F3E4BF;font-style:normal;font-weight:700;color:#75604B}
.kkmore{display:block;margin:10px auto}
.kkm{flex:1;min-height:0;overflow:auto;padding:12px 16px;background:#E7F3F9;display:flex;flex-direction:column;gap:4px}.kkm>:first-child{margin-top:auto}
.kkd{align-self:center;margin:12px 0 6px;color:#4F6570;font-size:13px;text-align:center}
.kkw{margin:8px 0 1px 4px;font-size:13.5px;font-weight:600;color:#4F6570}
.kkb{display:flex;align-items:flex-end;gap:6px;max-width:86%;align-self:flex-start}.kkb.me{align-self:flex-end;flex-direction:row-reverse}
.kkb p{margin:0;padding:8px 13px;border-radius:16px;background:#FFFBEC;white-space:pre-wrap;overflow-wrap:anywhere;line-height:1.5;min-width:0}.kkb.me p{background:#CFE3D2}.kkb p.etc{color:#75604B}.kkb a{color:#1F6A71;text-decoration:underline;text-underline-offset:3px;cursor:pointer}
.kkb small{flex:none;color:#4F6570;font-size:12px;line-height:1.35}.kkb.me small{text-align:right}.kkb small i{display:block;font-style:normal;font-weight:700;color:#8A5F0C}
.kkn{flex:none;display:flex;align-items:center;gap:10px;padding:8px 14px;background:#FBF0CF;color:#5E430A;font-size:14px}.kkn span{flex:1}
.kkf{flex:none;display:flex;align-items:flex-end;gap:8px;padding:10px 14px 12px;border-top:1.5px solid #EFE5CC}.kkf textarea{flex:1;min-width:0;height:42px;max-height:140px;padding:9px 12px;border:1.5px solid #E3D8BC;border-radius:13px;background:#fff;font:inherit;line-height:1.45;color:#4A3827;resize:none}
.kkf button{flex:none;height:42px;padding:0 16px;border-radius:13px;background:#A5C77F;color:#263D15;font-weight:700}.kkf button:disabled{opacity:.45}
"""#

let kakaoJS = #"""
/* ===== 카톡: 이 맥의 카카오톡 앱을 앱 쪽(KakaoBridge)이 읽고 보냄. 내용은 레토에게 보내지 않음 ===== */
const KK={rooms:null,total:0,n:40,q:'',ask:0,room:null,token:0,msgs:null,draft:{},busy:false,note:null,err:null,last:0,faces:{}};
const kkOn=()=>paneOf().on==='retto:kakao'&&!$('pane').hidden&&!!$('kk');
const kkTint=n=>['#F8E2A0','#CFE3D2','#CFE6EE','#F6D5C6','#E4D8F0','#DDE8B8'][[...n].reduce((a,c)=>(a*31+c.codePointAt(0))>>>0,7)%6];
/* 얼굴 그림은 한 번만 받아 스타일로 넣어 둠. 없으면 방 이름 첫 글자 */
function kkFaces(){const w=[...new Set((KK.rooms||[]).map(r=>r.f).filter(f=>f&&!(f in KK.faces)))];if(w.length){w.forEach(f=>KK.faces[f]=false);post('kakao',{op:'faces',names:w})}}
const kkKey=r=>r.n+'\n'+r.p;
function kkAsk(auto){KK.last=Date.now();post('kakao',{op:'rooms',n:KK.n,q:KK.q,ask:++KK.ask,auto:!!auto})}
function kkOpened(){kkNews(0);post('kakao',{op:'seen'});KK.err=null;if(!KK.room)kkAsk();else if(!KK.token)kkOpen(KK.room)}
function kkOpen(r){KK.room=r;KK.token=0;KK.msgs=null;KK.note=null;KK.last=Date.now();post('kakao',{op:'open',n:r.n,p:r.p,v:r.v,i:KK.q?-1:r.i??-1,ask:++KK.ask});kkDraw()}
function kkBack(){KK.room=null;KK.token=0;KK.msgs=null;KK.note=null;post('kakao',{op:'leave'});kkAsk();kkDraw()}
function kkDraw(){if(paneOf().on==='retto:kakao'&&$('pbody'))drawKakao()}
const kkNote=()=>KK.note?`<div class="kkn" role="alert"><span>${esc(KK.note)}</span><button data-kk="app">카톡에서 열기</button><button data-kk="hush">닫기</button></div>`:'';
const kkLink=s=>esc(s).replace(/https?:\/\/[^\s<]+/g,u=>`<a data-kkurl="${u}">${u}</a>`);
function kkRows(){const l=KK.rooms;if(KK.err)return `<div class="pempty"><b>카톡을 보여 줄 수 없어요</b>${esc(KK.err.why)}<br>${KK.err.err==='permission'?'<button data-kk="allow">권한 열기</button>':'<button data-kk="app">카톡 열기</button>'} <button data-kk="again">다시 읽기</button></div>`;
 if(!l)return '<div class="pempty"><b>불러오는 중</b></div>';if(!l.length)return '<div class="pempty"><b>맞는 방이 없어요</b></div>';
 return l.map((r,i)=>`<button class="kkr" data-kkr="${i}"><i class="kkp${KK.faces[r.f]?' kkf-'+r.f:''}" style="background-color:${kkTint(r.n)}" aria-hidden="true">${KK.faces[r.f]?'':esc([...r.n][0]||'')}</i><b>${esc(r.n)}${r.p?`<small>${r.p}</small>`:''}</b><time>${esc(r.t)}</time><span>${esc(r.v.replace(/\s+/g,' '))}</span>${r.u?`<em aria-label="안 읽은 메시지 ${r.u}개">${r.u>999?'999+':r.u}</em>`:'<i></i>'}</button>`).join('')+(!KK.q&&KK.total>l.length?'<button class="kkmore" data-kk="more">방 더 보기</button>':'')}
function kkTalk(){const l=KK.msgs;if(!l)return '<div class="pempty"><b>방을 여는 중</b></div>';if(!l.length)return '<div class="pempty"><b>보여 줄 메시지가 없어요</b></div>';let w='';
 return l.map((m,i)=>{if(m.k==='day'||m.k==='notice'){w='';return `<div class="kkd">${esc(m.x)}</div>`}
  const head=!m.m&&m.w&&m.w!==w?`<div class="kkw">${esc(m.w)}</div>`:'';w=m.m?'':m.w;const x=l[i+1],show=m.t&&!(x&&x.t===m.t&&x.m===m.m&&x.w===m.w);
  return head+`<div class="kkb${m.m?' me':''}"><p${m.k==='text'?'':' class="etc"'}>${m.k==='file'?'파일: ':''}${kkLink(m.x)}</p><small>${m.u?`<i aria-label="안 읽은 사람 ${m.u}명">${m.u}</i>`:''}${show?esc(m.t):''}</small></div>`}).join('')}
/* 목록이 새로 그려져도 고르던 방에 커서를 둠. 순서가 바뀌면 그 방을 따라감. 이름이 같은 방이 있어 하나로 못 정하거나 방이 빠졌으면 아무 방도 고르지 않음 */
function kkFill(el,html){if(el&&el.dataset.sig!==html){const a=document.activeElement,on=el.contains(a)&&a.dataset.kkr!=null;el.dataset.sig=html;el.innerHTML=html;if(on){const b=el.querySelector(`[data-kkr="${kkFind(KK.cur)}"]`)||el;b.focus({preventScroll:true})}}}
function drawKakao(){const o=$('pbody'),key=KK.room?'r:'+kkKey(KK.room):'list';
 if(!$('kk')||$('kk').dataset.v!==key){
  o.innerHTML=KK.room?`<div class="kk" id="kk"><header class="kkh"><button data-kk="back">목록</button><b>${esc(KK.room.n)} ${KK.room.p?`<small>${KK.room.p}명</small>`:''}</b><button data-kk="app">카톡에서 열기</button></header><div class="kkm" id="kkm" role="log" aria-label="카톡 대화"></div><div id="kkn"></div><form class="kkf" id="kkf"><textarea id="kkt" aria-label="${esc(KK.room.n)}에 보낼 카톡" placeholder="카톡 보내기"></textarea><button type="submit">보내기</button></form></div>`
   :`<div class="kk" id="kk"><header class="kkh"><input id="kkq" type="search" aria-label="카톡 방 찾기" placeholder="방 이름으로 찾기"></header><div id="kkn"></div><div class="kkl" id="kkl" tabindex="-1"></div></div>`;
  $('kk').dataset.v=key;
  if(KK.room){const t=$('kkt'),k=key;t.value=KK.draft[k]||'';const fit=()=>{t.style.height='42px';t.style.height=Math.min(140,t.scrollHeight+3)+'px'};fit();
   t.oninput=()=>{KK.draft[k]=t.value;fit();kkState()};t.onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing&&e.keyCode!==229){e.preventDefault();kkSend()}};
   $('kkf').onsubmit=e=>{e.preventDefault();kkSend()};t.onfocus=()=>{KK.foc=true};t.onblur=()=>{KK.foc=false};
   // 커서는 방을 직접 눌러 열었거나, 여기 쓰던 중에 화면이 다시 그려졌을 때만 옮김.
   if(KK.grab||(KK.foc&&document.activeElement===document.body))t.focus();KK.grab=false}
  else{KK.foc=false;const q=$('kkq');q.value=KK.q;let h;q.oninput=()=>{clearTimeout(h);h=setTimeout(()=>{if(!q.isConnected)return;KK.q=q.value.trim();KK.rooms=null;kkAsk();kkDraw()},250)}}}
 kkFill($('kkn'),kkNote());
 if(KK.room){const m=$('kkm'),stay=m.dataset.sig&&m.scrollHeight-m.scrollTop-m.clientHeight>60,at=m.scrollTop;kkFill(m,kkTalk());m.scrollTop=stay?at:m.scrollHeight;kkState()}else kkFill($('kkl'),kkRows())}
function kkState(){const t=$('kkt');if(!t)return;t.readOnly=KK.busy;const b=$('kkf').querySelector('button');b.disabled=KK.busy||!KK.token||!t.value.trim();b.textContent=KK.busy?'보내는 중':'보내기'}
function kkSend(){const t=$('kkt');if(!t||KK.busy||!KK.token||!t.value.trim())return;KK.busy=true;KK.note=null;KK.sent='r:'+kkKey(KK.room);post('kakao',{op:'send',token:KK.token,t:t.value});kkDraw()}
/* 막대 단추의 새 카톡 수. 카톡 탭을 보고 있으면 본 것으로 함 */
function kkNews(n){const u=$('kknew'),b=u.closest('button');if(n&&kkOn()&&document.visibilityState==='visible'){post('kakao',{op:'seen'});n=0}u.hidden=!n;u.textContent=n>99?'99+':n;b.setAttribute('aria-label',n?`카톡, 새 메시지 ${n}개`:'카톡')}
function kakaoInfo(d){
 if(d.op==='news'){kkNews(d.n);return}
 if(d.op==='sent'){KK.busy=false;if(!d.err){delete KK.draft[KK.sent];const t=$('kkt');if(t&&$('kk').dataset.v===KK.sent){t.value='';t.oninput()}}else KK.note=(KK.room&&'r:'+kkKey(KK.room)===KK.sent?'':`"${KK.sent.slice(2).split('\n')[0]}" 방: `)+d.why;kkDraw();return}
 if(d.op==='rooms'){if(d.ask!==KK.ask||KK.room)return;if(d.err)KK.err=d;else{KK.err=null;KK.rooms=d.rooms;KK.total=d.total;kkFaces()}kkDraw();return}
 if(d.op==='faces'){const s=document.createElement('style');s.textContent=Object.entries(d.art).map(([n,u])=>{KK.faces[n]=true;return `.kkr .kkf-${n}{background-image:url(${u})}`}).join('');document.head.append(s);kkDraw();return}
 if(d.op==='open'){if(d.ask!==KK.ask)return;KK.room=null;KK.token=0;KK.note=d.why;kkAsk();kkDraw();return}
 if(d.op==='tick'){if(d.err==='gone'){if(KK.room&&d.token===KK.token&&!KK.busy){KK.token=0;if(kkOn()&&document.visibilityState==='visible')kkOpen(KK.room)}return}if(d.token===KK.token&&!KK.busy){KK.token=0;KK.note=d.why;kkState();kkDraw()}return}
 if(d.op==='room'){if(!KK.room||(d.ask?d.ask!==KK.ask:d.token!==KK.token))return;KK.token=d.token;KK.msgs=d.msgs;kkDraw()}}
$('pane').addEventListener('click',e=>{const u=e.target.closest('[data-kkurl]');if(u){post('link',{url:u.dataset.kkurl});return}
 const r=e.target.closest('[data-kkr]');if(r){const i=+r.dataset.kkr;KK.grab=true;kkOpen(Object.assign({i},KK.rooms[i]));return}
 const b=e.target.closest('[data-kk]');if(!b)return;const w=b.dataset.kk;
 if(w==='back')kkBack();else if(w==='more'){KK.n+=80;kkAsk()}else if(w==='again'){KK.err=null;KK.rooms=null;kkAsk();kkDraw()}else if(w==='hush'){KK.note=null;kkDraw()}else post('kakao',{op:w})});
/* 보고 있을 때만 새로 읽음: 방은 3초, 목록은 10초마다. 다른 탭으로 가면 방을 닫고, 돌아오면 다시 엶 */
setInterval(()=>{if(kkOn()&&document.visibilityState==='visible'){if(KK.room){if(KK.token&&!KK.busy)post('kakao',{op:'tick',token:KK.token});else if(!KK.token&&!KK.note&&Date.now()-KK.last>8000)kkOpen(KK.room)}else if(!KK.err&&Date.now()-KK.last>10000)kkAsk(true)}
 else if(KK.token&&!KK.busy){KK.token=0;post('kakao',{op:'leave'})}},3000);
"""#

func kakaoSelfTest() -> Bool {
    func word(_ text: String, _ left: Double, id: String = "") -> KakaoPiece { KakaoPiece(role: "AXStaticText", id: id, text: text, left: left) }
    func area(_ text: String, _ left: Double) -> KakaoPiece { KakaoPiece(role: "AXTextArea", text: text, left: left) }
    let preview = KakaoPiece(role: "AXScrollArea", children: [area("곧 가요", 0)])
    let row = kakaoRoom([word("모임 3", 73), word("12명", 175, id: "Count Label"), word("오후 10:11, 새 메시지", 245), preview, word("안읽음 128", 270)])
    let plain = kakaoRoom([word("하늘", 73), word("어제", 245), preview])
    guard row == KakaoRoom(name: "모임 3", people: 12, time: "오후 10:11", preview: "곧 가요", unread: 128),
          plain == KakaoRoom(name: "하늘", people: 0, time: "어제", preview: "곧 가요", unread: 0), kakaoRoom([word("하늘", 73)]) == nil else { return false }
    var who = ""
    let rows: [[KakaoPiece]] = [
        [KakaoPiece(role: "AXButton", label: "2026년 12월 28일 월요일")],
        [KakaoPiece(role: "AXButton", label: "프로필", left: 11), word("바다 2", 56), area("안녕", 61)],
        [area("또 왔어요", 61), word("오후 1:05, 안읽음 3", 140)],
        [area("네", 296), word("오전 9:07", 235)],
        [KakaoPiece(role: "AXGroup", left: 120, children: [word("견적.pdf", 130), word("용량: 1MB", 130)])],
        [KakaoPiece(role: "AXImage", left: 55)],
        [word("하늘님이 들어왔습니다.", 120)], []]
    let got = rows.map { kakaoMessage($0, who: &who) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("retto-kakao-faces-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in ["a.svg", "b-1.svg", "dj-kk.svg", "나쁜 이름.svg", "c.txt"] { try? Data("<svg/>".utf8).write(to: folder.appendingPathComponent(name)) }
    let faces = KakaoFaces(folder: folder)
    guard faces.names == ["a", "b-1"], faces.pick("하늘") == KakaoFaces(folder: folder).pick("하늘"), faces.names.contains(faces.pick("하늘")),
          faces.art(["a", "../a", "없음"]).keys.sorted() == ["a"], KakaoFaces(folder: folder.appendingPathComponent("x")).pick("하늘") == "" else { return false }
    return got == [KakaoMessage(kind: .day, text: "2026년 12월 28일 월요일"),
                   KakaoMessage(kind: .text, who: "바다 2", text: "안녕"),
                   KakaoMessage(kind: .text, who: "바다 2", text: "또 왔어요", time: "오후 1:05", unread: 3),
                   KakaoMessage(kind: .text, mine: true, text: "네", time: "오전 9:07"),
                   KakaoMessage(kind: .file, mine: true, text: "견적.pdf"),
                   KakaoMessage(kind: .image, text: "사진"),
                   KakaoMessage(kind: .notice, text: "하늘님이 들어왔습니다."), nil]
        && kakaoTitleFits("하늘", "하늘") && kakaoTitleFits("바다", "하늘, 바다") && !kakaoTitleFits("바다", "하늘") && !kakaoTitleFits("", "") && !kakaoTitleFits("산", "하늘, 바다")
        && kakaoSent("가", "가") && kakaoSent(String(repeating: "가", count: 150), String(repeating: "가", count: 400)) && !kakaoSent("가", String(repeating: "가", count: 400))
        && kakaoSame("가\n나 다", "가 나\u{200B}다\n") && !kakaoSame("가", "나")
}
