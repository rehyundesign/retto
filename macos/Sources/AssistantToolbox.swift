import AppKit
import Foundation

// 옆 보기 도구 탭의 일: 터미널(명령 실행), 변경(git 상태, 커밋, 되돌리기), 파일 찾기, 파일 안 글 찾기.
// 사람이 직접 하는 일이라 AI 용 문지기(git, gh 감싸개)는 거치지 않는다. 화면에는 send 로만 알린다.
// 어느 폴더에서 해도 되는지는 부르는 쪽(AssistantWindow)이 이 대화의 작업 폴더와 내 레포로 정해 넘긴다.

/// UTF-8 조각을 이어 붙여 글자 중간에서 끊긴 바이트는 다음 조각과 합침.
struct AssistantUTF8Stream {
    private var pending = Data()
    mutating func push(_ data: Data) -> String {
        pending.append(data)
        for cut in 0...min(3, pending.count) {
            let end = pending.count - cut
            if let text = String(data: pending.prefix(end), encoding: .utf8) {
                pending = Data(pending.suffix(cut))
                return text
            }
        }
        // 깨진 바이트는 대체 글자로 바꾸고 비움.
        return flush()
    }

    /// 남은 바이트를 모두 글자로(깨진 것은 대체 글자).
    mutating func flush() -> String {
        let text = String(decoding: pending, as: UTF8.self)
        pending = Data()
        return text
    }
}

final class AssistantToolbox {
    /// 화면에 보낼 함수 이름과 값. 늘 main 에서 부름.
    var send: (String, Any) -> Void = { _, _ in }
    private let git: URL?
    private let environment: [String: String]
    private let queue = DispatchQueue(label: "retto.toolbox", qos: .userInitiated, attributes: .concurrent)
    /// 상태, 커밋, 되돌리기는 한 줄로 세움(index.lock 이 겹치지 않게).
    private let gitQueue = DispatchQueue(label: "retto.toolbox.git", qos: .userInitiated)
    private var terms: [String: Process] = [:]
    /// 돌고 있는 명령의 입력 통로. 사람이 입력칸에서 보낸 줄을 넘김.
    private var inputs: [String: FileHandle] = [:]
    private var cwds: [String: String] = [:]
    /// 새 대화에서 시작한 명령이 대화 id 를 받은 뒤에도 그 id 로 알리도록 옛 열쇠를 새 열쇠로 이음.
    private var renamed: [String: String] = [:]
    /// 한 명령에서 화면으로 보내는 출력 한도. 넘으면 나머지는 버리고 알림.
    static let outputLimit = 4_000_000

    init(searchPath: String) {
        git = assistantExecutable("git", searchPath: searchPath)
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        env["PATH"] = searchPath
        env["PAGER"] = "cat"
        env["GIT_PAGER"] = "cat"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["TERM"] = "dumb"
        environment = env
        // 입력을 닫은 프로그램에 쓰면 앱이 꺼지지 않게 함(오류로만 받음).
        signal(SIGPIPE, SIG_IGN)
    }

    // MARK: 터미널

    func isRunning(_ key: String) -> Bool { terms[key]?.isRunning == true }

    private func current(_ key: String) -> String { renamed[key] ?? key }

    /// 새 대화가 id 를 받으면 그 대화의 터미널과 폴더 기억을 옮김.
    func rekey(from old: String, to new: String) {
        if let process = terms.removeValue(forKey: old) { terms[new] = process; renamed[old] = new }
        if let input = inputs.removeValue(forKey: old) { inputs[new] = input }
        if let folder = cwds.removeValue(forKey: old) { cwds[new] = folder }
    }

    /// 새 대화 화면을 새로 열 때 전에 쓰던 폴더 기억을 지움.
    func forget(_ key: String) { if !isRunning(key) { cwds[key] = nil } }
    func cwd(_ key: String, start: URL) -> String {
        if let saved = cwds[key], FileManager.default.fileExists(atPath: saved) { return saved }
        return start.path
    }

    /// 명령 한 줄을 로그인 셸로 실행. 입력은 받지 않음(대화형 프로그램은 안 됨). 끝나면 다음 폴더를 기억.
    func run(key: String, command: String, start: URL) {
        guard !isRunning(key) else { return }
        let folder = cwd(key, start: start)
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("retto-cwd-\(UUID().uuidString)")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", #"cd -- "$RETTO_START" 2>/dev/null; eval "$RETTO_CMD"; __retto_s=$?; pwd -P > "$RETTO_CWD_FILE" 2>/dev/null; exit $__retto_s"#]
        var env = environment
        env["RETTO_START"] = folder
        env["RETTO_CMD"] = command
        env["RETTO_CWD_FILE"] = marker.path
        process.environment = env
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        let input = Pipe()
        process.standardInput = input
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        var stream = AssistantUTF8Stream()
        var sent = 0
        var cut = false
        // 끝 알림은 출력을 끝까지(EOF) 읽고 프로세스도 끝난 뒤 한 번만 보냄. 둘 다 main 에서 바뀜.
        var drained = false
        var exited: (Int32, String?)?
        var ended = false
        weak let box = self
        func deliver(_ text: String) {
            guard let self = box, !cut, !text.isEmpty else { return }
            sent += text.utf8.count
            if sent > Self.outputLimit {
                cut = true
                self.send("termOut", ["k": self.current(key), "t": "\n(출력이 너무 길어 나머지는 생략했어요)\n"])
            } else {
                self.send("termOut", ["k": self.current(key), "t": text])
            }
        }
        func finish() {
            guard let self = box, !ended, let exit = exited else { return }
            ended = true
            // EOF 전에 끝을 알렸다면(뒤에 띄운 프로그램) 이후 출력도 계속 받음. 터미널 앱과 같은 동작.
            let now = self.current(key)
            if let next = exit.1, !next.isEmpty { self.cwds[now] = next }
            if self.terms[now] === process {
                self.terms[now] = nil
                if let handle = self.inputs.removeValue(forKey: now) { try? handle.close() }
            }
            if drained { self.renamed[key] = nil }
            self.send("termEnd", ["k": now, "code": Int(exit.0), "cwd": self.cwds[now] ?? folder])
        }
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            let text = data.isEmpty ? stream.flush() : stream.push(data)
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard self != nil else { return }
                deliver(text)
                if data.isEmpty { drained = true; if ended { self?.renamed[key] = nil } else { finish() } }
            }
        }
        process.terminationHandler = { [weak self] finished in
            let code = finished.terminationStatus
            let next = (try? String(contentsOf: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            try? FileManager.default.removeItem(at: marker)
            DispatchQueue.main.async {
                guard self != nil else { return }
                exited = (code, next)
                if drained { finish() }
            }
            // 뒤에 띄운 프로그램이 출력을 붙잡고 있으면 EOF 가 오지 않으니 1초 뒤에는 끝을 알림.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if self != nil { finish() } }
        }
        do {
            try process.run()
            terms[key] = process
            // 막히지 않게 씀. 명령이 입력을 읽지 않아 통로가 차면 기다리지 않고 알림.
            let fd = input.fileHandleForWriting.fileDescriptor
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
            inputs[key] = input.fileHandleForWriting
            send("termStart", ["k": key, "cwd": folder])
        } catch {
            send("termEnd", ["k": key, "code": -1, "cwd": folder, "err": "명령을 시작하지 못했어요"])
        }
    }

    /// 멈춤: 프로세스 묶음 전체(손자까지)에 Ctrl+C 를 보내고, 1.5초 뒤에도 돌면 끔.
    /// Process 는 자식을 새 프로세스 묶음으로 띄우고, 비대화형 zsh 는 묶음을 새로 만들지 않음.
    func stop(key: String) {
        guard let process = terms[key], process.isRunning else { return }
        let pid = process.processIdentifier
        kill(-pid, SIGINT)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard process.isRunning else { return }
            kill(-pid, SIGTERM)
        }
    }

    enum InputResult { case sent, closed, full }

    /// 돌고 있는 명령에 한 줄을 보냄(끝에 줄바꿈). 막히지 않음: 통로가 차 있으면 full.
    @discardableResult
    func write(key: String, line: String) -> InputResult {
        guard isRunning(key), let handle = inputs[key] else { return .closed }
        let bytes = Array((line + "\n").utf8)
        var done = 0
        while done < bytes.count {
            let n = bytes.withUnsafeBufferPointer { Darwin.write(handle.fileDescriptor, $0.baseAddress! + done, bytes.count - done) }
            if n > 0 { done += n; continue }
            if n < 0 && errno == EINTR { continue }
            return n < 0 && errno == EAGAIN ? .full : .closed
        }
        return .sent
    }

    /// 입력 끝(Ctrl+D). 입력을 끝까지 읽는 프로그램이 마무리하게 함.
    func endInput(key: String) {
        guard let handle = inputs.removeValue(forKey: key) else { return }
        try? handle.close()
    }

    func stopAll() { terms.keys.forEach { stop(key: $0) } }

    /// 앱을 끌 때: 기다리지 않고 묶음 전체를 바로 끔.
    func killAll() {
        for process in terms.values where process.isRunning { kill(-process.processIdentifier, SIGTERM) }
    }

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

    private func runGit(_ folder: URL, _ arguments: [String], limit: Int = 8_000_000) -> (Int32, String, String) {
        guard let fixed = pin(folder) else { return (1, "", Self.refused) }
        return runGitRaw(folder, ["-c", "core.fsmonitor=false"] + arguments, env: fixed, limit: limit)
    }

    private func runGitRaw(_ folder: URL, _ arguments: [String], env extra: [String: String], limit: Int = 8_000_000) -> (Int32, String, String) {
        guard let git else { return (127, "", "git 을 찾지 못했어요") }
        let process = Process()
        process.executableURL = git
        process.arguments = ["-C", folder.path] + arguments
        // 경로 인자를 글자 그대로 읽게 함. 없으면 "app/[id]" 가 "app/i" 까지 맞음.
        var env = environment.merging(extra) { _, new in new }
        env["GIT_LITERAL_PATHSPECS"] = "1"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        guard (try? process.run()) != nil else { return (1, "", "git 을 실행하지 못했어요") }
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
                let hooks = self.runGit(root, ["rev-parse", "--git-path", "hooks"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
                let here = Self.real(root.path) ?? root.path, place = Self.real(hooks) ?? hooks
                let inside = !hooks.hasPrefix("/") || place == here || place.hasPrefix(here + "/")
                if inside { hookNote = "\n(작업 폴더 안의 훅은 돌리지 않았어요)" }
                result = self.runGit(root, (inside ? ["-c", "core.hooksPath=/dev/null"] : []) + ["commit", "-m", message] + only)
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
}
