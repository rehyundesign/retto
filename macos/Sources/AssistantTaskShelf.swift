import Foundation

// 작업 모아보기의 정리함과 고정. 레토 목록에서만 숨기고, 세션과 파일은 건드리지 않음.
// 정리한 뒤 그 세션이 다시 움직이면(updatedAtMs 가 커지면) 저절로 목록으로 돌아옴.

/// 이만큼 조용하면 한 번에 정리할 수 있음.
let assistantTaskQuietDays = 3.0

private let assistantLinkPattern = try! NSRegularExpression(pattern: #"https?://\S+"#)
private let assistantCodePattern = try! NSRegularExpression(pattern: #"```[\s\S]*?(```|$)"#)
private let assistantAskPattern = try! NSRegularExpression(
    pattern: #"[?？]|까요|할지|주세요|주시|주실|골라|정해|(알려|말해|해) ?줘|말씀|부탁|하시면|라고 (말)?하면|원하(시|면)|필요하(시|면)|끝나면 |허락|(여부|결정|확인) (결정|필요|대기)|please|let me know"#,
    options: .caseInsensitive)

/// 마지막 말이 물음이나 부탁으로 끝났는지. text 는 잘리지 않은 전체 글이어야 함(물음은 보통 맨 끝에 있음).
/// 말끝만 보는 어림이라, 애매하면 남기는 쪽(true)으로 둠. 주소와 코드 블록 안의 글자는 빼고 봄.
func assistantTaskAsks(_ text: String) -> Bool {
    func drop(_ pattern: NSRegularExpression, _ text: String) -> String {
        pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }
    let tail = String(drop(assistantCodePattern, drop(assistantLinkPattern, text)).trimmingCharacters(in: .whitespacesAndNewlines).suffix(250))
    return assistantAskPattern.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)) != nil
}

/// 훅과 기록 읽기는 마지막 말을 앞 400자까지만 남김. 그보다 짧으면 끝까지 다 있는 것.
func assistantTextIsWhole(_ text: String) -> Bool { !text.isEmpty && text.count < 399 && !text.hasSuffix("…") }

/// 끝난 것이 아니라 하다가 끊긴 작업: 소식 없는 작업 중, 앱이 꺼진 답 필요, 읽은 실패.
func assistantTaskHalted(kind: AssistantTaskKind, raw: PetState, stateSource: String?) -> Bool {
    kind == .idle && ([.running, .review, .jumping, .waiting, .failed].contains(raw) || stateSource == TaskStateSource.unavailable.rawValue)
}

final class AssistantTaskShelf {
    /// 정리한 작업: id 와 그때의 마지막 움직임 시각.
    private var tidied: [String: Double]
    /// 고정한 작업: id 와 고정한 시각. 한 번에 정리할 때 늘 빠짐.
    private var pins: [String: Double]
    private let defaults: UserDefaults?
    private static let tidyKey = "RettoTaskShelf", pinKey = "RettoTaskPins"

    /// defaults 가 nil 이면 저장하지 않음(미리보기, 검사).
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        tidied = defaults?.dictionary(forKey: Self.tidyKey) as? [String: Double] ?? [:]
        pins = defaults?.dictionary(forKey: Self.pinKey) as? [String: Double] ?? [:]
    }

    /// 다시 움직인 작업은 정리함에서 뺌. 안 보이는 작업의 기록은 두 달 뒤에 지움(목록이 잠깐 비어도 잃지 않게).
    func refresh(_ tasks: [AssistantTask], now: Double = Date().timeIntervalSince1970 * 1000) {
        guard !tasks.isEmpty else { return }
        let live = Dictionary(tasks.map { ($0.id, $0.updatedAtMs) }, uniquingKeysWith: max)
        let old = now - 60 * 86_400_000
        let nextTidied = tidied.filter { id, at in live[id].map { $0 <= at } ?? (at > old) }
        // 보이는 고정은 하루에 한 번 시각을 새로 적어, 오래 쓴 고정이 지워지지 않게 함.
        let nextPins = pins.filter { id, at in live[id] != nil || at > old }.map { id, at in (id, live[id] != nil && now - at > 86_400_000 ? now : at) }
            .reduce(into: [String: Double]()) { $0[$1.0] = $1.1 }
        guard nextTidied != tidied || nextPins != pins else { return }
        tidied = nextTidied
        pins = nextPins
        save()
    }

    func isTidied(_ task: AssistantTask) -> Bool {
        guard task.kind == .idle, let at = tidied[task.id] else { return false }
        return task.updatedAtMs <= at
    }
    func isPinned(_ id: String) -> Bool { pins[id] != nil }

    /// 한 번에 정리해도 되는 작업: 쉬는 중, 사흘 넘게 조용함, 고정 안 함, 물음이나 부탁으로 끝나거나 하다가 멈춘 것이 아님, 마지막 말을 끝까지 확인함.
    func canSweep(_ task: AssistantTask, now: Double = Date().timeIntervalSince1970 * 1000) -> Bool {
        task.kind == .idle && task.known && !task.asks && !task.halted && !isPinned(task.id) && !isTidied(task)
            && task.updatedAtMs > 0 && now - task.updatedAtMs > assistantTaskQuietDays * 86_400_000
    }

    /// 쉬는 작업만 정리됨. 정리한 id 를 돌려줌.
    @discardableResult
    func tidy(_ tasks: [AssistantTask]) -> [String] {
        let done = tasks.filter { $0.kind == .idle && !isTidied($0) }
        done.forEach { tidied[$0.id] = $0.updatedAtMs }
        if !done.isEmpty { save() }
        return done.map(\.id)
    }

    func takeOut(_ ids: [String]) {
        ids.forEach { tidied[$0] = nil }
        save()
    }

    func pin(_ id: String, _ on: Bool, now: Double = Date().timeIntervalSince1970 * 1000) {
        pins[id] = on ? now : nil
        if on { tidied[id] = nil }
        save()
    }

    private func save() {
        defaults?.set(tidied, forKey: Self.tidyKey)
        defaults?.set(pins, forKey: Self.pinKey)
    }
}

func assistantTaskShelfSelfTest() -> Bool {
    let now = 100 * 86_400_000.0
    func task(_ id: String, _ days: Double, _ kind: AssistantTaskKind = .idle, asks: Bool = false, known: Bool = true, halted: Bool = false) -> AssistantTask {
        AssistantTask(id: id, kind: kind, title: id, place: "", app: "Orca", updatedAtMs: now - days * 86_400_000, message: "", asks: asks, known: known, halted: halted)
    }
    let suite = "retto-shelf-test-\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { return false }
    defer { defaults.removePersistentDomain(forName: suite) }
    let shelf = AssistantTaskShelf(defaults: defaults)
    let all = [task("old", 4), task("new", 2), task("ask", 5, asks: true), task("pin", 5), task("run", 5, .run), task("unread", 5, known: false), task("stop", 5, halted: true)]
    shelf.pin("pin", true, now: now)
    let sweep = all.filter { shelf.canSweep($0, now: now) }
    let picked = sweep.map(\.id) == ["old"] && shelf.tidy(sweep) == ["old"] && shelf.isTidied(all[0]) && shelf.tidy([all[4]]).isEmpty
    // 하나씩 정리했다가 꺼내도 고정은 남음.
    shelf.tidy([all[3]]); shelf.takeOut(["pin"])
    // 다시 켜도 남고, 목록이 잠깐 비어도 잃지 않고, 다시 움직이면 돌아옴.
    let again = AssistantTaskShelf(defaults: defaults)
    again.refresh([], now: now)
    let kept = again.isTidied(all[0]) && again.isPinned("pin")
    let asking = !again.isTidied(task("old", 4, .ask))
    again.refresh([task("old", 0)], now: now)
    let back = !again.isTidied(task("old", 0)) && !again.isTidied(all[0])
    let words = assistantTaskAsks("다 했어요. 이대로 올릴까요?") && assistantTaskAsks("번호로 골라 주세요.") && ["의견 부탁드립니다!", "어느 쪽인지 알려줘", "필요하면 더 해 드릴게요.", "\"올려줘\"라고 하시면 만들게요.", String(repeating: "긴 설명이에요. ", count: 90) + "올릴까요?"].allSatisfy(assistantTaskAsks)
        && !assistantTaskAsks("커밋했어요. 검사도 통과했어요.")
        && !assistantTaskAsks("주소는 https://a.b/?q=1 이에요.") && !assistantTaskAsks("끝났어요.\n```\nls ?\n```")
    let halted = assistantTaskHalted(kind: .idle, raw: .running, stateSource: nil) && assistantTaskHalted(kind: .idle, raw: .idle, stateSource: "unavailable")
        && !assistantTaskHalted(kind: .idle, raw: .waving, stateSource: nil) && !assistantTaskHalted(kind: .run, raw: .running, stateSource: nil)
    print("assistant shelf: halted \(halted), picked \(picked), kept \(kept), asking \(asking), back \(back), words \(words)")
    return halted && picked && kept && asking && back && words
}
