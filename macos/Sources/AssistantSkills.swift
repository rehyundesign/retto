// 스킬을 터미널의 Claude Code 처럼 쓰게 하는 부분.
//
// 목록은 폴더를 직접 읽지 않고 claude 에게 물음(플러그인 스킬과 기본 명령까지 터미널과 같음).
// 질문은 보내지 않아 토큰을 쓰지 않음. 스킬이 띄우는 선택지 질문(AskUserQuestion)도 여기서 풀어 카드로 보임.

import Foundation

/// 터미널 화면이 있어야 뜻이 있는 기본 명령. 레토에서는 창의 단추와 설정으로 하므로 목록에서 뺌.
private let assistantTerminalOnly: Set<String> = [
    "clear", "agents", "auto-mode-setup", "autocompact", "color", "config", "output-style", "effort", "fast", "focus", "heapdump",
    "mcp", "import", "model", "workflow-launch-exec", "reload-plugins", "reload-skills", "rename", "list-agents", "team-onboarding",
]

/// 자주 쓰는 기본 명령의 우리말 설명. 없으면 claude 가 준 설명을 그대로 씀.
private let assistantBuiltinSummary = [
    "compact": "지금까지의 대화를 요약해 길이를 줄임", "context": "대화 길이를 무엇이 차지하는지 보기", "usage": "사용량 보기",
    "code-review": "바뀐 코드 검토", "security-review": "바뀐 코드의 보안 검토", "simplify": "바뀐 코드를 간단하게 다듬기",
    "init": "레포에 CLAUDE.md 만들기", "deep-research": "여러 자료를 찾아 깊게 조사",
]

/// initialize 응답 한 줄에서 스킬과 명령을 읽음. 그 응답이 아니면 nil. 순서는 내 것, 플러그인, 기본 명령.
func assistantSkills(fromInitialize line: String) -> [AssistantSkill]? {
    guard let data = line.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          object["type"] as? String == "control_response",
          let commands = ((object["response"] as? [String: Any])?["response"] as? [String: Any])?["commands"] as? [[String: Any]] else { return nil }
    var groups: [[AssistantSkill]] = [[], [], []]
    for command in commands {
        guard let name = command["name"] as? String, !name.isEmpty, !name.contains(" "), !name.hasPrefix("__") else { continue }
        let builtin = command["builtin"] as? Bool == true
        if builtin && assistantTerminalOnly.contains(name) { continue }
        var summary = command["description"] as? String ?? ""
        if let ending = command["descriptionEnding"] as? String, !ending.isEmpty, summary.hasSuffix(ending) { summary.removeLast(ending.count) }
        if builtin { summary = assistantBuiltinSummary[name] ?? command["menuDescription"] as? String ?? summary }
        let skill = AssistantSkill(name: name, summary: summary.replacingOccurrences(of: "\n", with: " "), hint: command["argumentHint"] as? String ?? "")
        groups[command["source"] as? String == "user" || command["source"] as? String == "project" ? 0 : builtin ? 2 : 1].append(skill)
    }
    return groups.flatMap { $0 }
}

/// claude 에게 쓸 수 있는 스킬과 명령을 물음. 훅과 연결 서버를 켜지 않고, 기록도 남기지 않음. 못 받으면 nil.
func assistantLoadClaudeSkills(executable: URL, environment: [String: String], folder: URL, done: @escaping ([AssistantSkill]?) -> Void) {
    DispatchQueue.global(qos: .utility).async {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["-p", "--output-format", "stream-json", "--input-format", "stream-json", "--verbose", "--no-session-persistence",
                             "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#]
        process.environment = environment
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        var found: [AssistantSkill]?
        if (try? process.run()) != nil {
            // 끝내라는 신호를 안 따르면 2초 뒤 강제로 끝냄. 기다리다 목록 읽기가 영영 멈추지 않게.
            func end() {
                guard process.isRunning else { return }
                process.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
            }
            let limit = DispatchWorkItem { end() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: limit)
            try? input.fileHandleForWriting.write(contentsOf: Data(#"{"type":"control_request","request_id":"skills","request":{"subtype":"initialize"}}"#.utf8 + [10]))
            var buffer = Data()
            while found == nil {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while found == nil, let end = buffer.firstIndex(of: 10) {
                    found = assistantSkills(fromInitialize: String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self))
                    buffer.removeSubrange(buffer.startIndex...end)
                }
            }
            try? input.fileHandleForWriting.close()
            end()
            limit.cancel()
        }
        DispatchQueue.main.async { done(found?.isEmpty == false ? found : nil) }
    }
}

/// 입력칸 커서 앞에서 쓰는 중인 스킬 이름. 문장 가운데나 끝에서도 찾음("커밋해 줘 /git-").
/// 문장 가운데에서는 한 글자라도 쳐야 함. 경로(/Users/...)는 스킬이 아님.
func assistantSkillQuery(_ text: String, cursor: Int, trigger: Character) -> (range: NSRange, query: String)? {
    let string = text as NSString, blank = CharacterSet.whitespacesAndNewlines
    func isBlank(_ index: Int) -> Bool { Unicode.Scalar(string.character(at: index)).map(blank.contains) ?? false }
    guard cursor > 0, cursor <= string.length, cursor == string.length || isBlank(cursor) else { return nil }
    var start = cursor
    while start > 0, !isBlank(start - 1) { start -= 1 }
    let word = string.substring(with: NSRange(location: start, length: cursor - start))
    guard word.first == trigger else { return nil }
    let query = String(word.dropFirst())
    guard !query.contains("/"), query.count <= 60, start == 0 || !query.isEmpty else { return nil }
    return (NSRange(location: start, length: cursor - start), query)
}

/// 말이 "/이름" 으로 시작하는지. 경로로 시작하는 말은 아님.
func assistantIsCommand(_ text: String) -> Bool {
    text.range(of: #"^/[\p{L}\p{N}][\p{L}\p{N}_:.-]*(\s|$)"#, options: .regularExpression) != nil
}

/// 말 앞에 붙이는 안내를 더함. claude 는 말이 "/이름" 으로 시작할 때만 스킬을 바로 부르므로 그때는 안내를 뒤에 둠.
func assistantJoin(note: String, prompt: String, engine: AssistantEngine) -> String {
    guard !note.isEmpty, engine == .claude, assistantIsCommand(prompt) else { return note + prompt }
    return prompt + "\n\n(아래는 레토가 덧붙인 맥락이야. 지금 할 일은 맨 앞의 명령이야.)\n" + note.trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - 선택지 질문

struct AssistantQuestion: Equatable {
    var text: String
    var header: String
    var multi: Bool
    var options: [[String]]

    var page: [String: Any] { ["q": text, "h": header, "m": multi, "o": options] }
}

/// AskUserQuestion 입력에서 질문을 읽음. 하나라도 모양이 다르면 빈 목록.
func assistantQuestions(_ json: String) -> [AssistantQuestion] {
    guard let data = json.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let list = object["questions"] as? [[String: Any]] else { return [] }
    let found = list.compactMap { item -> AssistantQuestion? in
        guard let text = item["question"] as? String, !text.isEmpty else { return nil }
        let options = (item["options"] as? [[String: Any]] ?? []).compactMap { option -> [String]? in
            guard let label = option["label"] as? String, !label.isEmpty else { return nil }
            return [label, option["description"] as? String ?? "", String((option["preview"] as? String ?? "").prefix(3000))]
        }
        return AssistantQuestion(text: text, header: item["header"] as? String ?? "", multi: item["multiSelect"] as? Bool == true, options: options)
    }
    return found.count == list.count ? found : []
}

/// 질문 입력에 고른 답을 실음. 빠진 답이 있으면 nil.
func assistantAnswered(_ json: String, answers: [String: String]) -> String? {
    let questions = assistantQuestions(json)
    guard !questions.isEmpty, let data = json.data(using: .utf8),
          var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    var filled: [String: String] = [:]
    for question in questions {
        guard let answer = answers[question.text]?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else { return nil }
        filled[question.text] = answer
    }
    object["answers"] = filled
    return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) }
}

/// 미리보기(--question)와 자체 시험에 쓰는 예시.
let previewAssistantQuestion = #"{"questions":[{"question":"어떤 방향으로 쓸까요?","header":"방향","multiSelect":false,"options":[{"label":"문제부터","description":"겪는 불편을 먼저 보여 주고 해결을 뒤에 둬요"},{"label":"결과부터","description":"달라진 숫자를 맨 앞에 둬요"}]},{"question":"어디에 올릴까요?","header":"채널","multiSelect":true,"options":[{"label":"LinkedIn","description":""},{"label":"노션","description":"팀이 보는 글"}]}]}"#

func assistantSkillsSelfTest() -> Bool {
    let line = #"{"type":"control_response","response":{"subtype":"success","request_id":"skills","response":{"commands":[{"name":"compact","description":"Free up","argumentHint":"","builtin":true},{"name":"clear","description":"x","builtin":true},{"name":"__remote","description":"x","builtin":true},{"name":"slack:standup","description":"Standup","argumentHint":""},{"name":"luxia-writing","description":"문체 검사 (user)","descriptionEnding":" (user)","argumentHint":"[파일]","source":"user"}]}}}"#
    let list = assistantSkills(fromInitialize: line)
    let live = list?.map(\.name) == ["luxia-writing", "slack:standup", "compact"] && list?.first == AssistantSkill(name: "luxia-writing", summary: "문체 검사", hint: "[파일]")
        && assistantSkills(fromInitialize: #"{"type":"system","subtype":"init"}"#) == nil
    func query(_ text: String, _ cursor: Int? = nil) -> String? { assistantSkillQuery(text, cursor: cursor ?? (text as NSString).length, trigger: "/")?.query }
    let typing = query("/") == "" && query("/lux") == "lux" && query("커밋해 줘 /git-m") == "git-m" && query("a\n/re") == "re"
        && query("가 /") == nil && query("/Users/luxia") == nil && query("/lux 해 줘") == nil && query("and/or") == nil && query("/lux 해", 4) == "lux" && query("/luxia", 3) == nil
        && assistantSkillQuery("커밋 /git", cursor: 7, trigger: "/")?.range == NSRange(location: 3, length: 4)
    let ranked = assistantFilterSkills([AssistantSkill(name: "fgi-ai", summary: ""), AssistantSkill(name: "fgi", summary: ""), AssistantSkill(name: "a:fgi", summary: "")], query: "fgi").map(\.name) == ["fgi", "fgi-ai", "a:fgi"]
        && assistantFilterSkills([AssistantSkill(name: "a", summary: ""), AssistantSkill(name: "b", summary: "")], query: "", recent: ["b"]).map(\.name) == ["b", "a"]
        && assistantFilterSkills([AssistantSkill(name: "slack:slack-docs", summary: "docs"), AssistantSkill(name: "slack:standup", summary: "")], query: "docs", startsOnly: true).isEmpty
        && assistantFilterSkills([AssistantSkill(name: "slack:standup", summary: "")], query: "stand", startsOnly: true).count == 1
    let join = assistantJoin(note: "맥락\n\n", prompt: "/retro 오늘", engine: .claude).hasPrefix("/retro 오늘\n") && assistantJoin(note: "맥락 ", prompt: "/Users/a 봐 줘", engine: .claude) == "맥락 /Users/a 봐 줘"
        && assistantJoin(note: "맥락 ", prompt: "/retro", engine: .codex) == "맥락 /retro" && assistantJoin(note: "", prompt: "/retro", engine: .claude) == "/retro"
    let ask = #"{"questions":[{"question":"점심?","header":"메뉴","multiSelect":false,"options":[{"label":"김밥","description":"가볍게"},{"label":"라면"}]}]}"#
    let answered = assistantAnswered(ask, answers: ["점심?": "라면"]).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    let questions = assistantQuestions(ask) == [AssistantQuestion(text: "점심?", header: "메뉴", multi: false, options: [["김밥", "가볍게", ""], ["라면", "", ""]])]
        && answered?["answers"] as? [String: String] == ["점심?": "라면"] && (answered?["questions"] as? [Any])?.count == 1
        && assistantAnswered(ask, answers: ["다른 물음": "라면"]) == nil && assistantAnswered(ask, answers: ["점심?": " "]) == nil && assistantQuestions("{}").isEmpty
    let rows = claudeToolSummary(name: "Skill", input: ["skill": "git-master", "args": "커밋"]) == "스킬: git-master"
        && claudeToolSummary(name: "AskUserQuestion", input: ["questions": [["question": "점심?"]]]) == "물어보기: 점심?"
    print("assistant skills: live \(live), typing \(typing), ranked \(ranked), join \(join), questions \(questions), rows \(rows)")
    return live && typing && ranked && join && questions && rows
}
