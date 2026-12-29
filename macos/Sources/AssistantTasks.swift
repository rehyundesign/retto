// 대화 창의 "작업 모아보기". Claude, Codex, Orca, Slack 작업을 LP 로 보여 줌.
//
// 첫 화면의 턴테이블에서 LP 를 바꾸고, 판이나 왼쪽 문을 누르면 전체 목록이 열림.
// 상태와 읽음 판정은 AppDelegate 의 것을 그대로 받아 씀. 여기서 따로 판단하지 않음.
// 주민 얼굴은 이 맥의 자료 폴더에만 둠. 앱과 레포에는 넣지 않으며, 없으면 레토 얼굴로 대신함.

import AppKit

/// 목록에서 묶는 이름. 순서가 곧 급한 순서.
enum AssistantTaskKind: String, CaseIterable {
    case ask, fail, slack, done, run, idle
}

/// state 는 읽음과 끊긴 작업까지 반영한 화면용 상태(AppDelegate.effectiveState).
func assistantTaskKind(state: PetState, source: String?, needsAttention: Bool) -> AssistantTaskKind {
    switch state {
    case .waiting: return .ask
    case .running, .review, .jumping: return .run
    case .failed: return needsAttention ? .fail : .idle
    case .waving: return !needsAttention ? .idle : source == "slack" ? .slack : .done
    case .idle, .sleeping: return .idle
    }
}

/// 어느 앱의 작업인지. 웹 화면의 APPS 와 같은 이름을 씀.
func assistantTaskApp(_ payload: StatePayload) -> String {
    if payload.source == "slack" { return "Slack" }
    if payload.isOrca { return "Orca" }
    if payload.sourceLabel == "Codex" { return "Codex" }
    switch payload.client {
    case "vscode": return "VS Code"
    case "claude": return "Claude 앱"
    case "cli": return "터미널"
    default: return "Claude Code"
    }
}

struct AssistantTask: Equatable {
    let id: String
    let kind: AssistantTaskKind
    let title: String
    let place: String
    let app: String
    let updatedAtMs: Double
    let message: String
    /// 마지막 말이 물음이나 부탁으로 끝남.
    var asks = false
    /// 마지막 말을 끝까지 확인함. 아직 못 읽었으면 한 번에 정리하지 않음.
    var known = true
    /// 끝난 것이 아니라 하다가 끊긴 작업.
    var halted = false
}

/// 급한 순서, 같은 상태에서는 최근 순서. asks 는 쉬는 작업에만 묻고, nil 이면 마지막 말을 끝까지 못 읽은 것.
func assistantTasks(_ sessions: [StatePayload], idleLimit: Int = .max, state: (StatePayload) -> PetState,
                    needsAttention: (StatePayload) -> Bool, message: (StatePayload) -> String?,
                    asks: (StatePayload) -> Bool? = { _ in nil }) -> [AssistantTask] {
    var groups: [AssistantTaskKind: [StatePayload]] = [:]
    for payload in sessions where !payload.isClosed && !payload.id.isEmpty {
        groups[assistantTaskKind(state: state(payload), source: payload.source,
                                 needsAttention: needsAttention(payload)), default: []].append(payload)
    }
    return AssistantTaskKind.allCases.flatMap { kind -> [AssistantTask] in
        let sorted = (groups[kind] ?? []).sorted { ($0.updatedAtMs ?? 0) > ($1.updatedAtMs ?? 0) }
        return (kind == .idle ? Array(sorted.prefix(idleLimit)) : sorted).map { payload in
            let app = assistantTaskApp(payload)
            let asked = kind == .idle ? asks(payload) : nil
            let text = (message(payload) ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return AssistantTask(id: payload.id, kind: kind, title: payload.title == "No name" ? "이름 없는 작업" : payload.title,
                                 place: payload.project == app ? "" : payload.project, app: app,
                                 updatedAtMs: payload.updatedAtMs ?? 0, message: String(text.prefix(200)),
                                 asks: asked == true, known: asked != nil,
                                 halted: assistantTaskHalted(kind: kind, raw: payload.petState, stateSource: payload.stateSource))
        }
    }
}

/// 작업마다 주민 한 명. 한 번 정한 얼굴은 그 작업이 목록에 있는 동안 바뀌지 않음.
func assistantAssignFaces(_ ids: [String], names: [String], previous: [String: String]) -> [String: String] {
    guard !names.isEmpty else { return [:] }
    var result = previous.filter { ids.contains($0.key) && names.contains($0.value) }
    for id in ids where result[id] == nil {
        // 실행할 때마다 바뀌는 hashValue 대신 고정된 계산을 씀.
        let start = Int(id.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 } % UInt32(names.count))
        let used = Set(result.values)
        let order = (0..<names.count).map { names[(start + $0) % names.count] }
        result[id] = order.first { !used.contains($0) } ?? order[0]
    }
    return result
}

/// 웹 화면에 보낼 그림과 작업 목록을 만듦. 이미 보낸 그림은 다시 보내지 않음.
final class AssistantTaskDeck {
    private static let facesKey = "RettoTaskFaces"
    private static let doorFace = "dj-kk"
    private let folder: URL
    private var names: [String]
    private var assigned: [String: String]
    private let defaults: UserDefaults?
    private var sentFaces: Set<String> = []
    private var sentApps: Set<String> = []
    private var sentBase = false

    /// defaults 가 nil 이면 정한 얼굴을 저장하지 않음(미리보기, 검사).
    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Retto/task-faces"),
         defaults: UserDefaults? = .standard) {
        self.folder = folder
        self.defaults = defaults
        names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".svg") }.map { String($0.dropLast(4)) }.filter { $0 != Self.doorFace }.sorted()
        assigned = defaults?.dictionary(forKey: Self.facesKey) as? [String: String] ?? [:]
    }

    /// 웹 화면을 다시 불러오면 그림도 처음부터 보냄.
    func reset() { sentFaces = []; sentApps = []; sentBase = false }

    func page(_ tasks: [AssistantTask], shelf: AssistantTaskShelf) -> [[String: Any]] {
        shelf.refresh(tasks)
        let next = assistantAssignFaces(tasks.map(\.id), names: names, previous: assigned)
        if next != assigned {
            assigned = next
            defaults?.set(next, forKey: Self.facesKey)
        }
        return tasks.map { ["id": $0.id, "k": $0.kind.rawValue, "t": $0.title, "r": $0.place, "app": $0.app,
                            "at": $0.updatedAtMs, "say": $0.message, "f": assigned[$0.id] ?? "",
                            "q": $0.asks || $0.halted, "h": $0.halted, "pin": shelf.isPinned($0.id), "x": shelf.isTidied($0), "old": shelf.canSweep($0)] }
    }

    /// 아직 보내지 않은 얼굴과 앱 아이콘. 보낼 것이 없으면 nil.
    func art(_ tasks: [AssistantTask]) -> [String: Any]? {
        var faces: [String: String] = [:], apps: [String: String] = [:], payload: [String: Any] = [:]
        if !sentBase {
            sentBase = true
            payload["retto"] = pngURL(NSApp.applicationIconImage, side: 280) ?? ""
            faces["door"] = svgURL(Self.doorFace)
        }
        for name in Set(tasks.compactMap { assigned[$0.id] }) where sentFaces.insert(name).inserted { faces[name] = svgURL(name) }
        for app in Set(tasks.map(\.app)) where sentApps.insert(app).inserted { apps[app] = appIcon(app) }
        if !faces.isEmpty { payload["faces"] = faces }
        if !apps.isEmpty { payload["apps"] = apps }
        return payload.isEmpty ? nil : payload
    }

    private func svgURL(_ name: String) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".svg")) else { return nil }
        return "data:image/svg+xml;base64," + data.base64EncodedString()
    }

    private func appIcon(_ app: String) -> String? {
        let ids = ["Orca": OpenApp.orca.bundleIdentifier, "Codex": OpenApp.codex.bundleIdentifier,
                   "VS Code": OpenApp.vscode.bundleIdentifier, "Claude 앱": OpenApp.claude.bundleIdentifier,
                   "Claude Code": OpenApp.claude.bundleIdentifier, "터미널": "com.apple.Terminal",
                   "Slack": "com.tinyspeck.slackmacgap"]
        guard let id = ids[app], let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return pngURL(NSWorkspace.shared.icon(forFile: url.path), side: 64)
    }

    private func pngURL(_ image: NSImage?, side: Int) -> String? {
        guard let image, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]).map { "data:image/png;base64," + $0.base64EncodedString() }
    }
}

/// 미리보기(--tasks)에 쓰는 예시.
func previewAssistantTasks() -> [AssistantTask] {
    let now = Date().timeIntervalSince1970 * 1000
    let rows: [(AssistantTaskKind, String, String, String, Double, String)] = [
        (.ask, "결제 오류 수정", "shop-web", "VS Code", 3, "결제 기록 파일을 지워도 될까요?"),
        (.ask, "로그인 문구 고치기", "shop-web", "Claude 앱", 8, "버튼 이름은 시작하기와 계속하기 중 어느 쪽이 좋을까요?"),
        (.fail, "설치 파일 만들기", "homebrew-retto", "Orca", 12, "서명 단계에서 멈췄어요. 인증서를 찾지 못했어요."),
        (.slack, "디자인 리뷰 시간 문의", "", "Slack", 5, "내일 리뷰를 3시로 옮겨도 괜찮을까요?"),
        (.run, "대화 창 디자인 다듬기", "retto", "Orca", 0, "버튼 간격을 4px 단위로 맞추는 중"),
        (.run, "사용법 문서 정리", "retto", "Codex", 0, "바뀐 메뉴 이름을 문서에 옮겨 줘"),
        (.done, "README 첫 문장 다듬기", "retto", "터미널", 6, "첫 문장을 두 줄로 줄이고 커밋했어요."),
        (.idle, "주간 정리 초안", "planning", "Claude Code", 130, "이번 주에 끝낸 일 다섯 가지를 정리했어요."),
        (.idle, "가격표 문구 바꾸기", "shop-web", "Orca", 5_900, "두 가지로 써 봤어요. 어느 쪽으로 할까요?"),
        (.idle, "아이콘 이름 맞추기", "retto", "Orca", 6_100, "이름을 모두 맞추고 커밋했어요."),
        (.idle, "회의록 옮기기", "planning", "VS Code", 7_300, "세 개를 옮겼어요."),
        (.idle, "안 쓰는 그림 찾기", "shop-web", "Codex", 8_200, "안 쓰는 그림 12개를 찾아 목록으로 적었어요."),
    ]
    return rows.enumerated().map { index, row in
        AssistantTask(id: "preview-\(index)", kind: row.0, title: row.1, place: row.2, app: row.3,
                      updatedAtMs: now - row.4 * 60_000, message: row.5, asks: row.0 == .idle && assistantTaskAsks(row.5))
    }
}

func runAssistantTasksSelfTest() -> Bool {
    func session(_ id: String, _ state: String, source: String = "claude", client: String? = nil, at: Double, title: String? = "제목") -> StatePayload {
        var record: [String: Any] = ["state": state, "sessionId": id, "source": source, "updatedAtMs": at,
                                     "projectName": source == "slack" ? "Slack" : "retto", "lastAssistantMessage": "한 줄\n 두 줄"]
        if let client { record["client"] = client }
        if let title { record["sessionTitle"] = title }
        return try! JSONDecoder().decode(StatePayload.self, from: JSONSerialization.data(withJSONObject: record))
    }
    let sessions = [session("idle-old", "idle", at: 1), session("idle-new", "idle", at: 9, title: nil),
                    session("run", "running", client: "vscode", at: 5), session("read", "waving", at: 8),
                    session("done", "waving", client: "cli", at: 4), session("slack", "waving", source: "slack", at: 3),
                    session("fail", "failed", client: "orca", at: 2), session("ask1", "waiting", source: "codex", at: 6),
                    session("ask2", "waiting", client: "claude", at: 7)]
    let tasks = assistantTasks(sessions, idleLimit: 2, state: { $0.petState }, needsAttention: { $0.id != "read" },
                               message: { $0.lastAssistantMessage })
    let order = tasks.map(\.id) == ["ask2", "ask1", "fail", "slack", "done", "run", "idle-new", "read"]
    let apps = tasks.map(\.app) == ["Claude 앱", "Codex", "Orca", "Slack", "터미널", "VS Code", "Claude Code", "Claude Code"]
    // "확인해 볼 것" 칸과 미니 레토 배지는 같은 작업을 모두 셈.
    let same = tasks.filter { [.ask, .fail, .slack, .done].contains($0.kind) }.map(\.id).sorted()
        == attentionBadgeSessions(sessions, needsAttention: { $0.id != "read" }).map(\.id).sorted()
    let text = tasks[0].message == "한 줄 두 줄" && tasks[3].place.isEmpty && tasks[6].title == "이름 없는 작업"
    let first = assistantAssignFaces(["a", "b", "c"], names: ["x", "y", "z"], previous: [:])
    let faces = Set(first.values).count == 3
        && assistantAssignFaces(["c", "a", "d"], names: ["x", "y", "z"], previous: first)["a"] == first["a"]
        && assistantAssignFaces(["a", "b"], names: ["x"], previous: [:]) == ["a": "x", "b": "x"]
        && assistantAssignFaces(["a"], names: [], previous: first).isEmpty
    print("assistant tasks: order \(order), apps \(apps), same \(same), text \(text), faces \(faces)")
    return order && apps && same && text && faces && assistantRepoFacesSelfTest() && assistantTaskShelfSelfTest() && assistantTaskLineSelfTest()
}

func assistantTasksStyle() -> String {
    #"""
.lproom{position:absolute;left:var(--sw,245px);top:0;right:0;bottom:0;z-index:25;display:flex;flex-direction:column;container-type:inline-size;background:#FFF8E6;color:#4A3827;font-size:16px;line-height:22.5px;outline:0;transition:left .45s cubic-bezier(.3,1.35,.5,1)}
.lproom[hidden]{display:none}.shut .lproom{left:88px}
.lphead{flex:none;display:flex;align-items:center;gap:13px;padding:32px 16px 7px 14px;background:#F1EAD8}
.lphead h2{margin:0;font:400 20px/26.5px Jua,ui-rounded,sans-serif;white-space:nowrap}
.lphead p{flex:1;min-width:0;margin:0;font-size:15.5px;color:#665039;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.lphead button{flex:none;width:34.5px;height:34.5px;display:grid;place-items:center;border-radius:50%}.lphead button:hover{background:#E4DAC0}
.lphead svg{width:17.5px;fill:none;stroke:currentColor;stroke-width:2.4;stroke-linecap:round}
.lp{--s:88px;position:relative;display:block;flex:none;width:var(--s);height:var(--s);border-radius:50%}
.lp .v{position:absolute;inset:0;border-radius:50%;display:grid;place-items:center;background:repeating-radial-gradient(circle,#352B25 0 1.5px,#463931 1.5px 3px)}
.lp .lb{width:64%;height:64%;border-radius:50%;display:grid;place-items:center;background:var(--l,#F8E2A0);box-shadow:0 0 0 2px #2C2420}
.lp img{width:86%;height:86%;display:block;-webkit-user-drag:none}
.lp:after{content:"";position:absolute;inset:0;border-radius:50%;pointer-events:none;background:conic-gradient(from 20deg,transparent 0 8%,rgba(255,255,255,.2) 13%,transparent 19% 57%,rgba(255,255,255,.16) 63%,transparent 69%);-webkit-mask:radial-gradient(circle,transparent 46%,#000 47%);mask:radial-gradient(circle,transparent 46%,#000 47%)}
.lpturn .v{animation:lpspin var(--t,2.6s) linear infinite}@keyframes lpspin{to{transform:rotate(1turn)}}
.lptag{display:inline-block;padding:1.5px 12px 2.5px;border-radius:13.5px;font-size:14.5px;line-height:21.5px;font-weight:650;background:var(--b);color:var(--f)}
.s-ask{--b:#A9D5F5;--f:#123F66;--r:#0174E3}.s-fail{--b:#DC0714;--f:#FFF;--r:#DC0714}.s-slack{--b:#CDB6E3;--f:#40235F}.s-run{--b:#A5C77F;--f:#263F14}.s-done{--b:#F7B27C;--f:#4F2200}.s-idle{--b:#E5DDCB;--f:#57493A}
.lpgo{padding:8px 21.5px 9.5px;border-radius:20px;font-weight:650;background:#A5C77F;color:#263F14;box-shadow:inset 0 0 0 2.5px rgba(255,255,255,.4),0 3.5px 0 #82A85B}
.lpgo:active{transform:translateY(2.5px);box-shadow:inset 0 0 0 2.5px rgba(255,255,255,.4)}
.lpempty{margin:auto;text-align:center;font-size:17.5px;line-height:26.5px}.lpempty b{display:block;font:400 22.5px/32px Jua,ui-rounded,sans-serif}
.lp.photo .lb{overflow:hidden}.lp.photo img{width:100%;height:100%;object-fit:cover;transform:scale(1.18)}
.songs{flex:1;min-height:0;overflow-y:auto;padding:5.5px 24px 29.5px}
.songs h4{display:flex;gap:8px;align-items:center;margin:18.5px 0 8px;font-size:16px;font-weight:400}
.song{position:relative;display:flex;align-items:center;gap:10.5px;margin-bottom:6.5px;padding-right:12px;border-radius:18.5px;background:#FFFEF7;box-shadow:0 2px 0 #E9DCC0}
.song:hover{background:#FBF3DF}.song.on{background:#F8E2A0;box-shadow:0 2px 0 #E3C778}
.pickjob{flex:1;min-width:0;display:grid;grid-template-columns:58.5px minmax(0,1fr) 132px 94px;align-items:center;column-gap:14.5px;padding:6.5px 0 8px 9.5px;text-align:left;border-radius:18.5px}
.song .lp{--s:58.5px}
.song b,.song small{display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.song b{font-size:17.5px;line-height:24px;font-weight:650}.song small{font-size:15.5px;line-height:21.5px;color:#5E4A32}
.song .lpnow{white-space:normal;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical}.song .wh{font-size:15.5px;line-height:21.5px}.song time{font-size:15.5px;color:#5E4A32;text-align:right}
.song .lpgo{flex:none;padding:4px 16px 5.5px;font-size:15.5px;border-radius:16px;box-shadow:inset 0 0 0 2px rgba(255,255,255,.4),0 2.5px 0 #82A85B}
.lpapp{flex:none;display:grid;place-items:center;width:24px;height:24px;border-radius:6.5px;font:650 13.5px/1 ui-rounded,sans-serif}i.lpapp{background:#4A3827;color:#fff}
.cover{position:relative}.cover .lpapp{position:absolute;right:-10px;bottom:-4px;width:26px;height:26px;border-radius:8px;background-color:#FFFEF7;box-shadow:0 0 0 2px #FFFEF7}.cover i.lpapp{background:#4A3827}
.pickjob{column-gap:20px}.song .wh b{font-size:16px;line-height:22.5px}
.lpapps{flex:none;display:flex;flex-wrap:wrap;gap:8px;padding:14.5px 24px 12px;border-bottom:1.5px solid #EADDBF}
.lpapps button{display:flex;align-items:center;gap:6.5px;height:37.5px;padding:0 14.5px 0 9.5px;border-radius:18.5px;background:#F3E8CE;font-size:16px;font-weight:600;white-space:nowrap}.lpapps button:first-child{padding-left:14.5px}
.lpapps button:hover{background:#EBDDBB}.lpapps button[aria-pressed=true]{background:#4A3827;color:#FFFBEC}
@container (max-width:470px){.songs{padding-inline:16px}.pickjob{grid-template-columns:50.5px minmax(0,1fr) auto;column-gap:12px}.song .lp{--s:50.5px}.song .wh{display:none}}
@container (max-width:470px){.lpapps{padding-inline:16px;gap:6.5px}.lpapps button{height:33.5px;padding:0 10.5px 0 6.5px;font-size:15.5px}.lpapps .lpapp{width:21.5px;height:21.5px}.pickjob{column-gap:17.5px}}
.songs h4 .n{flex:1}.lpsweep,.lpmore,.lpundo button,.lpfoot button{padding:4px 14px 5px;border-radius:15px;background:#F3E4BF;font-size:15px;line-height:21px;font-weight:600}.lpsweep:hover,.lpmore:hover,.lpundo button:hover,.lpfoot button:hover{background:#EBD8A8}
.song .st{display:flex;flex-direction:column;align-items:flex-end;gap:2px;white-space:nowrap}.song .st .lptag{padding:0 8px 1px;font-size:13.5px;line-height:20px;font-style:normal}
.lpmore{display:block;margin:4px auto 10px}.songs .lpnote{margin:0 0 10px;font-size:15px;color:#665039}
.lpacts{flex:none;display:flex;justify-content:flex-end;gap:2px;width:66px}.lpacts button{display:grid;place-items:center;width:32px;height:32px;border-radius:50%;opacity:0}.lpacts svg{width:17px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}.song:hover .lpacts button,.lpacts button:focus-visible,.lpacts [aria-pressed=true]{opacity:1}.lpacts button:hover{background:#EFE2C2}.lpacts [aria-pressed=true]{color:#A5432F}.lpacts [aria-pressed=true] svg{fill:#F3C0AE}
.lpfoot{flex:none;display:flex;align-items:center;gap:10px;padding:9px 24px 11px;border-top:1.5px solid #EADDBF;font-size:15px;color:#665039}.lpfoot span{flex:1;min-width:0}
.lpundo{flex:none;display:flex;align-items:center;gap:10px;padding:9px 24px;background:#E5EFD6;color:#2F4A1C;font-size:15.5px}.lpundo span{flex:1;min-width:0}
/* 여는 순간 커지는 판 */
.lpgrow{position:absolute;z-index:26;pointer-events:none}.lpgrow .lp{position:relative;inset:0}
/* 오른쪽 막대의 문: 터미널 아래, 카톡 위. 다른 막대 단추와 같은 크기 */
.rail .lpdoor{padding:0}.rail .lpdoor .lp{--s:30px}.rail .lpdoor[aria-pressed=true]{background:#FFFDF6;box-shadow:0 2px 0 #DDCFAE}
.rail .lpdoor em{position:absolute;top:-3px;right:-4px;min-width:18px;height:18px;padding:0 4px;border-radius:9px;background:var(--b);color:var(--f);font:700 11.5px/18px ui-rounded,sans-serif;font-style:normal;text-align:center}
.lpdoor:hover .lp .v{animation:lpspin 2.6s linear infinite}
/* 첫 화면의 턴테이블. 작업이 있으면 "최근 작업" 요약 대신 보임 */
.home-content:has(.player) .recap{display:none}.hi .player{margin:0 auto 22px;text-align:left}.hi:has(.player) p:not(.player p),.hi:has(.player)>h2{display:none}
.player{display:flex;align-items:center;gap:22px;width:min(100%,560px);padding:16px 22px 18px 16px;border-radius:34px;background:#FFFBEC;box-shadow:0 3px 0 #E8D9B4,0 8px 18px rgba(80,90,70,.1);color:#4A3827}
.lptable{position:relative;flex:none;width:236px;height:168px;border-radius:24px;background:#A6D9D0;box-shadow:inset 0 0 0 2px rgba(255,255,255,.4),0 4px 0 #83BDB3}
.plate{position:absolute;left:10px;top:10px;width:148px;height:148px;border-radius:50%;background:#8CC7BD;box-shadow:inset 0 0 0 3px #7DB9AF;cursor:pointer}
.plate .lp{--s:140px;position:absolute;left:4px;top:4px}
.plate .hint{position:absolute;left:50%;bottom:9px;z-index:2;transform:translateX(-50%);padding:1px 10px 3px;border-radius:12px;background:#FFFBEC;color:#4A3827;font-size:13.4px;white-space:nowrap;opacity:0;transition:opacity .15s;pointer-events:none}.plate:hover .hint,.plate:focus-visible .hint{opacity:1}
.arm{position:absolute;left:190px;top:14px;width:32px;height:128px;transform-origin:16px 16px;transition:transform .35s cubic-bezier(.3,1.2,.5,1);pointer-events:none}.lptable.on .arm{transform:rotate(41deg)}
.swap{position:absolute;right:9px;bottom:12px;display:flex;gap:5px}.swap button{display:grid;place-items:center;width:30px;height:30px;border-radius:50%;background:#F7CE85;box-shadow:inset 0 0 0 2px rgba(255,255,248,.45),0 2.5px 0 #D8AC62}.swap button:active{transform:translateY(2px);box-shadow:inset 0 0 0 2px rgba(255,255,248,.45)}.swap svg{width:14px;fill:none;stroke:#4A3827;stroke-width:3.4;stroke-linecap:round;stroke-linejoin:round}
.pinfo{flex:1;min-width:0;font-size:14.7px;line-height:21px}.pinfo p{margin:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.pinfo .lptag{display:inline-block;padding:1px 11px 3px;border-radius:13px;font-size:13.6px;line-height:20px;font-weight:650;background:var(--b);color:var(--f)}
.pinfo h2{margin:6px 0 0;font:400 21px/28px Jua,ui-rounded,sans-serif;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.pinfo .lpapp{width:24px;height:24px;border-radius:7px}.pinfo .from{display:flex;align-items:center;gap:6px;height:26px}
.pinfo .lpsay{margin-top:3px;min-height:42px;white-space:normal;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical}
.pbtn{display:flex;gap:8px;margin-top:11px}.pbtn button{white-space:nowrap;padding:5px 14px 7px;border-radius:17px;font-size:14.7px;font-weight:650;background:#F3E4BF;box-shadow:inset 0 0 0 2px rgba(255,255,255,.4),0 2.5px 0 #DEC994}.pbtn .pgo{background:#A5C77F;color:#263F14;box-shadow:inset 0 0 0 2px rgba(255,255,255,.4),0 2.5px 0 #82A85B}
@media (max-width:760px){.player{gap:14px;padding:12px 14px 14px 12px;border-radius:26px}.lptable{zoom:.74}.pinfo h2{font-size:18px;line-height:24px;margin-top:3px}.pinfo .lpsay{-webkit-line-clamp:1;margin-top:1px;min-height:0}.pbtn{margin-top:7px;gap:6px}.pbtn button{padding:3px 10px 5px;font-size:13.6px}}
@media (prefers-reduced-motion:reduce){.arm{transition:none}}
@media (max-height:650px){.home-content:has(.player) .isle{display:none}}
@media (prefers-reduced-motion:reduce){.lpturn .v,.lpdoor:hover .lp .v{animation:none}.lproom{transition:none}}
"""#
}

func assistantTasksScript() -> String {
    #"""
// 작업 모아보기: 오른쪽 막대의 문, 첫 화면 턴테이블, 전체 목록. 작업 자료는 R.tasks, 그림은 R.taskArt 로 받음.
(()=>{
const KIND={ask:'답 필요',fail:'실패',slack:'새 메시지',done:'새로 끝남',run:'작업 중',idle:'쉬는 중'};
// 미니 레토 배지가 세는 것과 같은 상태
const CHECK=['ask','fail','slack','done'],inCheck=j=>CHECK.includes(j.k);
const TINT=['#F8E2A0','#CFE0B4','#BFE3DC','#F6CDBF','#D9CDEB','#F3D6E2'],APPS=['Orca','Codex','VS Code','Claude 앱','터미널','Claude Code','Slack'];
const ART={faces:{},apps:{},retto:''},I=(p)=>`<svg viewBox="0 0 24 24" aria-hidden="true">${p}</svg>`;
let jobs=[],all=[],view='',more=false,oldOpen=false,restOpen=false,undo=null,undoT=0,pick=null,touched=false,open=false,only=null,src=null,turning=0,discKey='',drawn='',held=false,later=false;
const face=j=>ART.faces[j.f]||ART.retto,tint=j=>TINT[[...j.id].reduce((n,c)=>(n*31+c.charCodeAt(0))>>>0,7)%TINT.length];
const disc=(img,plain,l,spin)=>`<span class="lp${spin?' lpturn':''}${plain?' photo':''}" style="--l:${l}"><span class="v"><span class="lb">${img?`<img src="${img}" alt="">`:''}</span></span></span>`;
const lp=(j,spin)=>disc(face(j),!ART.faces[j.f],tint(j),spin);
const icon=a=>ART.apps[a]?`<img class="lpapp" src="${ART.apps[a]}" alt="">`:`<i class="lpapp" aria-hidden="true">${esc(a[0])}</i>`;
const ago=t=>{const m=Math.floor((Date.now()-t)/6e4);return !t?'':m<1?'방금':m<60?m+'분 전':m<1440?Math.floor(m/60)+'시간 전':Math.floor(m/1440)+'일 전'};
const summary=()=>Object.keys(KIND).filter(k=>k!=='idle').map(k=>[k,jobs.filter(j=>j.k===k).length]).filter(x=>x[1]).map(([k,n])=>`${KIND[k]} ${n}`).join(', ');
const go=id=>post('task',{id});
/* 정리함: 숨긴 작업. 첫 화면 턴테이블에는 쉬는 작업을 12개까지만 올림 */
const boxed=()=>all.filter(j=>j.x),deck=()=>{let n=0;return jobs.filter(j=>j.k!=='idle'||j.id===pick||(!j.old&&++n<=12))};
const PINI=I('<path d="M9 4h6l-1 6 3 3v2H7v-2l3-3zM12 15v5"/>'),BOXI=I('<path d="M4 8h16v11H4zM3 4.500h18V8H3zM10 12h4"/>'),OUTI=I('<path d="M4 13v6h16v-6M12 15V4M8 8l4-4 4 4"/>');
const acts=j=>`<span class="lpacts">${j.x?`<button data-out="${esc(j.id)}" aria-label="${esc(j.t)} 꺼내기" title="목록으로 꺼내기">${OUTI}</button>`:`<button data-pinj="${esc(j.id)}" aria-pressed="${!!j.pin}" aria-label="${esc(j.t)} ${j.pin?'고정 풀기':'고정'}" title="${j.pin?'고정 풀기':'고정: 한 번에 정리할 때 빠져요'}">${PINI}</button>${j.k==='idle'?`<button data-box="${esc(j.id)}" aria-label="${esc(j.t)} 정리함으로" title="정리함으로">${BOXI}</button>`:''}`}</span>`;
// 줄마다 붙는 작은 이름표: 확인해 볼 것은 상태, 쉬는 작업은 멈춤과 물음
const mark=j=>{const [k,n]=inCheck(j)?[j.k,KIND[j.k]]:j.h?['idle','하다가 멈춤']:j.q?['idle','물음으로 끝남']:[];return n?`<i class="lptag s-${k}">${n}</i>`:''};
const songs=js=>js.map(j=>`<div class="song${j.id===pick?' on':''}"><button class="pickjob" data-job="${esc(j.id)}" aria-pressed="${j.id===pick}"><span class="cover">${lp(j,j.id===pick)}${icon(j.app)}</span><span><b>${esc(j.t)}</b><small${j.k==='run'||j.k==='ask'?` class="lpnow" title="${esc(j.say)}"`:''}>${esc(j.say)}</small></span><span class="wh"><b>${esc(j.app)}</b><small>${esc(j.r)}</small></span><span class="st">${mark(j)}<time>${ago(j.at)}</time></span></button>${acts(j)}<button class="lpgo" data-go="${esc(j.id)}" aria-label="${esc(j.t)} 작업으로 가기">가기</button></div>`).join('');
const head=(k,name,n,btn)=>`<h4><span class="lptag s-${k}">${name}</span><span class="n">${n}</span>${btn||''}</h4>`;
/* 확인해 볼 것(미니 레토 배지와 같은 작업), 작업 중, 고정, 쉬는 중 순서. 쉬는 중은 한 줄로 접고, 그 안에 종료됨(사흘 넘게 조용함)을 또 접어 둠 */
function rooms(js){const chk=js.filter(inCheck).sort((a,b)=>CHECK.indexOf(a.k)-CHECK.indexOf(b.k)),run=js.filter(j=>j.k==='run'),idle=js.filter(j=>j.k==='idle'),pin=idle.filter(j=>j.pin),rest=idle.filter(j=>!j.pin);
 return head('ask','확인해 볼 것',chk.length)+(chk.length?songs(chk):'<p class="lpnote">지금은 확인할 것이 없어요</p>')
  +(run.length?head('run',KIND.run,run.length)+songs(run):'')+(pin.length?head('idle','고정',pin.length)+songs(pin):'')
  +(rest.length?head('idle',KIND.idle,rest.length,`<button class="lpsweep" data-rest aria-label="쉬는 중 ${restOpen?'접기':'펼치기'}" aria-expanded="${restOpen}">${restOpen?'접기':'펼치기'}</button>`)+(restOpen?restful(rest):''):'')}
/* 물음으로 끝났거나 하다가 멈춘 것을 앞에 둠 */
function restful(js){const live=js.filter(j=>!j.old),rest=[...live.filter(j=>j.q),...live.filter(j=>!j.q)],old=js.filter(j=>j.old),top=more?rest:rest.slice(0,12);
 return songs(top)+(rest.length>top.length?`<button class="lpmore" data-more>${rest.length-top.length}개 더 보기</button>`:'')
  +(old.length?head('idle','종료됨',old.length,`<button class="lpsweep" data-ended aria-label="종료됨 ${oldOpen?'접기':'펼치기'}" aria-expanded="${oldOpen}">${oldOpen?'접기':'펼치기'}</button><button class="lpsweep" data-sweep>모두 정리함으로</button>`)+(oldOpen?songs(old):'<p class="lpnote">3일 넘게 조용한 작업이에요. 다시 움직이면 위로 올라와요</p>'):'')}

const room=document.createElement('section');room.className='lproom';room.hidden=true;room.tabIndex=-1;room.setAttribute('aria-label','작업 모아보기');win.append(room);
const door=document.createElement('button');door.className='lpdoor';door.title='작업 모아보기';
{const rail=$('rail'),kk=rail.querySelector('[data-tool=kakao]');if(kk)kk.before(door);else rail.append(door)}
door.onclick=()=>{src=null;ask(!open)};
function ask(on){show(on);post('tasks',{on})}

function paintDoor(){const n=jobs.filter(inCheck).length,sum=summary(),tip='작업 모아보기'+(n?`, 확인해 볼 것 ${n}개`:'')+(sum?`: ${sum}`:''),ask=jobs.some(j=>j.k==='ask');door.setAttribute('aria-pressed',open);door.setAttribute('aria-label',tip);
 // 확인해 볼 것의 수(미니 레토 배지와 같음). 올리면 작업 중까지 무엇이 몇 개인지 보임. 답할 것이 있으면 파란색, 없으면 주황색.
 door.title=tip;delete door.dataset.tip;
 door.innerHTML=disc(ART.faces.door||ART.retto,!ART.faces.door,'#F8E2A0',open)+(n?`<em class="s-${ask?'ask':'done'}">${n>99?'99+':n}</em>`:'')}

function markup(){const box=view==='box',src=box?boxed():jobs,mine=()=>src.filter(j=>!only||j.app===only),n=boxed().length;
 return `<header class="lphead"><button ${box?'data-back aria-label="작업 모아보기로" title="작업 모아보기로"':'data-side aria-label="대화 목록 여닫기" title="대화 목록 여닫기"'}>${I(box?'<path d="M14 6l-6 6 6 6"/>':'<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M9 5v14"/>')}</button><h2>${box?'정리함':'작업 모아보기'}</h2><p>${box?'목록에서만 숨겼어요. 다시 움직이면 저절로 돌아와요':summary()}</p><button data-x aria-label="닫기" title="닫기 (Esc)">${I('<path d="M6 6l12 12M18 6L6 18"/>')}</button></header>`
 +(undo&&!box?`<div class="lpundo" role="status"><span>${undo.length}개를 정리함으로 옮겼어요</span><button data-undo>되돌리기</button></div>`:'')
 +(src.length?`<div class="lpapps" role="group" aria-label="앱으로 골라 보기"><button data-app="" aria-pressed="${!only}">전체 ${src.length}</button>${APPS.map(a=>[a,src.filter(j=>j.app===a).length]).filter(x=>x[1]).map(([a,c])=>`<button data-app="${a}" aria-pressed="${only===a}">${icon(a)}${a} ${c}</button>`).join('')}</div><div class="songs">${box?head('idle','정리한 작업',mine().length,`<button class="lpsweep" data-outall>모두 꺼내기</button>`)+songs(mine()):rooms(mine())}</div>`
  :box?'<div class="lpempty"><b>정리함이 비었어요</b></div>':'<div class="lpempty"><b>지금은 틀 LP가 없어요</b>Claude나 Codex에서 작업을 시작하면 여기에 나와요.</div>')
 +(!box&&n?`<footer class="lpfoot"><span></span><button data-openbox>정리함 ${n}</button></footer>`:'')}
function drawRoom(){const old=room.querySelector('.songs'),keep=old?old.scrollTop:0,at=document.activeElement&&room.contains(document.activeElement)?document.activeElement:null,key=at&&['job','go','app','pinj','box','out','sweep','rest','ended','more','undo','openbox','back','outall'].find(k=>at.dataset[k]!=null),back=key&&`[data-${key}${at.dataset[key]?`="${CSS.escape(at.dataset[key])}"`:''}]`;
 if(only&&!(view==='box'?boxed():jobs).some(j=>j.app===only))only=null;
 const html=markup();
 // 바뀐 것이 없으면 다시 그리지 않음. 누르던 단추와 도는 판이 그대로 남음.
 if(html===drawn&&room.childNodes.length)return;drawn=html;room.innerHTML=html;
 const s=room.querySelector('.songs');if(s)s.scrollTop=keep;if(back)(room.querySelector(back)||room).focus({preventScroll:true})}
/* 정리함에서 고른 LP 는 그 화면에서만. 나가면 목록에 있는 작업으로 돌아감 */
function keepPick(){if(jobs.some(j=>j.id===pick))return;touched=false;pick=jobs.length?jobs[0].id:null}
function choose(id){pick=id;touched=true;room.querySelectorAll('.song').forEach(r=>{const b=r.querySelector('[data-job]'),on=b.dataset.job===pick;r.classList.toggle('on',on);b.setAttribute('aria-pressed',on);r.querySelector('.lp').classList.toggle('lpturn',on)});drawn=markup();player()}
room.onclick=e=>{const t=e.target;if(t.closest('[data-x]'))return ask(false);if(t.closest('[data-side]'))return post('toggle');
 const hit=k=>{const b=t.closest('[data-'+k+']');return b&&(b.dataset[k]||true)};let v;
 if(hit('back')||hit('openbox')){view=view==='box'?'':'box';only=null;keepPick();drawRoom();room.focus({preventScroll:true});const l=room.querySelector('.songs');if(l)l.scrollTop=0;return}
 if(hit('rest')){restOpen=!restOpen;drawRoom();return}
 if(hit('ended')){oldOpen=!oldOpen;drawRoom();return}
 if(hit('more')){more=true;drawRoom();return}
 if(v=hit('pinj')){post('taskPin',{id:v,on:!(jobs.find(j=>j.id===v)||{}).pin});return}
 if(v=hit('box')){post('taskBox',{ids:[v]});return}
 if(v=hit('out')){post('taskOut',{ids:[v]});return}
 if(hit('outall')){post('taskOut',{ids:boxed().filter(j=>!only||j.app===only).map(j=>j.id)});return}
 if(hit('sweep')){post('taskBox',{ids:jobs.filter(j=>j.old&&(!only||j.app===only)).map(j=>j.id),sweep:true});return}
 if(hit('undo')){const ids=undo;undo=null;post('taskOut',{ids});drawRoom();return}
 const f=t.closest('[data-app]');if(f){only=f.dataset.app||null;drawRoom();room.querySelector('.songs').scrollTop=0;return}
 const g=t.closest('[data-go]');if(g){choose(g.dataset.go);go(g.dataset.go);return}
 const r=t.closest('.song');if(r)choose(r.querySelector('[data-job]').dataset.job)};
// 누르는 사이 새 상태가 오면 손을 뗀 뒤 그림.
room.addEventListener('pointerdown',()=>{held=true});['pointerup','pointercancel','blur'].forEach(t=>window.addEventListener(t,()=>setTimeout(()=>{held=false;if(later){later=false;if(open)drawRoom()}},0)));
room.ondblclick=e=>{const b=e.target.closest('[data-job]');if(b)go(b.dataset.job)};
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&open&&!e.defaultPrevented&&!renaming&&$('setp').hidden&&$('pal').hidden&&$('dlg').hidden){e.preventDefault();if(view==='box'){view='';only=null;keepPick();drawRoom();room.focus({preventScroll:true})}else ask(false)}});

function show(on){on=!!on;if(on===open)return;open=on;syncWeb();if(!on){keepPick();player()}
 const from=src&&src.isConnected?src:door.querySelector('.lp'),q=from.getBoundingClientRect(),html=from.outerHTML;
 if(on){only=null;view='';more=false;undo=null;
  // 턴테이블에서 쉬는 LP 를 고르고 판을 눌렀으면 그 줄이 보이게 펴서 엶.
  const rest=src&&touched&&jobs.find(j=>j.id===pick&&j.k==='idle'&&!j.pin);restOpen=!!rest;oldOpen=!!(rest&&rest.old);drawRoom();const s=room.querySelector('.song.on');room.hidden=false;if(s)s.scrollIntoView({block:'nearest'});room.focus({preventScroll:true})}
 paintDoor();room.getAnimations().forEach(a=>a.cancel());
 if(reduce.matches){room.hidden=!on;return}
 const box=room.getBoundingClientRect(),x=q.left+q.width/2-box.left,y=q.top+q.height/2,far=Math.hypot(innerWidth,innerHeight),small=`circle(0px at ${x}px ${y}px)`,big=`circle(${far}px at ${x}px ${y}px)`;
 const a=room.animate([{clipPath:on?small:big},{clipPath:on?big:small}],{duration:on?620:300,delay:on?160:0,fill:'both',easing:'ease-in-out'});
 // 창이 가려지면 움직임이 멈춰 끝났다는 알림이 오지 않음. 시간이 지나면 같은 정리를 함.
 let ended=false;const end=()=>{if(ended||a.playState==='idle')return;ended=true;a.cancel();room.hidden=!open};a.onfinish=end;setTimeout(end,on?900:420);
 if(on&&q.width){const g=document.createElement('div');g.className='lpgrow';g.innerHTML=html;const d=g.firstChild;d.classList.add('lpturn');d.style.setProperty('--s',q.width+'px');d.style.setProperty('--t','.7s');g.style.left=q.left+'px';g.style.top=q.top+'px';win.append(g);
  const cx=q.left+q.width/2,cy=q.top+q.height/2;
  g.animate([{transform:'none',opacity:1},{transform:`translate(${(innerWidth-cx)*.45}px,${(innerHeight/2-cy)*.7}px) scale(${400/q.width})`,opacity:1,offset:.7},{transform:`translate(${(innerWidth-cx)*.5}px,${(innerHeight/2-cy)*.8}px) scale(${520/q.width})`,opacity:0}],{duration:760,easing:'ease-in-out'}).onfinish=()=>g.remove();setTimeout(()=>g.remove(),900)}}

// 첫 화면의 턴테이블
const ARM='<svg class="arm" viewBox="0 0 32 128" aria-hidden="true"><circle cx="16" cy="16" r="14" fill="#F3E4BF"/><circle cx="16" cy="16" r="6" fill="#C9AE84"/><path d="M16 16V102" stroke="#FFFBEC" stroke-width="5" stroke-linecap="round"/><rect x="9.500" y="96" width="13" height="20" rx="4" fill="#E58668"/></svg>';
function player(dir){const home=col.querySelector('.home-content,.hi');if(!home)return;
 let box=home.querySelector('.player');if(!jobs.length){if(box)box.remove();return}
 const j=jobs.find(x=>x.id===pick),list=deck(),n=list.indexOf(j)+1;
 // 정리함에 있는 작업을 고른 때는 턴테이블을 그대로 둠.
 if(!j)return;
 if(!box){discKey='';box=document.createElement('section');box.className='player';box.setAttribute('aria-label','작업 턴테이블');home.prepend(box);
  box.innerHTML=`<div class="lptable"><button class="plate" aria-label="작업 목록 열기"><span class="hint">목록 보기</span></button>${ARM}<div class="swap"><button data-d="-1" aria-label="앞 LP" title="앞 LP">${I('<path d="M15 5l-7 7 7 7"/>')}</button><button data-d="1" aria-label="다음 LP" title="다음 LP">${I('<path d="M9 5l7 7-7 7"/>')}</button></div></div><div class="pinfo"></div>`;
  box.onclick=e=>{const s=e.target.closest('[data-d]');if(s)turn(+s.dataset.d);else if(e.target.closest('.pgo'))go(pick);else if(e.target.closest('.plate,.plist')){src=box.querySelector('.plate .lp');ask(true)}};
  box.onkeydown=e=>{const v={ArrowLeft:-1,ArrowRight:1}[e.key];if(v){e.preventDefault();turn(v)}}}
 const info=box.querySelector('.pinfo'),was=info.contains(document.activeElement)?document.activeElement.className:'';
 info.innerHTML=`<span class="lptag s-${j.k}">${KIND[j.k]}</span><h2 title="${esc(j.t)}">${esc(j.t)}</h2><p class="from">${icon(j.app)}<b>${esc(j.app)}</b>${esc(j.r)}</p><p class="lpsay">${esc(j.say)}</p><div class="pbtn"><button class="pgo" aria-label="${esc(j.t)} 작업으로 가기">가기</button><button class="plist">목록 ${n} / ${list.length}</button></div>`;
 if(was)info.querySelector('.'+was).focus();
 // 같은 판이면 다시 끼우지 않음. 상태만 바뀔 때 판이 튀지 않게.
 const key=j.id+face(j).length;if(key===discKey)return;discKey=key;
 const table=box.querySelector('.lptable'),plate=box.querySelector('.plate'),old=plate.querySelector('.lp:last-child'),mine=++turning,move=dir&&!reduce.matches;
 table.classList.remove('on');plate.insertAdjacentHTML('beforeend',lp(j,true));const now=plate.lastElementChild;
 plate.querySelectorAll('.lp').forEach(x=>{if(x!==now&&x!==old)x.remove()});
 if(old&&old.classList.contains('lp')){if(move)old.animate([{transform:'none',opacity:1},{transform:`translateX(${-dir*110}px) rotate(${-dir*50}deg)`,opacity:0}],{duration:260,easing:'ease-in',fill:'forwards'}).onfinish=()=>old.remove();else old.remove()}
 if(move)now.animate([{transform:`translateX(${dir*120}px) rotate(${dir*50}deg)`,opacity:0},{transform:'none',opacity:1}],{duration:340,delay:140,fill:'backwards',easing:'cubic-bezier(.3,1.2,.5,1)'});
 setTimeout(()=>{if(mine===turning)table.classList.add('on')},move?430:30)}
function turn(d){const l=deck(),i=l.findIndex(j=>j.id===pick);pick=l[(i+d+l.length)%l.length].id;touched=true;player(d)}

// 앱이 상태 순서대로 보냄. 직접 고른 LP 가 없으면 가장 급한 작업을 올려 둠.
R.taskBoxed=ids=>{undo=ids.length?ids:null;clearTimeout(undoT);undoT=setTimeout(()=>{undo=null;if(open)drawRoom()},12000);if(open)drawRoom()};
R.tasks=d=>{all=d;jobs=d.filter(j=>!j.x);if(!jobs.some(j=>j.id===pick))touched=false;if(!touched)pick=jobs.length?jobs[0].id:null;paintDoor();player();if(open){if(held)later=true;else drawRoom()}};
R.taskArt=d=>{Object.assign(ART.faces,d.faces||{});Object.assign(ART.apps,d.apps||{});if(d.retto)ART.retto=d.retto;paintDoor();player();if(open){if(held)later=true;else drawRoom()}};
R.taskRoom=on=>{src=null;show(on)};R.tasksOpen=()=>open;R.closeTasks=()=>ask(false);
const chat0=R.chat;R.chat=d=>{chat0(d);if(d.home)player()};
setInterval(()=>{if(open)room.querySelectorAll('.song').forEach(r=>{const j=jobs.find(x=>x.id===r.querySelector('[data-job]').dataset.job);if(j)r.querySelector('time').textContent=ago(j.at)})},30000);
paintDoor();
})();
"""#
}
