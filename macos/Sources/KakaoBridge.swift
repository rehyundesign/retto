import AppKit
import ApplicationServices
import CryptoKit
import os
import UniformTypeIdentifiers
// 이 맥에 켜진 카카오톡 앱을 손쉬운 사용으로 읽고, 직접 쓴 글을 대신 넣어 보냄.
// 카톡을 앞으로 가져오지 않음. 읽은 글은 화면에만 보내고 파일, 기록, AI 에는 넘기지 않음. 받은 사진은 자리(경로)와 크기만 설정에 적음.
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
    /// 사진과 파일만: 다시 읽어도 같은 것을 가리키는 이름표. 확실하지 않으면 빈 글이고, 그때는 받기를 막음.
    var id = ""
    /// 파일 용량이나 유효기간처럼 이름 말고 보여 줄 것.
    var info = ""
    var json: [String: Any] { ["k": kind.rawValue, "m": mine, "w": who, "x": text, "t": time, "u": unread, "id": id, "i": info] }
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
    case permission, off, list, room, twins, opened, draft, leftDraft, stuck, focus, send, unsure, long, gone, elsewhere, noMedia, noMenu, expired, noFile, already, folder, sheet, busySave, upload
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
        case .noMedia: return "카톡에서 이 사진이나 파일을 찾지 못했어요. 새 글이 많이 와서 위로 밀렸을 수 있어요."
        case .noMenu: return "카톡에서 저장 메뉴를 열지 못했어요. 한 번 더 눌러 주세요."
        case .expired: return "카톡이 저장하기를 보여 주지 않아요. 유효기간이 지났으면 받을 수 없어요."
        case .noFile: return "받은 파일을 찾지 못했어요. 지웠거나 옮겼으면 다시 받을 수 있어요."
        case .already: return "카톡에서 이미 받은 파일인데 다운로드 폴더에 없어요. 카톡에서 열어 주세요."
        case .folder: return "다운로드 폴더를 볼 수 없어요. 시스템 설정의 개인정보 보호에서 레토의 다운로드 폴더 접근을 켜 주세요."
        case .sheet: return "카톡에 파일을 넣지 못해서 보내지 않았어요. 다시 해 보고, 안 되면 카톡에서 보내 주세요."
        case .upload: return "카톡이 파일을 올리지 못했어요. 카톡에서 그 파일의 다시 보내기를 눌러 주세요."
        case .busySave: return "앞에 누른 것을 받는 중이에요. 끝난 뒤 다시 눌러 주세요."
        case .gone: return "방을 다시 여는 중이에요."
        case .draft: return "카톡에서 방금 이 방에 글을 치고 있어서 보내지 않았어요. 카톡에서 마저 보내거나 지운 뒤 다시 해 주세요."
        case .stuck: return "카톡 입력칸에 남은 글을 치우지 못해서 보내지 않았어요. 그 글은 레토에도 따로 보여 둘게요. 카톡 입력칸을 비운 뒤 다시 해 주세요."
        case .leftDraft: return "카톡 입력칸에 멘션(@)이나 이모티콘이 든 글이 남아 있어서 보내지 않았어요. 치우면 멘션과 그림이 사라져요. 카톡에서 그 글을 보내거나 지운 뒤 다시 해 주세요."
        case .focus: return "카톡에서 다른 칸을 쓰는 중이라 멈췄어요. 잠시 뒤 다시 해 주세요."
        case .send: return "보내지 못했어요. 쓴 글은 그대로 남겨 뒀어요."
        case .unsure: return "보냈는지 확인하지 못했어요. 두 번 보내지 않게 카톡에서 먼저 확인해 주세요."
        }
    }
}

// MARK: 읽은 조각을 뜻으로 바꾸기

func kakaoDigits(_ text: String) -> Int { Int(text.filter { $0.isASCII && $0.isNumber }) ?? 0 }

/// 보낸 글과 화면의 글을 견줄 때 줄바꿈과 빈칸 차이는 무시함.
func kakaoSame(_ a: String, _ b: String) -> Bool { kakaoPlain(a) == kakaoPlain(b) }
func kakaoPlain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "\u{FFFC}" && $0 != "\u{200B}" })) }

/// 대화에 보이는 글이 보낸 글인지. 긴 글은 카톡이 접어서 앞부분만 보일 수 있음.
func kakaoSent(_ shown: String, _ message: String) -> Bool {
    if kakaoSame(shown, message) { return true }
    let head = String(message.filter { !$0.isWhitespace }.prefix(100))
    return head.count == 100 && message.count > 300 && shown.filter { !$0.isWhitespace }.hasPrefix(head)
}

/// 레토가 이 방 입력칸에 넣고 보냈는지 확인 못 한 글의 지문. 글 원문은 남기지 않음.
func kakaoWroteMark(_ room: String, _ text: String) -> String {
    SHA256.hash(data: Data((room + "\n" + kakaoPlain(text)).utf8)).map { String(format: "%02x", $0) }.joined()
}
/// 카톡 입력칸의 글이 레토가 전에 이 방에 넣고 남은 글(카톡이 줄바꿈이나 빈칸을 바꾼 것 포함)인지.
/// 짧은 글("네")은 사람이 똑같이 쳤을 수 있어 4자 이상만, 이모티콘은 레토가 넣지 않으므로 섞이면 아님.
func kakaoWroteBefore(_ draft: String, room: String, _ marks: [String]) -> Bool {
    guard kakaoPlain(draft).count >= 4, !draft.unicodeScalars.contains("\u{FFFC}") else { return false }
    return marks.contains(kakaoWroteMark(room, draft))
}

/// 카톡 입력칸에 있던 글을 잠깐 치워도 되는지. 이모티콘이나 멘션(@이름)처럼 글자로 되돌릴 수 없는 것이 섞였으면 안 됨.
func kakaoCanSetAside(_ draft: String) -> Bool { !draft.unicodeScalars.contains("\u{FFFC}") && !draft.contains("@") }

/// 방 창 제목이 목록의 이름과 맞는지. 이름을 안 정한 단체방은 제목에 사람 이름이 일부만 나옴.
func kakaoTitleFits(_ title: String, _ name: String) -> Bool {
    if title == name { return !title.isEmpty }
    let people = Set(name.components(separatedBy: ", ")), shown = title.components(separatedBy: ", ")
    return people.count > 1 && shown.allSatisfy { !$0.isEmpty && people.contains($0) }
}

/// 목록의 미리보기가 방의 마지막 글 가운데 하나인지. 너무 짧은 글("네")은 다른 방에도 흔해서 믿지 않음.
func kakaoEndsWith(_ last: [String], _ preview: String) -> Bool {
    func plain(_ s: String) -> String { s.filter { !$0.isWhitespace && $0 != "…" } }
    let want = plain(preview)
    return want.count >= 6 && last.contains { plain($0).hasPrefix(want) }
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
/// 상대가 글을 치는 동안 카톡이 대화 끝에 잠깐 두는 줄. 사진이 아님.
func kakaoTypingRow(_ cell: [KakaoPiece]) -> Bool {
    cell.contains { $0.role == "AXImage" && $0.label.lowercased().hasPrefix("chatmsg bg typing") }
}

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
    // 줄에 이름이 없으면 누구인지 모르므로 앞에 말한 사람 이름을 쓰지 않음.
    if kakaoTypingRow(cell) {
        let name = names.first { !$0.isEmpty } ?? ""
        return KakaoMessage(kind: .notice, text: name.isEmpty ? "입력 중" : "\(name) 입력 중")
    }
    // 상대 말풍선은 프로필 사진 자리 바로 옆(55에서 61)에서, 내 말풍선은 80 넘어서 시작함.
    let mine = first.left > 70
    if mine { who = "" } else if let name = names.first(where: { !$0.isEmpty }) { who = name }
    var message = KakaoMessage(kind: .text, mine: mine, who: mine ? "" : who, time: time, unread: unread)
    let texts = body.filter { $0.role == "AXTextArea" && !$0.text.isEmpty }.map(\.text)
    if !texts.isEmpty { message.text = texts.joined(separator: "\n") }
    else if let file = body.first(where: { $0.role == "AXGroup" }) {
        message.kind = .file
        let words = file.children.filter { $0.role == "AXStaticText" && !$0.text.isEmpty }.map(\.text)
        message.text = words.first ?? "파일"
        message.info = words.dropFirst().filter { $0.hasPrefix("용량") || $0.hasPrefix("유효기간") || $0.contains("실패") }.joined(separator: ", ")
    } else { message.kind = .image; message.text = first.label.isEmpty ? "사진" : first.label }
    return message
}

/// 사진과 파일에 이름표를 붙임: 날짜, 보낸 사람, 시각, 그 안에서 몇 번째.
/// day 는 읽은 범위보다 위에 있던 날짜 줄. 못 찾았으면 "~" 이고, 그 이름표는 방을 열어 둔 동안에만 씀.
/// 맨 위 글과 같은 시각의 것은 앞이 잘려 몇 번째인지 알 수 없으므로 비워 둠. 시각은 이어진 말의 마지막 줄에만 있어 뒤에서 가져옴.
func kakaoLabeled(_ list: [KakaoMessage], day above: String = "~") -> [KakaoMessage] {
    var out = list, day = above.isEmpty ? "~" : above, counts: [String: Int] = [:], first: String?
    for i in out.indices {
        if out[i].kind == .day { day = out[i].text; first = ""; continue }
        if out[i].kind == .notice { continue }
        let time = out[i...].prefix { $0.kind != .day && $0.kind != .notice && $0.mine == out[i].mine && $0.who == out[i].who }.first { !$0.time.isEmpty }?.time ?? ""
        if first == nil { first = time }
        guard [.image, .file].contains(out[i].kind), !time.isEmpty, time != first else { continue }
        let base = [day, out[i].mine ? "나" : out[i].who, time, out[i].kind.rawValue, out[i].text].joined(separator: "|")
        counts[base, default: 0] += 1
        out[i].id = base + "|\(counts[base]!)"
    }
    return out
}

/// 카톡이 알려 준 용량("용량: 1.2MB")과 파일 크기가 맞는지. 이름만 같은 다른 파일을 가려냄.
func kakaoSizeFits(_ info: String, _ bytes: Int) -> Bool {
    guard let hit = info.range(of: "용량: *[0-9.,]+ *(bytes|KB|MB|GB)", options: [.regularExpression, .caseInsensitive]) else { return false }
    let word = info[hit].lowercased(), number = Double(word.filter { $0.isNumber || $0 == "." }) ?? -1
    let power = word.hasSuffix("gb") ? 3.0 : word.hasSuffix("mb") ? 2 : word.hasSuffix("kb") ? 1 : 0
    return [1000.0, 1024].contains { abs(Double(bytes) / pow($0, power) - number) <= 0.11 }
}

/// 눌러서 바로 열어도 되는 종류. 프로그램, 스크립트, 압축 파일, 웹 문서는 Finder 에서 보기만 함.
func kakaoSafeToOpen(_ url: URL) -> Bool {
    guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
    if [UTType.executable, .script, .html, .xml, .application].contains(where: { type.conforms(to: $0) }) { return false }
    return [UTType.image, .pdf, .audio, .movie, .presentation, .spreadsheet].contains { type.conforms(to: $0) }
        || ["txt", "md", "csv", "doc", "docx", "hwp", "hwpx", "pages"].contains(url.pathExtension.lowercased())
}

// MARK: 카톡 앱 다루기

protocol KakaoSource: AnyObject {
    /// 카톡을 앞에 두고 직접 쓰는 중. 이때는 저절로 방을 열거나 탭을 바꾸지 않음.
    var inUse: Bool { get }
    /// 클립보드를 잠깐 빌려 쓰는 중.
    var borrowing: Bool { get }
    func rooms(limit: Int, query: String, auto: Bool) throws -> (rooms: [KakaoRoom], total: Int)
    /// auto 는 끊긴 방에 저절로 다시 붙는 것.
    func open(_ room: KakaoRoom, at hint: Int?, auto: Bool) throws
    func messages(limit: Int) throws -> [KakaoMessage]
    func send(_ text: String) throws
    func send(files: [URL]) throws
    /// 보내려고 치웠다가 카톡 입력칸에 못 돌려놓은 글.
    func takeLeftover() -> String?
    /// 사진이나 파일을 카톡이 다운로드 폴더에 저장하게 함. 누르기 전의 폴더 모습을 돌려줌.
    func save(_ id: String) throws -> KakaoSaving
    /// 저장이 끝났거나 그만 기다릴 때 부름.
    func settle(_ files: [URL])
    /// 방 창을 앞으로 올리고 사용자에게 넘김. 그 뒤로 레토가 닫지 않음.
    func show()
    /// 사용자가 직접 카톡을 앞으로 부를 때. 쓰던 앱으로 되돌리지 않게 함.
    func freeFocus()
    func leave()
}

struct KakaoSaving {
    /// 저장하기를 누르기 전 다운로드 폴더에 있던 이름.
    var before: Set<String> = []
    var kind: KakaoMessage.Kind = .image
    var name = ""
    var info = ""
    /// 카톡이 전에 이미 받아 둔 것.
    var already = false
    /// 이미 받아 둔 사진을 카톡의 "폴더열기"로 찾은 것.
    var found: [URL] = []
}

func kakaoDownloads() -> URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads") }

/// 새로 생긴 이름 가운데 방금 받은 것. 사진과 동영상은 카톡이 KakaoTalk_ 으로 이름을 붙이고, 파일은 원래 이름(겹치면 뒤에 숫자)을 씀.
func kakaoArrived(_ now: Set<String>, _ saving: KakaoSaving) -> [String] {
    let new = now.subtracting(saving.before).filter { !$0.hasPrefix(".") }
    if saving.kind == .image { return new.filter { $0.hasPrefix("KakaoTalk_") }.sorted() }
    // 이름이 똑같거나, 겹쳐서 뒤에 번호만 붙은 것.
    let want = saving.name.precomposedStringWithCanonicalMapping as NSString
    let shape = "^" + NSRegularExpression.escapedPattern(for: want.deletingPathExtension) + "( ?\\([0-9]+\\)|[ _-][0-9]+)?$"
    return new.filter { let got = $0.precomposedStringWithCanonicalMapping as NSString
        return got.pathExtension.lowercased() == want.pathExtension.lowercased() && got.deletingPathExtension.range(of: shape, options: .regularExpression) != nil }.sorted()
}

/// 줄이 보이는 칸 가운데에 오는 스크롤 막대 값(0 맨 위, 1 맨 아래).
func kakaoScroll(line: CGRect, table: CGRect, view: CGRect) -> Double {
    guard table.height > view.height else { return 1 }
    return min(1, max(0, (line.midY - table.minY - view.height / 2) / (table.height - view.height)))
}

/// 대화에 보여 줄 수 있는 실제 사진과 동영상만.
func kakaoShowable(_ urls: [URL]) -> [URL] {
    urls.filter { url in
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) || type.conforms(to: .movie) else { return false }
        return (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }
}

/// 받은 사진의 자리. 레토를 껐다 켜도 다시 보여 주려고 설정에 적음.
/// 방 이름과 보낸 사람은 적지 않고, 알아볼 수 없게 바꾼 값(해시)과 파일 경로, 크기만 둠. 파일이 없어졌거나 바뀌었으면 잊음.
struct KakaoShelf {
    static let limit = 300
    private static let key = "RettoKakaoSaved"
    private let defaults: UserDefaults?
    private var order: [String] = []
    private var files: [String: [[String: Any]]] = [:]

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        for item in defaults?.array(forKey: Self.key) as? [[String: Any]] ?? [] {
            guard let id = item["id"] as? String, let list = item["files"] as? [[String: Any]], files[id] == nil else { continue }
            order.append(id); files[id] = list
        }
    }
    static func name(_ room: String, _ id: String) -> String {
        SHA256.hash(data: Data((room + "\n" + id).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private static func size(_ path: String) -> Int? { (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int }

    mutating func keep(_ room: String, _ id: String, _ urls: [URL]) {
        let name = Self.name(room, id), list = urls.compactMap { url in Self.size(url.path).map { ["path": url.path, "size": $0] as [String: Any] } }
        guard !list.isEmpty else { return }
        order.removeAll { $0 == name }
        order.append(name); files[name] = list
        while order.count > Self.limit { files[order.removeFirst()] = nil }
        defaults?.set(order.map { ["id": $0, "files": files[$0] ?? []] as [String: Any] }, forKey: Self.key)
    }
    func find(_ room: String, _ id: String) -> [URL]? {
        guard let list = files[Self.name(room, id)], !list.isEmpty else { return nil }
        let urls = list.compactMap { item -> URL? in
            guard let path = item["path"] as? String, let size = item["size"] as? Int, Self.size(path) == size else { return nil }
            return URL(fileURLWithPath: path)
        }
        return urls.count == list.count ? urls : nil
    }
}

/// 모든 함수는 한 줄로 된 뒤쪽 큐에서만 부름.
/// 카톡이 맨 앞일 때 친 키를 직접 쓰는 것으로 볼지. 방을 열거나 보내는 사이 카톡이 스스로 앞으로 나오면,
/// 레토에 치던 글자가 카톡으로 들어가 "쓰는 중"으로 잘못 막혔음(2026-12-29).
/// 앞으로 나오기 직전에 누른 손짓(클릭, ⌘, ⌃, ⌥, Enter)이 있거나, 나온 뒤 카톡을 눌렀거나, 돌려놓기(KakaoFocusGuard)가 끝나고도 계속 앞에 있으면 직접 쓰는 것임.
func kakaoByHand(came: Date, hand: Date, now: Date) -> Bool {
    hand.timeIntervalSince(came) > -KakaoFocusGuard.recent || now.timeIntervalSince(came) > KakaoFocusGuard.limit + 1
}

/// 카톡에 직접 키를 친 때. 카톡이 맨 앞인 동안 레토 밖에서 누른 키만 셈.
final class KakaoTyping {
    static let shared = KakaoTyping()
    private let lock = NSLock()
    private var last = Date.distantPast
    // 아래 값은 모두 메인에서만 씀.
    private var came = Date.distantPast, hand = Date.distantPast
    private var monitors: [Any] = []
    private var watcher: NSObjectProtocol?
    private init() {
        DispatchQueue.main.async {
            self.watcher = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == KakaoApp.bundle else { return }
                self?.came = Date()
            }
            if let away = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .flagsChanged], handler: { [weak self] in self?.saw($0) }) { self.monitors.append(away) }
            // 레토를 쓰다가 ⌘Tab 이나 단축키(⌃, ⌥)로 옮겨 가는 것. 트랙패드로 데스크톱을 넘긴 것은 몰라서, 그때는 5초 뒤부터 셈.
            if let here = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] in self?.saw($0); return $0 }) { self.monitors.append(here) }
        }
    }
    private func saw(_ event: NSEvent) {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == KakaoApp.bundle
        switch event.type {
        case .leftMouseDown: hand = Date()
        case .flagsChanged: if [54, 55, 58, 59, 61, 62].contains(event.keyCode) { hand = Date() }
        case .keyDown:
            // 실행기에서 Enter 로 카톡을 고른 것. 카톡 안의 Enter 는 옮겨 간 손짓이 아님.
            if !front { if [36, 76].contains(event.keyCode) { hand = Date() }; return }
            guard kakaoByHand(came: came, hand: hand, now: Date()) else { return }
            lock.lock(); last = Date(); lock.unlock()
        default: break
        }
    }
    /// 마지막으로 직접 친 뒤 지난 시간.
    var since: TimeInterval { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(last) }
    /// 최근 몇 초 안에 카톡에 직접 키를 쳤는지.
    func recently(_ seconds: TimeInterval = 8) -> Bool { since < seconds }
}

final class KakaoApp: KakaoSource {
    static let bundle = "com.kakao.KakaoTalkMac"
    var inUse: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundle }
    private let typing = KakaoTyping.shared
    /// 못 보낸 까닭을 찾는 기록. 방 이름과 글은 남기지 않고 길이와 상태만 적음.
    /// 보는 법: log show --last 1d --predicate 'subsystem == "com.luxia.retto" AND category == "kakao"'
    private let log = Logger(subsystem: "com.luxia.retto", category: "kakao")
    /// 레토가 카톡 입력칸에 넣고 아직 보낸 것을 확인 못 한 글의 지문(방 이름과 글의 해시). 원문은 남기지 않음.
    /// 입력칸에 남으면 다음 보내기 때 쓰던 글로 오해하지 않고 비움. 보낸 것이 확인되면 지움. 레토를 다시 켜도 알아보게 저장, 최근 5개만.
    private var wrote: [String] {
        get { UserDefaults.standard.stringArray(forKey: "kakao.wrote") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(5)), forKey: "kakao.wrote") }
    }
    private var pid: pid_t = 0
    /// 목록 창을 뒤에서 열어 본 때. 저절로 읽을 때마다 키를 보내지 않게 함.
    private var opening = Date.distantPast
    private var mainWindow: AXUIElement?
    private var roomWindow: AXUIElement?
    private var roomName = ""
    private var listName = ""
    private var openedHere = false
    /// 읽은 범위보다 위쪽의 마지막 날짜 줄. 줄 번호까지 훑어 둔 데를 기억해 새 줄만 더 봄.
    private var above = (rows: 0, upTo: 0, day: "")
    /// 스크롤을 보던 자리로 돌리는 일. 저장이 끝나기 전에 돌리면 그 줄이 사라져 카톡이 저장하지 않음(2026-12-28 확인).
    private var back: (() -> Void)?
    func settle(_ files: [URL] = []) {
        back?(); back = nil
        guard let view = finderView else { return }
        finderView = nil
        // 카톡이 저장한 것을 Finder 에서 골라 보일 때까지 잠깐 기다렸다가 정리함.
        if !files.isEmpty { _ = waitFor(1) { windows(view.root).contains { Set(chosen($0)) == Set(files) } } }
        tidy(view, files)
    }
    /// 클립보드를 빌려 쓰는 중.
    private(set) var borrowing = false
    /// "카톡에서 열기"로 넘긴 방 창. 다시 들어올 때 같은 방으로 알아봄.
    private var handed: (window: AXUIElement, room: String)?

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
            forget()
            throw KakaoProblem.off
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

    private func roomTable(switchTab: Bool = true, auto: Bool = false) throws -> (window: AXUIElement, table: AXUIElement) {
        let root = try root()
        if let known = mainWindow, text(known, "AXIdentifier") != "Main Window" { mainWindow = nil }
        if mainWindow == nil { mainWindow = windows(root).first { text($0, "AXIdentifier") == "Main Window" } }
        if mainWindow == nil { mainWindow = hiddenWindow { text($0, "AXIdentifier") == "Main Window" } }
        // 목록 창이 닫혀 있으면 뒤에서 엶. ⌘2(채팅)를 카톡에만 보내면 보던 화면과 앞에 있는 앱이 그대로임. 메뉴를 누르면 화면이 넘어가서 안 씀.
        if mainWindow == nil, switchTab, !auto || Date().timeIntervalSince(opening) > 60 {
            opening = Date()
            for down in [true, false] {
                let key = CGEvent(keyboardEventSource: nil, virtualKey: 19, keyDown: down)
                key?.flags = .maskCommand
                key?.postToPid(pid)
            }
            _ = waitFor(3) {
                mainWindow = windows(root).first { text($0, "AXIdentifier") == "Main Window" } ?? hiddenWindow { text($0, "AXIdentifier") == "Main Window" }
                return mainWindow != nil
            }
        }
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
        // 저절로 자주 읽을 때는 지키지 않음. 그사이 직접 카톡으로 간 것을 되돌리지 않게.
        if auto { return try readRooms(limit: limit, query: query, auto: true) }
        return try focus.during { try readRooms(limit: limit, query: query, auto: false) }
    }
    private func readRooms(limit: Int, query: String, auto: Bool) throws -> (rooms: [KakaoRoom], total: Int) {
        let rows = children(try roomTable(switchTab: !auto || !inUse, auto: auto).table)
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

    private let focus = KakaoFocusGuard()
    func freeFocus() { focus.stop() }
    func open(_ room: KakaoRoom, at hint: Int?, auto: Bool) throws { try focus.during { try openRoom(room, at: hint, auto: auto) } }
    private func openRoom(_ room: KakaoRoom, at hint: Int?, auto: Bool) throws {
        leave()
        let (window, table) = try roomTable(auto: auto)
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
        let usedBefore = inUse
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
        let fits = kakaoTitleFits(title, room.name)
        // 이름 없는 단체방이 카톡에 이미 열려 있던 경우: 카톡이 내내 뒤에 있었으면 그사이 다른 창을 누를 수 없으므로,
        // 고른 줄에서 엔터를 눌러 초점이 간 이 창이 그 방임. 카톡을 쓰는 중이었으면 마지막 글이 목록의 미리보기와 같을 때만 믿음.
        let sameTalk = fits && !fresh && ((!usedBefore && !inUse) || kakaoEndsWith(ending(opened), seen.preview))
        guard fits, title == room.name || fresh || sameTalk || handed.map({ CFEqual($0.window, opened) && $0.room == room.name }) == true else {
            // 잘못 열린 방은 바로 닫음. 원래 열려 있던 창은 그대로 둠.
            if fresh, input(opened).flatMap(typed)?.isEmpty == true, let close = element(opened, "AXCloseButton") { press(close) }
            throw fresh ? KakaoProblem.room : KakaoProblem.opened
        }
        roomWindow = opened
        roomName = title
        listName = room.name
        above = (0, 0, "")
        openedHere = fresh
    }

    /// 방의 마지막 글 몇 개.
    private func ending(_ window: AXUIElement) -> [String] {
        guard let table = child(window, where: { text($0, "AXRole") == "AXTable" }) else { return [] }
        let origin = left(table)
        var who = ""
        return children(table).suffix(8).compactMap { kakaoMessage(cell($0, origin: origin), who: &who) }.filter { $0.kind == .text }.suffix(3).map(\.text)
    }

    /// 입력칸의 글. 읽지 못했으면 nil(빈 글로 보지 않음).
    private func typed(_ box: AXUIElement) -> String? { value(box, "AXValue") as? String }

    private func write(_ box: AXUIElement, _ text: String) { AXUIElementSetAttributeValue(box, "AXValue" as CFString, text as CFString) }

    /// 쓰던 글이 있으면 비우고 그 글을 돌려줌. 끝나면 putBack 으로 돌려놓음. 카톡에서 이 칸에 쓰는 중이면 건드리지 않음.
    private func setAside(_ box: AXUIElement, _ root: AXUIElement) throws -> String {
        guard let draft = typed(box) else { throw KakaoProblem.send }
        if draft.isEmpty { return "" }
        // 쓰는 중: 카톡이 맨 앞이고 초점이 이 칸이며, 방금 카톡에 실제로 키를 쳤을 때만. 레토가 남긴 글을 고치는 중이어도 건드리지 않음.
        let front = inUse, since = typing.since, focused = element(root, "AXFocusedUIElement").map { CFEqual($0, box) } ?? false
        func note(_ why: String) {
            log.notice("\(why, privacy: .public): 남은 글 \(draft.count, privacy: .public)자, 지금 \(self.typed(box)?.count ?? -1, privacy: .public)자, 카톡이 앞 \(front, privacy: .public), 초점 \(focused, privacy: .public), 직접 친 지 \(Int(min(since, 9999)), privacy: .public)초")
        }
        if front, focused, typing.recently() { note("쓰는 중이라 막음"); throw KakaoProblem.draft }
        // 레토가 전에 이 방에 넣고 남은 글이면 쓰던 글이 아님. 비우고 돌려놓지 않음.
        let mine = kakaoWroteBefore(draft, room: roomName, wrote)
        guard mine || kakaoCanSetAside(draft) else { note("멘션이나 이모티콘이라 막음"); throw KakaoProblem.leftDraft }
        // 카톡이 바빠 한 번에 안 비워질 때가 있어 한 번 더 함. 그사이 글이 달라졌으면 누가 쓰는 것이라 건드리지 않음.
        write(box, "")
        var empty = waitFor(1) { typed(box)?.isEmpty == true }
        if !empty, typed(box) == draft { write(box, ""); empty = waitFor(1.5) { typed(box)?.isEmpty == true } }
        guard empty else {
            note("남은 글을 못 치움")
            // 카톡이 뒤늦게 비울 수도 있어, 지금 그대로 보여도 레토가 보여 주게 남겨 둠.
            if !mine, !kakaoSame(draft, "") { leftover = draft }
            throw KakaoProblem.stuck
        }
        // 빈칸이나 줄바꿈만 있던 것과 레토가 남긴 글은 돌려놓지 않음.
        return mine || kakaoSame(draft, "") ? "" : draft
    }
    /// 그사이 새로 쓴 글이 있거나 창이 닫혔으면 덮지 않고, 레토가 보여 주게 남겨 둠.
    private func putBack(_ draft: String, _ box: AXUIElement) {
        guard !draft.isEmpty else { return }
        if waitFor(1, { typed(box)?.isEmpty == true }) { write(box, draft); if waitFor(1, { typed(box) == draft }) { return } }
        leftover = draft
    }
    private var leftover: String?
    func takeLeftover() -> String? { defer { leftover = nil }; return leftover }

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
        let rows = children(table)
        return kakaoLabeled(rows.suffix(limit).compactMap { kakaoMessage(cell($0, origin: origin), who: &who) }, day: dayAbove(rows, max(0, rows.count - limit)))
    }

    /// 말이 많은 방은 최근 50줄 안에 날짜 줄이 없어서, 그 위에서 가장 가까운 날짜 줄을 찾음.
    private func dayAbove(_ rows: [AXUIElement], _ start: Int) -> String {
        // 줄이 줄었거나 옛 대화가 한꺼번에 불러와졌으면 처음부터 다시 봄.
        if rows.count < above.rows || rows.count > above.rows + 30 || start < above.upTo { above = (rows.count, 0, "") }
        above.rows = rows.count
        for i in stride(from: start - 1, through: max(above.upTo, start - 300), by: -1) {
            let label = children(rows[i]).first.map(children)?.first { text($0, "AXRole") == "AXButton" }.map { text($0, "AXDescription") } ?? ""
            if label.range(of: "^\\d{4}년 ", options: .regularExpression) != nil { above.day = label; break }
        }
        above.upTo = start
        return above.day
    }
    /// 정해진 줄부터 끝까지. 새 줄이 생겨도 시작이 그대로라, 앞뒤로 세어 견줄 수 있음.
    private func since(_ start: Int, _ table: AXUIElement) -> [KakaoMessage] {
        let origin = left(table)
        var who = ""
        return children(table).dropFirst(start).compactMap { kakaoMessage(cell($0, origin: origin), who: &who) }
    }

    /// 우클릭 메뉴. 첫 번에 안 나올 때가 있어 세 번까지 다시 엶.
    private func menu(_ target: AXUIElement, in window: AXUIElement, root: AXUIElement) -> AXUIElement? {
        func look(_ parent: AXUIElement, _ depth: Int) -> AXUIElement? {
            for kid in children(parent) {
                let role = text(kid, "AXRole")
                if role == "AXMenu" { return kid }
                if depth > 0, role != "AXMenuBar", role != "AXTable" || depth > 2, let hit = look(kid, depth - 1) { return hit }
            }
            return nil
        }
        for _ in 0..<3 {
            AXUIElementPerformAction(target, "AXShowMenu" as CFString)
            var found: AXUIElement?
            // 메뉴는 누른 칸 바로 아래나 창 아래에 붙음.
            if waitFor(0.7, { found = look(target, 1) ?? look(window, 1) ?? look(root, 0); return found != nil }) { return found }
        }
        return nil
    }
    private func frame(_ element: AXUIElement) -> CGRect {
        var point = CGPoint.zero, size = CGSize.zero
        if let raw = value(element, "AXPosition"), CFGetTypeID(raw) == AXValueGetTypeID() { AXValueGetValue(raw as! AXValue, .cgPoint, &point) }
        if let raw = value(element, "AXSize"), CFGetTypeID(raw) == AXValueGetTypeID() { AXValueGetValue(raw as! AXValue, .cgSize, &size) }
        return CGRect(origin: point, size: size)
    }
    /// 카톡은 화면에 보이는 줄에서만 우클릭 메뉴를 엶. 위로 지나간 사진을 누르면 "찾지 못했어요"가 되던 까닭(2026-12-28 확인:
    /// 안 보이는 줄 7개 모두 실패, 스크롤하면 10개 모두 바로 열림). 그 줄까지 스크롤하고, 보던 자리로 돌리는 일을 돌려줌.
    private func scroll(to row: AXUIElement, in table: AXUIElement) -> () -> Void {
        guard let area = element(table, "AXParent"), let bar = element(area, "AXVerticalScrollBar"), let old = value(bar, "AXValue") as? Double else { return {} }
        let view = frame(area), line = frame(row)
        if line.minY >= view.minY, line.maxY <= view.maxY { return {} }
        AXUIElementSetAttributeValue(bar, "AXValue" as CFString, kakaoScroll(line: line, table: frame(table), view: view) as CFNumber)
        _ = waitFor(1) { let now = frame(row); return now.midY > view.minY && now.midY < view.maxY }
        usleep(150_000)
        let mine = value(bar, "AXValue") as? Double
        return { [weak self] in
            // 그사이 직접 스크롤했으면 그대로 둠.
            guard let self, let mine, let now = self.value(bar, "AXValue") as? Double, abs(now - mine) < 0.02 else { return }
            AXUIElementSetAttributeValue(bar, "AXValue" as CFString, old as CFNumber)
        }
    }

    /// 누르기 전 Finder 의 모습. 카톡은 저장할 때도, "폴더열기"를 누를 때도 Finder 에서 그 사진을 골라 둠(2026-12-28 확인).
    private struct FinderView {
        let root: AXUIElement, pid: pid_t, windows: [AXUIElement], numbers: Set<Int>, front: NSRunningApplication?
        /// 비우지 못해 그대로 골라져 있는 사진. 다른 사진일 수 있어 답으로 쓰지 않음.
        let stuck: Set<URL>
    }
    private var finderView: FinderView?
    private static let finder = "com.apple.finder"

    private func watchFinder() -> FinderView? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.finder).first else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier), list = windows(root)
        // 전에 골라 둔 카톡 사진이 남아 있으면 이번 것과 구분할 수 없어 선택을 비움. 카톡 사진이 아닌 선택은 건드리지 않음.
        for window in list where !kakaoNamed(chosen(window)).isEmpty { clear(window) }
        return FinderView(root: root, pid: app.processIdentifier, windows: list, numbers: Self.windowNumbers(app.processIdentifier),
                          front: NSWorkspace.shared.frontmostApplication, stuck: Set(list.flatMap(chosen)))
    }
    private func kakaoNamed(_ urls: [URL]) -> [URL] { urls.filter { $0.lastPathComponent.hasPrefix("KakaoTalk_") } }
    private func clear(_ window: AXUIElement) {
        func walk(_ element: AXUIElement, _ depth: Int) {
            for name in ["AXSelectedRows", "AXSelectedChildren"] {
                // 고른 것이 모두 카톡 사진일 때만 비움. 옆 막대나 상위 폴더, 다른 파일과 함께 고른 것은 그대로 둠.
                guard let rows = value(element, name) as? [AXUIElement], !rows.isEmpty, rows.count <= 30,
                      rows.allSatisfy({ let own = self.files($0); return !own.isEmpty && self.kakaoNamed(own).count == own.count }) else { continue }
                AXUIElementSetAttributeValue(element, name as CFString, [] as CFArray)
            }
            if depth > 0 { children(element).prefix(40).forEach { walk($0, depth - 1) } }
        }
        walk(window, 7)
        _ = waitFor(0.5) { kakaoNamed(chosen(window)).isEmpty }
    }

    /// 새로 골라진 카톡 사진만 이 사진으로 봄. 확실하지 않으면 빈 목록이고, 화면에 찾지 못했다고 알림.
    private func reveal(_ press: () -> Void) -> [URL] {
        guard let view = watchFinder() else { press(); return [] }
        press()
        var hit: [URL] = [], since = Date()
        _ = waitFor(4) {
            let now = windows(view.root).lazy.map { self.chosen($0) }.first { !$0.isEmpty && self.kakaoNamed($0).count == $0.count && view.stuck.isDisjoint(with: $0) } ?? []
            if now != hit { hit = now; since = Date() }
            return !hit.isEmpty && Date().timeIntervalSince(since) > 0.25
        }
        tidy(view, hit)
        return hit
    }
    /// 이 사진을 보여 주려고 방금 생긴 Finder 창만 닫고, Finder 가 앞으로 나왔으면 쓰던 앱으로 돌아옴.
    /// 다른 데스크톱에 있던 창이나 그사이 직접 연 창은 그대로 둠.
    private func tidy(_ view: FinderView, _ files: [URL]) {
        if !files.isEmpty, Self.windowNumbers(view.pid).subtracting(view.numbers).count == 1,
           let made = windows(view.root).first(where: { window in !view.windows.contains { CFEqual($0, window) } }), Set(chosen(made)) == Set(files),
           // 탭이 있는 창은 닫으면 다른 탭까지 닫힐 수 있음.
           !children(made).contains(where: { text($0, "AXRole") == "AXTabGroup" }),
           let close = element(made, "AXCloseButton") { press(close) }
        // 사진을 못 찾았으면 그사이 직접 Finder 로 간 것일 수 있어 그대로 둠.
        guard !files.isEmpty, view.front?.bundleIdentifier != Self.finder, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finder else { return }
        // 레토에서 누른 것이면 레토가 스스로 앞으로 나옴. 다른 앱을 대신 올리는 것은 맥이 막을 때가 있음.
        DispatchQueue.main.async { if view.front?.processIdentifier == getpid() { NSApp.activate(ignoringOtherApps: true) } else { view.front?.activate(options: []) } }
    }
    /// 모든 데스크톱에 있는 보통 창의 번호.
    private static func windowNumbers(_ pid: pid_t) -> Set<Int> {
        Set((CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 ? $0[kCGWindowNumber as String] as? Int : nil })
    }
    /// Finder 의 줄이나 칸 하나가 가리키는 파일.
    private func files(_ element: AXUIElement, _ depth: Int = 4) -> [URL] {
        var out: [URL] = []
        if let url = value(element, "AXURL") as? NSURL, let path = url.filePathURL { out.append(path) }
        if depth > 0 { for kid in children(element) { out += files(kid, depth - 1).filter { !out.contains($0) } } }
        return out
    }
    /// Finder 창에서 고른 사진과 동영상.
    private func chosen(_ window: AXUIElement) -> [URL] {
        var out: [URL] = [], left = 400
        func walk(_ element: AXUIElement, _ depth: Int) {
            left -= 1
            guard left > 0 else { return }
            for name in ["AXSelectedRows", "AXSelectedChildren"] {
                for row in (value(element, name) as? [AXUIElement] ?? []).prefix(30) { out += files(row).filter { !out.contains($0) } }
            }
            if depth > 0 { children(element).prefix(40).forEach { walk($0, depth - 1) } }
        }
        walk(window, 7)
        return kakaoShowable(out)
    }

    private func item(_ menu: AXUIElement, _ names: [String]) -> AXUIElement? {
        children(menu).first { names.contains(text($0, "AXTitle")) && (value($0, "AXEnabled") as? Bool ?? false) }
    }
    private func dismiss(_ menu: AXUIElement) { AXUIElementPerformAction(menu, "AXCancel" as CFString) }

    func save(_ id: String) throws -> KakaoSaving { try focus.during { try saveMedia(id) } }
    private func saveMedia(_ id: String) throws -> KakaoSaving {
        let window = try currentRoom(), root = try root()
        guard let before = try? FileManager.default.contentsOfDirectory(atPath: kakaoDownloads().path) else { throw KakaoProblem.folder }
        guard !id.isEmpty, let table = child(window, where: { text($0, "AXRole") == "AXTable" }) else { throw KakaoProblem.noMedia }
        // 그사이 새 글로 줄이 밀렸을 수 있어, 이름표를 새로 읽어 맞는 줄을 찾음.
        let origin = left(table), all = children(table), rows = Array(all.suffix(50))
        var who = "", kept: [(row: AXUIElement, message: KakaoMessage)] = []
        for row in rows { if let message = kakaoMessage(cell(row, origin: origin), who: &who) { kept.append((row, message)) } }
        let labeled = kakaoLabeled(kept.map(\.message), day: dayAbove(all, max(0, all.count - 50)))
        guard let at = labeled.firstIndex(where: { $0.id == id }), let box = children(kept[at].row).first else { throw KakaoProblem.noMedia }
        var saving = KakaoSaving(before: Set(before), kind: labeled[at].kind, name: labeled[at].text, info: labeled[at].info)
        settle()
        back = scroll(to: kept[at].row, in: table)
        var waiting = false
        defer { if !waiting { settle() } }
        guard let menu = menu(box, in: window, root: root) else { throw KakaoProblem.noMenu }
        if let press = item(menu, ["저장하기", "저장", "모두 저장하기", "모두 저장", "전체 저장"]) {
            finderView = saving.kind == .image ? watchFinder() : nil
            self.press(press); waiting = true
            return saving
        }
        // 전에 받은 것이면 "폴더열기"(사진)나 "열기"(파일)만 있음.
        saving.already = item(menu, ["폴더열기", "열기"]) != nil
        if saving.kind == .image, let folder = item(menu, ["폴더열기"]) { saving.found = reveal { self.press(folder) } } else { dismiss(menu) }
        guard saving.already else { throw KakaoProblem.expired }
        return saving
    }

    func send(files: [URL]) throws { try focus.during { try sendFiles(files) } }
    private func sendFiles(_ files: [URL]) throws {
        let window = try currentRoom(), root = try root()
        func sheet() -> AXUIElement? { children(window).first { text($0, "AXRole") == "AXSheet" } }
        guard !files.isEmpty, let box = input(window), let table = child(window, where: { text($0, "AXRole") == "AXTable" }) else { throw KakaoProblem.sheet }
        guard sheet() == nil else { throw KakaoProblem.sheet }
        let draft = try setAside(box, root)
        defer { putBack(draft, box) }
        guard let menu = menu(box, in: window, root: root) else { throw KakaoProblem.sheet }
        // 카톡은 파일을 클립보드로만 받음. 잠깐 빌려 쓰고 원래 것으로 돌려놓음.
        borrowing = true
        defer { borrowing = false }
        let board = NSPasteboard.general
        let saved = (board.pasteboardItems ?? []).map { old -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        board.clearContents()
        board.writeObjects(files.map { $0 as NSURL })
        // 클립보드 기록 앱이 이 파일을 남기지 않게 함.
        board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        let mine = board.changeCount
        func restore() {
            // 그사이 직접 복사한 것이 있으면 건드리지 않음.
            guard board.changeCount == mine else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        guard let paste = item(menu, ["붙여넣기"]) else { dismiss(menu); restore(); throw KakaoProblem.sheet }
        press(paste)
        let names = files.map { $0.lastPathComponent.precomposedStringWithCanonicalMapping }.sorted()
        /// 확인 창에 뜬 파일 이름. 내가 넣은 것과 똑같을 때만 보냄.
        func listed(_ sheet: AXUIElement) -> [String] {
            guard let list = child(sheet, where: { text($0, "AXRole") == "AXTable" }) else { return [] }
            return children(list).filter { text($0, "AXRole") == "AXRow" }
                .compactMap { children($0).first.flatMap { children($0).first { text($0, "AXRole") == "AXStaticText" } }.map { text($0, "AXValue").precomposedStringWithCanonicalMapping } }.sorted()
        }
        let ready = waitFor(5) { sheet().map { listed($0) == names } ?? false }
        restore()
        borrowing = false
        func cancel() { if let open = sheet(), let button = children(open).first(where: { text($0, "AXTitle") == "취소" }) { press(button) } }
        guard ready, let open = sheet(), text(window, "AXTitle") == roomName,
              let button = children(open).first(where: { text($0, "AXTitle") == "\(files.count)개 전송" }) else { cancel(); throw KakaoProblem.sheet }
        // 같은 줄부터 세어 견줌. 예전에 보낸 사진이나 예전에 실패한 줄을 이번 것으로 보지 않게 함.
        let start = max(0, children(table).count - 30)
        func sent(_ list: [KakaoMessage]) -> Int { list.filter { $0.mine && [.image, .file].contains($0.kind) }.count }
        func failed(_ list: [KakaoMessage]) -> Int { list.filter { $0.mine && $0.info.contains("실패") }.count }
        let old = since(start, table), oldSent = sent(old), oldFailed = failed(old)
        press(button)
        if waitFor(15, { sheet() == nil && sent(since(start, table)) > oldSent }) {
            // 바로 실패하는 것만 잡음. 큰 파일은 올리는 데 오래 걸려 끝까지 기다리지 않음.
            if waitFor(1.5, { failed(since(start, table)) > oldFailed }) { throw KakaoProblem.upload }
            return
        }
        if sheet() != nil { cancel(); throw KakaoProblem.sheet }
        throw KakaoProblem.unsure
    }

    func show() {
        guard let window = try? currentRoom() else { return }
        focus.stop()
        handed = (window, listName)
        openedHere = false
        // 다른 데스크톱에 있으면 앞으로 오라는 말만으로는 안 나올 때가 있어 앱 열기를 씀. 앱이 앞에 온 뒤 방 창을 맨 위로 올림.
        if let url = NSRunningApplication(processIdentifier: pid)?.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, "AXFrontmost" as CFString, kCFBooleanTrue)
        _ = waitFor(2) { value(app, "AXFrontmost") as? Bool == true }
        _ = waitFor(1.5) {
            AXUIElementPerformAction(window, "AXRaise" as CFString)
            AXUIElementSetAttributeValue(window, "AXMain" as CFString, kCFBooleanTrue)
            usleep(150_000)
            return element(app, "AXFocusedWindow").map { CFEqual($0, window) } ?? false
        }
    }

    func send(_ message: String) throws { try focus.during { try sendText(message) } }
    private func sendText(_ message: String) throws {
        let window = try currentRoom(), root = try root()
        guard let box = input(window), let button = children(window).first(where: { text($0, "AXRole") == "AXButton" && text($0, "AXTitle") == "전송" }) else { throw KakaoProblem.send }
        guard let table = child(window, where: { text($0, "AXRole") == "AXTable" }) else { throw KakaoProblem.send }
        // 카톡이 스스로 앞에 나와 있으면 치던 글자가 섞일 수 있어, 쓰던 앱으로 돌아갈 때까지 잠깐 기다림.
        if inUse, !typing.recently() { _ = waitFor(2) { !inUse } }
        let draft = try setAside(box, root)
        defer { putBack(draft, box) }
        // 상대의 "입력 중" 줄은 보내는 사이 생기거나 없어져서 빼고 셈.
        func count() -> Int {
            let rows = children(table)
            return rows.count - rows.suffix(4).filter { kakaoTypingRow(cell($0)) }.count
        }
        let before = count()
        // 대화 끝 쪽에 새 줄로 생긴 내 글만 보낸 것으로 봄.
        func landed() -> Bool {
            // 넣은 글이 입력칸에 남아 있으면, 대화에 같은 옛 글이 있어도 보낸 것이 아님.
            guard let now = typed(box), !kakaoSame(now, message) else { return false }
            return count() > before && ((try? messages(limit: 8)) ?? []).contains { $0.mine && kakaoSent($0.text, message) }
        }
        // 레토가 넣은 글일 때만 비움. 그사이 카톡에 직접 쓴 글은 지우지 않음.
        func clear() { if let now = typed(box), kakaoSame(now, message) { AXUIElementSetAttributeValue(box, "AXValue" as CFString, "" as CFString) } }
        let mark = kakaoWroteMark(roomName, message)
        wrote = wrote.filter { $0 != mark } + [mark]
        // 나갈 때 입력칸에 이 글이 그대로 남아 있을 때만 지문을 둠. 비웠거나 보냈으면 지움(사람이 나중에 같은 글을 써도 지우지 않게).
        defer { if typed(box).map({ kakaoSame($0, message) }) != true { wrote = wrote.filter { $0 != mark } } }
        AXUIElementSetAttributeValue(box, "AXValue" as CFString, message as CFString)
        let ready = waitFor(1) { typed(box).map { kakaoSame($0, message) } == true && (value(button, "AXEnabled") as? Bool ?? false) }
        guard ready, text(window, "AXTitle") == roomName else { clear(); throw KakaoProblem.send }
        // 카톡은 보내고도 오류를 돌려줌(26.11.0). 돌려준 값 대신 대화에 생긴 글로 판단하고, 다시 누르지 않음.
        press(button)
        if waitFor(5, landed) { wrote = wrote.filter { $0 != mark }; return }
        guard let left = typed(box), kakaoSame(left, message) else { throw KakaoProblem.unsure }
        clear()
        throw landed() ? KakaoProblem.unsure : KakaoProblem.send
    }

    /// 레토가 연 방만 닫음. 쓰던 글이 있으면 그대로 둠.
    func leave() {
        defer { roomWindow = nil; roomName = ""; openedHere = false }
        guard openedHere, let window = roomWindow, text(window, "AXTitle") == roomName,
              input(window).flatMap(typed)?.isEmpty == true, let close = element(window, "AXCloseButton") else {
            // 열린 채 두는 방은 기억해 둠. 다시 누르면 같은 방으로 알아봄.
            if let window = roomWindow, !roomName.isEmpty { handed = (window, listName) }
            return
        }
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
    var inUse = false
    let borrowing = false
    var leftover: String?
    func takeLeftover() -> String? { defer { leftover = nil }; return leftover }
    var saving = KakaoSaving()
    var opened: String?
    private func check() throws { if let problem { throw problem } }
    func rooms(limit: Int, query: String, auto: Bool) throws -> (rooms: [KakaoRoom], total: Int) {
        try check()
        let found = query.isEmpty ? list : list.filter { $0.name.contains(query) }
        return (Array(found.prefix(limit)), found.count)
    }
    func open(_ room: KakaoRoom, at hint: Int?, auto: Bool) throws { try check(); opened = room.name }
    func messages(limit: Int) throws -> [KakaoMessage] { try check(); return kakaoLabeled(log) }
    func send(_ text: String) throws { try check(); log.append(KakaoMessage(kind: .text, mine: true, text: text, time: "오후 2:20", unread: 4)) }
    func send(files: [URL]) throws {
        try check()
        sentFiles = files.map(\.lastPathComponent)
        for file in files { log.append(KakaoMessage(kind: UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true ? .image : .file, mine: true, text: file.lastPathComponent, time: "오후 2:21")) }
    }
    func settle(_ files: [URL]) {}
    /// 이미 받아 둔 사진을 카톡이 가리키는 경우.
    var found: [URL] = []
    func save(_ id: String) throws -> KakaoSaving {
        try check()
        saved = id
        if !found.isEmpty { return KakaoSaving(already: true, found: found) }
        // 미리보기가 다운로드 폴더에 있던 진짜 사진을 받은 것으로 보여 주지 않게 함.
        var work = saving
        work.before = Set((try? FileManager.default.contentsOfDirectory(atPath: kakaoDownloads().path)) ?? [])
        return work
    }
    func show() { shown = true }
    func freeFocus() {}
    func leave() { opened = nil }
    var sentFiles: [String] = [], saved = "", shown = false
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
    /// 고른 파일. 화면에는 번호와 이름만 주고, 경로는 앱만 앎. 메인에서만 씀.
    private var picked: [Int: URL] = [:]
    private var nextPick = 0
    /// 받은 것: 방과 이름표마다 파일. 레토를 끄면 잊음. 사진은 shelf 에도 적어 껐다 켜도 남음. 뒤쪽 큐에서만 씀.
    private var got: [String: [URL]] = [:]
    var shelf = KakaoShelf(defaults: nil)
    /// 이번에 연 방에서 화면에 이미 알려 준 이름표.
    private var told: Set<String> = []
    private var roomKey = ""
    private var lastTop: [KakaoRoom] = [], lastFull = Date.distantPast
    private var saving = false
    /// 받기를 기다리다 그만둔 사진. 늦게 온 사진을 다음 사진으로 잘못 보여 주지 않게, 한동안은 자리에 붙이지 않음.
    private var late = Date.distantPast
    var downloads = kakaoDownloads()
    static let pickLimit = 10, sizeLimit = 300 * 1024 * 1024

    /// 메인에서 부름. 폴더와 너무 큰 파일은 빼고, 뺀 것이 있으면 알림.
    func pick(_ urls: [URL], room: String) {
        var items: [[String: Any]] = [], bad = false
        for url in urls {
            let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info?.isRegularFile == true, let size = info?.fileSize, size > 0, size <= Self.sizeLimit, items.count < Self.pickLimit else { bad = true; continue }
            nextPick += 1
            picked[nextPick] = url
            items.append(["id": nextPick, "n": url.lastPathComponent, "s": ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)])
        }
        reply(["op": "picked", "room": room, "items": items, "why": bad ? "폴더, 빈 파일, 300MB 넘는 파일은 뺐어요. 한 번에 \(Self.pickLimit)개까지 보낼 수 있어요." : ""])
    }

    private static func thumb(_ url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }
    /// 날짜를 모르는 이름표("~")는 다른 날 것과 헷갈릴 수 있어, 방을 닫으면 쓰지 않음.
    private func keep(_ id: String, _ urls: [URL], kind: KakaoMessage.Kind, room: String, token mine: Int) {
        got[(id.hasPrefix("~") ? "\(mine)\n" : "") + room + "\n" + id] = urls
        // 파일은 이름에 내용이 드러날 수 있어 설정에 적지 않음. 사진 이름은 카톡이 붙인 날짜뿐임.
        if kind == .image, !id.hasPrefix("~") { shelf.keep(room, id, urls) }
        if mine == token { told.insert(id) }
    }
    private func kept(_ id: String) -> [URL]? {
        if let urls = got[(id.hasPrefix("~") ? "\(token)\n" : "") + roomKey + "\n" + id], urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) { return urls }
        return id.hasPrefix("~") ? nil : shelf.find(roomKey, id)
    }
    /// 전에 받은 사진과 파일을 그 자리에 다시 보여 줌.
    private func tellKept(_ list: [KakaoMessage]) {
        for message in list where [.image, .file].contains(message.kind) && !message.id.isEmpty && !told.contains(message.id) {
            if let urls = kept(message.id) { told.insert(message.id); tellSaved(message.id, urls, token: token) }
        }
    }
    private func tellSaved(_ id: String, _ urls: [URL], token: Int) {
        say(["op": "saved", "id": id, "token": token, "items": urls.map { url -> [String: Any] in
            ["n": url.lastPathComponent, "img": Self.thumb(url) ?? "", "open": kakaoSafeToOpen(url)] }])
    }

    /// 카톡이 저장을 마칠 때까지 폴더를 봄. 기다리는 동안 다른 일도 할 수 있게 짧게 나눠 봄.
    private func await(_ id: String, _ work: KakaoSaving, room: String, token mine: Int, last: [String: Int] = [:], until end: Date) {
        let names = kakaoArrived(Set((try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []), work)
        var sizes: [String: Int] = [:]
        for name in names { sizes[name] = (try? FileManager.default.attributesOfItem(atPath: downloads.appendingPathComponent(name).path)[.size] as? Int) ?? 0 }
        // 크기가 그대로면 다 받은 것.
        if !sizes.isEmpty, sizes == last, !sizes.values.contains(0) {
            saving = false
            defer { source.settle(names.map { downloads.appendingPathComponent($0) }) }
            if work.kind == .image, Date().timeIntervalSince(late) < 600 {
                say(["op": "saved", "id": id, "token": mine, "items": [[String: Any]](), "why": "사진을 다운로드 폴더에 저장했어요. 앞에 받던 사진과 헷갈리지 않게 한 번 더 누르면 보여 드려요."])
                return
            }
            let urls = names.map { downloads.appendingPathComponent($0) }
            keep(id, urls, kind: work.kind, room: room, token: mine)
            tellSaved(id, urls, token: mine)
        } else if Date() > end {
            saving = false
            source.settle([])
            if work.kind == .image { late = Date() }
            fail("saved", KakaoProblem.noFile, ["id": id, "token": mine])
        } else {
            queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.await(id, work, room: room, token: mine, last: sizes, until: end) }
        }
    }

    init(source: KakaoSource, reply: @escaping ([String: Any]) -> Void) { self.source = source; self.reply = reply }

    private func say(_ payload: [String: Any]) { DispatchQueue.main.async { self.reply(payload) } }
    private func fail(_ op: String, _ error: Error, _ extra: [String: Any] = [:]) {
        let problem = error as? KakaoProblem ?? .room
        say(extra.merging(["op": op, "err": problem.rawValue, "why": problem.message]) { $1 })
    }

    func receive(_ message: [String: Any]) {
        let op = message["op"] as? String ?? ""
        // 고른 파일은 메인에서 경로로 바꿔 넘김.
        var files: [URL] = []
        if op == "sendFiles" { files = (message["ids"] as? [Int] ?? []).compactMap { picked[$0] } }
        if op == "unpick" { for id in message["ids"] as? [Int] ?? [] { picked[id] = nil }; return }
        // 앞 읽기가 밀려 있으면 새로 줄 세우지 않음.
        if op == "tick" { if busyPoll { return }; busyPoll = true }
        queue.async { [self] in
            defer { if op == "tick" { DispatchQueue.main.async { self.busyPoll = false } } }
            beat = Date()
            switch op {
            case "rooms":
                let query = String((message["q"] as? String ?? "").prefix(80)), ask = message["ask"] as? Int ?? 0, auto = message["auto"] as? Bool ?? false
                do {
                    // 새 메시지가 온 방은 위로 올라오므로, 저절로 볼 때는 위 15개만 읽고 그대로면 끝냄. 30초마다 한 번은 다 읽음.
                    if auto, query.isEmpty, Date().timeIntervalSince(lastFull) < 30 {
                        if try source.rooms(limit: 15, query: "", auto: true).rooms == lastTop { say(["op": "same", "ask": ask]); return }
                    }
                    let got = try source.rooms(limit: min(600, max(20, message["n"] as? Int ?? 40)), query: query, auto: auto)
                    if query.isEmpty { lastTop = Array(got.rooms.prefix(15)); lastFull = Date() }
                    say(["op": "rooms", "ask": ask, "rooms": got.rooms.map { $0.json.merging(["f": faces.pick($0.name)]) { $1 } }, "total": got.total])
                } catch {
                    // 카톡이 친구 탭이면 보던 목록을 그대로 둠.
                    if (error as? KakaoProblem) == .elsewhere { say(["op": "later", "ask": ask]) } else { fail("rooms", error, ["ask": ask]) }
                }
            case "guide":
                let name = faces.pick("쪽지")
                say(["op": "guide", "art": faces.art([name])[name] ?? ""])
            case "faces": say(["op": "faces", "art": faces.art(message["names"] as? [String] ?? [])])
            case "open":
                guard let name = message["n"] as? String, !name.isEmpty else { return }
                token += 1
                told = []
                let ask = message["ask"] as? Int ?? 0
                // 끊긴 방을 저절로 다시 여는 것은 카톡을 직접 쓰는 중이면 미룸.
                if message["auto"] as? Bool == true, source.inUse { say(["op": "later", "ask": ask]); return }
                roomKey = name + "\n\(message["p"] as? Int ?? 0)"
                do {
                    try source.open(KakaoRoom(name: name, people: message["p"] as? Int ?? 0, time: "", preview: message["v"] as? String ?? "", unread: 0),
                                    at: message["i"] as? Int, auto: message["auto"] as? Bool ?? false)
                    let list = try source.messages(limit: 50)
                    say(["op": "room", "ask": ask, "token": token, "msgs": list.map(\.json)])
                    tellKept(list)
                    watch(token)
                } catch { source.leave(); fail("open", error, ["ask": ask]) }
            case "tick":
                guard message["token"] as? Int == token else { fail("tick", KakaoProblem.gone, ["token": message["token"] as? Int ?? 0]); return }
                do {
                    let list = try source.messages(limit: 50)
                    say(["op": "room", "token": token, "msgs": list.map(\.json)])
                    tellKept(list)
                }
                catch { fail("tick", error, ["token": token]) }
            case "send":
                // 화면이 "보내는 중"에 멈추지 않게, 안 보낼 때도 꼭 답함.
                let text = message["t"] as? String ?? ""
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 5000 else {
                    fail("sent", text.count > 5000 ? KakaoProblem.long : .send, ["token": token]); return
                }
                guard message["token"] as? Int == token else { fail("sent", KakaoProblem.room, ["token": message["token"] as? Int ?? 0]); return }
                // 카톡이 느려 오래 걸려도, 끝나자마자 방을 닫지 않게 함.
                defer { beat = Date(); if let left = source.takeLeftover() { say(["op": "left", "k": "r:" + roomKey, "t": left]) } }
                do {
                    try source.send(text)
                    say(["op": "sent", "token": token])
                    if let list = try? source.messages(limit: 50) { say(["op": "room", "token": token, "msgs": list.map(\.json)]) }
                } catch { fail("sent", error, ["token": token]) }
            case "sendFiles":
                guard message["token"] as? Int == token else { fail("sent", KakaoProblem.room, ["token": message["token"] as? Int ?? 0]); return }
                defer { beat = Date(); if let left = source.takeLeftover() { say(["op": "left", "k": "r:" + roomKey, "t": left]) } }
                do {
                    guard !files.isEmpty, files.count == (message["ids"] as? [Int])?.count, files.allSatisfy({ FileManager.default.isReadableFile(atPath: $0.path) }) else { throw KakaoProblem.sheet }
                    try source.send(files: files)
                    say(["op": "sent", "token": token, "files": true])
                    if let list = try? source.messages(limit: 50) { say(["op": "room", "token": token, "msgs": list.map(\.json)]) }
                } catch {
                    // 카톡에 넘어간 뒤의 실패는 다시 보내면 두 번 갈 수 있어, 고른 목록에서 뺌.
                    let handed = [.upload, .unsure].contains(error as? KakaoProblem)
                    fail("sent", error, ["token": token, "files": true, "handed": handed])
                }
            case "save":
                let id = message["id"] as? String ?? ""
                defer { beat = Date() }
                do {
                    guard message["token"] as? Int == token else { throw KakaoProblem.room }
                    guard !saving else { throw KakaoProblem.busySave }
                    let work = try source.save(id)
                    if work.already {
                        // 사진은 카톡이 Finder 에서 보여 줌. 파일은 이름과 용량이 같은 것이 다운로드 폴더에 있으면 그것을 보여 줌.
                        let file = downloads.appendingPathComponent((work.name as NSString).lastPathComponent)
                        if work.kind == .image {
                            if work.found.isEmpty { say(["op": "saved", "id": id, "token": token, "items": [[String: Any]](), "why": "전에 받은 사진인데 어느 파일인지 찾지 못했어요. Finder나 카톡에서 확인해 주세요."]) }
                            else { keep(id, work.found, kind: .image, room: roomKey, token: token); tellSaved(id, work.found, token: token) }
                        }
                        else if let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, kakaoSizeFits(work.info, size) { keep(id, [file], kind: .file, room: roomKey, token: token); tellSaved(id, [file], token: token) }
                        else { throw KakaoProblem.already }
                    } else {
                        saving = true
                        self.await(id, work, room: roomKey, token: token, until: Date().addingTimeInterval(work.kind == .image ? 60 : 180))
                    }
                } catch { fail("saved", error, ["id": id, "token": token]) }
            case "reveal", "look":
                let id = message["id"] as? String ?? ""
                guard let urls = kept(id), let at = message["at"] as? Int, urls.indices.contains(at), FileManager.default.fileExists(atPath: urls[at].path) else {
                    // 보여 준 뒤에 지우거나 옮긴 것.
                    fail("saved", KakaoProblem.noFile, ["id": id, "token": token]); return
                }
                let url = urls[at], open = op == "look" && kakaoSafeToOpen(url)
                DispatchQueue.main.async { if open { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
            // 방을 놓지 않아 카톡 옆에 레토를 두고 봐도 계속 새로 읽음.
            case "show": if message["token"] as? Int == token { source.show() }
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
        queue.async { [self] in token += 1; source.settle([]); source.leave(); done.signal() }
        // 클립보드를 빌려 쓰는 중이면 돌려놓을 때까지 조금 더 기다림.
        _ = done.wait(timeout: .now() + (source.borrowing ? 6 : 1))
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
.kkf .kkadd{width:42px;padding:0;background:#F3E4BF;color:#4A3827;font-size:22px;font-weight:400;line-height:1}
.kkc{flex:none;display:flex;flex-wrap:wrap;gap:6px;padding:10px 14px;border-top:1.5px solid #EFE5CC}.kkc span{display:flex;align-items:center;gap:6px;max-width:100%;padding:4px 5px 4px 11px;border-radius:10px;background:#F5EEDC;font-size:13.5px}.kkc b{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-weight:600}.kkc small{flex:none;color:#75604B}.kkc button{flex:none;padding:2px 8px;border-radius:7px;color:#8C3A28;font-size:13px;font-weight:600}.kkc button:hover{background:#EBD8A8}
.kkg{min-width:0;padding:9px 12px;border-radius:16px;background:#FFFBEC}.kkb.me .kkg{background:#CFE3D2}.kkg b{display:block;font-weight:600;overflow-wrap:anywhere}.kkg em{display:block;margin-top:1px;color:#5F4D3B;font-style:normal;font-size:13px}.kkg img{display:block;max-width:100%;max-height:320px;border-radius:10px;cursor:zoom-in}.kkg div{display:flex;flex-wrap:wrap;gap:6px;margin-top:7px}
.kkg button{min-height:28px;padding:0 11px;border-radius:9px;background:#F3E4BF;color:#4A3827;font-size:13.5px;font-weight:600}.kkg button:hover{background:#EBD8A8}.kkg button.kki{display:block;min-height:0;padding:0;background:none}.kkg button:disabled{opacity:.55}
.kkf button{flex:none;height:42px;padding:0 16px;border-radius:13px;background:#A5C77F;color:#263D15;font-weight:700}.kkf button:disabled{opacity:.45}
"""#

let kakaoJS = #"""
/* ===== 카톡: 이 맥의 카카오톡 앱을 앱 쪽(KakaoBridge)이 읽고 보냄. 내용은 레토에게 보내지 않음 ===== */
const KK={tries:0,pend:0,out:[],rooms:null,total:0,n:40,q:'',ask:0,room:null,token:0,msgs:null,draft:{},busy:false,note:null,err:null,last:0,faces:{},files:{},got:{},bad:{},wait:null,line:[],hold:[],seq:0,moved:0,since:0,tried:0,guide:false};
const kkOn=()=>paneOf().on==='retto:kakao'&&!$('pane').hidden&&!!$('kk');
const kkTint=n=>['#F8E2A0','#CFE3D2','#CFE6EE','#F6D5C6','#E4D8F0','#DDE8B8'][[...n].reduce((a,c)=>(a*31+c.codePointAt(0))>>>0,7)%6];
/* 얼굴 그림은 한 번만 받아 스타일로 넣어 둠. 없으면 방 이름 첫 글자 */
function kkFaces(){const w=[...new Set((KK.rooms||[]).map(r=>r.f).filter(f=>f&&!(f in KK.faces)))];if(w.length){w.forEach(f=>KK.faces[f]=false);post('kakao',{op:'faces',names:w})}}
const kkKey=r=>r.n+'\n'+r.p;
/* 앞에 물은 답이 아직이면 저절로는 또 묻지 않음. 자꾸 새로 물으면 앞의 답을 버려 영영 안 보임 */
function kkAsk(auto){if(auto&&KK.pend&&Date.now()-KK.pend<25000)return;const now=Date.now();
 // 읽기 시작한 때부터 셈. 한동안 안 읽었으면(다른 탭, 방 안) 그 시간은 빼고 새로 셈.
 if(!KK.since||now-KK.tried>25000)KK.since=now;KK.tried=now;if(!KK.rooms)setTimeout(()=>{if(kkOn()&&!KK.room&&!KK.rooms)kkDraw()},5100);
 KK.last=KK.pend=now;post('kakao',{op:'rooms',n:KK.n,q:KK.q,ask:++KK.ask,auto:!!auto})}
function kkOpened(){if(!KK.guide){KK.guide=true;post('kakao',{op:'guide'})}kkNews(0);post('kakao',{op:'seen'});KK.err=null;if(!KK.room)kkAsk();else if(!KK.token)kkAgain()}
function kkOpen(r){kkReturn();KK.seq++;KK.room=r;KK.token=0;KK.msgs=null;KK.note=null;KK.got={};KK.bad={};KK.wait=null;KK.tries=0;KK.last=Date.now();post('kakao',{op:'open',n:r.n,p:r.p,v:r.v,i:KK.q?-1:r.i??-1,ask:++KK.ask});kkDraw()}
/* 끊긴 방에 다시 붙음. 보던 글과 알림은 그대로 두고, 세 번 안 되면 알림 */
function kkAgain(){const r=KK.room;KK.token=0;KK.wait=null;for(const k in KK.got)if(k[0]==='~')delete KK.got[k];KK.last=Date.now();post('kakao',{op:'open',n:r.n,p:r.p,v:r.v,i:-1,ask:++KK.ask,auto:true})}
/* 닫으면 방에서 나옴. 다시 열 때 방이 저절로 열려 모르는 새 읽음이 되지 않게, 늘 목록부터 보임. 쓰던 글은 그 방에 남음 */
function kkShut(){if(!KK.room)return;const n=kkReturn(),name=KK.room.n;KK.room=null;KK.token=0;KK.msgs=null;KK.grab=KK.foc=false;KK.ask++;if(KK.q){KK.q='';KK.rooms=null}KK.note=n?`"${name}" 방에 아직 안 보낸 글 ${n}개를 그 방 입력칸에 남겨 뒀어요.`:null;post('kakao',{op:'leave'})}
function kkBack(){const n=kkReturn(),name=KK.room.n;KK.room=null;KK.token=0;KK.msgs=null;KK.note=n?`"${name}" 방에 아직 안 보낸 글 ${n}개를 그 방 입력칸에 남겨 뒀어요.`:null;post('kakao',{op:'leave'});kkAsk();kkDraw()}
function kkDraw(){if(paneOf().on==='retto:kakao'&&$('pbody'))drawKakao()}
const kkNote=()=>KK.note?`<div class="kkn" role="alert"><span>${esc(KK.note)}</span><button data-kk="hush">닫기</button></div>`:'';
/* 사진, 파일 한 칸. 받기 전에는 받기 단추, 받은 뒤에는 그림이나 파일 이름과 여는 단추 */
function kkMedia(m){const g=m.id&&KK.got[m.id],id=esc(m.id),img=m.k==='image';
 if(g&&g.length)return `<div class="kkg">${g.map((f,i)=>(f.img?`<button class="kki" data-kkm="look" data-id="${id}" data-at="${i}" aria-label="${esc(f.n)} 크게 보기"><img src="${esc(f.img)}" alt="${esc(f.n)}"></button>`:`<b>${esc(f.n)}</b>`)+`<div>${f.open?`<button data-kkm="look" data-id="${id}" data-at="${i}">${f.img?'크게 보기':'열기'}</button>`:''}<button data-kkm="reveal" data-id="${id}" data-at="${i}">Finder에서 보기</button></div>`).join('')}</div>`;
 const w=m.id&&KK.wait===m.id,why=!w&&m.id&&KK.bad[m.id];
 return `<div class="kkg"><b>${esc(m.x)}</b>${m.i?`<em>${esc(m.i)}</em>`:''}${why?`<em role="alert">${esc(why)}</em>`:''}${m.id?`<div><button data-kkm="save" data-id="${id}"${KK.wait?' disabled':''}>${w?'받는 중':why?'다시 받기':img?'받아서 보기':'다운로드'}</button>${why?'<button data-kk="app">카톡에서 열기</button>':''}</div>`:m.m?'':'<em>받으려면 "카톡에서 열기"를 눌러 주세요</em>'}</div>`}
const kkRoomKey=()=>KK.room?'r:'+kkKey(KK.room):'';
function kkChips(){const l=KK.files[kkRoomKey()]||[];return l.length?`<div class="kkc" role="group" aria-label="보낼 파일 ${l.length}개">${l.map(f=>`<span><b>${esc(f.n)}</b><small>${esc(f.s)}</small><button data-kkx="${f.id}" aria-label="${esc(f.n)} 빼기"${KK.busy?' disabled':''}>빼기</button></span>`).join('')}</div>`:''}
const kkLink=s=>esc(s).replace(/https?:\/\/[^\s<]+/g,u=>`<a data-kkurl="${u}">${u}</a>`);
/* 기다리는 동안: 뛰는 주민과 터미널 스피너. 5초가 넘으면 하는 일을 알려 줌 */
const kkSpin=t=>`<div class="pempty kkspin" role="status"><i class="kkhop" aria-hidden="true"></i><b><i class="kkbr" aria-hidden="true"></i>${t}</b></div>`;
/* 목록을 못 읽음. 막 켜졌거나 창을 여는 중이면 곧 되므로, 20초 동안 이어질 때만 오류로 보여 줌. 권한이 없거나 카톡이 꺼진 것은 바로 알림 */
function kkMiss(d){const now=Date.now();if(['permission','off'].includes(d.err)){KK.since=0;KK.err=d;return}if(!KK.since)KK.since=now;if(now-KK.since>=20000){KK.err=d;return}
 KK.err=null;setTimeout(()=>{if(kkOn()&&!KK.room&&KK.since)kkAsk(true)},2000)}
function kkRows(){const l=KK.rooms;if(KK.err)return `<div class="pempty"><b>카톡을 보여 줄 수 없어요</b>${esc(KK.err.why)}<br>${KK.err.err==='permission'?'<button data-kk="allow">권한 열기</button>':'<button data-kk="app">카톡 열기</button>'} <button data-kk="again">다시 읽기</button></div>`;
 if(!l)return kkSpin(KK.since&&Date.now()-KK.since>5000?'카톡 창을 여는 중':'쪽지 가져오는 중');if(!l.length)return '<div class="pempty"><b>맞는 방이 없어요</b></div>';
 return l.map((r,i)=>`<button class="kkr" data-kkr="${i}"><i class="kkp${KK.faces[r.f]?' kkf-'+r.f:''}" style="background-color:${kkTint(r.n)}" aria-hidden="true">${KK.faces[r.f]?'':esc([...r.n][0]||'')}</i><b>${esc(r.n)}${r.p?`<small>${r.p}</small>`:''}</b><time>${esc(r.t)}</time><span>${esc(r.v.replace(/\s+/g,' '))}</span>${r.u?`<em aria-label="안 읽은 메시지 ${r.u}개">${r.u>999?'999+':r.u}</em>`:'<i></i>'}</button>`).join('')+(!KK.q&&KK.total>l.length?'<button class="kkmore" data-kk="more">방 더 보기</button>':'')}
const kkWait=()=>KK.line.filter(o=>o.s===KK.seq).map(o=>`<div class="kkb me wait"><p>${kkLink(o.t)}</p><small>보내는 중</small></div>`).join('')
 +KK.hold.filter(o=>o.k===kkRoomKey()).map(o=>`<div class="kkb me held"><p>${kkLink(o.t)}</p><small>${esc(o.why)}<br><button data-kkh="back" data-id="${o.id}">입력칸으로</button> <button data-kkh="drop" data-id="${o.id}">지우기</button></small></div>`).join('');
function kkTalk(){return kkSaid()+kkWait()}
function kkSaid(){const l=KK.msgs;if(!l)return kkSpin('방을 여는 중');if(!l.length)return '<div class="pempty"><b>보여 줄 메시지가 없어요</b></div>';let w='';
 return l.map((m,i)=>{if(m.k==='day'||m.k==='notice'){w='';return `<div class="kkd">${esc(m.x)}</div>`}
  const head=!m.m&&m.w&&m.w!==w?`<div class="kkw">${esc(m.w)}</div>`:'';w=m.m?'':m.w;const x=l[i+1],show=m.t&&!(x&&x.t===m.t&&x.m===m.m&&x.w===m.w);
  return head+`<div class="kkb${m.m?' me':''}">${m.k==='text'?`<p>${kkLink(m.x)}</p>`:kkMedia(m)}<small>${m.u?`<i aria-label="안 읽은 사람 ${m.u}명">${m.u}</i>`:''}${show?esc(m.t):''}</small></div>`}).join('')}
/* 목록이 새로 그려져도 고르던 방에 커서를 둠. 순서가 바뀌면 그 방을 따라감. 이름이 같은 방이 있어 하나로 못 정하거나 방이 빠졌으면 아무 방도 고르지 않음 */
function kkFill(el,html){if(el&&el.dataset.sig!==html){const a=document.activeElement,on=el.contains(a)&&a.dataset.kkr!=null;el.dataset.sig=html;el.innerHTML=html;if(on){const b=el.querySelector(`[data-kkr="${kkFind(KK.cur)}"]`)||el;b.focus({preventScroll:true})}}}
/* 탭 줄의 카톡 자리: 목록에서는 "~/마을 $ 쪽지 보기", 방에서는 뒤로 가기와 방 이름. 다른 탭을 보고 있을 때는 "카톡" */
const kkTab=i=>`<div class="ptab on kktab">${KK.room?'<button data-kk="back" aria-label="목록" title="목록"></button>':''}<button role="tab" aria-selected="true" aria-label="카톡, ${KK.room?esc(KK.room.n):'목록'}" data-tab="${i}"${KK.room?` title="${esc(KK.room.n)}"`:''}>${KK.room?`<b>${esc(KK.room.n)}</b>${KK.room.p?`<small>${KK.room.p}명</small>`:''}`:'~/마을 $ 쪽지 보기'}</button></div>`;
const kkOut=()=>`<button class="kkout" data-kk="app"${KK.room?'':' hidden'}>카톡에서 열기</button>`;
function kkHead(){const t=document.querySelector('#pane .kktab'),o=document.querySelector('#pane .kkout');if(o)o.hidden=!KK.room;
 // 단추가 보이면 탭 줄이 줄어드므로, 먼저 보이게 한 뒤 밂.
 if(t){t.outerHTML=kkTab(t.querySelector('[data-tab]').dataset.tab);
 // 파일 탭과 함께 열려 줄이 넘치면, 뒤로 가기가 보이게 옆으로 밂.
 const n=document.querySelector('#pane .kktab');n.scrollIntoView({block:'nearest',inline:'start'})}}
function drawKakao(){const o=$('pbody'),key=KK.room?'r:'+kkKey(KK.room):'list';
 if(!$('kk')||$('kk').dataset.v!==key){
  o.innerHTML=KK.room?`<div class="kk" id="kk"><div class="kkm" id="kkm" role="log" aria-label="카톡 대화"></div><div id="kkn"></div><div id="kkc"></div><form class="kkf" id="kkf"><button type="button" class="kkadd" data-kk="pick" aria-label="사진이나 파일 고르기" title="사진이나 파일 고르기">+</button><textarea id="kkt" aria-label="${esc(KK.room.n)}에 보낼 카톡" placeholder="카톡 보내기"></textarea><button type="submit">보내기</button></form></div>`
   :`<div class="kk" id="kk"><header class="kkh"><input id="kkq" type="search" aria-label="카톡 방 찾기" placeholder="방 이름으로 찾기"></header><div id="kkn"></div><div class="kkl" id="kkl" tabindex="-1"></div></div>`;
  $('kk').dataset.v=key;kkHead();
  if(KK.room){const t=$('kkt'),k=key;t.value=KK.draft[k]||'';const fit=()=>{t.style.height='42px';t.style.height=Math.min(140,t.scrollHeight+3)+'px'};fit();
   t.oninput=()=>{KK.draft[k]=t.value;fit();kkState()};t.onpaste=e=>{if([...(e.clipboardData||{types:[]}).types].includes('Files')){e.preventDefault();if(!KK.busy)post('kakao',{op:'paste',room:kkRoomKey()})}};t.onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing&&e.keyCode!==229){e.preventDefault();kkSend()}};
   $('kkf').onsubmit=e=>{e.preventDefault();kkSend()};t.onfocus=()=>{KK.foc=true};t.onblur=()=>{KK.foc=false};
   // 커서는 방을 직접 눌러 열었거나, 여기 쓰던 중에 화면이 다시 그려졌을 때만 옮김.
   if(KK.grab||(KK.foc&&document.activeElement===document.body))t.focus();KK.grab=false}
  else{KK.foc=false;const q=$('kkq');q.value=KK.q;let h;q.oninput=()=>{clearTimeout(h);h=setTimeout(()=>{if(!q.isConnected)return;KK.q=q.value.trim();KK.rooms=null;kkAsk();kkDraw()},250)}}}
 kkFill($('kkn'),kkNote());
 if(KK.room){const m=$('kkm'),stay=m.dataset.sig&&m.scrollHeight-m.scrollTop-m.clientHeight>60,at=m.scrollTop;kkFill(m,kkTalk());kkFill($('kkc'),kkChips());m.scrollTop=stay?at:m.scrollHeight;kkState()}else kkFill($('kkl'),kkRows())}
function kkState(){const t=$('kkt');if(!t)return;const lock=kkLocked(),n=(KK.files[kkRoomKey()]||[]).length,b=$('kkf').querySelector('[type=submit]');t.readOnly=lock;b.disabled=n?KK.busy||!KK.token:lock||!t.value.trim();b.textContent=lock?'보내는 중':n?`${n}개 보내기`:'보내기';$('kkf').querySelector('.kkadd').disabled=lock}
/* 고른 파일이 있으면 파일부터 보내고, 다 갔으면 쓴 글을 이어서 보냄 */
function kkSend(){const t=$('kkt');if(!t)return;const f=KK.files[kkRoomKey()]||[];
 // 글만 보낼 때는 기다리지 않음: 입력칸을 바로 비우고, 대화에 "보내는 중"으로 보인 뒤 차례로 보냄. 방을 여는 중에도 됨.
 if(!f.length){if(!t.value.trim()||kkLocked())return;KK.line.push({k:kkRoomKey(),s:KK.seq,at:Date.now(),t:t.value});KK.note=null;t.value='';t.oninput();kkPump();kkDraw();$('kkm').scrollTop=$('kkm').scrollHeight;return}
 if(KK.busy||!KK.token)return;
 if(KK.wait&&Date.now()-KK.waitAt<5000){KK.note='사진이나 파일을 받는 중이에요. 다 받은 뒤 보내 주세요.';kkDraw();return}
 KK.busy=true;KK.note=null;KK.sent=kkRoomKey();KK.out=f.map(x=>x.id);post('kakao',{op:'sendFiles',token:KK.token,ids:f.map(x=>x.id)});kkDraw()}
/* 파일을 보내는 중. 글은 줄을 서므로 입력칸을 잠그지 않음 */
const kkLocked=()=>KK.busy&&!KK.line.some(o=>o.go);
/* 줄 선 글을 하나씩 보냄. 쓸 때 열려 있던 바로 그 방일 때만. 오래 기다린 글은 뒤늦게 나가지 않게 돌려놓음 */
function kkPump(){if(kkStale())return;const o=KK.line[0];if(!o||KK.busy||!KK.token||o.s!==KK.seq)return;/* 받는 중에 보내면 카톡이 맨 아래로 내려가 저장이 끊길 수 있어, 5초까지 기다림 */if(KK.wait&&Date.now()-KK.waitAt<5000)return;KK.busy=true;o.go=true;KK.sent=o.k;post('kakao',{op:'send',token:KK.token,t:o.t})}
function kkStale(){const o=KK.line[0];if(!o||o.go||KK.busy||Date.now()-Math.max(o.at,KK.moved)<15000)return false;kkReturn();KK.note='방에 연결되지 않아 보내지 않았어요. 쓴 글은 입력칸에 돌려놨어요.';kkDraw();return true}
/* 못 보낸 글을 그 방의 입력칸으로 돌려놓고 개수를 돌려줌. 그사이 쓴 글은 뒤에 이어 둠. all 이 아니면 이미 카톡에 넘긴 글은 둠.
   이름과 인원이 같은 다른 방을 열어 둔 때는 그 방 입력칸에 섞이지 않게 따로 보여 줌 */
function kkReturn(all){const back=KK.line.filter(o=>all||!o.go);KK.line=KK.line.filter(o=>!back.includes(o));const now=kkRoomKey(),mix=back.filter(o=>o.k===now&&o.s!==KK.seq),mine=back.filter(o=>!mix.includes(o));
 mix.forEach(o=>kkHold(o.t,'이름이 같은 다른 방에 보내려던 글이에요',o.k));
 for(const k of new Set(mine.map(o=>o.k))){const t=$('kkt'),here=t&&$('kk').dataset.v===k,was=here?t.value:KK.draft[k]||'',v=[...mine.filter(o=>o.k===k).map(o=>o.t),...(was?[was]:[])].join('\n');KK.draft[k]=v;if(here){t.value=v;t.oninput()}}return back.length}
/* 바로 다시 보내면 안 되는 글: 대화 끝에 따로 보여 주고, 직접 고르게 함 */
function kkHold(t,why,k){KK.hold.push({t,why,k,id:KK.hid=(KK.hid||0)+1})}
/* 막대 단추의 새 카톡 수. 카톡 탭을 보고 있으면 본 것으로 함 */
function kkNews(n){const u=$('kknew'),b=u.closest('button');if(n&&kkOn()&&document.visibilityState==='visible'){post('kakao',{op:'seen'});n=0}u.hidden=!n;u.textContent=n>99?'99+':n;b.setAttribute('aria-label',n?`카톡, 새 메시지 ${n}개`:'카톡')}
function kakaoInfo(d){
 if(d.op==='shut'){kkShut();kkDraw();return}
 if(d.op==='news'){kkNews(d.n);return}
 if((d.op==='same'||d.op==='later'||d.op==='rooms')&&d.ask===KK.ask)KK.pend=0;
 if(d.op==='same'&&!KK.rooms&&!KK.room&&d.ask===KK.ask){kkAsk();return}
 if(d.op==='later'&&!KK.rooms&&!KK.room&&d.ask===KK.ask){kkMiss({err:'elsewhere',why:'카톡에서 채팅 탭을 열면 목록이 보여요.'});kkDraw();return}
 if(d.op==='guide'){if(d.art){const s=document.createElement('style');s.textContent=`.kkhop{display:block;background-image:url(${d.art})}`;document.head.append(s)}return}
 if(d.op==='same'&&d.ask===KK.ask)KK.since=0;
 if(d.op==='same'||d.op==='later'){if(d.op==='same'&&d.ask===KK.ask&&KK.err){KK.err=null;kkDraw()}return}
 if(d.op==='picked'){const k=d.room,all=[...(KK.files[k]||[]),...d.items];if(k&&all.length)KK.files[k]=all.slice(0,10);if(all.length>10)post('kakao',{op:'unpick',ids:all.slice(10).map(x=>x.id)});if(d.why||all.length>10)KK.note=d.why||'한 번에 10개까지 보낼 수 있어서 나머지는 뺐어요.';kkDraw();const t=$('kkt');if(t&&d.items.length)t.focus();return}
 if(d.op==='saved'){if(KK.wait===d.id)KK.wait=null;if(d.token===KK.token){delete KK.bad[d.id];if(d.err)delete KK.got[d.id];if(!d.err&&d.items.length)KK.got[d.id]=d.items;if(d.why)KK.bad[d.id]=d.why}kkPump();kkDraw();return}
 // 실제로 보낸 것만 목록에서 뺌. 보내는 사이에 더 고른 파일은 남음.
 if(d.op==='sent'&&d.files&&(!d.err||d.handed)){const f=(KK.files[KK.sent]||[]).filter(x=>!KK.out.includes(x.id));post('kakao',{op:'unpick',ids:KK.out});KK.out=[];if(f.length)KK.files[KK.sent]=f;else delete KK.files[KK.sent];
  if(!d.err){KK.busy=false;kkDraw();const t=$('kkt');if(!f.length&&t&&kkRoomKey()===KK.sent&&d.token===KK.token&&t.value.trim())kkSend();return}}
 if(d.op==='sent'){KK.busy=false;KK.moved=Date.now();if(!d.err)KK.line=KK.line.filter(o=>!o.go);else{if(d.err==='unsure'){KK.line.filter(o=>o.go).forEach(o=>kkHold(o.t,'보냈는지 확인하지 못했어요',o.k));KK.line=KK.line.filter(o=>!o.go)}kkReturn(true);KK.note=(KK.room&&'r:'+kkKey(KK.room)===KK.sent?'':`"${KK.sent.slice(2).split('\n')[0]}" 방: `)+d.why}kkDraw();kkPump();return}
 if(d.op==='left'){const k=d.k;kkHold(d.t,'카톡에 쓰던 글인데 돌려놓지 못했어요',k);if(k!==kkRoomKey())KK.note=`"${k.slice(2).split('\n')[0]}" 방에 쓰던 글을 카톡에 돌려놓지 못해 그 방에 남겨 뒀어요.`;kkDraw();return}
 if(d.op==='rooms'){if(d.ask!==KK.ask||KK.room)return;if(d.err)kkMiss(d);else{KK.err=null;KK.since=0;KK.rooms=d.rooms;KK.total=d.total;kkFaces()}kkDraw();return}
 if(d.op==='faces'){const s=document.createElement('style');s.textContent=Object.entries(d.art).map(([n,u])=>{KK.faces[n]=true;return `.kkr .kkf-${n}{background-image:url(${u})}`}).join('');document.head.append(s);kkDraw();return}
 if(d.op==='open'){if(d.ask!==KK.ask)return;if(KK.msgs&&KK.room){if(++KK.tries>=3){KK.note='방을 새로 읽지 못하고 있어요. '+d.why;kkReturn()}kkDraw();return}kkReturn();KK.room=null;KK.token=0;KK.note=d.why;kkAsk();kkDraw();return}
 if(d.op==='tick'){if(d.err==='gone'){if(KK.room&&d.token===KK.token&&!KK.busy){KK.token=0;if(kkOn()&&document.visibilityState==='visible')kkAgain()}return}if(d.token===KK.token&&!KK.busy){KK.token=0;KK.last=Date.now()-5000;kkState()}return}
 if(d.op==='room'){if(!KK.room||(d.ask?d.ask!==KK.ask:d.token!==KK.token))return;KK.token=d.token;KK.msgs=d.msgs;KK.tries=0;kkPump();kkDraw()}}
$('pane').addEventListener('click',e=>{const h=e.target.closest('[data-kkh]');if(h){const o=KK.hold.find(x=>x.id===+h.dataset.id),t=$('kkt');if(o){KK.hold=KK.hold.filter(x=>x!==o);if(h.dataset.kkh==='back'&&t){t.value=t.value?t.value+'\n'+o.t:o.t;t.oninput();t.focus()}kkDraw()}return}
 const u=e.target.closest('[data-kkurl]');if(u){post('link',{url:u.dataset.kkurl});return}
 const r=e.target.closest('[data-kkr]');if(r){const i=+r.dataset.kkr;KK.grab=true;kkOpen(Object.assign({i},KK.rooms[i]));return}
 const x=e.target.closest('[data-kkx]');if(x){const k=kkRoomKey();KK.files[k]=(KK.files[k]||[]).filter(f=>f.id!==+x.dataset.kkx);post('kakao',{op:'unpick',ids:[+x.dataset.kkx]});kkDraw();return}
 const y=e.target.closest('[data-kkm]');if(y){const o=y.dataset;if(o.kkm==='save'){if(KK.wait||!KK.token||KK.busy)return;KK.wait=o.id;KK.waitAt=Date.now();KK.note=null;delete KK.bad[o.id];post('kakao',{op:'save',id:o.id,token:KK.token});kkDraw()}else post('kakao',{op:o.kkm,id:o.id,at:+o.at});return}
 const b=e.target.closest('[data-kk]');if(!b)return;const w=b.dataset.kk;
 // 방 창을 카톡에서 앞으로 띄움. 레토는 계속 새로 읽음.
 if(w==='app'&&KK.room&&KK.token){post('kakao',{op:'show',token:KK.token});return}
 if(w==='back')kkBack();else if(w==='more'){KK.n+=80;kkAsk()}else if(w==='again'){KK.err=null;KK.rooms=null;KK.since=0;kkAsk();kkDraw()}else if(w==='hush'){KK.note=null;kkDraw()}else post('kakao',{op:w,room:kkRoomKey()})});
/* 보고 있을 때만 새로 읽음: 방은 3초, 목록은 6초쯤마다. 다른 탭으로 가면 방을 닫고, 돌아오면 다시 엶 */
function kkTick(){kkStale();if(kkOn()&&document.visibilityState==='visible'){if(KK.room){if(KK.token&&!KK.busy)post('kakao',{op:'tick',token:KK.token});else if(!KK.token&&Date.now()-KK.last>(KK.msgs?8000:15000))kkAgain()}else if(!KK.q&&Date.now()-KK.last>(KK.err?8000:4000))kkAsk(true)}
 else{const n=kkReturn();if(n){KK.note='다른 화면으로 가서 보내지 않은 글을 입력칸에 돌려놨어요.';kkDraw()}if(KK.token&&!KK.busy){KK.token=0;post('kakao',{op:'leave'})}}}
setInterval(kkTick,3000);
"""#

/// 받은 자리 기억: 껐다 켜도 남고, 지우거나 바뀐 파일은 잊고, 방 이름이나 보낸 사람은 적지 않음.
private func kakaoShelfSelfTest() -> Bool {
    let suite = "retto-kakao-shelf-\(UUID().uuidString)", folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    guard let defaults = UserDefaults(suiteName: suite) else { return false }
    defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let photo = folder.appendingPathComponent("a.png"), other = folder.appendingPathComponent("b.png")
    try? Data("one".utf8).write(to: photo); try? Data("two".utf8).write(to: other)
    var shelf = KakaoShelf(defaults: defaults)
    shelf.keep("비밀 방\n3", "월요일|하늘|오후 1:00|image|사진|1", [photo])
    shelf.keep("비밀 방\n3", "월요일|하늘|오후 1:01|image|사진|1", [other])
    let again = KakaoShelf(defaults: defaults)
    guard again.find("비밀 방\n3", "월요일|하늘|오후 1:00|image|사진|1") == [URL(fileURLWithPath: photo.path)],
          again.find("다른 방\n3", "월요일|하늘|오후 1:00|image|사진|1") == nil,
          !String(describing: defaults.dictionaryRepresentation()["RettoKakaoSaved"] ?? "").contains("하늘"),
          !String(describing: defaults.dictionaryRepresentation()["RettoKakaoSaved"] ?? "").contains("비밀") else { return false }
    try? Data("changed".utf8).write(to: photo); try? FileManager.default.removeItem(at: other)
    guard again.find("비밀 방\n3", "월요일|하늘|오후 1:00|image|사진|1") == nil, again.find("비밀 방\n3", "월요일|하늘|오후 1:01|image|사진|1") == nil else { return false }
    for i in 0...KakaoShelf.limit { shelf.keep("r", "\(i)", [photo]) }
    return shelf.find("r", "0") == nil && shelf.find("r", "1") != nil && KakaoShelf(defaults: defaults).find("r", "\(KakaoShelf.limit)") != nil
        && kakaoShowable([photo, folder, URL(fileURLWithPath: "/없음.png")]) == [photo]
}

func kakaoSelfTest() -> Bool {
    func word(_ text: String, _ left: Double, id: String = "") -> KakaoPiece { KakaoPiece(role: "AXStaticText", id: id, text: text, left: left) }
    func area(_ text: String, _ left: Double) -> KakaoPiece { KakaoPiece(role: "AXTextArea", text: text, left: left) }
    let preview = KakaoPiece(role: "AXScrollArea", children: [area("곧 가요", 0)])
    let row = kakaoRoom([word("모임 3", 73), word("12명", 175, id: "Count Label"), word("오후 10:11, 새 메시지", 245), preview, word("안읽음 128", 270)])
    let plain = kakaoRoom([word("하늘", 73), word("어제", 245), preview])
    // 카톡이 스스로 나온 직후에 들어간 글자는 쓰는 중이 아님. 누르고 갔거나, 나온 뒤 눌렀거나, 오래 앞에 있으면 쓰는 중.
    let came = Date()
    guard !kakaoByHand(came: came, hand: came.addingTimeInterval(-5), now: came.addingTimeInterval(1)),
          kakaoByHand(came: came, hand: came.addingTimeInterval(-0.3), now: came.addingTimeInterval(1)),
          kakaoByHand(came: came, hand: came.addingTimeInterval(2), now: came.addingTimeInterval(3)),
          kakaoByHand(came: came, hand: .distantPast, now: came.addingTimeInterval(20)) else { return false }
    var typist = "하늘"
    guard kakaoMessage([KakaoPiece(role: "AXImage", label: "chatmsg bg typing white", left: 52), KakaoPiece(role: "AXImage", left: 62)], who: &typist)
            == KakaoMessage(kind: .notice, text: "입력 중"), typist == "하늘" else { return false }
    guard kakaoCanSetAside("쓰던 글\n"), !kakaoCanSetAside("이모티콘 \u{FFFC}"), !kakaoCanSetAside("@하늘 안녕") else { return false }
    let marks = [kakaoWroteMark("하늘", "저녁에 도서관 앞에서 봐요"), kakaoWroteMark("하늘", "@하늘 내일 봐요"), kakaoWroteMark("하늘", "네")]
    guard kakaoWroteBefore("저녁에 도서관\n앞에서 봐요", room: "하늘", marks), kakaoWroteBefore("@하늘 내일 봐요", room: "하늘", marks),
          !kakaoWroteBefore("저녁에 도서관 앞에서 봐요", room: "다른 방", marks), !kakaoWroteBefore("네", room: "하늘", marks),
          !kakaoWroteBefore("다른 글 쓰는 중", room: "하늘", marks), !kakaoWroteBefore("저녁에 도서관 앞에서 봐요 \u{FFFC}", room: "하늘", marks),
          !marks[0].contains("저녁") else { return false }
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
    func shot(_ who: String, _ time: String = "", mine: Bool = false) -> KakaoMessage { KakaoMessage(kind: .image, mine: mine, who: who, text: "사진", time: time) }
    let day = KakaoMessage(kind: .day, text: "1일"), ids = kakaoLabeled([shot("가", "오전 1:00"), day, shot("가"), shot("가", "오전 1:00"), shot("나", "오전 1:00"), shot("가", "오전 1:00"), shot("가")]).map(\.id)
    guard ids[0] == "", ids[6] == "", Set(ids[2...5]).count == 4, ids[2].hasSuffix("|1"), ids[5].hasSuffix("|3"),
          kakaoLabeled([day, shot("가"), shot("가", "오전 1:00")])[1].id == ids[2] else { return false }
    // 날짜 줄이 범위 밖: 맨 위와 같은 시각은 비우고, 그 뒤는 위쪽 날짜로 붙임. 날짜를 모르면 "~".
    let cutTop = [shot("가", "오전 1:00"), shot("나", "오전 1:00"), shot("가"), shot("가", "오전 1:02")]
    let known = kakaoLabeled(cutTop, day: "1일").map(\.id), blind = kakaoLabeled(cutTop).map(\.id)
    guard known[0] == "", known[1] == "", known[2].hasPrefix("1일|가|오전 1:02"), known[2] != known[3], blind[2].hasPrefix("~|") else { return false }
    guard kakaoSizeFits("유효기간: ~2027. 1. 11., 용량: 21.0bytes", 21), kakaoSizeFits("용량: 76.7MB", 80_425_779), !kakaoSizeFits("용량: 76.7MB", 90_000_000), !kakaoSizeFits("", 0) else { return false }
    let photo = KakaoSaving(before: ["KakaoTalk_Photo_1.jpeg"], kind: .image), doc = KakaoSaving(before: ["견적.pdf"], kind: .file, name: "견적.pdf")
    guard kakaoArrived(["KakaoTalk_Photo_1.jpeg", "KakaoTalk_Photo_2.jpeg", "b.png"], photo) == ["KakaoTalk_Photo_2.jpeg"],
          kakaoArrived(["견적.pdf", "견적 (1).pdf", "견적서.pdf", "견적.zip", "x.pdf"], doc) == ["견적 (1).pdf"],
          ["a.png", "a.pdf", "a.hwp", "a.mp4"].allSatisfy({ kakaoSafeToOpen(URL(fileURLWithPath: "/" + $0)) }),
          !["a.app", "a.command", "a.sh", "a.html", "a.svg", "a.zip", "a.dmg", "a", "a.py", "a.webloc"].contains(where: { kakaoSafeToOpen(URL(fileURLWithPath: "/" + $0)) }) else { return false }
    // 안 보이는 줄로 스크롤: 맨 위와 맨 아래를 넘지 않고, 가운데 줄은 칸 가운데로.
    let view = CGRect(x: 0, y: 100, width: 300, height: 400), table = CGRect(x: 0, y: -1500, width: 300, height: 2000)
    func at(_ y: Double) -> Double { kakaoScroll(line: CGRect(x: 0, y: y, width: 300, height: 100), table: table, view: view) }
    guard at(-1500) == 0, at(400) == 1, abs(at(-550) - 0.5) < 0.001, kakaoScroll(line: view, table: view, view: view) == 1 else { return false }
    guard kakaoShelfSelfTest() else { return false }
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
                   KakaoMessage(kind: .file, mine: true, text: "견적.pdf", info: "용량: 1MB"),
                   KakaoMessage(kind: .image, text: "사진"),
                   KakaoMessage(kind: .notice, text: "하늘님이 들어왔습니다."), nil]
        && kakaoTitleFits("하늘", "하늘") && kakaoTitleFits("바다", "하늘, 바다") && !kakaoTitleFits("바다", "하늘") && !kakaoTitleFits("", "") && !kakaoTitleFits("산", "하늘, 바다")
        && kakaoEndsWith(["가", "토요일 9시에\n봐요 꼭"], "토요일 9시에 봐요") && !kakaoEndsWith(["네"], "네") && !kakaoEndsWith(["다른 글이에요"], "토요일 9시에 봐요")
        && kakaoSent("가", "가") && kakaoSent(String(repeating: "가", count: 150), String(repeating: "가", count: 400)) && !kakaoSent("가", String(repeating: "가", count: 400))
        && kakaoSame("가\n나 다", "가 나\u{200B}다\n") && !kakaoSame("가", "나")
}
