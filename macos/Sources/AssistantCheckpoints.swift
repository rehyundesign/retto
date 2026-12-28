import Foundation

// 되감을 때 파일도 그때로 되돌리기.
// 내 말을 보낼 때마다 이 대화 작업 폴더의 파일 모습을 git 개체로 찍어 둔다. 스테이징, 브랜치, 커밋은 건드리지 않는다.
// 찍은 것은 refs/retto/files/<대화 id 8자>/ 아래에 둬서 git 이 청소하지 않게 하고, 대화마다 최근 것만 남긴다.

/// 말 하나를 보낼 때의 작업 폴더들. line 은 기록 파일에서 그 말의 줄 번호.
struct AssistantCheckpoint: Codable, Equatable {
    struct Folder: Codable, Equatable { var root: String; var commit: String }
    var line: Int
    var at: Double
    var folders: [Folder]
}

extension AssistantStore {
    private func checkpointsURL(_ id: String) -> URL { root.appendingPathComponent("checkpoints").appendingPathComponent("\(id).json") }

    func checkpoints(_ id: String) -> [AssistantCheckpoint] {
        (try? JSONDecoder().decode([AssistantCheckpoint].self, from: Data(contentsOf: checkpointsURL(id)))) ?? []
    }

    func saveCheckpoints(_ id: String, _ list: [AssistantCheckpoint]) {
        let url = checkpointsURL(id)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(list).write(to: url, options: .atomic)
    }

    func dropCheckpoints(_ id: String) { try? FileManager.default.removeItem(at: checkpointsURL(id)) }
}

/// 대화마다 남길 개수.
let assistantCheckpointLimit = 40

extension AssistantToolbox {
    private static func checkpointRef(_ id: String, _ name: String) -> String { "refs/retto/files/\(id.prefix(8))/\(name)" }

    /// 지금 파일 모습(새 파일 포함, git 무시 목록 제외)을 커밋 개체 하나로 찍음. 실패하면 nil. git 큐에서 부름.
    private func capture(_ root: URL, id: String, name: String) -> String? {
        let place = runGit(root, ["rev-parse", "--git-path", "index"])
        guard place.0 == 0 else { return nil }
        let index = place.1.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = index.hasPrefix("/") ? URL(fileURLWithPath: index) : root.appendingPathComponent(index)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("retto-index-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: copy) }
        // 진짜 스테이징을 복사해서 씀. 파일 시각 기록이 남아 있어 큰 레포도 금방 끝남.
        try? FileManager.default.copyItem(at: source, to: copy)
        let own = ["GIT_INDEX_FILE": copy.path, "GIT_AUTHOR_NAME": "retto", "GIT_AUTHOR_EMAIL": "retto@localhost",
                   "GIT_COMMITTER_NAME": "retto", "GIT_COMMITTER_EMAIL": "retto@localhost"]
        if runGit(root, ["add", "-A"], extra: own).0 != 0 {
            // 커밋이 없는 안쪽 git 폴더("/" 로 끝남)는 담을 수 없고, 하나만 있어도 전체 담기가 실패함. 그것만 빼고 담음.
            let listed = runGit(root, ["ls-files", "-z", "-o", "--exclude-standard"], extra: own, limit: 64_000_000)
            let inner = Set(listed.1.split(separator: "\0").map(String.init).filter { $0.hasSuffix("/") }).prefix(200).map { ":(exclude,literal)" + $0.dropLast() }
            guard listed.0 == 0, !inner.isEmpty,
                  runGit(root, ["add", "-A", "--", "."] + inner, extra: own.merging(["GIT_LITERAL_PATHSPECS": "0"]) { _, new in new }).0 == 0 else { return nil }
        }
        let tree = runGit(root, ["write-tree"], extra: own)
        guard tree.0 == 0 else { return nil }
        let made = runGit(root, ["commit-tree", tree.1.trimmingCharacters(in: .whitespacesAndNewlines), "-m", "레토가 찍어 둔 파일 모습"], extra: own)
        let commit = made.1.trimmingCharacters(in: .whitespacesAndNewlines)
        guard made.0 == 0, !commit.isEmpty, runGit(root, ["update-ref", Self.checkpointRef(id, name), commit]).0 == 0 else { return nil }
        return commit
    }

    /// 이름이 많아도 되게 파일로 넘김.
    private func pathFile(_ names: [String]) -> URL? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("retto-paths-\(UUID().uuidString)")
        return (try? Data(names.joined(separator: "\0").utf8).write(to: file)) == nil ? nil : file
    }

    private func names(_ root: URL, in commit: String) -> Set<String> {
        Set(runGit(root, ["ls-tree", "-r", "-z", "--name-only", "--full-tree", commit], limit: 64_000_000).1.split(separator: "\0").map(String.init))
    }

    /// 말을 보내기 직전 모습을 찍음. 끝나면 main 에서 done(찍은 것). 못 찍어도 대화는 이어짐.
    func checkpoint(id: String, line: Int, roots: [URL], done: @escaping (AssistantCheckpoint) -> Void) {
        gitQueue.async { [weak self] in
            var folders: [AssistantCheckpoint.Folder] = []
            for (order, root) in roots.enumerated() {
                if let commit = self?.capture(root, id: id, name: "\(line)-\(order)") { folders.append(.init(root: root.path, commit: commit)) }
            }
            let point = AssistantCheckpoint(line: line, at: Date().timeIntervalSince1970, folders: folders)
            DispatchQueue.main.async { done(point) }
        }
    }

    /// 그때 모습의 커밋. 그때 작업 폴더가 아직 없었으면 작업 폴더를 처음 만든 커밋.
    private func target(_ root: URL, _ point: AssistantCheckpoint) -> String? {
        let commit: String
        if let saved = point.folders.first(where: { $0.root == root.path }) { commit = saved.commit } else {
            // 그때 폴더가 있었는데 못 찍은 것이면 되돌릴 곳을 모름. 폴더가 생긴 때와 비교해 가림.
            // 커밋 날짜가 아니라 기록된 때(HEAD@{초})를 봄. 오래된 커밋에서 시작한 폴더도 맞게 가림.
            let log = runGit(root, ["log", "-g", "--format=%H %gd", "--date=unix", "HEAD"]).1.split(separator: "\n")
            guard let first = log.last?.split(separator: " "), first.count == 2,
                  let born = Double(first[1].drop { $0 != "{" }.dropFirst().dropLast()), born >= point.at - 1 else { return nil }
            commit = String(first[0])
        }
        return runGit(root, ["rev-parse", "--verify", "--quiet", commit + "^{commit}"]).0 == 0 ? commit : nil
    }

    /// 두 모습에서 다른 파일. (쓸 파일, 지울 파일)
    /// 지금 그 자리에 찍히지 않은 것(git 무시 목록의 파일이나 그런 파일이 든 폴더)이 있으면 뺌. 덮으면 되살릴 길이 없음.
    private func changes(_ root: URL, from now: String, to then: String) -> (write: [String], remove: [String])? {
        let (code, out, _) = runGit(root, ["diff", "--no-renames", "--no-abbrev", "--raw", "-z", now, then], limit: 64_000_000)
        guard code == 0 else { return nil }
        let parts = out.split(separator: "\0").map(String.init)
        var write: [String] = [], remove: [String] = [], at = 0
        while at + 1 < parts.count {
            // ":옛모드 새모드 옛것 새것 종류" 다음에 이름이 옴. 안쪽에 든 다른 git 레포(160000)는 내용이 안 찍혀 되살릴 수 없으므로 건드리지 않음.
            let info = parts[at].dropFirst().split(separator: " ")
            if info.count == 5, !info.prefix(2).contains("160000") {
                if info[4] == "D" { remove.append(parts[at + 1]) } else { write.append(parts[at + 1]) }
            }
            at += 2
        }
        let known = names(root, in: now), going = Set(remove)
        return (write.filter { free(root, $0, known: known, going: going) }, remove)
    }

    /// 그 이름에 써도 찍히지 않은 것을 덮지 않는지.
    private func free(_ root: URL, _ rel: String, known: Set<String>, going: Set<String>) -> Bool {
        let fm = FileManager.default
        func kind(_ rel: String) -> FileAttributeType? { (try? fm.attributesOfItem(atPath: root.appendingPathComponent(rel).path))?[.type] as? FileAttributeType }
        // 위쪽 폴더 자리에 파일이 있으면 곧 지울 것이어야 함.
        var up = (rel as NSString).deletingLastPathComponent
        while !up.isEmpty {
            if let type = kind(up), type != .typeDirectory { return going.contains(up) }
            up = (up as NSString).deletingLastPathComponent
        }
        switch kind(rel) {
        case nil: return true
        case .typeDirectory?:
            // 폴더 안의 것이 모두 곧 지울 파일이어야 함.
            guard let walker = fm.enumerator(atPath: root.appendingPathComponent(rel).path) else { return false }
            for case let name as String in walker where walker.fileAttributes?[.type] as? FileAttributeType != .typeDirectory {
                if !going.contains(rel + "/" + name) { return false }
            }
            return true
        default:
            if known.contains(rel) { return true }
            // 이름의 대소문자만 바뀐 파일: 맥은 두 이름을 같은 파일로 봄. 곧 지울 바로 그 파일이면 써도 됨.
            func number(_ rel: String) -> Int? { (try? fm.attributesOfItem(atPath: root.appendingPathComponent(rel).path))?[.systemFileNumber] as? Int }
            let same = rel.lowercased(), mine = number(rel)
            return going.contains { $0.lowercased() == same && number($0) == mine }
        }
    }

    /// 되돌리면 바뀔 파일 이름. 되돌릴 수 없는 폴더가 있으면 known 이 false.
    func checkpointChanges(id: String, point: AssistantCheckpoint, roots: [URL], done: @escaping (_ files: [String], _ known: Bool) -> Void) {
        gitQueue.async { [weak self] in
            var files: [String] = [], known = true
            for (order, root) in roots.enumerated() {
                guard let self, let then = self.target(root, point), let now = self.capture(root, id: id, name: "look-\(order)"),
                      let diff = self.changes(root, from: now, to: then) else { known = false; continue }
                files += (diff.write + diff.remove).map { root.lastPathComponent + "/" + $0 }
            }
            DispatchQueue.main.async { done(files, known) }
        }
    }

    /// 파일을 그때 모습으로 되돌림. 커밋과 브랜치는 그대로 두고 파일 내용만 바꿈. 새로 생긴 파일은 휴지통으로 옮김.
    /// 되돌리기 직전 모습도 찍어서 넘김(되돌리기 취소용). 하나라도 실패하면 직전 모습으로 되살림.
    func restoreCheckpoint(id: String, point: AssistantCheckpoint, roots: [URL], undoName: String,
                           done: @escaping (_ undo: AssistantCheckpoint?, _ count: Int) -> Void) {
        gitQueue.async { [weak self] in
            guard let self else { return }
            var plan: [(root: URL, now: String, then: String, write: [String], remove: [String])] = []
            for (order, root) in roots.enumerated() {
                guard let then = self.target(root, point), let now = self.capture(root, id: id, name: "\(undoName)-\(order)"),
                      let diff = self.changes(root, from: now, to: then) else { DispatchQueue.main.async { done(nil, 0) }; return }
                plan.append((root, now, then, diff.write, diff.remove))
            }
            var finished = true
            for item in plan where finished {
                for rel in item.remove {
                    let url = item.root.appendingPathComponent(rel)
                    if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) == nil { finished = false; break }
                }
                if finished { finished = self.write(item.root, item.write, from: item.then) }
            }
            if !finished {
                for item in plan { _ = self.write(item.root, item.write + item.remove, from: item.now) }
                DispatchQueue.main.async { done(nil, 0) }
                return
            }
            let undo = AssistantCheckpoint(line: point.line, at: Date().timeIntervalSince1970,
                                           folders: plan.map { .init(root: $0.root.path, commit: $0.now) })
            DispatchQueue.main.async { done(undo, plan.reduce(0) { $0 + $1.write.count + $1.remove.count }) }
        }
    }

    /// 파일들을 그 커밋의 내용으로 씀(스테이징은 그대로). 그 커밋에 없는 이름은 뺌.
    private func write(_ root: URL, _ names: [String], from commit: String) -> Bool {
        guard !names.isEmpty else { return true }
        let there = self.names(root, in: commit)
        let list = names.filter(there.contains)
        guard !list.isEmpty else { return true }
        guard let file = pathFile(list) else { return false }
        defer { try? FileManager.default.removeItem(at: file) }
        return runGit(root, ["restore", "--source=" + commit, "--worktree", "--pathspec-from-file=" + file.path, "--pathspec-file-nul"]).0 == 0
    }

    /// 오래된 것과 지운 대화의 것을 지움. keep 은 남길 커밋.
    func pruneCheckpoints(id: String, roots: [URL], keep: Set<String>) {
        gitQueue.async { [weak self] in
            guard let self else { return }
            for root in roots {
                for line in self.runGit(root, ["for-each-ref", "--format=%(objectname) %(refname)", Self.checkpointRef(id, "")]).1.split(separator: "\n") {
                    let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
                    if parts.count == 2, !keep.contains(parts[0]) { _ = self.runGit(root, ["update-ref", "-d", parts[1], parts[0]]) }
                }
            }
        }
    }
}
