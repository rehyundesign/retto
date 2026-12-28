import Foundation

// 문제 목록: 터미널 출력에서 오류, 경고 줄(파일, 줄, 칸, 내용)을 모음. VS Code 의 "문제" 칸과 같은 쓰임.
// 누르면 그 파일의 그 줄로 감. 상대 경로는 명령을 실행한 폴더 기준.

struct AssistantProblem: Equatable {
    let path: String
    let line: Int
    let column: Int
    /// error, warning, note
    let severity: String
    let message: String
}

private let problemANSI = try! NSRegularExpression(pattern: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]|\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)")

/// 정규식은 한 번만 만들어 둠.
private var problemRegexCache: [String: NSRegularExpression] = [:]
private let problemRegexLock = NSLock()
private func problemRegex(_ pattern: String) -> NSRegularExpression? {
    problemRegexLock.lock(); defer { problemRegexLock.unlock() }
    if let cached = problemRegexCache[pattern] { return cached }
    let made = try? NSRegularExpression(pattern: pattern)
    problemRegexCache[pattern] = made
    return made
}

/// 오류, 경고 줄 찾기. 같은 곳은 한 번만, 200개까지.
func assistantProblems(_ raw: String, cwd: String) -> [AssistantProblem] {
    let text = problemANSI.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "")
    func absolute(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("/") { return URL(fileURLWithPath: trimmed).standardizedFileURL.path }
        if trimmed.hasPrefix("~/") { return (trimmed as NSString).expandingTildeInPath }
        return URL(fileURLWithPath: cwd).appendingPathComponent(trimmed).standardizedFileURL.path
    }
    func match(_ pattern: String, _ line: String) -> [String]? {
        guard let regex = problemRegex(pattern),
              let found = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (0..<found.numberOfRanges).map { index in
            Range(found.range(at: index), in: line).map { String(line[$0]) } ?? ""
        }
    }
    var out: [AssistantProblem] = []
    var keys = Set<String>()
    func add(_ path: String, _ line: Int, _ column: Int, _ severity: String, _ message: String) {
        let full = absolute(path)
        let key = "\(full):\(line):\(column):\(message)"
        guard out.count < 200, line > 0, keys.insert(key).inserted else { return }
        let kind = severity.lowercased().contains("warn") ? "warning" : severity.lowercased().contains("note") ? "note" : "error"
        out.append(AssistantProblem(path: full, line: line, column: column, severity: kind, message: message.trimmingCharacters(in: .whitespaces)))
    }
    let lines = text.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\r", with: "") }
    var eslintFile: String?
    var rustMessage: (String, String)?
    var pythonFrame: (String, Int)?
    // 아주 긴 줄(압축된 출력 등)은 보지 않음. 정규식이 느려지지 않게.
    for line in lines where line.utf16.count <= 2000 {
        // swift, clang, gcc, go vet: 파일:줄:칸: error: 내용
        if let m = match(#"^(\S[^:]*\.[A-Za-z0-9]+):(\d+):(\d+):\s*(fatal error|error|warning|note):\s*(.*)$"#, line) {
            add(m[1], Int(m[2]) ?? 0, Int(m[3]) ?? 0, m[4], m[5]); continue
        }
        // tsc: 파일(줄,칸): error TS1234: 내용
        if let m = match(#"^(\S[^(]*\.[A-Za-z0-9]+)\((\d+),(\d+)\):\s*(error|warning)\s+TS\d+:\s*(.*)$"#, line) {
            add(m[1], Int(m[2]) ?? 0, Int(m[3]) ?? 0, m[4], m[5]); continue
        }
        // rust: error[E0308]: 내용 다음 줄  --> 파일:줄:칸
        if let m = match(#"^(error|warning)(\[[A-Z0-9]+\])?:\s*(.*)$"#, line) { rustMessage = (m[1], m[3]); continue }
        if let m = match(#"^\s*-->\s*(\S+):(\d+):(\d+)"#, line), let (kind, message) = rustMessage {
            add(m[1], Int(m[2]) ?? 0, Int(m[3]) ?? 0, kind, message); rustMessage = nil; continue
        }
        // eslint stylish: 파일 경로 한 줄, 그 아래 "  12:5  error  내용  규칙"
        if let m = match(#"^(/\S+\.[A-Za-z0-9]+)$"#, line) { eslintFile = m[1]; continue }
        if let file = eslintFile, let m = match(#"^\s+(\d+):(\d+)\s+(error|warning)\s+(.*)$"#, line) {
            // 끝의 규칙 이름(두 칸 이상 띄운 마지막 낱말)은 뺌.
            var message = m[4].trimmingCharacters(in: .whitespaces)
            if let cut = message.range(of: "  ", options: .backwards) { message = String(message[..<cut.lowerBound]) }
            add(file, Int(m[1]) ?? 0, Int(m[2]) ?? 0, m[3], message); continue
        }
        // python: File "파일", line 12 ... 마지막 줄 "XxxError: 내용"
        if let m = match(#"^\s*File "([^"]+)", line (\d+)"#, line) { pythonFrame = (m[1], Int(m[2]) ?? 0); continue }
        if let frame = pythonFrame, let m = match(#"^([A-Za-z_][A-Za-z0-9_.]*(Error|Exception)):\s*(.*)$"#, line) {
            add(frame.0, frame.1, 0, "error", m[1] + ": " + m[3]); pythonFrame = nil; continue
        }
        if line.trimmingCharacters(in: .whitespaces).isEmpty { eslintFile = nil }
    }
    return out
}

func assistantProblemsSelfTest() -> Bool {
    let sample = """
    \u{1B}[1mSources/App.swift:12:5: error: cannot find 'x' in scope\u{1B}[0m
    src/a.ts(3,7): error TS2322: Type 'string' is not assignable to type 'number'.
    error[E0308]: mismatched types
      --> src/main.rs:4:9
    /repo/web/b.js
       10:2  warning  Unexpected console statement  no-console

    Traceback (most recent call last):
      File "tool.py", line 8, in <module>
    ValueError: bad value
    Sources/App.swift:12:5: error: cannot find 'x' in scope
    """
    let found = assistantProblems(sample, cwd: "/repo")
    return found.count == 5
        && found[0] == AssistantProblem(path: "/repo/Sources/App.swift", line: 12, column: 5, severity: "error", message: "cannot find 'x' in scope")
        && found[1].path == "/repo/src/a.ts" && found[1].line == 3
        && found[2].path == "/repo/src/main.rs" && found[2].message == "mismatched types"
        && found[3].path == "/repo/web/b.js" && found[3].severity == "warning" && found[3].message == "Unexpected console statement"
        && found[4].path == "/repo/tool.py" && found[4].line == 8 && found[4].message == "ValueError: bad value"
}
