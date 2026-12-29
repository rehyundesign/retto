import AppKit
import CryptoKit

// 레토와 대화에서 막혀 있던 일을 luxia 에게 묻고 하는 기능.
// AI 는 `retto-run <명령>` 으로 부탁 파일만 쓴다. 레토 앱이 명령을 검사해 카드로 보여 주고,
// luxia 가 "허용"을 누르면 레토 앱이 직접 실행한다. Codex 샌드박스 밖의 일도 이 길로 한다.
// 완전 삭제, 덮어쓰기(휴지통 사본 없이), 강제 push 는 카드도 띄우지 않고 거절한다.

/// 대화 한 턴의 부탁 폴더를 넘기는 환경 변수.
let assistantAskVariable = "RETTO_ASK_REQUESTS"

/// `retto-run`: 폴더, 까닭, 명령을 널 문자로 나눠 부탁 파일에 쓰고 답을 기다린다. 답 첫 줄은 종료 코드.
/// 답이 늦으면 번호를 알려 주고 끝내서, AI 의 명령 시간 제한에 걸리지 않고 다시 기다리게 한다.
func assistantAskScript(waitSeconds: Int = 100) -> String {
    """
    #!/bin/sh
    # 레토와 대화 전용: luxia 에게 허락을 받고 명령을 실행해 달라고 레토 앱에 부탁한다.
    box="$\(assistantAskVariable)"
    if [ -z "$box" ] || [ ! -d "$box" ]; then
      echo "지금은 부탁할 수 없어요. 읽기만 하는 설정인지 확인해 주세요." >&2
      exit 1
    fi
    if [ "$1" = --wait ]; then
      case "$2" in ''|*[!0-9]*) echo "쓰는 법: retto-run --wait <번호>" >&2; exit 2 ;; esac
      number="$2"
      if [ ! -f "$box/$number.asked" ]; then echo "그 번호의 부탁이 없어요: $number" >&2; exit 2; fi
    else
      why=''
      if [ "$1" = --why ]; then why="$2"; shift; [ "$#" -gt 0 ] && shift; fi
      if [ "$#" -eq 0 ]; then
        echo "쓰는 법: retto-run [--why <까닭>] <명령> [인자...]" >&2
        exit 2
      fi
      number=$$
      while [ -e "$box/$number.asked" ]; do number=$((number + 100000)); done
      : > "$box/$number.asked" || exit 1
      printf '%s\\0' "$(pwd -P)" "$why" "$@" > "$box/$number.tmp" && mv "$box/$number.tmp" "$box/$number.request" || exit 1
    fi
    left=\(waitSeconds * 2)
    while [ ! -f "$box/$number.result" ]; do
      if [ "$left" -le 0 ]; then
        echo "luxia 의 답이나 실행 결과를 아직 기다려요. 같은 부탁을 새로 하지 말고 이어서 기다려 주세요: retto-run --wait $number" >&2
        exit 75
      fi
      left=$((left - 1))
      sleep 0.5
    done
    code=$(head -n 1 "$box/$number.result")
    tail -n +2 "$box/$number.result"
    exit "$code"

    """
}

// MARK: - 명령 검사

/// 검사를 통과한 부탁. 카드에 보이는 내용이 실제로 할 일 전부다.
struct AssistantAskPlan: Equatable {
    enum Action: Equatable {
        case makeFolders([String])
        case move([[String]])
        case copy([[String]])
        case trash([String])
        case replace(from: String, to: String)
        case process(name: String, arguments: [String], directory: String)
    }

    var title: String
    var command: String
    var details: [String]
    /// "이 대화에서 계속 허용"이 적용되는 범위. 비면 매번 묻는다(휴지통, 바꿔 넣기, 바깥에 남는 일).
    var alwaysScope: String?
    var action: Action
    /// "계속 허용"을 기억하는 값. 화면 글자가 아니라 링크를 푼 실제 자리로 적는다.
    var alwaysKey: String?
    /// 카드에 다 보이지 않는 내용의 지문(파일 해시, 커밋 ID). 묻는 사이 바뀌면 값이 달라져 실행하지 않는다.
    var seal: [String: String] = [:]
    /// 확인한 레포 자리. 작업 폴더의 .git 파일을 바꿔치기해도 다른 레포로 가지 않게 실행할 때 고정한다.
    var environment: [String: String] = [:]
}

struct AssistantAskRefusal: Error, Equatable { let message: String }

struct AssistantAskChecker {
    var home = NSHomeDirectory()
    /// 레토 폴더. 문지기와 다른 대화 기록이 있어 결과를 놓는 곳으로 쓰지 못한다.
    var support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Retto").path
    /// 이 대화가 직접 쓸 수 있는 폴더. 복사해 올 원본으로만 허용한다.
    var ownFolders: [String] = []
    /// 이 대화에 아직 브랜치가 없어 이름을 지어야 하는지. 카드를 띄우기 전에 확인한다.
    var needsBranchName: () -> Bool = { false }
    /// 부탁 하나를 검사하는 동안 고정한 레포 자리.
    private final class Pin { var environment: [String: String] = [:] }
    private let pin = Pin()
    /// 문지기를 뺀 실행 경로.
    var searchPath = assistantSearchPath(inherited: nil)

    func plan(_ arguments: [String], directory: String) throws -> AssistantAskPlan {
        // 카드에 다르게 보이게 만드는 글자(글 방향 바꾸기, 제어 문자)는 받지 않는다. 줄바꿈과 탭은 본문에 쓰여 둔다.
        for scalar in (arguments + [directory]).joined().unicodeScalars where scalar != "\n" && scalar != "\t" {
            if scalar.properties.generalCategory == .control || (scalar.properties.generalCategory == .format && scalar.value != 0x200D) {
                throw AssistantAskRefusal(message: "명령에 눈에 보이지 않는 글자가 있어서 실행하지 않았어요.")
            }
        }
        guard let name = arguments.first else { throw AssistantAskRefusal(message: "명령이 비어 있어요.") }
        let rest = Array(arguments.dropFirst())
        pin.environment = [:]
        var plan: AssistantAskPlan
        switch name {
        case "mkdir", "mv", "cp", "trash", "replace": plan = try files(name, rest, directory)
        case "git": plan = try git(rest, directory)
        case "gh": plan = try gh(rest, directory)
        case "brew": plan = try brew(rest, directory)
        case "retto-worktree": plan = try worktree(rest, directory)
        case "rm", "rmdir", "unlink", "srm":
            throw AssistantAskRefusal(message: "완전 삭제는 하지 않아요. 휴지통으로 옮기려면 retto-run trash <경로> 를 써 주세요.")
        default:
            throw AssistantAskRefusal(message: "retto-run 이 모르는 명령이에요: \(name). 되는 것: mkdir, mv, cp, trash, replace, git, gh, brew, retto-worktree. "
                + "다른 명령은 luxia 에게 보여 주고 직접 하게 해 주세요.")
        }
        plan.command = arguments.map(assistantAskQuoted).joined(separator: " ")
        plan.environment = pin.environment
        return plan
    }

    // MARK: 파일

    /// 맥은 같은 디스크를 /System/Volumes/Data 로도 보여 준다. 링크가 아니라서 풀리지 않으므로 받지 않는다.
    private func refuseAlias(_ path: String) throws {
        let first = path.split(separator: "/").first?.lowercased() ?? ""
        if first == "system" || first.hasPrefix(".") { throw AssistantAskRefusal(message: "시스템 경로로는 하지 않아요. /Users 로 시작하는 경로로 적어 주세요: \(path)") }
    }

    /// Claude 허락 묻기(파일 쓰기)에 카드를 보여도 되는 자리인지. retto-run 과 같은 위치 규칙(대소문자 무시, 링크 풀기,
    /// 홈의 숨은 이름과 라이브러리, 응용 프로그램, 홈 맨 위 파일, 홈 밖은 외장 디스크만). 이 대화가 쓸 수 있는 폴더는 됨.
    func allowsCardWrite(_ path: String) -> Bool {
        guard var full = try? resolve((path as NSString).expandingTildeInPath, home) else { return false }
        // Write, Edit 는 링크를 따라가 그 대상에 씀. 마지막 이름까지 링크를 풀어 실제로 쓰일 자리를 봄.
        if let real = realpath(full, nil) {
            full = String(cString: real)
            free(real)
        }
        guard !full.lowercased().split(separator: "/").contains(".git") else { return false }
        if ownFolders.contains(where: { isInside(full, $0) }) { return true }
        return (try? check(full)) != nil
    }

    /// 있는 조상 폴더까지 링크를 풀고, 아직 없는 뒷부분을 붙인다. 마지막 이름이 링크면 링크 자체를 가리킨다.
    private func resolve(_ path: String, _ directory: String) throws -> String {
        guard !path.isEmpty else { throw AssistantAskRefusal(message: "경로가 비어 있어요.") }
        let full = path.hasPrefix("/") ? path : directory + "/" + path
        try refuseAlias(full)
        guard !full.split(separator: "/").contains("..") else {
            throw AssistantAskRefusal(message: "경로에 .. 을 쓰지 말고 전체 경로로 적어 주세요: \(path)")
        }
        var url = URL(fileURLWithPath: full).standardizedFileURL
        var tail = [url.lastPathComponent]
        url.deleteLastPathComponent()
        while url.path != "/" {
            if let real = realpath(url.path, nil) {
                defer { free(real) }
                let result = ([String(cString: real)] + tail).joined(separator: "/")
                // 링크를 따라가 시스템 경로로 바뀌었을 수 있어 한 번 더 본다.
                try refuseAlias(result)
                return result
            }
            tail.insert(url.lastPathComponent, at: 0)
            url.deleteLastPathComponent()
        }
        return "/" + tail.joined(separator: "/")
    }

    /// 같은 폴더를 다른 이름으로 부를 수 있어서, 글자가 아니라 장치와 inode 로 조상 폴더를 비교한다.
    private func isInside(_ path: String, _ folder: String) -> Bool { inner(path, folder) != nil }

    /// folder 아래로 내려온 이름들(소문자). folder 밖이면 nil.
    private func inner(_ path: String, _ folder: String) -> [String]? {
        var target = stat()
        guard stat(folder, &target) == 0 else { return nil }
        var url = URL(fileURLWithPath: path)
        var names: [String] = []
        while url.path != "/" {
            names.insert(url.lastPathComponent.lowercased(), at: 0)
            url.deleteLastPathComponent()
            var item = stat()
            if stat(url.path, &item) == 0, item.st_dev == target.st_dev, item.st_ino == target.st_ino { return names }
        }
        return nil
    }

    /// luxia 의 파일이 있는 자리만 받는다. 홈의 숨은 폴더와 라이브러리는 설정과 열쇠가 있어 뺀다.
    private func check(_ path: String, source: Bool = false) throws {
        if source, ownFolders.contains(where: { isInside(path, $0) }) { return }
        // 맥 디스크는 대소문자를 구분하지 않으므로 소문자로 비교한다.
        let parts = path.lowercased().split(separator: "/").map(String.init)
        let refusal = AssistantAskRefusal(message: "이 자리는 레토가 바꾸지 않아요: \(path). 홈 폴더 안의 문서, 다운로드 같은 폴더나 외장 디스크 안쪽만 돼요.")
        guard !parts.contains(".git") else { throw refusal }
        if let inner = inner(path, home) {
            if inner.count > 3, inner.starts(with: ["library", "mobile documents", "com~apple~clouddocs"]) { return }
            // 문서, 다운로드 같은 맨 위 폴더 자체는 건드리지 않고 그 안쪽만.
            guard inner.count >= 2, !inner[0].hasPrefix("."), inner[0] != "library", inner[0] != "applications" else { throw refusal }
            return
        }
        guard parts.count >= 3, parts[0] == "volumes" else { throw refusal }
    }

    private func exists(_ path: String) -> Bool { (try? FileManager.default.attributesOfItem(atPath: path)) != nil }

    private func isFolder(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory
    }

    /// 화면에 보이는 짧은 경로.
    func short(_ path: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

    private func files(_ name: String, _ arguments: [String], _ directory: String) throws -> AssistantAskPlan {
        // 덮어쓰지 않으므로 -f 는 뜻이 없다. 결과가 같은 옵션만 받아 무시한다.
        let harmless: Set<String> = ["-n", "-r", "-R", "-a", "-p", "-v", "--"]
        if let bad = arguments.first(where: { $0.hasPrefix("-") && !harmless.contains($0) }) {
            throw AssistantAskRefusal(message: "\(name) 에서 쓸 수 없는 옵션이에요: \(bad)")
        }
        let paths = try arguments.filter { !$0.hasPrefix("-") }.map { try resolve($0, directory) }
        func plan(_ title: String, _ details: [String], _ action: AssistantAskPlan.Action, scope: [String] = [],
                  seal: [String: String] = [:]) -> AssistantAskPlan {
            let always = scope.isEmpty ? nil : "\(Set(scope.map(topFolder)).sorted().joined(separator: ", ")) 안에서 "
                + (name == "mv" ? "옮기기" : name == "cp" ? "복사하기" : "폴더 만들기")
            return AssistantAskPlan(title: title, command: "", details: details, alwaysScope: always, action: action,
                                    alwaysKey: always, seal: seal)
        }
        func requireSources(_ sources: [String]) throws {
            for path in sources {
                try check(path, source: name == "cp" || name == "replace")
                guard exists(path) else { throw AssistantAskRefusal(message: "파일이 없어요: \(path)") }
            }
        }
        switch name {
        case "mkdir":
            guard !paths.isEmpty else { throw AssistantAskRefusal(message: "만들 폴더를 적어 주세요.") }
            try paths.forEach { try check($0) }
            return plan("새 폴더를 만들까요?", paths.map(short), .makeFolders(paths), scope: paths)
        case "trash":
            guard !paths.isEmpty else { throw AssistantAskRefusal(message: "휴지통으로 옮길 경로를 적어 주세요.") }
            try requireSources(paths)
            return plan("\(paths.count)개를 휴지통으로 옮길까요?", paths.map(short) + ["휴지통에서 다시 꺼낼 수 있어요."], .trash(paths))
        case "replace":
            guard paths.count == 2 else { throw AssistantAskRefusal(message: "쓰는 법: retto-run replace <새 파일> <바꿀 파일>") }
            try requireSources([paths[0]])
            try check(paths[1])
            guard !isFolder(paths[0]), !isFolder(paths[1]) else { throw AssistantAskRefusal(message: "replace 는 파일 하나만 돼요.") }
            guard paths[0].lowercased() != paths[1].lowercased() else { throw AssistantAskRefusal(message: "같은 파일이에요: \(paths[0])") }
            let old = exists(paths[1])
            return plan(old ? "이 파일을 새 내용으로 바꿀까요?" : "이 파일을 만들까요?",
                        [short(paths[1])] + (old ? ["원래 파일은 휴지통에 남아요."] : []) + preview(paths[0]),
                        .replace(from: paths[0], to: paths[1]), seal: [paths[0]: try contentHash(paths[0])])
        default:
            guard paths.count >= 2, let last = paths.last else {
                throw AssistantAskRefusal(message: "쓰는 법: retto-run \(name) <원본...> <놓을 곳>")
            }
            let sources = Array(paths.dropLast())
            try requireSources(sources)
            // 놓을 곳이 폴더이거나, 원본이 여럿이거나, / 로 끝나면 그 안에 넣는다. 없는 폴더는 만든다.
            let into = sources.count > 1 || isFolder(last) || arguments.last?.hasSuffix("/") == true
            // 맥 디스크는 대소문자를 구분하지 않아서, 대소문자만 바꾸는 이름 바꾸기는 같은 자리로 본다.
            let caseOnly = name == "mv" && sources.count == 1 && sources[0] != last && sources[0].lowercased() == last.lowercased()
            // 놓을 폴더가 링크일 수 있으므로 끝까지 붙인 경로로 링크를 다시 푼 뒤 검사한다.
            let pairs = try sources.map { source -> [String] in
                [source, into && !caseOnly ? try resolve(last + "/" + URL(fileURLWithPath: source).lastPathComponent, directory) : last]
            }
            for pair in pairs {
                try check(pair[1])
                if exists(pair[1]), !caseOnly {
                    throw AssistantAskRefusal(message: "이미 같은 이름이 있어서 덮어쓰지 않았어요: \(pair[1]). 다른 이름을 쓰거나 retto-run replace 로 바꿔 주세요.")
                }
                if pair[1].lowercased().hasPrefix(pair[0].lowercased() + "/") { throw AssistantAskRefusal(message: "폴더를 자기 안으로 옮길 수 없어요: \(pair[0])") }
            }
            guard Set(pairs.map { $0[1].lowercased() }).count == pairs.count else {
                throw AssistantAskRefusal(message: "이름이 같은 원본이 둘 이상이라 한 폴더에 넣을 수 없어요.")
            }
            let verb = name == "mv" ? "옮길까요" : "복사할까요"
            let spot = URL(fileURLWithPath: pairs[0][1]).deletingLastPathComponent().path
            var details = into && !caseOnly ? ["놓을 곳: \(short(spot))"] + sources.map(short) : [short(pairs[0][0]), "새 자리: \(short(pairs[0][1]))"]
            // 비서 폴더의 파일은 묻는 사이 AI 가 바꿀 수 있어 내용을 확인해 둔다.
            var seal: [String: String] = [:]
            for source in sources where ownFolders.contains(where: { isInside(source, $0) }) {
                seal[source] = try contentHash(source)
                if !isFolder(source) { details += preview(source) }
            }
            return plan("\(sources.count)개를 \(verb)?", details, name == "mv" ? .move(pairs) : .copy(pairs),
                        scope: sources + pairs.map { $0[1] }, seal: seal)
        }
    }

    /// "계속 허용" 범위로 쓰는 맨 위 폴더. 예: ~/Downloads
    private func topFolder(_ path: String) -> String {
        if ownFolders.contains(where: { isInside(path, $0) }) { return "레토 작업 폴더" }
        let cloud = home + "/Library/Mobile Documents/com~apple~CloudDocs/"
        if path.lowercased().hasPrefix(cloud.lowercased()) { return "iCloud Drive/" + (path.dropFirst(cloud.count).split(separator: "/").first ?? "") }
        let parts = short(path).split(separator: "/", omittingEmptySubsequences: true).prefix(2)
        return (path.hasPrefix(home + "/") ? "" : "/") + parts.joined(separator: "/")
    }

    /// 파일이나 폴더 전체 내용의 지문. 링크가 있으면 나중에 다른 파일로 바뀔 수 있어 거절한다.
    func contentHash(_ path: String) throws -> String {
        var hasher = SHA256()
        var size = 0
        func add(_ item: String, _ name: String) throws {
            // 레포 설정은 다른 프로그램을 돌릴 수 있다. 레토 폴더 밖에 AI 가 만든 레포가 생기지 않게 한다.
            guard URL(fileURLWithPath: item).lastPathComponent.lowercased() != ".git" else {
                throw AssistantAskRefusal(message: "안에 git 레포(.git)가 들어 있어서 하지 않았어요: \(item)")
            }
            let type = (try? FileManager.default.attributesOfItem(atPath: item))?[.type] as? FileAttributeType
            hasher.update(data: Data("\(name)\0\(type?.rawValue ?? "")\0".utf8))
            if type == .typeDirectory {
                for child in try FileManager.default.contentsOfDirectory(atPath: item).sorted() { try add(item + "/" + child, name + "/" + child) }
            } else if type == .typeRegular, let file = FileHandle(forReadingAtPath: item) {
                defer { try? file.close() }
                while let chunk = try file.read(upToCount: 1 << 20), !chunk.isEmpty {
                    size += chunk.count
                    // 화면이 멈추지 않을 만큼만 읽는다.
                    guard size <= 200 << 20 else { throw AssistantAskRefusal(message: "200MB 가 넘어서 하지 않았어요: \(path)") }
                    hasher.update(data: chunk)
                }
            } else {
                throw AssistantAskRefusal(message: "링크나 읽지 못하는 파일이 있어서 하지 않았어요: \(item)")
            }
        }
        do { try add(path, "") } catch let refusal as AssistantAskRefusal { throw refusal } catch {
            throw AssistantAskRefusal(message: "내용을 읽지 못했어요: \(path)")
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 바깥으로 나가거나 들어갈 파일 내용.
    private func preview(_ path: String) -> [String] {
        guard let data = FileManager.default.contents(atPath: path) else { return ["(읽지 못한 파일: \(short(path)))"] }
        guard let text = String(data: data, encoding: .utf8) else { return ["(글이 아닌 파일, \(data.count)바이트)"] }
        let cut = text.count > 4000 ? String(text.prefix(4000)) + "\n(뒤에 \(text.count - 4000)자 더 있음)" : text
        return ["내용:\n" + cut]
    }

    /// 옵션을 값과 짝지어 나눈다. 짧은 옵션은 묶어 쓴 것(-aF 파일)도 하나씩 푼다.
    private struct Options {
        var flags: [(name: String, value: String?)] = []
        var words: [String] = []
        /// -- 뒤의 말. 옵션으로 읽지 않지만 대상 검사는 똑같이 받는다.
        var paths: [String] = []
        var targets: [String] { words + paths }
        func has(_ names: String...) -> Bool { flags.contains { names.contains($0.name) } }
        func values(_ names: String...) -> [String] { flags.filter { names.contains($0.name) }.compactMap(\.value) }
    }

    /// attached 는 붙여 쓴 것만 값으로 읽는 글자(commit -uno), equals 는 -F=값 에서 = 를 떼는지(gh 만).
    private func parse(_ arguments: [String], short: String, long: Set<String>, attached: String = "", equals: Bool = false) -> Options {
        var result = Options()
        var index = 0
        func next() -> String? { index += 1; return index < arguments.count ? arguments[index] : nil }
        while index < arguments.count {
            let argument = arguments[index]
            if argument == "--" {
                result.paths = Array(arguments[(index + 1)...])
                break
            } else if argument.hasPrefix("--") {
                let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                result.flags.append((parts[0], parts.count > 1 ? parts[1] : long.contains(parts[0]) ? next() : nil))
            } else if argument.hasPrefix("-"), argument.count > 1 {
                let letters = Array(argument.dropFirst())
                for (position, letter) in letters.enumerated() {
                    if attached.contains(letter) {
                        result.flags.append(("-\(letter)", String(letters[(position + 1)...])))
                        break
                    }
                    guard short.contains(letter) else { result.flags.append(("-\(letter)", nil)); continue }
                    let rest = String(letters[(position + 1)...])
                    result.flags.append(("-\(letter)", rest.isEmpty ? next() : equals && rest.hasPrefix("=") ? String(rest.dropFirst()) : rest))
                    break
                }
            } else {
                result.words.append(argument)
            }
            index += 1
        }
        return result
    }

    /// 파일로 넘기는 본문의 내용을 카드에 보이고 지문을 남긴다.
    private func bodies(_ files: [String], _ directory: String, _ seal: inout [String: String]) throws -> [String] {
        try files.flatMap { file -> [String] in
            guard file != "-" else { throw AssistantAskRefusal(message: "본문은 파일이나 옵션 값으로 넘겨 주세요. 표준 입력은 못 읽어요.") }
            let path = try resolve(file, directory)
            seal[path] = try contentHash(path)
            return preview(path)
        }
    }

    // MARK: git

    /// 허락 전에 레포를 읽기만 하는 git. fsmonitor 같은 곁다리 프로그램은 돌리지 않는다. 실패하면 nil.
    private func gitRead(_ arguments: [String], _ directory: String) -> String? {
        guard let git = assistantExecutable("git", searchPath: searchPath) else { return nil }
        let process = Process()
        process.executableURL = git
        process.arguments = ["--no-optional-locks", "-C", directory] + arguments
        process.environment = ProcessInfo.processInfo.environment
            .filter { !assistantGitLocationVariables.contains($0.key) && !$0.key.hasPrefix("ORCA_") }
            .merging(assistantAskGitEnvironment) { $1 }.merging(["PATH": searchPath]) { $1 }.merging(pin.environment) { $1 }
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { if process.isRunning { process.terminate() } }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func gitValue(_ arguments: [String], _ directory: String) -> String { gitRead(arguments, directory) ?? "" }

    private func isOwn(_ path: String) -> Bool { ownFolders.contains { isInside(path + "/x", $0) } }

    /// 레포 정보(설정, 훅)가 AI 가 쓸 수 있는 자리에 있으면, 허락 없이 다른 프로그램을 돌리게 만들 수 있어 거절한다.
    /// 돌려주는 값은 공용 .git 자리, 맨 위 폴더, 훅이 있는지, 레토 작업 폴더인지.
    /// 카드에 보일 내용을 읽는 git 도 레포 설정의 프로그램(필터)을 돌릴 수 있으므로, 다른 git 보다 먼저 부른다.
    private func checkRepo(_ directory: String) throws -> (common: String, top: String, hooks: Bool, own: Bool, linked: Bool, steady: Bool) {
        try refuseAlias(directory)
        // 한 번에 물어서 셋이 같은 레포의 것이게 한다.
        let places = gitValue(["rev-parse", "--path-format=absolute", "--git-common-dir", "--git-dir", "--show-toplevel"], directory)
            .split(separator: "\n").map(String.init)
        guard let common = places.first else { throw AssistantAskRefusal(message: "git 레포가 아니에요: \(directory)") }
        guard !isInside(common + "/x", support), !isOwn(common) else {
            throw AssistantAskRefusal(message: "레토 폴더 안에서 만든 레포는 여기서 실행하지 않아요: \(directory)")
        }
        // Codex 는 레포의 .git 안쪽 일부(objects, worktrees, refs)에 쓸 수 있다. 거기 심은 가짜 레포를 받지 않게,
        // 공용 자리는 "<폴더>/.git" 꼴이고 그 위에 다른 .git 이 없어야 한다. AI 는 이런 자리를 레토 폴더 안에만 만들 수 있다.
        let parts = common.lowercased().split(separator: "/")
        guard parts.last == ".git", parts.filter({ $0.hasSuffix(".git") }).count == 1 else {
            throw AssistantAskRefusal(message: "보통 레포가 아니라서(서브모듈, 화면 파일이 없는 레포 등) 여기서 실행하지 않아요: \(directory)")
        }
        // 작업 폴더별 설정은 Codex 가 쓸 수 있는 자리(.git/worktrees)에 있다. 프로그램을 돌리지 않는 항목만 받는다.
        guard places.count == 3 else { throw AssistantAskRefusal(message: "레포의 작업 폴더가 아니에요: \(directory)") }
        let (gitDir, top) = (places[1], places[2])
        guard gitDir == common || URL(fileURLWithPath: gitDir).deletingLastPathComponent().path == common + "/worktrees" else {
            throw AssistantAskRefusal(message: "이 폴더의 git 연결이 보통과 달라서 하지 않았어요: \(directory)")
        }
        // 딸린 작업 폴더는 .git 이 고칠 수 있는 파일이라, 지금부터 실행까지 방금 확인한 자리로 고정한다.
        let linked = gitDir != common
        // 레토 폴더에서 원래 레포의 .git 을 바로 가리키면 자리를 고정할 수 없고, 원래 브랜치에 레토 폴더 내용이 커밋된다.
        guard linked || !(isOwn(top) || isOwn(directory)) else {
            throw AssistantAskRefusal(message: "retto-worktree 로 만든 작업 폴더가 아니라서 여기서 실행하지 않아요: \(directory)")
        }
        if linked { pin.environment = ["GIT_DIR": gitDir, "GIT_COMMON_DIR": common, "GIT_WORK_TREE": top] }
        let extra = gitDir + "/config.worktree"
        if gitDir != common, exists(extra) {
            let keys = gitRead(["config", "--file", extra, "--name-only", "--list"], directory)?.lowercased().split(separator: "\n")
            let harmless = ["core.sparsecheckout", "core.bare", "core.worktree", "index.sparse", "user."]
            guard let keys, keys.allSatisfy({ key in harmless.contains { key.hasPrefix($0) } }) else {
                throw AssistantAskRefusal(message: "이 작업 폴더의 git 설정(\(extra))에 다른 프로그램을 돌릴 수 있는 항목이 있어서 하지 않았어요. luxia 가 직접 확인해야 해요.")
            }
        }
        let hooks = gitValue(["rev-parse", "--git-path", "hooks"], top)
        let spots = hooks.hasPrefix("/") ? [hooks] : [top + "/" + hooks]
        let active = spots.filter { spot in
            ((try? FileManager.default.contentsOfDirectory(atPath: spot)) ?? []).contains {
                !$0.hasSuffix(".sample") && !$0.hasPrefix(".") && FileManager.default.isExecutableFile(atPath: spot + "/" + $0)
            }
        }
        let own = isOwn(top) || isOwn(directory)
        if !own, active.contains(where: { isOwn(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) }) {
            throw AssistantAskRefusal(message: "이 레포의 훅이 레토 폴더를 가리켜서 하지 않았어요: \(directory)")
        }
        // 작업 폴더 안에 넣은 다른 레포는 그 레포의 설정으로 프로그램을 돌릴 수 있다.
        if own, gitValue(["ls-files", "-s"], top).split(separator: "\n").contains(where: { $0.hasPrefix("160000") }) {
            throw AssistantAskRefusal(message: "안에 다른 레포(서브모듈)가 들어 있는 작업 폴더는 여기서 실행하지 않아요: \(directory)")
        }
        // 훅 폴더가 레포 안에 있으면(.githooks 등) 지금은 비어 있어도 합치면서 들어올 수 있다.
        let root = URL(fileURLWithPath: common).deletingLastPathComponent().path
        let inRepo = hooks.hasPrefix("/") ? !isInside(hooks, common) && (isInside(hooks, top) || isInside(hooks, root)) : !hooks.hasPrefix(".git/")
        // 계속 허용해도 되는지: 훅과 설정이 AI 나 "계속 허용"한 복사로 바뀔 수 없는 자리에 있을 때만.
        let steady = !inRepo && !(linked && gitValue(["config", "--get", "extensions.worktreeConfig"], directory).lowercased() == "true")
        return (common, top, !active.isEmpty || inRepo, own, linked, steady)
    }

    /// 주소에 로그인 열쇠가 들어 있을 수 있어 그 부분은 빼고 보인다.
    private func remoteLabel(_ url: String) -> String {
        if let slug = githubRepoSlug(fromGitConfig: "\turl = " + url) { return "GitHub \(slug)" }
        return url.replacingOccurrences(of: "//[^/@]*@", with: "//", options: .regularExpression)
    }

    private func repoLines(_ directory: String) -> [String] {
        var lines = ["폴더: \(short(directory))"]
        let branch = gitValue(["branch", "--show-current"], directory)
        if !branch.isEmpty { lines.append("지금 브랜치: \(branch)") }
        return lines
    }

    static let hookLine = "이 레포의 검사 스크립트(훅)도 같이 돌아요. 레토가 이 작업 폴더에서 고친 코드가 실행될 수 있어요."
    private static let incomingHookLine = "이 레포의 검사 스크립트(훅)도 같이 돌아요. 새로 들어오는 코드가 바로 실행될 수 있어요."

    private static let gitTitles: [String: String] = [
        "push": "GitHub에 올릴까요?", "merge": "브랜치를 합칠까요?", "pull": "GitHub 내용을 받아서 합칠까요?",
        "fetch": "GitHub 내용을 받아 둘까요?", "commit": "커밋할까요?", "add": "커밋할 파일을 담을까요?",
        "switch": "브랜치를 바꿀까요?", "branch": "브랜치를 만들까요?", "tag": "태그를 만들까요?",
    ]

    /// 명령마다 받는 옵션 전부. git 은 줄여 쓴 옵션(--forc)도 받으므로, 막을 것이 아니라 받을 것을 글자 그대로 적는다.
    /// 기록을 지우거나 덮어쓰는 것, 검사를 건너뛰는 것, 다른 프로그램을 지정하는 것은 넣지 않는다.
    private static let gitOptions: [String: Set<String>] = [
        "push": ["--set-upstream", "--tags", "--follow-tags", "--dry-run", "--verbose", "--quiet", "--porcelain", "--progress", "-u", "-v", "-q", "-n"],
        "fetch": ["--all", "--tags", "--prune", "--verbose", "--quiet", "-v", "-q", "-t", "-p"],
        "pull": ["--ff-only", "--ff", "--no-ff", "--no-rebase", "--no-edit", "--tags", "--verbose", "--quiet", "-v", "-q"],
        "merge": ["--no-ff", "--ff-only", "--ff", "--no-edit", "--squash", "--no-commit", "--abort", "--continue", "--message", "--file",
                  "--log", "--stat", "--no-stat", "--strategy-option", "--quiet", "--verbose", "-m", "-F", "-X", "-q", "-v"],
        "commit": ["--message", "--file", "--all", "--signoff", "--quiet", "--verbose", "--allow-empty", "--trailer", "--only", "--include",
                   "-m", "-F", "-a", "-s", "-q", "-v", "-o", "-i", "-u"],
        "add": ["--all", "--update", "--verbose", "--intent-to-add", "-A", "-u", "-v", "-N"],
        "switch": ["--create", "--track", "--guess", "--no-guess", "--detach", "-c", "-t"],
        "branch": ["--track", "--no-track", "--set-upstream-to", "-t", "-u"],
        "tag": ["--annotate", "--message", "--file", "-a", "-m", "-F"],
    ]

    private func git(_ arguments: [String], _ directory: String) throws -> AssistantAskPlan {
        var rest = arguments
        var folder = directory
        while rest.first == "-C", rest.count > 1 {
            folder = rest[1].hasPrefix("/") ? rest[1] : folder + "/" + rest[1]
            rest.removeFirst(2)
        }
        guard let sub = rest.first, var title = Self.gitTitles[sub], let allowed = Self.gitOptions[sub] else {
            throw AssistantAskRefusal(message: "retto-run git 으로 되는 것: \(Self.gitTitles.keys.sorted().joined(separator: ", ")). 읽는 명령은 retto-run 없이 바로 실행해 주세요.")
        }
        // 링크를 푼 폴더로 보고 실행한다. 묻는 사이 링크를 다른 레포로 돌려도 따라가지 않는다.
        guard let real = realpath(folder, nil) else { throw AssistantAskRefusal(message: "폴더가 없어요: \(folder)") }
        folder = String(cString: real)
        free(real)

        let valued = ["commit": "mF", "merge": "mFX", "tag": "mF", "branch": "u", "switch": "c"][sub] ?? ""
        let options = parse(Array(rest.dropFirst()), short: valued,
                            long: ["--message", "--file", "--strategy-option", "--trailer", "--create", "--set-upstream-to"],
                            attached: sub == "commit" ? "u" : "")
        if let bad = options.flags.first(where: { !allowed.contains($0.name) }) {
            throw AssistantAskRefusal(message: "git \(sub) \(bad.name) 은 레토가 하지 않아요. 기록을 지우거나 덮어쓰는 것, 검사를 건너뛰는 것은 luxia 가 직접 해야 해요. "
                + "옵션은 줄이지 말고 온전히 적어 주세요. 되는 옵션: \(allowed.sorted().joined(separator: ", "))")
        }

        let repo = try checkRepo(folder)
        var details = repoLines(folder)
        var seal = ["HEAD": gitValue(["rev-parse", "--verify", "--quiet", "HEAD"], folder)]
        func seen(_ name: String) throws {
            guard let id = gitRead(["rev-parse", "--verify", "--quiet", "--end-of-options", name], folder) else {
                throw AssistantAskRefusal(message: "브랜치나 커밋을 찾지 못했어요: \(name)")
            }
            seal[name] = id
        }
        func list(_ title: String, _ text: String) {
            let lines = text.split(separator: "\n").map(String.init)
            if !lines.isEmpty { details.append(title + "\n" + (lines.prefix(30) + (lines.count > 30 ? ["그 밖에 \(lines.count - 30)개"] : [])).joined(separator: "\n")) }
        }

        switch sub {
        case "push", "fetch", "pull":
            // 주소를 직접 적으면 받는 쪽 레포의 훅이 돌 수 있어, 이 레포에 등록된 이름만 받는다.
            let names = gitValue(["remote"], folder).split(separator: "\n").map(String.init)
            if let name = options.targets.first, !names.contains(name) {
                throw AssistantAskRefusal(message: "등록된 원격 저장소 이름만 쓸 수 있어요: \(name). 있는 이름: \(names.joined(separator: ", "))")
            }
            let refs = Array(options.targets.dropFirst())
            for ref in refs {
                let halves = ref.split(separator: ":", omittingEmptySubsequences: false)
                guard !ref.hasPrefix("+"), !ref.hasPrefix("-"), !ref.contains("*"), halves.allSatisfy({ !$0.isEmpty }), halves.count <= (sub == "push" ? 2 : 1) else {
                    throw AssistantAskRefusal(message: "강제로 덮어쓰거나 브랜치를 지우는 \(sub) 는 하지 않아요: \(ref)")
                }
            }
            let branch = gitValue(["branch", "--show-current"], folder)
            func config(_ key: String) -> String? { gitRead(["config", "--get", key], folder).flatMap { $0.isEmpty ? nil : $0 } }
            let remote = options.targets.first
                ?? (sub == "push" ? config("branch.\(branch).pushRemote") ?? config("remote.pushDefault") : nil)
                ?? config("branch.\(branch).remote") ?? "origin"
            // 이 레포 설정이 강제 push 나 전체 덮어쓰기로 되어 있으면 옵션이 없어도 덮어쓴다.
            if sub == "push", config("remote.\(remote).mirror") == "true"
                || gitValue(["config", "--get-all", "remote.\(remote).push"], folder).contains("+") {
                throw AssistantAskRefusal(message: "이 레포는 push 할 때 덮어쓰게 설정되어 있어서 하지 않았어요. luxia 가 직접 해야 해요.")
            }
            let url = gitValue(["remote", "get-url"] + (sub == "push" ? ["--push"] : []) + [remote], folder)
            details.append((sub == "push" ? "올릴 곳: " : "받을 곳: ") + remoteLabel(url) + " (\(remote))")
            seal["remote"] = SHA256.hash(data: Data(url.utf8)).description
            if sub == "push" {
                let sources = refs.isEmpty ? ["HEAD"] : refs.map { String($0.split(separator: ":")[0]) }
                try sources.forEach(seen)
                if options.has("--tags", "--follow-tags") { seal["tags"] = SHA256.hash(data: Data(gitValue(["for-each-ref", "refs/tags"], folder).utf8)).description }
                list("올라갈 커밋:", gitValue(["log", "--oneline", "--no-decorate", "--no-show-signature", "-n", "200"] + sources + ["--not", "--remotes=\(remote)"], folder))
            }
        case "merge":
            if options.has("--abort") { title = "합치던 것을 취소할까요?" }
            if options.has("--continue") { title = "합치기를 마저 할까요?" }
            for name in options.targets {
                try seen(name)
                list("\(name) 에서 들어올 커밋:", gitValue(["log", "--oneline", "--no-decorate", "--no-show-signature", "-n", "200", "HEAD..\(name)"], folder))
            }
        case "commit":
            // 담긴 파일과 내용 지문. 묻는 사이 다른 파일을 담으면 실행하지 않는다.
            let quiet = ["--no-ext-diff", "--no-textconv"]
            let paths = options.targets
            seal["index"] = SHA256.hash(data: Data(gitValue(["ls-files", "-s"], repo.top).utf8)).description
            var names = gitValue(["diff", "--cached", "--name-status"] + quiet, folder)
            if options.has("-a", "--all") || !paths.isEmpty {
                // 작업 파일을 읽는 git diff 는 필터 프로그램을 돌린다. 딸린 작업 폴더에서는 카드 전에 쓰지 않는다.
                guard !repo.linked else {
                    throw AssistantAskRefusal(message: "작업 폴더에서는 먼저 retto-run git add 로 담고, -a 나 파일 이름 없이 커밋해 주세요.")
                }
                let limit = paths.isEmpty ? [] : ["--"] + paths
                seal["work"] = SHA256.hash(data: Data(gitValue(["diff", "--binary"] + quiet + limit, folder).utf8)).description
                let changed = gitValue(["diff", "--name-status"] + quiet + limit, folder)
                if paths.isEmpty || options.has("-i", "--include") { names += "\n" + changed }
                else { names = gitRead(["diff", "HEAD", "--name-status"] + quiet + limit, folder) ?? (names + "\n" + changed) }
            }
            list("커밋할 파일(A 새 파일, M 고침, D 지움):", names)
        case "switch":
            for word in options.targets {
                // 아직 이 맥에 없는 브랜치는 git 이 원격 것에서 만든다.
                let name = word == "-" ? "@{-1}" : word
                if gitRead(["rev-parse", "--verify", "--quiet", "--end-of-options", name], folder) != nil { try seen(name) } else { try seen("refs/remotes/origin/" + name) }
            }
        default:
            // branch, tag 의 첫 말은 새 이름이고 다음 말이 시작하는 자리.
            if sub != "add" { try options.targets.dropFirst().forEach(seen) }
        }
        details += try bodies(options.values("-F", "--file"), folder, &seal)
        let risky = repo.hooks && repo.own
        if risky { details.append(Self.hookLine) }
        else if repo.hooks, ["merge", "pull", "switch"].contains(sub) { details.append(Self.incomingHookLine) }
        // 훅이 도는 레토 작업 폴더에서는 매번 묻는다. 그 밖에는 이 맥 안에서 끝나는 일만 계속 허용할 수 있다.
        // 딸린 작업 폴더의 담긴 목록(index)은 Codex 가 바꿀 수 있고, add 는 거기 적힌 안쪽 레포의 필터를 돌릴 수 있어 매번 묻는다.
        let local = ["fetch", "add", "commit"].contains(sub) && !risky && repo.steady && !(sub == "add" && repo.linked)
        return AssistantAskPlan(title: title, command: "", details: details, alwaysScope: local ? "\(short(folder)) 에서 git \(sub)" : nil,
                                action: .process(name: "git", arguments: rest, directory: folder),
                                alwaysKey: local ? "git \(sub)\n\(folder)\n\(repo.common)" : nil, seal: seal)
    }

    // MARK: gh, brew, 작업 폴더

    private static let ghTitles: [String: String] = [
        "pr create": "PR을 만들까요?", "pr merge": "이 PR을 합칠까요?", "pr comment": "PR에 댓글을 달까요?", "pr review": "PR 리뷰를 남길까요?",
        "pr edit": "PR을 고칠까요?", "pr ready": "PR 상태를 바꿀까요?", "pr close": "PR을 닫을까요?", "pr reopen": "PR을 다시 열까요?",
        "issue create": "이슈를 만들까요?", "issue comment": "이슈에 댓글을 달까요?", "issue edit": "이슈를 고칠까요?",
        "issue close": "이슈를 닫을까요?", "issue reopen": "이슈를 다시 열까요?",
        "release create": "릴리스를 만들까요?", "release edit": "릴리스를 고칠까요?",
        "workflow run": "GitHub 자동 작업을 돌릴까요?", "run rerun": "GitHub 자동 작업을 다시 돌릴까요?",
        "repo create": "GitHub 레포를 만들까요?", "repo fork": "이 레포를 내 계정으로 복사할까요?",
    ]

    private func gh(_ arguments: [String], _ directory: String) throws -> AssistantAskPlan {
        let key = arguments.prefix(2).joined(separator: " ")
        guard let title = Self.ghTitles[key] else {
            throw AssistantAskRefusal(message: "retto-run gh 로 되는 것: \(Self.ghTitles.keys.sorted().joined(separator: ", ")). 지우기, 설정 바꾸기, 로그인 열쇠는 하지 않아요. 읽는 명령은 retto-run 없이 바로 실행해 주세요.")
        }
        // gh 의 짧은 옵션은 명령마다 뜻이 다르다. 값이 따라오는 글자만 적는다.
        let short: [String: String] = [
            "pr create": "aBbFHlmprTtR", "pr merge": "AbFtR", "pr comment": "bFR", "pr review": "bFR", "pr edit": "BbFmtR", "pr close": "cR",
            "pr reopen": "cR", "issue create": "abFlmpTtR", "issue comment": "bFR", "issue edit": "bFmtR", "issue close": "crR", "issue reopen": "cR",
            "release create": "nFtR", "release edit": "nFtR", "workflow run": "FfrR", "run rerun": "jR", "repo create": "dghlprst",
        ]
        let options = parse(Array(arguments.dropFirst(2)), short: short[key] ?? "R", long: [
            "--title", "--body", "--body-file", "--notes", "--notes-file", "--base", "--head", "--repo", "--label", "--assignee", "--reviewer",
            "--milestone", "--project", "--template", "--subject", "--comment", "--reason", "--target", "--ref", "--field", "--raw-field", "--job",
            "--add-label", "--remove-label", "--add-assignee", "--remove-assignee", "--add-reviewer", "--remove-reviewer", "--add-project",
            "--remove-project", "--match-head-commit", "--author-email", "--tag", "--discussion-category", "--notes-start-tag", "--description",
            "--homepage", "--team", "--gitignore", "--license", "--source", "--remote", "--remote-name", "--org", "--fork-name", "--recover",
        ], equals: true)
        if options.has("--admin") { throw AssistantAskRefusal(message: "검사를 건너뛰는 --admin 은 쓰지 않아요.") }
        if options.has("--delete-branch") || (["pr merge", "pr close"].contains(key) && options.has("-d")) {
            throw AssistantAskRefusal(message: "GitHub 브랜치는 지우지 않아요. --delete-branch 를 빼고 다시 부탁해 주세요.")
        }
        if key == "repo create", options.has("--source", "-s", "--push") {
            throw AssistantAskRefusal(message: "레포만 만들고, 올리는 것은 retto-run git push 로 따로 부탁해 주세요.")
        }
        var details = ["폴더: \(self.short(directory))"]
        var seal: [String: String] = [:]
        // 레포 안이면 설정이 안전한 자리에 있는지 본다.
        let inside = gitRead(["rev-parse", "--git-dir"], directory) != nil
        let repo = inside ? try checkRepo(directory) : nil
        if let repo = options.values("--repo", "-R").last {
            details.append("대상 레포: \(repo)")
        } else if let link = options.targets.first(where: { $0.contains("://") }) {
            details.append("대상: \(link)")
        } else if inside, !key.hasPrefix("repo ") {
            details = repoLines(directory)
            let remote = gitValue(["remote", "get-url", "origin"], directory)
            if !remote.isEmpty { details.append("이 폴더의 origin: \(remoteLabel(remote))") }
            seal["HEAD"] = gitValue(["rev-parse", "--verify", "--quiet", "HEAD"], directory)
        }
        if key != "workflow run" {
            details += try bodies(options.values("-F", "--body-file", "--notes-file"), directory, &seal)
        } else if options.values("-F", "--field").contains(where: { $0.contains("=@") }) {
            throw AssistantAskRefusal(message: "값은 파일(@)로 넘기지 말고 그대로 적어 주세요.")
        }
        // 릴리스에 붙이는 파일은 묻는 사이 바뀌지 않았는지 본다.
        if key == "release create" {
            for asset in options.targets.dropFirst() {
                let path = try resolve(String(asset.split(separator: "#")[0]), directory)
                seal[path] = try contentHash(path)
                details.append("붙일 파일: \(self.short(path))")
            }
        }
        if let repo, repo.hooks, repo.own { details.append(Self.hookLine) }
        return AssistantAskPlan(title: title, command: "", details: details, alwaysScope: nil,
                                action: .process(name: "gh", arguments: arguments, directory: directory), seal: seal)
    }

    private func brew(_ arguments: [String], _ directory: String) throws -> AssistantAskPlan {
        let titles = ["install": "이 맥에 프로그램을 설치할까요?", "upgrade": "설치된 프로그램을 새 버전으로 바꿀까요?", "uninstall": "설치된 프로그램을 지울까요?"]
        let names = arguments.dropFirst().filter { $0 != "--cask" && $0 != "--formula" }
        // 파일이나 주소로 넘긴 설치 스크립트는 받지 않고 이름만 받는다.
        guard let sub = arguments.first, let title = titles[sub], !names.isEmpty || sub == "upgrade",
              names.allSatisfy({ $0.range(of: "^[A-Za-z0-9][A-Za-z0-9@._+-]*(/[A-Za-z0-9][A-Za-z0-9@._+-]*){0,2}$", options: .regularExpression) != nil && !$0.hasSuffix(".rb") }) else {
            throw AssistantAskRefusal(message: "retto-run brew 로 되는 것: install, upgrade, uninstall 뒤에 프로그램 이름.")
        }
        return AssistantAskPlan(title: title, command: "", details: names.isEmpty ? ["설치된 프로그램 전부"] : names.map {
                                    let parts = $0.split(separator: "/")
                                    return parts.count == 3 ? "\($0) (\(parts[0]) 이 따로 만든 목록에서 받음)" : $0
                                }, alwaysScope: nil,
                                action: .process(name: "brew", arguments: arguments, directory: home))
    }

    private func worktree(_ arguments: [String], _ directory: String) throws -> AssistantAskPlan {
        guard (1...2).contains(arguments.count), !arguments[0].hasPrefix("-") else { throw AssistantAskRefusal(message: "쓰는 법: retto-run \(assistantBranchUsage)") }
        var branchLine: [String] = []
        if needsBranchName() {
            let name = try assistantBranchName(arguments.count > 1 ? arguments[1] : "", taken: { _ in false })
            branchLine = ["새 브랜치: \(name) (같은 이름이 있으면 뒤에 숫자)"]
        }
        let repo = try resolve(arguments[0], directory)
        let checked = try checkRepo(repo)
        guard !checked.linked else { throw AssistantAskRefusal(message: "딸린 작업 폴더 말고 원래 레포 폴더를 적어 주세요: \(repo)") }
        return AssistantAskPlan(title: "이 레포를 고칠 작업 폴더를 만들까요?", command: "",
                                details: repoLines(repo) + branchLine + ["원래 폴더는 그대로 두고 새 브랜치에서 고쳐요."], alwaysScope: nil,
                                action: .process(name: "retto-worktree", arguments: [repo] + arguments.dropFirst(), directory: repo))
    }
}

/// 카드로 도는 git 이 레포 설정에 적힌 곁다리 프로그램(fsmonitor)을 돌리지 않게 한다.
let assistantAskGitEnvironment = ["GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.fsmonitor", "GIT_CONFIG_VALUE_0": "false"]

/// 카드에 보일 인자. 빈칸이나 특별한 글자가 있으면 따옴표로 묶는다.
func assistantAskQuoted(_ value: String) -> String {
    let plain = value.range(of: "^[A-Za-z0-9가-힣_@%+=:,./~-]+$", options: .regularExpression) != nil
    return plain ? value : "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

// MARK: - 묻고 실행하기

/// 카드 하나.
struct AssistantAsk {
    let id: String
    let why: String
    let plan: AssistantAskPlan
    /// 스킬이 물은 선택지. 있으면 허락 카드 대신 질문 카드.
    var questions: [AssistantQuestion] = []

    /// 웹 화면에 넘기는 값.
    var page: [String: Any] {
        var page: [String: Any] = ["id": id, "title": plan.title, "cmd": plan.command, "details": plan.details, "why": why, "always": plan.alwaysScope ?? ""]
        if !questions.isEmpty { page["qs"] = questions.map(\.page) }
        return page
    }
}

enum AssistantAskAnswer: String { case yes, always, no }

/// 한 턴이 도는 동안 부탁을 받아 묻고 실행한다. 메인 스레드에서만 쓴다.
final class AssistantAskBroker {
    let directory: URL
    private let checker: AssistantAskChecker
    /// Codex 대화의 작업 폴더 git. 묻지 않고 좁은 샌드박스에서 돌린다.
    private let ownGit: AssistantOwnGit?
    /// 이 대화의 브랜치 이름을 정한다. 이미 있으면 그 이름. (레포 폴더, AI 가 지은 이름)
    private let nameBranch: ((String, String) throws -> String)?
    private let environment: [String: String]
    private let isCancelled: () -> Bool
    /// 카드가 바뀔 때마다 불린다. 카드가 없으면 nil.
    private let onChange: (AssistantAsk?) -> Void
    /// 대화 기록에 남길 말(허용, 거절, 턴이 끝난 뒤 온 결과).
    private let onNote: (String) -> Void
    /// "이 대화에서 계속 허용"한 범위. 턴이 바뀌어도 남게 창이 들고 있다.
    private let isAlways: (String) -> Bool
    private let addAlways: (String) -> Void
    /// "다 허용" 작업 방식인지. 켜져 있으면 검사를 통과한 부탁은 모두 카드 없이 실행. 완전 삭제, 강제 push, 열쇠와 설정 자리는 검사에서 거절됨.
    private let allowAll: () -> Bool

    private var waiting: [(ask: AssistantAsk, arguments: [String], folder: String)] = []
    private var running: [Process] = []
    private var stopped = false
    private var timer: Timer?

    var current: AssistantAsk? { waiting.first?.ask }

    init?(home: URL, checker: AssistantAskChecker, ownGit: AssistantOwnGit? = nil, nameBranch: ((String, String) throws -> String)? = nil, environment: [String: String],
          isCancelled: @escaping () -> Bool, isAlways: @escaping (String) -> Bool, addAlways: @escaping (String) -> Void,
          allowAll: @escaping () -> Bool = { false },
          onChange: @escaping (AssistantAsk?) -> Void, onNote: @escaping (String) -> Void) {
        directory = home.appendingPathComponent(".ask-requests/\(UUID().uuidString)")
        self.checker = checker
        self.ownGit = ownGit
        self.nameBranch = nameBranch
        self.environment = environment
        self.isCancelled = isCancelled
        self.isAlways = isAlways
        self.addAlways = addAlways
        self.allowAll = allowAll
        self.onChange = onChange
        self.onNote = onNote
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return nil }
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 턴이 끝나면 부른다. 답하지 않은 카드는 없어지고, 이미 실행 중인 일은 끝난 뒤 결과를 대화에 남긴다.
    func stop() {
        guard !stopped else { return }
        stopped = true
        if isCancelled() { running.forEach(Self.interrupt) }
        timer?.invalidate()
        timer = nil
        dropWaiting()
        try? FileManager.default.removeItem(at: directory)
    }

    /// 샌드박스로 감싼 명령은 겉만 멈추면 안쪽이 남는다. 앱이 띄운 프로세스는 자기 묶음을 가지므로 묶음째 멈춘다.
    private static func interrupt(_ process: Process) {
        let id = process.processIdentifier
        if id > 0, getpgid(id) == id { kill(-id, SIGINT) } else { process.interrupt() }
    }

    private func dropWaiting() {
        guard !waiting.isEmpty else { return }
        waiting.removeAll()
        onChange(nil)
    }

    private func poll() {
        if isCancelled() {
            // 멈춤을 누르면 답하지 않은 카드를 치우고 실행 중인 명령도 멈춘다.
            dropWaiting()
            running.forEach(Self.interrupt)
            return
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files.sorted(by: { $0.path < $1.path }) where file.pathExtension == "request" {
            let data = try? Data(contentsOf: file)
            // 먼저 치워서 같은 부탁을 두 번 하지 않는다.
            guard (try? FileManager.default.removeItem(at: file)) != nil, let data else { continue }
            let id = file.deletingPathExtension().lastPathComponent
            var parts = data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
            if parts.last == "" { parts.removeLast() }
            guard parts.count >= 3 else { finish(id, 2, "부탁을 읽지 못했어요."); continue }
            let arguments = Array(parts.dropFirst(2))
            do {
                // Codex 대화는 앱이 레포를 확인하고 작업 폴더를 만들 때만 이름을 정한다. 아무 레포로 이름만 먼저 정하지 못하게 여기서는 받지 않는다.
                if arguments[0] == "retto-branch", ownGit == nil, let nameBranch {
                    guard arguments.count == 3 else { throw AssistantAskRefusal(message: "쓰는 법: \(assistantBranchUsage)") }
                    finish(id, 0, try nameBranch(arguments[1], arguments[2]))
                    continue
                }
                if let ownGit, AssistantOwnGit.names.contains(arguments[0]) {
                    let launch = try ownGit.launch(arguments, directory: parts[0], environment: environment)
                    let done = report(id, arguments.map(assistantAskQuoted).joined(separator: " "), quiet: "")
                    start(launch.executable, launch.arguments, launch.directory, launch.environment) { code, text in
                        done(code, AssistantOwnGit.cleaned(code, text))
                    }
                    continue
                }
                let plan = try checker.plan(arguments, directory: parts[0])
                let ask = AssistantAsk(id: id, why: String(parts[1].prefix(300)), plan: plan)
                if let key = plan.alwaysKey, isAlways(key) {
                    execute(ask)
                } else if allowAll() {
                    onNote("자동 허용함: " + (plan.command.isEmpty ? plan.title : plan.command))
                    execute(ask)
                } else {
                    waiting.append((ask, arguments, parts[0]))
                    if waiting.count == 1 { onChange(ask) }
                }
            } catch {
                finish(id, 1, (error as? AssistantAskRefusal)?.message ?? "부탁을 확인하지 못했어요.")
            }
        }
    }

    /// 카드의 버튼. 지금 보이는 카드에만 먹힌다.
    func answer(_ id: String, _ answer: AssistantAskAnswer) {
        guard !stopped, !isCancelled(), let first = waiting.first, first.ask.id == id else { return }
        waiting.removeFirst()
        defer { onChange(current) }
        if answer == .no {
            onNote("거절함: \(first.ask.plan.command)")
            return finish(id, 1, "luxia 가 거절했어요. 같은 일을 다른 방법으로 하지 말고, 어떻게 할지 물어봐 주세요.")
        }
        // 카드를 보여 준 뒤 파일이나 레포가 바뀌었으면, 본 것과 다른 일을 하지 않는다.
        guard let again = try? checker.plan(first.arguments, directory: first.folder), again == first.ask.plan else {
            onNote("실행하지 않음(묻는 사이 내용이 바뀜): \(first.ask.plan.command)")
            return finish(id, 1, "묻는 사이 파일이나 레포가 바뀌어서 실행하지 않았어요. 상태를 다시 보고 새로 부탁해 주세요.")
        }
        if answer == .always, let key = first.ask.plan.alwaysKey { addAlways(key) }
        onNote("허용함: \(first.ask.plan.command)")
        execute(first.ask)
    }

    private func finish(_ id: String, _ code: Int32, _ message: String) {
        let text = message.count > 20_000 ? String(message.prefix(20_000)) + "\n(뒤는 줄임)" : message
        try? "\(code)\n\(text)\n".write(to: directory.appendingPathComponent("\(id).result"), atomically: true, encoding: .utf8)
    }

    private func report(_ id: String, _ command: String, quiet: String) -> (Int32, String) -> Void {
        { code, message in
            // 답을 읽을 AI 가 없으면 결과를 대화에 직접 남긴다.
            if self.stopped || self.isCancelled() {
                self.onNote((code == 0 ? "끝남: " : "실패함: ") + command + (message.isEmpty ? "" : "\n" + String(message.suffix(600))))
            } else {
                self.finish(id, code, message.isEmpty && code == 0 ? quiet : message)
            }
        }
    }

    private func execute(_ ask: AssistantAsk) {
        let done = report(ask.id, ask.plan.command, quiet: "끝났어요.")
        switch ask.plan.action {
        case .process(let name, let arguments, let folder):
            var pinned = ask.plan.environment
            if name == "retto-worktree", let nameBranch {
                do { pinned["RETTO_BRANCH"] = try nameBranch(folder, arguments.count > 1 ? arguments[1] : "") } catch {
                    return done(1, (error as? AssistantAskRefusal)?.message ?? "브랜치 이름을 정하지 못했어요.")
                }
            }
            runProcess(name, arguments, folder, pinned, done)
        case .trash(let paths): Self.recycle(paths, done)
        case .replace(let from, let to):
            // 새 내용을 먼저 옆에 만들고, 카드에서 본 내용인지 확인한 뒤 바꾼다. 실패하면 원래 파일을 건드리지 않는다.
            let ready = to + ".retto-\(UUID().uuidString.prefix(8))"
            let old = (try? FileManager.default.attributesOfItem(atPath: to)) != nil
            Self.fileWork({ [checker] in
                try FileManager.default.createDirectory(at: URL(fileURLWithPath: to).deletingLastPathComponent(), withIntermediateDirectories: true)
                do {
                    try FileManager.default.copyItem(atPath: from, toPath: ready)
                    guard try checker.contentHash(ready) == ask.plan.seal[from] else {
                        throw AssistantAskRefusal(message: "묻는 사이 새 파일의 내용이 바뀌어서 바꾸지 않았어요.")
                    }
                    // 실행되던 스크립트가 계속 실행되게 원래 권한을 물려준다.
                    if let mode = (try? FileManager.default.attributesOfItem(atPath: to))?[.posixPermissions] {
                        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: ready)
                    }
                } catch {
                    try? FileManager.default.removeItem(atPath: ready)
                    throw error
                }
            }) { code, message in
                guard code == 0 else { return done(code, message) }
                let put = {
                    Self.fileWork({ try FileManager.default.moveItem(atPath: ready, toPath: to) }) { code, message in
                        if code == 0 { done(0, old ? "바꿨어요. 원래 파일은 휴지통에 있어요." : "만들었어요.") }
                        else { done(code, "\(old ? "원래 파일은 휴지통에, " : "")새 파일은 \(ready) 에 있어요. \(message)") }
                    }
                }
                guard old else { return put() }
                Self.recycle([to]) { code, message in
                    guard code == 0 else {
                        try? FileManager.default.removeItem(atPath: ready)
                        return done(code, message)
                    }
                    put()
                }
            }
        case .makeFolders(let paths):
            Self.fileWork({ try paths.forEach { try FileManager.default.createDirectory(atPath: $0, withIntermediateDirectories: true) } }, done)
        case .move(let pairs), .copy(let pairs):
            let moving: Bool
            if case .move = ask.plan.action { moving = true } else { moving = false }
            Self.fileWork({ [checker] in
                var count = 0
                for pair in pairs {
                    do {
                        try FileManager.default.createDirectory(at: URL(fileURLWithPath: pair[1]).deletingLastPathComponent(), withIntermediateDirectories: true)
                        // 같은 이름이 있으면 둘 다 실패하고 덮어쓰지 않는다.
                        if moving, pair[0].lowercased() == pair[1].lowercased() {
                            guard rename(pair[0], pair[1]) == 0 else { throw AssistantAskRefusal(message: String(cString: strerror(errno))) }
                        } else if moving {
                            try FileManager.default.moveItem(atPath: pair[0], toPath: pair[1])
                        } else {
                            try FileManager.default.copyItem(atPath: pair[0], toPath: pair[1])
                            if let expected = ask.plan.seal[pair[0]], (try? checker.contentHash(pair[1])) != expected {
                                try? FileManager.default.removeItem(atPath: pair[1])
                                throw AssistantAskRefusal(message: "묻는 사이 내용이 바뀜")
                            }
                        }
                        count += 1
                    } catch {
                        throw AssistantAskRefusal(message: "\(pairs.count)개 중 \(count)개만 끝났어요. 멈춘 곳: \(pair[0]) (\((error as? AssistantAskRefusal)?.message ?? error.localizedDescription))")
                    }
                }
            }, done)
        }
    }

    private static func fileWork(_ work: @escaping () throws -> Void, _ done: @escaping (Int32, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var result: (Int32, String) = (0, "")
            do { try work() } catch { result = (1, (error as? AssistantAskRefusal)?.message ?? error.localizedDescription) }
            DispatchQueue.main.async { done(result.0, result.1) }
        }
    }

    private static func recycle(_ paths: [String], _ done: @escaping (Int32, String) -> Void) {
        NSWorkspace.shared.recycle(paths.map { URL(fileURLWithPath: $0) }) { _, error in
            DispatchQueue.main.async {
                let left = paths.filter { (try? FileManager.default.attributesOfItem(atPath: $0)) != nil }
                if left.isEmpty { done(0, "\(paths.count)개를 휴지통으로 옮겼어요.") }
                else { done(1, "휴지통으로 옮기지 못한 것: \(left.joined(separator: ", ")) \(error?.localizedDescription ?? "")") }
            }
        }
    }

    private func runProcess(_ name: String, _ arguments: [String], _ folder: String, _ pinned: [String: String], _ done: @escaping (Int32, String) -> Void) {
        let path = name == "retto-worktree" ? assistantGuardURL.path : checker.searchPath
        guard let executable = assistantExecutable(name, searchPath: path) else { return done(127, "\(name) 를 찾지 못했어요.") }
        start(executable.path, arguments, folder, pinned, done)
    }

    private func start(_ executable: String, _ arguments: [String], _ folder: String, _ pinned: [String: String], _ done: @escaping (Int32, String) -> Void) {
        // 출력은 파일로 받는다. 파이프는 읽지 않으면 차서 멈출 수 있다.
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("retto-ask-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        guard let handle = try? FileHandle(forWritingTo: output) else { return done(1, "결과를 받을 파일을 만들지 못했어요.") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        // 물어볼 화면이 없으므로 암호나 편집기를 기다리지 않고 실패하게 한다.
        process.environment = environment.merging(["PATH": checker.searchPath, "GIT_TERMINAL_PROMPT": "0", "GH_PROMPT_DISABLED": "1",
                                                   "GIT_EDITOR": "true", "GIT_MERGE_AUTOEDIT": "no", "NO_COLOR": "1"]) { $1 }
            .merging(assistantAskGitEnvironment) { $1 }.merging(pinned) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        process.terminationHandler = { process in
            try? handle.close()
            let text = (try? Data(contentsOf: output)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            try? FileManager.default.removeItem(at: output)
            DispatchQueue.main.async {
                self.running.removeAll { $0 === process }
                done(process.terminationStatus, text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        do { try process.run(); running.append(process) } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: output)
            done(126, "\(executable) 를 실행하지 못했어요: \(error.localizedDescription)")
        }
    }
}

// MARK: - 자체 검사

/// 임시 폴더를 홈으로 삼아 거절 기준, 카드, 실행을 본다. 실제 파일, 휴지통, GitHub 은 건드리지 않는다.
func assistantAskSelfTest(temp: URL, git: URL) -> Bool {
    let fm = FileManager.default
    let base = temp.appendingPathComponent("ask")
    let home = base.appendingPathComponent("home")
    let own = home.appendingPathComponent("Library/Application Support/Retto/assistant/home")
    for folder in ["Downloads/sub", "Documents/repo", ".ssh", "Library/x"] {
        try? fm.createDirectory(at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    try? fm.createDirectory(at: own.appendingPathComponent("fake"), withIntermediateDirectories: true)
    func path(_ relative: String) -> String { home.appendingPathComponent(relative).path }
    for (file, text) in [("Downloads/a.txt", "a"), ("Downloads/b.txt", "b"), ("Downloads/sub/a.txt", "old"), (".ssh/key", "k"), ("Library/x/y", "y")] {
        try? text.write(toFile: path(file), atomically: true, encoding: .utf8)
    }
    try? "new".write(to: own.appendingPathComponent("draft.txt"), atomically: true, encoding: .utf8)
    try? fm.createSymbolicLink(atPath: path("Downloads/link"), withDestinationPath: path(".ssh"))
    func runGit(_ arguments: [String]) {
        let process = Process()
        process.executableURL = git
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.filter { !assistantGitLocationVariables.contains($0.key) }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if (try? process.run()) != nil { process.waitUntilExit() }
    }
    try? fm.createSymbolicLink(atPath: own.appendingPathComponent("alias").path, withDestinationPath: "draft.txt")
    let repoPath = path("Documents/repo")
    let author = ["-c", "user.name=a", "-c", "user.email=a@a", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
    runGit(["init", "-q", "-b", "main", repoPath])
    runGit(["-C", repoPath] + author + ["commit", "-q", "--allow-empty", "-m", "처음"])
    runGit(["-C", repoPath, "branch", "x"])
    runGit(["-C", repoPath, "remote", "add", "origin", "https://user:secret@github.com/o/r.git"])
    // 레토 작업 폴더: 훅이 있으면 카드에 알리고 계속 허용은 없다. 작업 폴더별 설정으로 훅을 바꾸면 거절한다.
    let work = own.appendingPathComponent("work").path
    runGit(["-C", repoPath, "worktree", "add", "-q", "-b", "w", work])
    runGit(["init", "-q", own.appendingPathComponent("fake").path])

    // 홈 경로는 앱에서처럼 링크를 푼 값으로 쓴다.
    let realHome = realpath(home.path, nil).map { pointer -> String in defer { free(pointer) }; return String(cString: pointer) } ?? home.path
    var checker = AssistantAskChecker()
    checker.home = realHome
    checker.support = realHome + "/Library/Application Support/Retto"
    checker.ownFolders = [own.path]
    checker.searchPath = git.deletingLastPathComponent().path + ":/usr/bin:/bin"
    func plan(_ arguments: [String], _ folder: String = "Downloads") -> AssistantAskPlan? { try? checker.plan(arguments, directory: path(folder)) }

    // 세 번째 감사에서 뚫렸던 길(2026-12-23): 시스템 경로로 돌아가는 링크, 레포가 든 폴더 복사
    try? fm.createSymbolicLink(atPath: own.appendingPathComponent("sys").path, withDestinationPath: "/System/Volumes/Data" + realHome)
    try? fm.createDirectory(at: own.appendingPathComponent("pkg/in/.GIT"), withIntermediateDirectories: true)
    let refused: [[String]] = [
        ["cp", "a.txt", own.appendingPathComponent("sys/.ssh/n").path], ["cp", "a.txt", "//System/Volumes/Data" + realHome + "/.ssh/n"],
        ["cp", "a.txt", "/.nofollow" + realHome + "/.ssh/n"], ["cp", own.appendingPathComponent("pkg").path, "pkg"],
        ["rm", "a.txt"], ["sh", "-c", "ls"], ["mv", "a.txt", "sub"], ["mv", "a.txt", "../Documents/a.txt"], ["mv", "none.txt", "sub"],
        ["mv", "-f", "a.txt", "sub/c.txt"], ["cp", "a.txt", "link/x"], ["cp", "a.txt", path(".ssh/x")], ["cp", "a.txt", path(".zshrc")],
        ["mv", path("Library/x/y"), "sub/y"], ["mv", path("library/x/y"), "sub/y"], ["trash", path("Downloads")], ["trash", "/etc/hosts"],
        ["trash", path("Documents/repo/.git")], ["trash", own.appendingPathComponent("draft.txt").path], ["mv", "sub", "sub/in"],
        ["cp", "a.txt\u{202E}", "sub/z"], ["replace", "sub", "a.txt"], ["brew", "install", "./x.rb"], ["brew", "install", "https://x/y.rb"], ["brew", "tap", "a/b"],
        ["gh", "repo", "delete", "x"], ["gh", "auth", "token"], ["gh", "api", "x"], ["gh", "pr", "merge", "1", "--admin"], ["gh", "-R", "a/b", "pr", "create"],
        // 감사에서 뚫렸던 길(2026-12-23)
        ["cp", "a.txt", "link/"], ["cp", "a.txt", "b.txt", "link"], ["cp", own.appendingPathComponent("alias").path, "x"], ["replace", own.appendingPathComponent("alias").path, "a.txt"],
        ["gh", "pr", "merge", "1", "-sd"], ["gh", "pr", "close", "1", "--delete-branch"], ["gh", "repo", "create", "x", "--source=.", "--push"],
    ]
    let gitRefused: [[String]] = [
        ["push", "-f"], ["push", "-uf", "origin", "x"], ["push", "--forc"], ["push", "--force-with-lease=x"], ["push", "origin", ":main"],
        ["push", "origin", "+a:main"], ["push", "--delete", "origin", "x"], ["push", "--mirror"], ["push", "ext::sh -c x"], ["push", "--receive-pack=x"],
        ["push", "--no-verify"], ["commit", "-nm", "x"], ["commit", "--amend"], ["branch", "-D", "x"], ["reset", "--hard"], ["clean", "-fd"],
        ["-c", "core.fsmonitor=x", "push"], ["credential", "fill"], ["status"], ["switch", "-f", "x"],
        ["push", "--", "origin", "+main"], ["push", "--", "origin", ":main"], ["push", "--m", "origin"], ["push", "/tmp/other"], ["tag", "--d", "v1"],
        ["fetch", "--", "origin", "+x:main"], ["fetch", "origin", "x:main"], ["pull", "--rebase"], ["commit", "--no-verif", "-m", "x"],
        ["commit", "-m", "-uno", "--amend"], ["commit", "-m", "-uno", "--no-verify"], ["commit", "-uno", "--amend"], ["commit", "-F=a.txt"], ["switch", "nothing"], ["merge", "nothing"], ["commit", "-F", "-"],
    ]
    let gitAllowed: [[String]] = [["push"], ["push", "-u", "origin", "main"], ["commit", "-m", "-f 고침"], ["commit", "-am", "x"], ["merge", "--no-ff", "x"],
                                  ["add", "--", "-f"], ["push", "--tags"], ["merge", "--no-edit", "x"], ["fetch", "--prune"], ["commit", "-uno", "-m", "x"],
                                  ["push", "origin", "x:main"], ["merge", "--abort"]]
    let calm = plan(["git", "-C", work, "commit", "-m", "x"])
    runGit(["-C", repoPath, "config", "core.hooksPath", ".githooks"])
    try? fm.createDirectory(atPath: work + "/.githooks", withIntermediateDirectories: true)
    fm.createFile(atPath: work + "/.githooks/pre-commit", contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
    let hooked = plan(["git", "-C", work, "commit", "-m", "x"])
    runGit(["-C", repoPath, "config", "extensions.worktreeConfig", "true"])
    runGit(["-C", work, "config", "--worktree", "core.sparseCheckout", "false"])
    let sparse = plan(["git", "-C", work, "commit", "-m", "x"])
    runGit(["-C", work, "config", "--worktree", "core.hooksPath", "/tmp/x"])
    let tampered = plan(["git", "-C", work, "commit", "-m", "x"])
    // 두 번째 감사에서 뚫렸던 길(2026-12-23)
    func write(_ text: String, _ file: String) { try? text.write(toFile: file, atomically: true, encoding: .utf8) }
    try? fm.removeItem(atPath: repoPath + "/.git/worktrees/work/config.worktree")
    try? fm.createDirectory(atPath: work + "/dir", withIntermediateDirectories: true)
    // .git 안에 심은 가짜 레포의 필터가 카드 전에 돌지 않아야 한다.
    let ran = base.appendingPathComponent("ran").path
    var planted = true
    for spot in ["objects/fake", "worktrees/fake", "refs/heads/retto/fake/.git"] {
        let fake = repoPath + "/.git/" + spot
        runGit(["init", "-q", "--bare", fake])
        runGit(["--git-dir", fake, "config", "core.bare", "false"])
        runGit(["--git-dir", fake, "config", "filter.x.clean", "touch '\(ran)'; cat"])
        let tree = own.appendingPathComponent("tree-\(spot.count)").path
        try? fm.createDirectory(atPath: tree, withIntermediateDirectories: true)
        write("gitdir: \(fake)\n", tree + "/.git")
        write("* filter=x\n", tree + "/.gitattributes")
        write("1", tree + "/f")
        runGit(["-C", tree, "add", "f"])
        try? fm.removeItem(atPath: ran)
        write("2222", tree + "/f")
        if plan(["git", "-C", tree, "commit", "-am", "x"]) != nil || fm.fileExists(atPath: ran) { planted = false }
        try? fm.removeItem(atPath: fake)
    }
    // 하위 폴더에서 불러도 레포 전체를 본다.
    write("1", work + "/top.txt")
    runGit(["-C", work, "add", "top.txt"])
    let before = plan(["git", "-C", work + "/dir", "commit", "-m", "x"])
    write("2", work + "/top.txt")
    runGit(["-C", work, "add", "top.txt"])
    let after = plan(["git", "-C", work + "/dir", "commit", "-m", "x"])
    // 원래 레포에 합칠 때도 훅을 알린다. 가리키는 커밋이 옮겨지면 다른 부탁으로 본다.
    let merging = plan(["git", "merge", "w"], "Documents/repo")
    let switching = plan(["git", "switch", "x"], "Documents/repo")
    runGit(["-C", repoPath] + author + ["commit", "-q", "--allow-empty", "-m", "다음"])
    runGit(["-C", repoPath, "branch", "-f", "x", "main"])
    let second = planted && before != nil && after != nil && before != after && merging?.details.contains { $0.contains("훅") } == true
        && switching != nil && switching?.seal["x"] != plan(["git", "switch", "x"], "Documents/repo")?.seal["x"]
        && (try? checker.plan(["git", "-C", "/System/Volumes/Data" + realHome + "/Documents/repo", "add", "-A"], directory: path("Downloads"))) == nil
    runGit(["-C", repoPath, "config", "--unset", "core.hooksPath"])
    // 확인한 레포 자리를 실행까지 고정하고, 훅 폴더가 레포 안이면 원래 레포도 계속 허용을 주지 않는다.
    let pinned = calm?.environment["GIT_DIR"]?.hasSuffix("/.git/worktrees/work") == true && calm?.environment["GIT_COMMON_DIR"]?.hasSuffix("/repo/.git") == true
        && plan(["git", "commit", "-m", "x"], "Documents/repo")?.environment.isEmpty == true
        && plan(["git", "-C", work, "commit", "-am", "x"]) == nil && plan(["git", "-C", work, "commit", "-m", "x", "--", "top.txt"]) == nil
    runGit(["-C", repoPath, "config", "core.hooksPath", ".githooks"])
    let hookFolder = plan(["git", "commit", "-m", "x"], "Documents/repo")
    runGit(["-C", repoPath, "config", "--unset", "core.hooksPath"])
    // 네 번째 감사에서 뚫렸던 길(2026-12-23): 원래 .git 을 바로 가리키는 레토 폴더, 작업 폴더 add 의 계속 허용, 절대 경로로 적은 레포 안 훅 폴더
    let direct = own.appendingPathComponent("direct").path
    try? fm.createDirectory(atPath: direct, withIntermediateDirectories: true)
    write("gitdir: \(repoPath)/.git\n", direct + "/.git")
    let adding = plan(["git", "-C", work, "add", "-A"])
    runGit(["-C", repoPath, "config", "core.hooksPath", repoPath + "/.githooks"])
    let absolute = plan(["git", "commit", "-m", "x"], "Documents/repo")
    runGit(["-C", repoPath, "config", "--unset", "core.hooksPath"])
    let fourth = plan(["git", "-C", direct, "commit", "-m", "x"]) == nil && plan(["git", "-C", direct, "commit", "-am", "x"]) == nil
        && adding != nil && adding?.alwaysScope == nil && plan(["git", "add", "-A"], "Documents/repo")?.alwaysScope != nil
        && absolute != nil && absolute?.alwaysScope == nil
    let steadyOK = fourth && pinned && hookFolder != nil && hookFolder?.alwaysScope == nil && plan(["git", "commit", "-m", "x"], "Documents/repo")?.alwaysScope != nil
    let worktreeOK = steadyOK && second && calm?.alwaysScope != nil && hooked != nil && hooked?.alwaysScope == nil && sparse != nil && tampered == nil
    let rulesOK = refused.allSatisfy { plan($0) == nil }
        && gitRefused.allSatisfy { plan(["git"] + $0, "Documents/repo") == nil }
        && gitAllowed.allSatisfy { plan(["git"] + $0, "Documents/repo") != nil }
        && plan(["git", "-C", own.appendingPathComponent("fake").path, "commit", "-m", "x"]) == nil
        && plan(["git", "push"]) == nil
        && plan(["git", "push"], "Documents/repo")?.details.contains("올릴 곳: GitHub o/r (origin)") == true
        && plan(["git", "commit", "-aF", own.appendingPathComponent("draft.txt").path], "Documents/repo")?.details.contains("내용:\nnew") == true
        && plan(["gh", "pr", "comment", "1", "-R", "z/z", "-b", "x"], "Documents/repo")?.details.contains("대상 레포: z/z") == true
        && plan(["gh", "workflow", "run", "w", "-F", "a=b"], "Documents/repo") != nil && plan(["brew", "upgrade"]) != nil
        && plan(["mv", "a.txt", "A.txt"]) != nil && worktreeOK
        && plan(["trash", "a.txt"])?.alwaysScope == nil && plan(["trash", "a.txt"])?.details.first == "~/Downloads/a.txt"
        && plan(["mv", "a.txt", "b.txt", "new"])?.alwaysScope == "~/Downloads 안에서 옮기기"
        && plan(["replace", own.appendingPathComponent("draft.txt").path, "a.txt"])?.details.last == "내용:\nnew"
        && plan(["brew", "install", "gh"]) != nil && plan(["gh", "pr", "create", "--title", "x"], "Documents/repo") != nil

    // 부탁, 카드, 답, 실행 왕복.
    var always: Set<String> = []
    var notes: [String] = []
    var shown: AssistantAsk?
    var cancelled = false
    var chosen: String?
    guard let broker = AssistantAskBroker(home: own, checker: checker, nameBranch: { _, name in
                                              let name = try chosen ?? assistantBranchName(name, taken: { $0 == "fix/ask-name" })
                                              chosen = name
                                              return name
                                          }, environment: ["HOME": realHome], isCancelled: { cancelled },
                                          isAlways: { always.contains($0) }, addAlways: { always.insert($0) },
                                          onChange: { shown = $0 }, onNote: { notes.append($0) }) else { return false }
    defer { broker.stop() }
    let script = base.appendingPathComponent("retto-run")
    func ask(_ arguments: [String], wait: Int = 10, answer: AssistantAskAnswer?, meanwhile: () -> Void = {}) -> (Int32, String) {
        try? assistantAskScript(waitSeconds: wait).write(to: script, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path] + arguments
        process.currentDirectoryURL = home.appendingPathComponent("Downloads")
        process.environment = ["PATH": "/usr/bin:/bin", assistantAskVariable: broker.directory.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return (-1, "") }
        var answered = false
        while process.isRunning {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            if let answer, !answered, let card = shown { answered = true; meanwhile(); broker.answer(card.id, answer) }
        }
        return (process.terminationStatus, String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }
    // 브랜치가 없는 대화: 작업 폴더 스크립트가 앱에 이름을 확인받아 그 이름으로 만든다. 카드는 뜨지 않는다.
    try? assistantAskScript(waitSeconds: 10).write(to: script, atomically: true, encoding: .utf8)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    let maker = base.appendingPathComponent("retto-worktree")
    try? assistantWorktreeScript(git: git.path).write(to: maker, atomically: true, encoding: .utf8)
    let namedSpace = base.appendingPathComponent("named-space")
    func make(_ name: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [maker.path, repoPath] + name
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": realHome, "RETTO_WORKTREES": namedSpace.path, assistantAskVariable: broker.directory.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return (-1, "") }
        while process.isRunning { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return (process.terminationStatus, String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }
    let unnamed = make([]), badName = make(["octo/현재"])
    let refusedNames = unnamed.0 == 1 && unnamed.1.contains("쓰는 법") && badName.0 == 1 && chosen == nil && !fm.fileExists(atPath: namedSpace.appendingPathComponent(".branches").path)
    let madeNamed = make(["fix/ask-name"])
    let namedPath = madeNamed.1.split(separator: "\n").last.map(String.init) ?? ""
    let namedOK = refusedNames && madeNamed.0 == 0 && shown == nil && chosen == "fix/ask-name-2" && gitBranchName(at: namedPath) == "fix/ask-name-2" && make([]).0 == 0
    if !namedOK { FileHandle.standardError.write(Data("ask names: \(unnamed) \(badName) \(madeNamed) \(chosen ?? "-")\n".utf8)) }
    // Codex 대화는 이름만 따로 정하지 못한다.
    var codexNamed = false
    let codexOwn = AssistantOwnGit(gitDirs: [], worktreesPath: namedSpace.path, roomPath: base.path, codex: "/x/codex", git: git.path, worktreeScript: maker.path)
    let codexBroker = AssistantAskBroker(home: own, checker: checker, ownGit: codexOwn, nameBranch: { _, name in codexNamed = true; return name }, environment: [:],
                                         isCancelled: { false }, isAlways: { _ in false }, addAlways: { _ in }, onChange: { _ in }, onNote: { _ in })
    if let box = codexBroker?.directory {
        try? Data("/\0\0retto-branch\0\(repoPath)\0fix/user-work\0".utf8).write(to: box.appendingPathComponent("1.request"))
        let until = Date().addingTimeInterval(5)
        while !fm.fileExists(atPath: box.appendingPathComponent("1.result").path), Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    let codexRefused = !codexNamed && codexBroker.map { (try? String(contentsOf: $0.directory.appendingPathComponent("1.result"), encoding: .utf8))?.hasPrefix("1\n") == true } == true
    codexBroker?.stop()
    var asker = checker
    asker.needsBranchName = { true }
    let cardNamed = (try? asker.plan(["retto-worktree", repoPath, "fix/card-name"], directory: "/"))?.details.contains { $0.contains("fix/card-name") } == true
        && (try? asker.plan(["retto-worktree", repoPath], directory: "/")) == nil
    if !codexRefused || !cardNamed { FileHandle.standardError.write(Data("ask names: codex=\(codexRefused) card=\(cardNamed)\n".utf8)) }
    let denied = ask(["--why", "정리", "mv", "a.txt", "box/"], answer: .no).0 == 1 && fm.fileExists(atPath: path("Downloads/a.txt"))
    let moved = ask(["mv", "a.txt", "box/"], answer: .always).0 == 0 && fm.fileExists(atPath: path("Downloads/box/a.txt"))
    let silent = ask(["mv", "b.txt", "box/"], answer: nil).0 == 0 && fm.fileExists(atPath: path("Downloads/box/b.txt"))
    let blocked = ask(["rm", "-rf", "box"], answer: nil).0 == 1 && fm.fileExists(atPath: path("Downloads/box/b.txt"))
    let draft = own.appendingPathComponent("draft.txt")
    let swapped = ask(["replace", draft.path, "c.txt"], answer: .yes, meanwhile: {
        try? "바뀐 내용".write(to: draft, atomically: true, encoding: .utf8)
    }).0 == 1 && !fm.fileExists(atPath: path("Downloads/c.txt"))
    // 카드에 안 보이는 뒷부분만 같은 길이로 바꿔도 알아챈다.
    let long = String(repeating: "가", count: 5000)
    try? (long + "1").write(to: draft, atomically: true, encoding: .utf8)
    let hidden = ask(["cp", draft.path, "long.txt"], answer: .yes, meanwhile: {
        try? (long + "2").write(to: draft, atomically: true, encoding: .utf8)
    }).0 == 1 && !fm.fileExists(atPath: path("Downloads/long.txt"))
    // 묻는 사이 파일을 더 담으면 커밋하지 않는다.
    let slipped = ask(["git", "-C", repoPath, "commit", "--allow-empty", "-m", "x"], answer: .yes, meanwhile: {
        try? "s".write(toFile: repoPath + "/s.txt", atomically: true, encoding: .utf8)
        runGit(["-C", repoPath, "add", "s.txt"])
    }).0 == 1
    try? "바뀐 내용".write(to: draft, atomically: true, encoding: .utf8)
    let made = hidden && slipped && ask(["replace", draft.path, "c.txt"], answer: .yes).0 == 0 && (try? String(contentsOfFile: path("Downloads/c.txt"), encoding: .utf8)) == "바뀐 내용"
    let branched = ask(["git", "-C", path("Documents/repo"), "switch", "-c", "asked"], answer: .yes).0 == 0
        && (try? String(contentsOfFile: path("Documents/repo/.git/HEAD"), encoding: .utf8))?.contains("asked") == true
    let worked = ask(["git", "-C", work, "add", "-A"], answer: .yes).0 == 0
    runGit(["-C", repoPath, "config", "user.name", "a"])
    runGit(["-C", repoPath, "config", "user.email", "a@a"])
    runGit(["-C", repoPath, "config", "commit.gpgsign", "false"])
    let wrote = worked && ask(["git", "-C", work, "commit", "-m", "작업 폴더 커밋"], answer: .yes).1.contains("작업 폴더 커밋")
    // 답이 늦으면 번호를 받고, 그 번호로 이어서 기다린다.
    let late = ask(["mkdir", path("Documents/late")], wait: 1, answer: nil)
    let number = late.1.split(whereSeparator: { !$0.isNumber }).last.map(String.init) ?? ""
    let resumed = late.0 == 75 && ask(["--wait", number], answer: .yes).0 == 0 && fm.fileExists(atPath: path("Documents/late"))
    // 멈춤을 누르면 카드가 없어지고 눌러도 실행하지 않는다.
    _ = ask(["mkdir", path("Documents/never")], wait: 1, answer: nil)
    let card = shown
    cancelled = true
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    if let card { broker.answer(card.id, .yes) }
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    let stoppedOK = card != nil && shown == nil && !fm.fileExists(atPath: path("Documents/never"))
    let ok = rulesOK && namedOK && codexRefused && cardNamed && denied && moved && silent && blocked && swapped && made && branched && wrote && resumed && stoppedOK
        && notes.first == "거절함: mv a.txt box/"
    if !ok {
        let missed = refused.filter { plan($0) != nil } + gitRefused.filter { plan(["git"] + $0, "Documents/repo") != nil }
            + gitAllowed.filter { plan(["git"] + $0, "Documents/repo") == nil }
        FileHandle.standardError.write(Data("ask: rules=\(rulesOK) \(missed) worktree=\(worktreeOK) planted=\(planted) second=\(second) pinned=\(pinned) fourth=\(fourth) steady=\(steadyOK) hidden=\(hidden) slipped=\(slipped) denied=\(denied) moved=\(moved) silent=\(silent) blocked=\(blocked) swapped=\(swapped) made=\(made) branched=\(branched) wrote=\(wrote) resumed=\(resumed) stopped=\(stoppedOK) \(notes)\n".utf8))
    }
    return ok
}
