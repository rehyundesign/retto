import Foundation

// Codex 대화의 작업 폴더에서 git 쓰기를 레토 앱이 대신 한다.
//
// 샌드박스는 시작할 때 연 폴더만 쓰게 하는데, 작업 폴더의 git 자리(`.git/worktrees/<이름>`)는 대화 도중에 생긴다.
// 예전에는 `.git/worktrees` 를 통째로 열어서, 다른 작업 폴더의 연결 정보를 바꿔 luxia 의 git 이 AI 코드를 돌리게 할 수 있었다(2026-12-23 감사).
// 이제 Codex 에게는 레포의 `.git` 을 열지 않는다. 문지기 git 이 쓰기 명령을 여기로 넘기고, 앱이 자리를 확인한 뒤
// 이 대화의 자리만 연 Codex 샌드박스 안에서 돌린다. 훅으로 AI 가 고친 코드가 돌아도 샌드박스 밖으로 나가지 못한다.

/// 문지기가 git 쓰기를 앱에 넘길지 알리는 환경 변수. Codex 대화에만 있다.
let assistantOwnGitVariable = "RETTO_GIT_ASK"

struct AssistantOwnGit {
    /// 묻지 않고 고칠 수 있는 레포의 공용 .git 자리.
    var gitDirs: [String]
    /// 이 대화의 작업 폴더 자리.
    var worktreesPath: String
    /// 실행할 때 서 있을 빈 폴더. Codex 샌드박스는 서 있는 폴더도 열어 주므로, AI 가 바꿔치기할 수 없는 자리여야 한다.
    var roomPath: String
    var codex: String
    var git: String
    var worktreeScript: String
    /// 이 대화의 브랜치. retto/ 밖 이름이면 luxia 의 브랜치와 같은 폴더에 있으므로 이 하나만 연다.
    var branch: String?
    /// 도는 중에 브랜치 이름이 정해질 수 있어 그때그때 묻는다.
    var currentBranch: (() -> String?)?
    /// 새 브랜치 이름을 확인하고 이 대화의 것으로 적는다. (레포 폴더, AI 가 지은 이름)
    var nameBranch: ((String, String) throws -> String)?
    private var openBranch: String? { currentBranch?() ?? branch }

    struct Launch: Equatable {
        var executable: String
        var arguments: [String]
        var directory: String
        var environment: [String: String]
    }

    static let names = ["retto-git", "retto-own-worktree"]
    /// 문지기 스크립트의 목록과 같아야 한다.
    static let commands = ["add", "am", "branch", "checkout", "cherry-pick", "commit", "merge", "mv", "rebase", "reset", "restore", "revert", "rm", "switch", "update-index"]

    func launch(_ arguments: [String], directory: String, environment: [String: String]) throws -> Launch {
        let rest = Array(arguments.dropFirst())
        return try arguments.first == "retto-own-worktree" ? create(rest, directory, environment) : write(rest, directory)
    }

    /// 성공했을 때는 packed-refs 를 못 열었다는 말을 뺀다. 일부러 닫은 자리이고, AI 가 실패로 잘못 읽을 수 있다.
    static func cleaned(_ code: Int32, _ text: String) -> String {
        guard code == 0 else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !($0.hasPrefix("error: Unable to create '") && $0.hasSuffix("/packed-refs.lock': Operation not permitted")) }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: git 쓰기

    private func write(_ arguments: [String], _ directory: String) throws -> Launch {
        var folder = directory
        var settings: [String] = []
        var rest = arguments[...]
        while let first = rest.first, first.hasPrefix("-") {
            rest = rest.dropFirst()
            guard let value = rest.first, first == "-C" || first == "-c" else {
                throw AssistantAskRefusal(message: "작업 폴더에서는 git 앞에 -C 와 -c 만 쓸 수 있어요: \(first)")
            }
            rest = rest.dropFirst()
            if first == "-C" { folder = value.hasPrefix("/") ? value : folder + "/" + value; continue }
            // 다른 설정은 프로그램을 돌릴 수 있다.
            guard ["user.name=", "user.email=", "commit.gpgsign=", "core.quotepath="].contains(where: { value.lowercased().hasPrefix($0) }) else {
                throw AssistantAskRefusal(message: "작업 폴더에서는 git -c 로 이 설정을 쓰지 않아요: \(value)")
            }
            settings += ["-c", value]
        }
        guard let sub = rest.first, Self.commands.contains(sub) else {
            throw AssistantAskRefusal(message: "작업 폴더에서 바로 되는 git 쓰기: \(Self.commands.joined(separator: ", "))")
        }
        if sub == "rebase", rest.contains(where: { $0.hasPrefix("--ex") || $0.range(of: "^-[A-Za-z]*x", options: .regularExpression) != nil }) {
            throw AssistantAskRefusal(message: "git rebase --exec 는 하지 않아요.")
        }
        let place = try self.place(folder)
        prepareAssistantGitDirs(place.common, branch: openBranch)
        // packed-refs 를 열지 않아서 git 이 끝난 cherry-pick, revert 표시를 못 지운다. 남으면 브랜치를 못 바꾸므로 같은 샌드박스 안에서 지운다.
        let finishes = ["cherry-pick", "revert", "commit", "rebase"].contains(sub) || (sub == "reset" && rest.contains("--hard"))
        let wrap = finishes ? ["/bin/sh", "-c", "\"$@\" || exit; rm -f \"$GIT_DIR/CHERRY_PICK_HEAD\" \"$GIT_DIR/REVERT_HEAD\"", "git"] : []
        return sandboxed(wrap + [git, "-C", place.folder] + settings + rest, roots: [worktreesPath, place.entry] + shared(place.common, branch: openBranch),
                         environment: assistantAskGitEnvironment.merging(["GIT_DIR": place.entry, "GIT_COMMON_DIR": place.common, "GIT_WORK_TREE": place.top]) { $1 })
    }

    /// 이 대화의 작업 폴더인지, 그 폴더의 진짜 git 자리가 어디인지. 작업 폴더의 .git 파일은 AI 가 바꿀 수 있어 그대로 믿지 않는다.
    func place(_ folder: String) throws -> (folder: String, top: String, entry: String, common: String) {
        let other = AssistantAskRefusal(message: "이 대화의 작업 폴더가 아니에요: \(folder). 먼저 retto-worktree <레포 폴더> <종류>/<작업 이름> 으로 작업 폴더를 만들어 주세요. 다른 레포는 retto-run git ... 으로 허락을 받아 주세요.")
        guard let real = Self.real(folder), let space = Self.real(worktreesPath), real.hasPrefix(space + "/"),
              let name = real.dropFirst(space.count + 1).split(separator: "/").first else { throw other }
        let top = space + "/" + name
        guard Self.kind(top) == .typeDirectory, Self.kind(top + "/.git") == .typeRegular,
              let link = try? String(contentsOfFile: top + "/.git", encoding: .utf8), link.hasPrefix("gitdir: ") else { throw other }
        let entry = link.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
        // 레포에 등록된 자리이고, 그 자리도 이 작업 폴더를 가리켜야 한다. 남의 작업 폴더 자리를 열지 않기 위해서다.
        guard let common = gitDirs.compactMap(Self.real).first(where: { entry.hasPrefix($0 + "/worktrees/") }) else { throw other }
        let id = entry.dropFirst((common + "/worktrees/").count)
        guard !id.isEmpty, !id.contains("/"), id != ".", id != "..", Self.kind(entry) == .typeDirectory, Self.real(entry) == entry,
              let back = try? String(contentsOfFile: entry + "/gitdir", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              back.hasSuffix("/.git"), Self.real(String(back.dropLast(5))) == top else { throw other }
        return (real, top, entry, common)
    }

    // MARK: 작업 폴더 만들기

    private func create(_ arguments: [String], _ directory: String, _ environment: [String: String]) throws -> Launch {
        let asked = arguments.first ?? environment["RETTO_REPO"] ?? ""
        guard arguments.count <= 2, !asked.isEmpty, !asked.hasPrefix("-") else { throw AssistantAskRefusal(message: "쓰는 법: \(assistantBranchUsage)") }
        let repo = asked.hasPrefix("/") ? asked : directory + "/" + asked
        guard let common = commonDir(repo) else { throw AssistantAskRefusal(message: "git 레포가 아니에요: \(repo)") }
        guard common.hasSuffix("/.git"), gitDirs.contains(where: { Self.real($0) == common }) else {
            throw AssistantAskRefusal(message: "바로 고칠 수 있는 레포가 아니에요: \(repo). luxia 가 시킨 일이면 retto-run retto-worktree \(assistantAskQuoted(repo)) <종류>/<작업 이름> 으로 허락을 받아 주세요.")
        }
        // 받은 경로는 AI 가 링크로 바꿔치기할 수 있어 확인에만 쓰고, 실행에는 앱이 아는 원래 레포 폴더를 넘긴다(2026-12-23 감사에서 뚫렸던 길).
        let main = String(common.dropLast("/.git".count))
        let named = try openBranch ?? environment["RETTO_BRANCH"] ?? nameBranch?(main, arguments.count > 1 ? arguments[1] : "")
        prepareAssistantGitDirs(common, branch: named)
        // 새 자리의 이름은 git 이 정하므로 worktrees 를 연다. 그 사이 AI 가 고친 코드가 돌지 않게 훅은 끈다.
        return sandboxed([worktreeScript, main], roots: [worktreesPath, common + "/worktrees"] + shared(common, branch: named),
                         environment: ["GIT_CONFIG_COUNT": "2", "GIT_CONFIG_KEY_0": "core.fsmonitor", "GIT_CONFIG_VALUE_0": "false",
                                       "GIT_CONFIG_KEY_1": "core.hooksPath", "GIT_CONFIG_VALUE_1": "/dev/null"].merging(named.map { ["RETTO_BRANCH": $0] } ?? [:]) { $1 })
    }

    private func commonDir(_ folder: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: git)
        process.arguments = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", folder, "rev-parse", "--path-format=absolute", "--git-common-dir"]
        process.environment = ProcessInfo.processInfo.environment.filter { !assistantGitLocationVariables.contains($0.key) }
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return Self.real(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: 샌드박스

    /// 커밋에 필요한 나머지 자리. retto/ 와 이 대화의 브랜치 말고 다른 브랜치, 설정, 훅은 열지 않는다.
    private func shared(_ common: String, branch: String?) -> [String] {
        var open = ["objects", "refs/heads/retto", "logs/refs/heads/retto"]
        // git 은 <브랜치>.lock 을 쓴 뒤 이름을 바꿔 끼운다.
        if let own = assistantOwnBranch(branch) { open += ["refs/heads/" + own, "refs/heads/" + own + ".lock", "logs/refs/heads/" + own] }
        return open.map { common + "/" + $0 }
    }

    private func sandboxed(_ command: [String], roots: [String], environment: [String: String]) -> Launch {
        try? FileManager.default.createDirectory(atPath: roomPath, withIntermediateDirectories: true)
        let options = assistantCodexSandbox(roots: roots, readOnly: false).flatMap { ["-c", $0] }
        return Launch(executable: codex, arguments: ["sandbox"] + options + ["--"] + command, directory: roomPath, environment: environment)
    }

    private static func real(_ path: String) -> String? {
        guard let pointer = realpath(path, nil) else { return nil }
        defer { free(pointer) }
        return String(cString: pointer)
    }

    /// 링크를 따라가지 않고 본 종류.
    private static func kind(_ path: String) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }
}

/// Codex 샌드박스 설정. 대화와 앱이 대신 하는 git 이 같은 규칙을 쓴다.
func assistantCodexSandbox(roots: [String], readOnly: Bool) -> [String] {
    let list = roots.map { "\"\($0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"" }
    // 읽기만이어도 workspace-write 를 씀. read-only 는 네트워크까지 막아 GitHub 조회가 안 됨.
    // 읽기만일 때는 부르는 쪽이 쓰기 자리를 home(기억 파일)만 넘겨 레포와 작업 폴더는 못 고침.
    _ = readOnly
    return ["sandbox_mode=\"workspace-write\"",
            "sandbox_workspace_write.network_access=true",
            // 기본으로 열린 /tmp 와 $TMPDIR 도 닫는다.
            "sandbox_workspace_write.exclude_slash_tmp=true",
            "sandbox_workspace_write.exclude_tmpdir_env_var=true",
            "sandbox_workspace_write.writable_roots=[\(list.joined(separator: ","))]"]
}

/// 샌드박스는 있는 폴더만 열어 주므로 실행 전에 만들어 둔다.
func prepareAssistantGitDirs(_ gitDir: String, branch: String? = nil) {
    let parent = assistantOwnBranch(branch).map { String($0.split(separator: "/")[0]) }
    for name in ["worktrees", "objects", "refs/heads/retto", "logs/refs/heads/retto"] + (parent.map { ["refs/heads/" + $0, "logs/refs/heads/" + $0] } ?? []) {
        try? FileManager.default.createDirectory(atPath: gitDir + "/" + name, withIntermediateDirectories: true)
    }
}

/// 따로 열어 줄 브랜치 이름. `아이디/이름` 두 마디일 때만. retto/ 는 이미 열려 있어 nil.
func assistantOwnBranch(_ name: String?) -> String? {
    guard let name else { return nil }
    let parts = name.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0] != "retto", !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") || $0.hasPrefix("-") }),
          !name.contains(".."), !name.hasSuffix(".lock"), !name.contains(where: { $0.isNewline || $0 == "\"" || $0 == "\\" }) else { return nil }
    return name
}

// MARK: - 자체 검사

func assistantOwnGitSelfTest(temp: URL, git: URL) -> Bool {
    let fm = FileManager.default
    guard let pointer = realpath(temp.path, nil) else { return false }
    let base = String(cString: pointer) + "/own-git"
    free(pointer)
    let (repo, other, space) = (base + "/repo", base + "/other", base + "/space")
    try? fm.createDirectory(atPath: space, withIntermediateDirectories: true)
    @discardableResult func run(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = git
        process.arguments = ["-c", "user.name=a", "-c", "user.email=a@a", "-c", "commit.gpgsign=false"] + arguments
        // 커밋 훅 안에서 돌 때 훅의 임시 스테이징(GIT_INDEX_FILE)을 물려받으면 진짜 커밋이 빈다(2026-12-23 에 실제로 빔).
        process.environment = ProcessInfo.processInfo.environment.filter { !assistantGitLocationVariables.contains($0.key) }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
    for path in [repo, other] {
        run(["init", "-q", "-b", "main", path])
        run(["-C", path, "commit", "-q", "--allow-empty", "-m", "처음"])
    }
    run(["-C", repo, "worktree", "add", "-q", "-b", "retto/a", space + "/a"])
    run(["-C", repo, "worktree", "add", "-q", "-b", "mine", base + "/mine"])
    run(["-C", other, "worktree", "add", "-q", "-b", "retto/b", space + "/b"])
    let own = AssistantOwnGit(gitDirs: [repo + "/.git"], worktreesPath: space, roomPath: base + "/room", codex: "/x/codex", git: git.path, worktreeScript: "/x/retto-worktree")
    func launch(_ arguments: [String], _ folder: String) -> AssistantOwnGit.Launch? { try? own.launch(arguments, directory: folder, environment: [:]) }

    let commit = launch(["retto-git", "commit", "-m", "x"], space + "/a")
    let roots = commit?.arguments.first { $0.contains("writable_roots") } ?? ""
    let made = commit?.directory == base + "/room" && commit?.environment["GIT_DIR"] == repo + "/.git/worktrees/a"
        && commit?.arguments.suffix(3) == ["commit", "-m", "x"] && roots.contains("\"\(repo)/.git/worktrees/a\"")
        && !roots.contains("\"\(repo)/.git/worktrees\"") && !roots.contains("\"\(repo)/.git\"")
        && launch(["retto-git", "-C", space + "/a", "-c", "user.name=x", "add", "-A"], base) != nil
    // 아이디로 시작하는 브랜치는 그 하나만 열고, 옆 브랜치나 폴더째로는 열지 않는다.
    var named = own
    named.branch = "octo/일"
    let namedRoots = (try? named.launch(["retto-git", "commit", "-m", "x"], directory: space + "/a", environment: [:]))?.arguments.first { $0.contains("writable_roots") } ?? ""
    let single = namedRoots.contains("\"\(repo)/.git/refs/heads/octo/일\"") && namedRoots.contains("\"\(repo)/.git/refs/heads/octo/일.lock\"")
        && !namedRoots.contains("\"\(repo)/.git/refs/heads/octo\"") && !namedRoots.contains("\"\(repo)/.git/refs/heads\"") && !roots.contains("octo")
        && fm.fileExists(atPath: repo + "/.git/refs/heads/octo")
        && ["octo/../main", "main", "octo/", "/x", "octo/a/b", "octo/.x", "octo/x.lock", "retto/x"].allSatisfy { assistantOwnBranch($0) == nil }
    let refused: [([String], String)] = [
        (["commit", "-m", "x"], repo), (["commit", "-m", "x"], base + "/mine"), (["add", "-A"], space + "/b"), (["add", "-A"], space),
        (["push"], space + "/a"), (["config", "x.y", "z"], space + "/a"), (["-c", "core.hooksPath=/tmp", "commit"], space + "/a"),
        (["--git-dir", repo + "/.git", "commit"], space + "/a"), (["rebase", "--exec", "x", "main"], space + "/a"), (["rebase", "-ix", "x", "main"], space + "/a"),
    ]
    let allRefused = refused.allSatisfy { launch(["retto-git"] + $0.0, $0.1) == nil }
    try? fm.createSymbolicLink(atPath: space + "/to-repo", withDestinationPath: repo)
    let fresh = launch(["retto-own-worktree", repo], base)
    let created = fresh?.environment["GIT_CONFIG_VALUE_1"] == "/dev/null" && fresh?.arguments.suffix(2) == ["/x/retto-worktree", repo]
        && launch(["retto-own-worktree", space + "/to-repo"], base)?.arguments.last == repo && launch(["retto-own-worktree", base + "/mine"], base)?.arguments.last == repo
        && launch(["retto-own-worktree", other], base) == nil && launch(["retto-own-worktree"], base) == nil
    // 이름이 없던 대화: 앱이 확인한 이름 하나만 열고 스크립트에 넘긴다. 규칙에 안 맞으면 만들지 않는다.
    var nameless = own
    nameless.nameBranch = { _, name in try assistantBranchName(name, taken: { $0 == "fix/a-b" }) }
    let given = try? nameless.launch(["retto-own-worktree", repo, "fix/a-b"], directory: base, environment: [:])
    let naming = given?.environment["RETTO_BRANCH"] == "fix/a-b-2" && given?.arguments.last == repo
        && given?.arguments.contains { $0.contains("\"\(repo)/.git/refs/heads/fix/a-b-2\"") && !$0.contains("/refs/heads/fix/a-b\"") } == true
        && (try? nameless.launch(["retto-own-worktree", repo], directory: base, environment: [:])) == nil
        && (try? nameless.launch(["retto-own-worktree", repo, "main"], directory: base, environment: [:])) == nil
    // 작업 폴더의 .git 을 luxia 의 작업 폴더 자리로 바꾸거나 링크로 바꾸면 거절한다.
    let file = space + "/a/.git"
    try? "gitdir: \(repo)/.git/worktrees/mine\n".write(toFile: file, atomically: true, encoding: .utf8)
    let stolen = launch(["retto-git", "add", "-A"], space + "/a") == nil
    try? "gitdir: \(repo)/.git/worktrees/mine/../a\n".write(toFile: file, atomically: true, encoding: .utf8)
    let dotted = launch(["retto-git", "add", "-A"], space + "/a") == nil
    try? fm.createSymbolicLink(atPath: space + "/link", withDestinationPath: base + "/mine")
    let linked = launch(["retto-git", "add", "-A"], space + "/link") == nil
    let quiet = AssistantOwnGit.cleaned(0, "a\nerror: Unable to create '/r/.git/packed-refs.lock': Operation not permitted\nb") == "a\nb"
        && AssistantOwnGit.cleaned(1, "error: Unable to create '/r/.git/packed-refs.lock': Operation not permitted") != ""
    let ok = naming && quiet && single && made && allRefused && created && stolen && dotted && linked
    if !ok { FileHandle.standardError.write(Data("own-git: naming=\(naming) single=\(single) made=\(made) refused=\(allRefused) created=\(created) stolen=\(stolen) dotted=\(dotted) linked=\(linked)\n".utf8)) }
    return ok
}
