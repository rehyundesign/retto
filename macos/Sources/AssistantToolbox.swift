import AppKit
import Foundation

// 옆 보기 도구 탭의 일: 터미널(명령 실행), 변경(git 상태, 커밋, 되돌리기), 파일 찾기, 파일 안 글 찾기.
// 사람이 직접 하는 일이라 AI 용 문지기(git, gh 감싸개)는 거치지 않는다. 화면에는 send 로만 알린다.
// 어느 폴더에서 해도 되는지는 부르는 쪽(AssistantWindow)이 이 대화의 작업 폴더와 내 레포로 정해 넘긴다.

final class AssistantToolbox {
    /// 화면에 보낼 함수 이름과 값. 늘 main 에서 부름.
    var send: (String, Any) -> Void = { _, _ in }
    private let git: URL?
    private let environment: [String: String]
    private let queue = DispatchQueue(label: "retto.toolbox", qos: .userInitiated, attributes: .concurrent)
    /// 상태, 커밋, 되돌리기는 한 줄로 세움(index.lock 이 겹치지 않게).
    let gitQueue = DispatchQueue(label: "retto.toolbox.git", qos: .userInitiated)
    /// GitHub 읽기는 느려서 git 과 따로 세움.
    let prQueue = DispatchQueue(label: "retto.toolbox.pr", qos: .utility)
    private let gh: URL?
    /// 작업 폴더(브랜치)마다 터미널 하나. 옆 보기나 창을 닫아도 돌고, 레토를 끄면 끝남.
    private var shells: [String: AssistantShell] = [:]
    private var ending: [AssistantShell] = []
    /// 새 대화에서 연 터미널이 대화 id 를 받은 뒤에도 그 id 로 알리도록 옛 열쇠를 새 열쇠로 이음.
    private var shellKeys: [pid_t: String] = [:]
    private let shellEnvironment: [String: String]

    init(searchPath: String) {
        git = assistantExecutable("git", searchPath: searchPath)
        gh = assistantExecutable("gh", searchPath: searchPath)
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        env["PATH"] = searchPath
        env["PAGER"] = "cat"
        env["GIT_PAGER"] = "cat"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["TERM"] = "dumb"
        environment = env
        // Finder 에서 켠 앱이 받는 것만 넘김. 레토를 띄운 앱(Orca, Claude Code, Codex)의 표시와 토큰이 셸에 안 감.
        // 나머지는 로그인 셸이 사용자 설정 파일에서 직접 읽음.
        let keep: Set = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "SSH_AUTH_SOCK", "LANG", "ZDOTDIR", "__CF_USER_TEXT_ENCODING"]
        var shell = ProcessInfo.processInfo.environment.filter { keep.contains($0.key) || $0.key.hasPrefix("LC_") }
        shell["PATH"] = searchPath
        shell["TERM"] = "xterm-256color"
        shell["COLORTERM"] = "truecolor"
        shell["TERM_PROGRAM"] = "Retto"
        // Finder 에서 켠 앱에는 LANG 이 없어 셸에서 한글이 깨짐.
        if shell["LANG"] == nil && shell["LC_ALL"] == nil { shell["LANG"] = "ko_KR.UTF-8" }
        shellEnvironment = shell
        // 입력을 닫은 프로그램에 쓰면 앱이 꺼지지 않게 함(오류로만 받음).
        signal(SIGPIPE, SIG_IGN)
    }

    // MARK: 터미널

    /// 터미널에서 명령이 돌고 있음(셸이 다음 명령을 기다리는 중이면 false).
    func isRunning(_ key: String) -> Bool { shells[key]?.isBusy == true }
    func shellPid(_ key: String) -> pid_t? { shells[key]?.pid }
    var busyCount: Int { shells.values.filter(\.isBusy).count }

    /// 새 대화가 id 를 받으면 그 대화의 터미널을 옮김.
    func rekey(from old: String, to new: String) {
        guard let shell = shells.removeValue(forKey: old) else { return }
        shells[new] = shell
        shellKeys[shell.pid] = new
    }

    /// 새 대화 화면을 새로 열 때, 쓰지 않는 터미널은 닫아 다음 새 대화가 처음 폴더에서 시작하게 함.
    func forget(_ key: String) { if !isRunning(key) { end(key) } }

    /// 터미널을 끝내고 화면에서도 지움(대화를 지울 때도 씀).
    func end(_ key: String) {
        guard let shell = shells.removeValue(forKey: key) else { return }
        shellKeys[shell.pid] = nil
        shell.end()
        // 2초 뒤 강제 종료 전에 앱을 꺼도 끝나게 잠시 기억함.
        ending.append(shell)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.ending.removeAll { $0 === shell } }
        send("termGone", ["k": key])
    }

    func cwd(_ key: String, start: URL) -> String { shells[key]?.folder ?? start.path }

    /// 터미널 탭이 화면에 뜸. 돌고 있는 셸이 있으면 이어 쓰고, 없으면 새로 띄움.
    func openShell(key: String, start: URL, columns: Int, rows: Int) {
        if let shell = shells[key], shell.isAlive {
            // 화면이 새로 떠 앞 글이 없음. 쉬는 셸은 Ctrl+L 로 프롬프트를, 도는 프로그램은 크기 신호로 화면을 다시 그리게 함.
            shell.screenReset()
            if shell.isBusy { shell.resize(columns: columns, rows: max(1, rows - 1)) } else if shell.isAtPrompt { shell.write(Data([12])) }
            shell.resize(columns: columns, rows: rows)
            return
        }
        var pid: pid_t = 0
        let shell = AssistantShell(folder: start.path, environment: shellEnvironment, columns: columns, rows: rows, onData: { [weak self] data in
            guard let self, let key = self.shellKeys[pid] else { return }
            self.send("termOut", ["k": key, "b": data.base64EncodedString()])
        }, onExit: { [weak self] code in
            guard let self, let key = self.shellKeys.removeValue(forKey: pid) else { return }
            self.shells[key] = nil
            self.send("termEnd", ["k": key, "code": Int(code)])
        })
        guard let shell else { send("termEnd", ["k": key, "code": -1]); return }
        // 위 두 알림은 main 에서 나중에 오므로 여기서 번호를 넣어도 늦지 않음.
        pid = shell.pid
        shells[key] = shell
        shellKeys[pid] = key
    }

    func write(_ key: String, _ text: String) { shells[key]?.write(Data(text.utf8)) }
    func resize(_ key: String, columns: Int, rows: Int) { shells[key]?.resize(columns: columns, rows: rows) }
    func drew(_ key: String, _ count: Int) { shells[key]?.drew(count) }

    /// 앱을 끌 때 모든 터미널을 끝냄.
    func killAll() { AssistantShell.endNow(Array(shells.values) + ending) }

    /// 터미널 명령 버튼: 폴더의 package.json, Makefile, Package.swift, Cargo.toml, go.mod, scripts/*.sh 에서 자주 쓰는 명령.
    /// 누르면 입력칸에 넣기만 함(바로 실행하지 않음). l 은 버튼 글, c 는 명령.
    static func tasks(in folder: URL) -> [[String: String]] {
        let fm = FileManager.default
        func has(_ name: String) -> Bool { fm.fileExists(atPath: folder.appendingPathComponent(name).path) }
        func quote(_ text: String) -> String {
            text.range(of: #"^[A-Za-z0-9_.:/@+-]+$"#, options: .regularExpression) != nil ? text : "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        }
        var out: [[String: String]] = []
        var inRepo = false
        var up = folder
        for _ in 0..<12 {
            if fm.fileExists(atPath: up.appendingPathComponent(".git").path) { inRepo = true; break }
            let parent = up.deletingLastPathComponent()
            if parent.path == up.path { break }
            up = parent
        }
        if inRepo {
            out.append(["l": "git status", "c": "git status -sb"])
            out.append(["l": "git log", "c": "git log --oneline -15"])
            out.append(["l": "git pull", "c": "git pull --ff-only"])
        }
        if let data = try? Data(contentsOf: folder.appendingPathComponent("package.json")), data.count < 1_000_000,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            // pnpm, yarn 도 run 을 붙여야 publish 같은 자체 명령 대신 스크립트가 돎.
            let runner = has("pnpm-lock.yaml") ? "pnpm run" : has("yarn.lock") ? "yarn run" : (has("bun.lockb") || has("bun.lock")) ? "bun run" : "npm run"
            if let scripts = json["scripts"] as? [String: Any] {
                let preferred = ["dev", "start", "build", "test", "lint", "typecheck", "format"]
                let names = scripts.keys.sorted { (preferred.firstIndex(of: $0) ?? 99, $0) < (preferred.firstIndex(of: $1) ?? 99, $1) }
                for name in names.prefix(10) { out.append(["l": name, "c": "\(runner) \(quote(name))"]) }
            }
            if !has("node_modules") { out.append(["l": "설치", "c": runner.replacingOccurrences(of: " run", with: "") + " install"]) }
        }
        if let text = try? String(contentsOf: folder.appendingPathComponent("Makefile"), encoding: .utf8) {
            var seen = Set<String>()
            for line in text.split(separator: "\n") where seen.count < 8 {
                guard let match = line.range(of: #"^[A-Za-z0-9][A-Za-z0-9_.-]*:(?!=)"#, options: .regularExpression) else { continue }
                let name = String(line[match].dropLast())
                if seen.insert(name).inserted { out.append(["l": "make " + name, "c": "make " + name]) }
            }
        }
        if has("Package.swift") { out += [["l": "swift build", "c": "swift build"], ["l": "swift test", "c": "swift test"]] }
        if has("Cargo.toml") { out += [["l": "cargo build", "c": "cargo build"], ["l": "cargo test", "c": "cargo test"]] }
        if has("go.mod") { out += [["l": "go build", "c": "go build ./..."], ["l": "go test", "c": "go test ./..."]] }
        let scripts = folder.appendingPathComponent("scripts")
        if let names = try? fm.contentsOfDirectory(atPath: scripts.path) {
            for name in names.filter({ $0.hasSuffix(".sh") }).sorted().prefix(8) {
                let head = (try? FileHandle(forReadingFrom: scripts.appendingPathComponent(name)))?.readData(ofLength: 64) ?? Data()
                let shell = String(decoding: head, as: UTF8.self).hasPrefix("#!/bin/bash") || String(decoding: head, as: UTF8.self).hasPrefix("#!/usr/bin/env bash") ? "bash" : "zsh"
                out.append(["l": name, "c": "\(shell) scripts/\(quote(name))"])
            }
        }
        return Array(out.prefix(30))
    }

    // MARK: git

    /// AI 가 쓸 수 있는 대화 작업 폴더 자리와, 작업 폴더가 가리켜도 되는 원래 레포의 .git 자리. main 에서 바뀌고 git 큐에서 읽음.
    private let trustLock = NSLock()
    private var trustSpace = ""
    private var trustGitDirs: [String] = []
    /// 미리보기 전용: 예시 레포의 .git 자리.
    static var previewGitDirs: [String] = []
    func trust(worktrees: String, gitDirs: [String]) {
        trustLock.lock(); defer { trustLock.unlock() }
        trustSpace = Self.real(worktrees) ?? worktrees
        trustGitDirs = gitDirs.compactMap(Self.real)
    }

    private static func real(_ path: String) -> String? {
        guard let pointer = realpath(path, nil) else { return nil }
        defer { free(pointer) }
        return String(cString: pointer)
    }

    private static func kind(_ path: String) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }

    /// 대화 작업 폴더는 AI 가 .git 파일과 작업 폴더별 설정을 바꿀 수 있어, 그대로 git 을 돌리면 설정에 적힌 프로그램이
    /// 샌드박스 밖에서 돎. 그래서 .git 이 원래 레포에 등록된 자리를 정확히 가리킬 때만 그 자리로 고정해서 돌림.
    /// 작업 폴더 자리 밖(내 레포 원본)은 빈 값(고정 없음). 확인에 실패하면 nil(돌리지 않음).
    private func pin(_ folder: URL) -> [String: String]? {
        trustLock.lock()
        let (space, dirs) = (trustSpace, trustGitDirs + Self.previewGitDirs.compactMap(Self.real))
        trustLock.unlock()
        guard let real = Self.real(folder.path) else { return nil }
        guard !space.isEmpty, real == space || real.hasPrefix(space + "/") else { return [:] }
        guard real != space, let name = real.dropFirst(space.count + 1).split(separator: "/").first else { return nil }
        // 대화 폴더(<id>) 아래 한 단계가 작업 폴더.
        let parts = real.dropFirst(space.count + 1).split(separator: "/")
        guard parts.count >= 2 else { return nil }
        let top = space + "/" + name + "/" + parts[1]
        guard Self.kind(top + "/.git") == .typeRegular,
              let link = try? String(contentsOfFile: top + "/.git", encoding: .utf8), link.hasPrefix("gitdir: ") else { return nil }
        let entry = link.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let common = dirs.first(where: { entry.hasPrefix($0 + "/worktrees/") }) else { return nil }
        let id = entry.dropFirst((common + "/worktrees/").count)
        guard !id.isEmpty, !id.contains("/"), id != ".", id != "..", Self.kind(entry) == .typeDirectory, Self.real(entry) == entry,
              let back = try? String(contentsOfFile: entry + "/gitdir", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              back.hasSuffix("/.git"), Self.real(String(back.dropLast(5))) == top else { return nil }
        // 작업 폴더별 설정(AI 가 쓸 수 있는 자리)은 프로그램을 돌리지 않는 항목만 받음.
        let extra = entry + "/config.worktree"
        if FileManager.default.fileExists(atPath: extra) {
            let keys = runGitRaw(URL(fileURLWithPath: "/"), ["config", "--file", extra, "--name-only", "--list"], env: [:]).1
                .lowercased().split(separator: "\n")
            let harmless = ["core.sparsecheckout", "core.bare", "core.worktree", "index.sparse", "user."]
            guard keys.allSatisfy({ key in harmless.contains { key.hasPrefix($0) } }) else { return nil }
        }
        return ["GIT_DIR": entry, "GIT_COMMON_DIR": common, "GIT_WORK_TREE": top]
    }

    private static let refused = "이 작업 폴더의 git 연결이나 설정이 보통과 달라서 git 을 돌리지 않았어요. 터미널에서 직접 확인해 주세요."

    /// 레포에 이 이름의 로컬 브랜치가 있음.
    func hasBranch(_ name: String, in repo: URL) -> Bool {
        runGit(repo, ["show-ref", "--verify", "--quiet", "refs/heads/" + name]).0 == 0
    }

    /// 훅은 끔. 레포가 .githooks 처럼 작업 폴더 안의 훅을 쓰면 AI 가 만든 훅이 샌드박스 밖에서 돌기 때문. 사람이 누른 커밋만 hooks 로 켬.
    func runGit(_ folder: URL, _ arguments: [String], extra: [String: String] = [:], hooks: Bool = false, limit: Int = 8_000_000, input: Data? = nil) -> (Int32, String, String) {
        guard let fixed = pin(folder) else { return (1, "", Self.refused) }
        return runGitRaw(folder, ["-c", "core.fsmonitor=false"] + (hooks ? [] : ["-c", "core.hooksPath=/dev/null"]) + arguments, env: fixed.merging(extra) { _, new in new }, limit: limit, input: input)
    }

    /// GitHub 읽기. 레포는 인자로만 정하므로 폴더는 홈에서 돌림. 30초가 넘으면 그만둠.
    func runGh(_ arguments: [String]) -> (Int32, Data) {
        guard let gh else { return (127, Data()) }
        let process = Process()
        process.executableURL = gh
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = environment.merging(["GH_PROMPT_DISABLED": "1", "NO_COLOR": "1"]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let out = Pipe()
        process.standardOutput = out
        guard (try? process.run()) != nil else { return (1, Data()) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if process.isRunning { process.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    private func runGitRaw(_ folder: URL, _ arguments: [String], env extra: [String: String], limit: Int = 8_000_000, input: Data? = nil) -> (Int32, String, String) {
        guard let git else { return (127, "", "git 을 찾지 못했어요") }
        let process = Process()
        process.executableURL = git
        process.arguments = ["-C", folder.path] + arguments
        // 경로 인자를 글자 그대로 읽게 함. 없으면 "app/[id]" 가 "app/i" 까지 맞음.
        var env = environment.merging(extra) { _, new in new }
        if extra["GIT_LITERAL_PATHSPECS"] == nil { env["GIT_LITERAL_PATHSPECS"] = "1" }
        process.environment = env
        let feed = input.map { _ in Pipe() }
        process.standardInput = feed ?? FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        guard (try? process.run()) != nil else { return (1, "", "git 을 실행하지 못했어요") }
        if let feed, let input {
            // 입력(패치)은 뒤에서 써서 출력 읽기와 서로 막히지 않게 함.
            DispatchQueue.global().async {
                try? feed.fileHandleForWriting.write(contentsOf: input)
                try? feed.fileHandleForWriting.close()
            }
        }
        var data = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        while true {
            let chunk = out.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if data.count < limit { data.append(chunk) }
        }
        process.waitUntilExit()
        group.wait()
        return (process.terminationStatus, String(decoding: data.prefix(limit), as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }

    private func isRepo(_ folder: URL) -> Bool { runGit(folder, ["rev-parse", "--is-inside-work-tree"]).0 == 0 }

    /// 기본 브랜치: origin 의 HEAD, 없으면 main, master 중 있는 것.
    private func baseBranch(_ folder: URL) -> String? {
        let (code, out, _) = runGit(folder, ["symbolic-ref", "--short", "refs/remotes/origin/HEAD"])
        if code == 0, !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return out.trimmingCharacters(in: .whitespacesAndNewlines) }
        for name in ["origin/main", "main", "origin/master", "master"] where runGit(folder, ["rev-parse", "--verify", "--quiet", name]).0 == 0 { return name }
        return nil
    }

    /// 작업 폴더마다 브랜치, 바뀐 파일, 기본 브랜치보다 앞선 커밋.
    func status(key: String, roots: [URL]) {
        gitQueue.async { [weak self] in
            guard let self else { return }
            var repos: [[String: Any]] = []
            for root in roots {
                if self.pin(root) == nil {
                    repos.append(["root": root.path, "name": root.lastPathComponent, "br": "", "base": "", "files": [], "commits": [], "err": Self.refused])
                    continue
                }
                guard self.isRepo(root) else { continue }
                let branch = self.runGit(root, ["rev-parse", "--abbrev-ref", "HEAD"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
                let base = self.baseBranch(root)
                var counts: [String: (Int, Int)] = [:]
                for line in self.runGit(root, ["diff", "HEAD", "--numstat", "-z"]).1.split(separator: "\0") {
                    let parts = line.split(separator: "\t", maxSplits: 2)
                    if parts.count == 3 { counts[String(parts[2])] = (Int(parts[0]) ?? 0, Int(parts[1]) ?? 0) }
                }
                var files: [[String: Any]] = []
                let entries = self.runGit(root, ["status", "--porcelain=v1", "-z", "-uall"]).1.split(separator: "\0", omittingEmptySubsequences: true)
                var index = 0
                while index < entries.count && files.count < 2000 {
                    let entry = String(entries[index])
                    index += 1
                    guard entry.count > 3 else { continue }
                    let code = String(entry.prefix(2))
                    let rel = String(entry.dropFirst(3))
                    // 이름 바꾸기는 다음 칸에 옛 이름이 옴.
                    var old: String?
                    if code.contains("R") || code.contains("C") {
                        if index < entries.count, code.contains("R") { old = String(entries[index]) }
                        index += 1
                    }
                    let count = counts[rel]
                    var lines = count.map { [$0.0, $0.1] } ?? [0, 0]
                    let url = root.appendingPathComponent(rel)
                    // 줄 수는 2MB 이하 새 파일만 셈.
                    if code == "??", ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max) <= 2_000_000,
                       let text = try? String(contentsOf: url, encoding: .utf8) {
                        lines = [text.split(separator: "\n", omittingEmptySubsequences: false).count, 0]
                    }
                    var file: [String: Any] = ["p": url.path, "r": rel, "s": code, "a": lines[0], "d": lines[1]]
                    if let old { file["o"] = old }
                    files.append(file)
                }
                var commits: [[String: String]] = []
                if let base {
                    for line in self.runGit(root, ["log", "--format=%h%x09%s%x09%cr", "\(base)..HEAD", "-30"]).1.split(separator: "\n") {
                        let parts = line.split(separator: "\t", maxSplits: 2).map(String.init)
                        if parts.count == 3 { commits.append(["h": parts[0], "t": parts[1], "w": parts[2]]) }
                    }
                }
                repos.append(["root": root.path, "name": root.lastPathComponent, "br": branch, "base": base ?? "", "files": files, "commits": commits])
            }
            DispatchQueue.main.async { self.send("gitInfo", ["k": key, "repos": repos]) }
        }
    }

    /// 로컬 커밋. paths 가 없으면 모두, 있으면 그 파일만 담음(이미 담아 둔 다른 파일은 커밋에 넣지 않음). 커밋 훅이 있으면 그대로 돎.
    func commit(key: String, root: URL, message: String, paths: [String]? = nil, roots: [URL]) {
        gitQueue.async { [weak self] in
            guard let self else { return }
            let only = paths.map { ["--"] + $0 } ?? []
            // 이름을 바꿔 이미 담긴 옛 이름처럼 작업 폴더에도 색인에도 없는 경로는 add 에서 빼야 오류가 안 남.
            let addable: [String] = paths.map { list -> [String] in
                ["--"] + list.filter { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
                    || self.runGit(root, ["ls-files", "--error-unmatch", "--", $0]).0 == 0 }
            } ?? []
            let added = paths != nil && addable.count == 1 ? (0, "", "") : self.runGit(root, ["add", "-A"] + addable)
            var result = added
            // 훅 폴더가 작업 폴더 안(.githooks 등, AI 가 쓸 수 있는 자리)이면 커밋 훅을 돌리지 않음.
            var hookNote = ""
            if added.0 == 0 {
                let hooks = self.runGit(root, ["rev-parse", "--git-path", "hooks"], hooks: true).1.trimmingCharacters(in: .whitespacesAndNewlines)
                let here = Self.real(root.path) ?? root.path, place = Self.real(hooks) ?? hooks
                let inside = !hooks.hasPrefix("/") || place == here || place.hasPrefix(here + "/")
                if inside { hookNote = "\n(작업 폴더 안의 훅은 돌리지 않았어요)" }
                result = self.runGit(root, ["commit", "-m", message] + only, hooks: !inside)
            }
            let text = (result.1 + result.2).trimmingCharacters(in: .whitespacesAndNewlines) + hookNote
            DispatchQueue.main.async {
                self.send("gitDone", ["k": key, "ok": result.0 == 0, "t": String(text.suffix(4000))])
                self.status(key: key, roots: roots)
            }
        }
    }

    /// 마지막 커밋에 그 경로가 파일로 있는지(폴더는 아님).
    private func isFileInHead(_ root: URL, _ rel: String) -> Bool {
        let (code, out, _) = runGit(root, ["cat-file", "-t", "HEAD:" + rel])
        return code == 0 && out.trimmingCharacters(in: .whitespacesAndNewlines) == "blob"
    }

    /// 마지막 커밋에 그 경로가 있는지(되돌리면 내용이 돌아오는지).
    func inHead(root: URL, rel: String, done: @escaping (Bool) -> Void) {
        gitQueue.async { [weak self] in
            let found = self?.isFileInHead(root, rel) == true
            DispatchQueue.main.async { done(found) }
        }
    }

    /// 파일 하나를 마지막 커밋대로. 마지막 커밋에 없는 파일은 담기를 풀고 휴지통으로 옮김(지우지 않음).
    /// 이름을 바꾼 파일은 옛 이름(old)도 마지막 커밋대로 되살림.
    func discard(key: String, root: URL, rel: String, old: String?, roots: [URL], done: @escaping (Bool) -> Void) {
        gitQueue.async { [weak self] in
            guard let self else { return }
            // 연결을 믿을 수 없으면 아무것도 하지 않음(커밋된 파일을 새 파일로 잘못 보고 휴지통에 넣지 않게).
            guard self.pin(root) != nil else { DispatchQueue.main.async { done(false) }; return }
            var ok: Bool
            if self.isFileInHead(root, rel) {
                ok = self.runGit(root, ["restore", "--source=HEAD", "--staged", "--worktree", "--", rel]).0 == 0
            } else {
                _ = self.runGit(root, ["rm", "--cached", "-q", "--ignore-unmatch", "--", rel])
                let url = root.appendingPathComponent(rel)
                var folder: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &folder), folder.boolValue {
                    DispatchQueue.main.async { done(false) }
                    return
                }
                ok = !FileManager.default.fileExists(atPath: url.path)
                    || (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil
            }
            if ok, let old, self.isFileInHead(root, old) {
                ok = self.runGit(root, ["restore", "--source=HEAD", "--staged", "--worktree", "--", old]).0 == 0
            }
            DispatchQueue.main.async {
                done(ok)
                self.status(key: key, roots: roots)
            }
        }
    }

    // MARK: 파일 찾기

    /// 폴더마다 파일 목록. git 레포면 무시 목록을 따름. 화면에는 실제 경로와 보여 줄 이름(레포/상대 경로).
    func files(key: String, roots: [URL]) {
        fileItems(roots: roots) { [weak self] items in self?.send("fileList", ["k": key, "items": items]) }
    }

    /// 파일 목록을 만들어 main 에서 done 으로 넘김(입력칸 @ 파일 넣기도 씀).
    func fileItems(roots: [URL], done: @escaping ([[String]]) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            var items: [[String]] = []
            // 이름이 같은 레포가 둘 이상이면 위 폴더 이름까지 붙여 구분.
            let names = roots.map(\.lastPathComponent)
            for root in roots where items.count < 40_000 {
                let label = names.filter { $0 == root.lastPathComponent }.count > 1
                    ? root.deletingLastPathComponent().lastPathComponent + "/" + root.lastPathComponent : root.lastPathComponent
                if self.isRepo(root) {
                    for rel in self.runGit(root, ["ls-files", "-co", "--exclude-standard", "-z"]).1.split(separator: "\0").prefix(40_000 - items.count) {
                        items.append([root.appendingPathComponent(String(rel)).path, label + "/" + rel])
                    }
                } else if let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                    for case let url as URL in walker where items.count < 40_000 {
                        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                        let rel = url.path.dropFirst(root.path.count + 1)
                        items.append([url.path, label + "/" + rel])
                    }
                }
            }
            DispatchQueue.main.async { done(items) }
        }
    }

    /// 파일 안 글 찾기(대소문자 무시, 글자 그대로). 결과는 300개까지.
    func grep(key: String, query: String, roots: [URL]) {
        queue.async { [weak self] in
            guard let self else { return }
            var items: [[String: Any]] = []
            for root in roots where items.count < 300 && self.isRepo(root) {
                let out = self.runGit(root, ["grep", "-n", "-I", "-i", "-F", "--no-color", "--untracked", "-z", "-e", query], limit: 2_000_000).1
                for line in out.split(separator: "\n") where items.count < 300 {
                    // -z 면 "파일\0줄\0글"
                    let parts = line.split(separator: "\0", maxSplits: 2, omittingEmptySubsequences: false)
                    guard parts.count == 3, let number = Int(parts[1]) else { continue }
                    let rel = String(parts[0])
                    items.append(["p": root.appendingPathComponent(rel).path, "r": root.lastPathComponent + "/" + rel, "n": number,
                                  "t": String(parts[2].trimmingCharacters(in: .whitespaces).prefix(300))])
                }
            }
            DispatchQueue.main.async { self.send("found", ["k": key, "q": query, "items": items, "more": items.count >= 300]) }
        }
    }

    // MARK: 파일 안 바꾸기

    /// 찾은 글(대소문자 무시, 글자 그대로)이 든 파일과 곳 수. 작업 폴더 안 파일만.
    private func replaceTargets(_ query: String, roots: [URL]) -> [(URL, Int)] {
        var out: [(URL, Int)] = []
        var seen = Set<String>()
        for root in roots where pin(root) != nil {
            let listed = runGit(root, ["grep", "-l", "-I", "-i", "-F", "--untracked", "-z", "-e", query]).1
            let rootReal = Self.real(root.path) ?? root.path
            for rel in listed.split(separator: "\0").map(String.init) where !rel.isEmpty {
                let url = root.appendingPathComponent(rel)
                // 링크를 따라 작업 폴더 밖으로 나가는 파일은 바꾸지 않음.
                guard let real = Self.real(url.path), real.hasPrefix(rootReal + "/"), Self.kind(url.path) == .typeRegular,
                      seen.insert(real).inserted,
                      // 5MB 넘는 파일(로그 등)은 건너뜀.
                      ((try? FileManager.default.attributesOfItem(atPath: real))?[.size] as? Int ?? .max) <= 5_000_000,
                      let text = Self.readText(url)?.text else { continue }
                let count = text.lowercased().components(separatedBy: query.lowercased()).count - 1
                if count > 0 { out.append((url, count)) }
            }
        }
        return out
    }

    /// 바꿀 곳 세기(미리보기). done(파일 수, 곳 수).
    func replaceCount(query: String, roots: [URL], done: @escaping (Int, Int) -> Void) {
        gitQueue.async { [weak self] in
            let targets = self?.replaceTargets(query, roots: roots) ?? []
            DispatchQueue.main.async { done(targets.count, targets.reduce(0) { $0 + $1.1 }) }
        }
    }

    /// 모두 바꾸기. 대소문자 무시로 찾아 글자 그대로 바꿈. done(바꾼 파일 경로들).
    func replaceAll(query: String, with replacement: String, roots: [URL], done: @escaping ([String]) -> Void) {
        gitQueue.async { [weak self] in
            var changed: [String] = []
            for (url, _) in self?.replaceTargets(query, roots: roots) ?? [] {
                guard let (text, bom) = Self.readText(url) else { continue }
                let next = text.replacingOccurrences(of: query, with: replacement, options: [.caseInsensitive, .literal])
                guard next != text else { continue }
                // 읽을 때 있던 UTF-8 BOM 은 다시 붙임. 권한은 atomic 쓰기가 원래 파일 것을 이어받음.
                var data = Data(bom ? [0xEF, 0xBB, 0xBF] : [])
                data.append(Data(next.utf8))
                if (try? data.write(to: url, options: .atomic)) != nil { changed.append(url.path) }
            }
            DispatchQueue.main.async { done(changed) }
        }
    }

    /// UTF-8 글 읽기. 앞에 BOM 이 있었는지도 돌려줌(바꿀 때 다시 붙이려고).
    private static func readText(_ url: URL) -> (text: String, bom: Bool)? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let bom = data.starts(with: [0xEF, 0xBB, 0xBF])
        guard let text = String(data: bom ? data.dropFirst(3) : data, encoding: .utf8) else { return nil }
        return (text, bom)
    }

    // MARK: 파일 기록

    /// root 가 roots 중 하나와 같은 자리인지(링크 풀어 비교).
    private func within(_ root: URL, _ roots: [URL]) -> Bool {
        let real = Self.real(root.path) ?? root.path
        return roots.contains { Self.real($0.path) == real }
    }

    /// 파일이 든 레포 맨 위 폴더와 그 안의 상대 경로.
    private func repoPlace(_ path: String) -> (URL, String)? {
        let file = URL(fileURLWithPath: path)
        let folder = file.deletingLastPathComponent()
        let top = runGit(folder, ["rev-parse", "--show-toplevel"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !top.isEmpty, let realTop = Self.real(top), let realFile = Self.real(folder.path).map({ $0 + "/" + file.lastPathComponent }),
              realFile.hasPrefix(realTop + "/") else { return nil }
        return (URL(fileURLWithPath: top), String(realFile.dropFirst(realTop.count + 1)))
    }

    /// 파일의 지난 커밋(최근 40개). 이름을 바꾼 것도 따라감.
    func fileHistory(path: String, roots: [URL], done: @escaping ([[String: String]], String?) -> Void) {
        gitQueue.async { [weak self] in
            // 레포 설정의 프로그램(textconv 등)이 돌 수 있어 이 대화 작업 폴더나 내 레포 안 파일만.
            guard let self, let (root, rel) = self.repoPlace(path) else {
                DispatchQueue.main.async { done([], "git 레포 안의 파일이 아니에요") }
                return
            }
            guard self.within(root, roots) else {
                DispatchQueue.main.async { done([], "이 대화 작업 폴더나 내 레포의 파일만 기록을 볼 수 있어요") }
                return
            }
            let out = self.runGit(root, ["log", "--follow", "--format=%h%x09%s%x09%an%x09%cr", "-40", "--", rel])
            let items = out.1.split(separator: "\n").compactMap { line -> [String: String]? in
                let parts = line.split(separator: "\t", maxSplits: 3).map(String.init)
                return parts.count == 4 ? ["h": parts[0], "t": parts[1], "a": parts[2], "w": parts[3]] : nil
            }
            DispatchQueue.main.async { done(items, out.0 == 0 ? nil : String(out.2.prefix(300))) }
        }
    }

    /// 한 커밋에서 이 파일이 바뀐 점.
    func fileChange(path: String, hash: String, roots: [URL], done: @escaping (String) -> Void) {
        gitQueue.async { [weak self] in
            guard let self, hash.range(of: "^[0-9a-f]{4,40}$", options: .regularExpression) != nil,
                  let (root, rel) = self.repoPlace(path), self.within(root, roots) else { DispatchQueue.main.async { done("") }; return }
            let out = self.runGit(root, ["show", "--no-textconv", "--no-ext-diff", "--format=%h %s%n%an, %cr%n", hash, "--", rel], limit: 2_000_000)
            DispatchQueue.main.async { done(out.1) }
        }
    }

    // MARK: 덩어리 단위로 담기

    /// git diff 출력을 머리(파일 정보)와 덩어리(@@ 부터)로 나눔.
    static func splitHunks(_ diff: String) -> (head: String, hunks: [String]) {
        var head: [Substring] = []
        var hunks: [[Substring]] = []
        // \r\n 을 한 글자로 보지 않게 \n 기준으로 나눔(CRLF 파일의 덩어리가 합쳐지지 않게).
        for line in diff.components(separatedBy: "\n").map({ Substring($0) }) {
            if line.hasPrefix("@@") { hunks.append([line]) }
            else if hunks.isEmpty { head.append(line) }
            else { hunks[hunks.count - 1].append(line) }
        }
        // 맨 끝 빈 줄은 덩어리에 넣지 않음.
        if var last = hunks.popLast() {
            while last.last == "" { last.removeLast() }
            hunks.append(last)
        }
        return (head.joined(separator: "\n"), hunks.map { $0.joined(separator: "\n") })
    }

    /// 파일의 덩어리 목록. staged 면 담아 둔 것, 아니면 아직 안 담은 것. 작업 폴더 안 파일만.
    func hunks(path: String, staged: Bool, roots: [URL], done: @escaping ([String]) -> Void) {
        gitQueue.async { [weak self] in
            guard let self, let (root, rel) = self.repoPlace(path), roots.contains(where: { Self.real($0.path) == Self.real(root.path) }) else {
                DispatchQueue.main.async { done([]) }; return
            }
            let diff = self.runGit(root, Self.diffArguments + (staged ? ["--cached"] : []) + ["--", rel]).1
            let parts = Self.splitHunks(diff).hunks
            DispatchQueue.main.async { done(parts) }
        }
    }

    /// 덩어리용 diff 인자. 앞붙이(a/, b/)를 고정하고 textconv 를 꺼서 패치가 원본에 그대로 맞게 함.
    static let diffArguments = ["diff", "--no-color", "--no-ext-diff", "--no-textconv", "--src-prefix=a/", "--dst-prefix=b/", "-U3"]

    /// 덩어리 하나를 담거나(stage) 뺌(unstage). 커밋은 따로("담은 것만 커밋").
    func stageHunk(path: String, index: Int, expected: String, unstage: Bool, roots: [URL], done: @escaping (Bool, String) -> Void) {
        gitQueue.async { [weak self] in
            guard let self, let (root, rel) = self.repoPlace(path), roots.contains(where: { Self.real($0.path) == Self.real(root.path) }) else {
                DispatchQueue.main.async { done(false, "이 대화 작업 폴더의 파일이 아니에요") }; return
            }
            let diff = self.runGit(root, Self.diffArguments + (unstage ? ["--cached"] : []) + ["--", rel]).1
            let (head, parts) = Self.splitHunks(diff)
            // 화면에서 본 덩어리와 지금 덩어리가 같을 때만(그사이 파일이 바뀌면 다른 덩어리가 담기지 않게).
            guard parts.indices.contains(index), !head.isEmpty, parts[index] == expected else {
                DispatchQueue.main.async { done(false, "파일이 그사이 바뀌었어요. 다시 불러와 주세요") }; return
            }
            let patch = head + "\n" + parts[index] + "\n"
            let result = self.runGit(root, ["apply", "--cached"] + (unstage ? ["-R"] : []) + ["-"], input: Data(patch.utf8))
            DispatchQueue.main.async { done(result.0 == 0, String(result.2.prefix(400))) }
        }
    }

    /// 담아 둔 것만 커밋(add 없이). 커밋 훅 규칙은 commit 과 같음.
    func commitStaged(key: String, root: URL, message: String, roots: [URL]) {
        gitQueue.async { [weak self] in
            guard let self else { return }
            let hooks = self.runGit(root, ["rev-parse", "--git-path", "hooks"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
            let here = Self.real(root.path) ?? root.path, place = Self.real(hooks) ?? hooks
            let inside = !hooks.hasPrefix("/") || place == here || place.hasPrefix(here + "/")
            // 사람이 누른 커밋이라 훅을 켬. 단 훅 자리가 작업 폴더 안이면 끔(commit 과 같은 규칙).
            let result = self.runGit(root, (inside ? ["-c", "core.hooksPath=/dev/null"] : []) + ["commit", "-m", message], hooks: true)
            let text = (result.1 + result.2).trimmingCharacters(in: .whitespacesAndNewlines) + (inside ? "\n(작업 폴더 안의 훅은 돌리지 않았어요)" : "")
            DispatchQueue.main.async {
                self.send("gitDone", ["k": key, "ok": result.0 == 0, "t": String(text.suffix(4000))])
                self.status(key: key, roots: roots)
            }
        }
    }
}
