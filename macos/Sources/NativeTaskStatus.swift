import Foundation
import Darwin

/// 확인되지 않은 승인 훅은 사용자 입력을 요구한다는 근거로 사용하지 않는다.
func unconfirmedInputTask(_ task: ReconciledCodexTask) -> ReconciledCodexTask {
    guard task.state == .waiting else { return task }
    return ReconciledCodexTask(state: .idle, observedAtMs: task.observedAtMs,
        needsAttention: false, title: task.title, source: .unavailable)
}

/// Codex 앱 상태를 확인하지 못해도, 작업 기록이 이 시간 안에 쓰였으면 작업 중을 유지한다.
let codexTranscriptActiveWindowMs: Double = 2 * 60 * 1000

/// 연결 확인 실패는 독립적으로 확인된 완료·실패 알림을 취소하지 않는다.
///
/// 작업 중도 무조건 대기로 내리면, Codex 앱이 일하는 동안 상태 스트림 확인만 실패한 세션이 회색 대기로 보인다
/// (2026-11-23 기록: Codex 앱 세션 3개, 17번, 길게는 67분. 그동안 롤아웃은 몇 초 간격으로 계속 쓰였다).
/// 그래서 롤아웃이 최근 2분 안에 쓰였으면 작업 중을 유지한다. Codex 앱이 꺼져 롤아웃이 멈춘 턴은 지금처럼 내린다.
func unavailableCodexTask(_ task: ReconciledCodexTask, transcriptModifiedAtMs: Double? = nil,
                          nowMs: Double = Date().timeIntervalSince1970 * 1000) -> ReconciledCodexTask {
    guard task.state != .waving && task.state != .failed else { return task }
    if [.running, .review].contains(task.state), let modified = transcriptModifiedAtMs,
       nowMs - modified <= codexTranscriptActiveWindowMs {
        return ReconciledCodexTask(state: task.state, observedAtMs: task.observedAtMs,
            needsAttention: false, title: task.title, source: .rollout)
    }
    return ReconciledCodexTask(state: .idle, observedAtMs: task.observedAtMs,
        needsAttention: false, title: task.title, source: .unavailable)
}

struct ClaudeNativeStatus: Equatable {
    let state: PetState
    let changedAtMs: Double
    var client: String? = nil
}

private struct ClaudeNativeSessionKey: Hashable {
    let sessionID: String
    let client: String
}

private func normalizedClaudeClient(_ value: String?) -> String? {
    switch value {
    case "claude", "claude-desktop", "claude-desktop-3p", "local-agent": return "claude"
    case "vscode", "claude-vscode": return "vscode"
    case "cli": return "cli"
    // Orca 채팅도 `~/.claude/sessions` 에 busy·waiting·idle 을 남긴다. 예전에는 모르는 값으로 건너뛰어
    // Orca 세션의 입력 대기를 표시하지 못했다.
    case "orca": return "orca"
    default: return nil
    }
}

/// Claude Code가 Desktop·VS Code·터미널·Orca에서 직접 쓰는 세션 메타데이터만 읽는다.
/// 대화 본문이나 메시징 소켓에 접근하지 않는다.
final class ClaudeNativeStatusReader {
    private struct Record: Decodable {
        let pid: Int32
        let sessionId: String
        let status: String?
        let statusUpdatedAt: Double?
        let procStart: String?
        let kind: String?
        let entrypoint: String?
        let pidDomain: String?
    }
    private let directory: URL
    private let processMatches: (Int32, String) -> Bool
    private var lastRefresh = Date.distantPast
    private var timer: Timer?
    private var clientStatuses: [ClaudeNativeSessionKey: ClaudeNativeStatus] = [:]
    private var ambiguousLegacySessions: Set<String> = []
    /// 클라이언트 정보가 없는 이전 기록에는 모든 소유자가 같은 상태인 세션만 사용한다.
    var statuses: [String: ClaudeNativeStatus] {
        Dictionary(grouping: clientStatuses, by: { $0.key.sessionID }).filter {
            !ambiguousLegacySessions.contains($0.key)
        }.compactMapValues { rows in
            guard Set(rows.map { $0.value.state }).count == 1 else { return nil }
            return rows.map(\.value).max { $0.changedAtMs < $1.changedAtMs }
        }
    }

    func status(for payload: StatePayload) -> ClaudeNativeStatus? {
        if let raw = payload.effectiveClient, !raw.isEmpty {
            guard let client = normalizedClaudeClient(raw) else { return nil }
            return clientStatuses[ClaudeNativeSessionKey(sessionID: payload.navigationSessionId, client: client)]
        }
        return statuses[payload.navigationSessionId]
    }

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions"),
         processMatches: @escaping (Int32, String) -> Bool = ClaudeNativeStatusReader.sameProcess) {
        self.directory = directory
        self.processMatches = processMatches
    }

    func refresh(now: Date = Date()) {
        let elapsed = now.timeIntervalSince(lastRefresh)
        // 시스템 시각이 역행해도 이전 waiting을 그대로 보존하지 않는다.
        guard elapsed < 0 || elapsed >= 0.5 else { return }
        lastRefresh = now
        var candidates: [ClaudeNativeSessionKey: [ClaudeNativeStatus]] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            var info = stat()
            guard lstat(file.path, &info) == 0, info.st_uid == getuid(),
                  info.st_mode & S_IFMT == S_IFREG, info.st_size <= 64 * 1024,
                  let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  record.kind == "interactive", record.pidDomain == "darwin",
                  let start = record.procStart, processMatches(record.pid, start),
                  let changed = record.statusUpdatedAt, changed > 0,
                  changed <= now.timeIntervalSince1970 * 1000 + 5_000 else { continue }
            let state: PetState
            switch record.status {
            case "busy": state = .running
            case "waiting": state = .waiting
            case "idle": state = .idle
            default: continue
            }
            // 내부 작업자가 부모 채팅의 상태를 대신하지 않도록 대화형 세션만 사용한다.
            guard let client = normalizedClaudeClient(record.entrypoint) else { continue }
            let key = ClaudeNativeSessionKey(sessionID: record.sessionId, client: client)
            candidates[key, default: []].append(ClaudeNativeStatus(state: state, changedAtMs: changed, client: client))
        }
        ambiguousLegacySessions = Set(candidates.filter { Set($0.value.map(\.state)).count != 1 }.map { $0.key.sessionID })
        clientStatuses = candidates.compactMapValues { rows in
            guard Set(rows.map(\.state)).count == 1 else { return nil }
            return rows.max { $0.changedAtMs < $1.changedAtMs }
        }
    }

    func start(onChange: @escaping () -> Void) {
        timer?.invalidate()
        refresh()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let before = self.clientStatuses
            let beforeAmbiguity = self.ambiguousLegacySessions
            self.refresh()
            if before != self.clientStatuses || beforeAmbiguity != self.ambiguousLegacySessions { onChange() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    deinit { timer?.invalidate() }

    static func sameProcess(_ pid: Int32, _ expected: String) -> Bool {
        guard pid > 0 else { return false }
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size,
              info.pbi_uid == getuid() else { return false }
        return processStarts(expected).contains { abs($0 - Double(info.pbi_start_tvsec)) < 1 }
    }

    private static let startFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return formatter
    }()
    /// 같은 글자의 시작 시각은 다시 해석하지 않음. 0.5초마다 파일마다 DateFormatter 를 새로 만들어 이 확인의 대부분을 썼음(2026-12-28).
    /// 메인 스레드에서만 부름. 시간대가 바뀌면 다시 해석함.
    private static var startCache: [String: [Double]] = [:]
    private static func processStarts(_ text: String) -> [Double] {
        let key = TimeZone.current.identifier + "|" + String(TimeZone.current.secondsFromGMT()) + "|" + text
        if let known = startCache[key] { return known }
        // Claude의 프로세스 메타데이터는 실행 환경의 TZ를 사용한다.
        let starts = [TimeZone.current, TimeZone(secondsFromGMT: 0)!].compactMap { zone -> Double? in
            startFormatter.timeZone = zone
            return startFormatter.date(from: text)?.timeIntervalSince1970
        }
        if startCache.count >= 256 { startCache.removeAll() }
        startCache[key] = starts
        return starts
    }
}

func applyClaudeNativeStatus(_ native: ClaudeNativeStatus?, to payload: StatePayload) -> StatePayload {
    guard !payload.isClosed, payload.source != "slack", payload.source != "codex", payload.client != "codex" else { return payload }
    var result = payload
    let matchedNative = native.flatMap { status -> ClaudeNativeStatus? in
        if let client = status.client, let requested = payload.effectiveClient, !requested.isEmpty,
           normalizedClaudeClient(requested) != client { return nil }
        return status
    }
    guard let native = matchedNative else {
        if payload.petState == .waiting {
            result.state = PetState.idle.rawValue
            result.attention = false
            result.stateSource = TaskStateSource.unavailable.rawValue
        }
        return result
    }
    // idle은 완료 알림과 함께 존재한다. 새 작업·입력 대기가 시작되면 앱 상태가 우선한다.
    let state = native.state == .idle && [.waving, .failed].contains(payload.petState) ? payload.petState : native.state
    result.state = state.rawValue
    result.attention = needsInputStates.contains(state)
    result.updatedAtMs = state == .waving || state == .failed ? payload.updatedAtMs : native.changedAtMs
    result.stateSource = TaskStateSource.live.rawValue
    return result
}

/// 뒤에서 도는 작업이 이만큼 소식이 없으면 완료로 알림. 미리보기 서버처럼 끝나지 않는 작업 때문에 완료를 놓치지 않게 함.
let backgroundWorkQuietMs: Double = 30 * 60 * 1000

/// 답은 끝났지만 뒤에서 도는 작업이 남은 세션을 작업 중으로 봄. 작업이 끝나면 Claude 가 이어서 답하고, 그때 완료가 됨.
///
/// 예전에는 답이 끝난 것만 보고 완료로 알려서, 눌러 보면 아직 진행 중이었음(2026-12-28).
/// `processAlive` 가 false 면 앱이 꺼져 뒤 작업도 끝난 것이라 완료를 그대로 둠. 알 수 없으면 nil.
func applyBackgroundWork(to payload: StatePayload, processAlive: Bool?, transcriptModifiedAtMs: Double?,
                         nowMs: Double = Date().timeIntervalSince1970 * 1000) -> StatePayload {
    guard !payload.isClosed, payload.petState == .waving, (payload.backgroundTaskCount ?? 0) > 0,
          payload.source != "slack", processAlive != false else { return payload }
    var result = payload
    let announceAt = max(payload.updatedAtMs ?? 0, transcriptModifiedAtMs ?? 0) + backgroundWorkQuietMs
    guard nowMs < announceAt else {
        // 완료 시각을 알리는 때로 옮김. 답이 끝난 시각 그대로 두면, 초록일 때 한 번 눌러 본 것 때문에 읽음으로 가려짐.
        result.updatedAtMs = announceAt
        return result
    }
    result.state = PetState.running.rawValue
    result.attention = false
    result.stateSource = TaskStateSource.live.rawValue
    return result
}

/// 본문 없는 상태 전환 기록. 확인 시각·revision만 바뀌면 기록을 추가하지 않는다.
final class TaskStatusDiagnostics {
    private let url: URL
    private let currentURL: URL
    private let queue = DispatchQueue(label: "retto.status-diagnostics", qos: .utility)
    private var keys: [String: String] = [:]
    private var records: [[String: Any]] = []
    private var currentRecords: [String: [String: Any]] = [:]
    private var trackedIDs: Set<String>?
    private var stopped = false
    init(url: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/retto-pet/status-transitions.json")) {
        self.url = url
        currentURL = url.deletingLastPathComponent().appendingPathComponent("status-current.json")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.intValue <= 512 * 1024,
           let data = try? Data(contentsOf: url),
           let previous = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            records = Array(previous.suffix(256))
        }
    }
    func retain(_ ids: Set<String>) {
        guard !stopped else { return }
        trackedIDs = ids
        keys = keys.filter { ids.contains($0.key) }
        let count = currentRecords.count
        currentRecords = currentRecords.filter { ids.contains($0.key) }
        if currentRecords.count != count { persist() }
    }
    func record(input: StatePayload, output: StatePayload, live: CodexLiveStatus?, nativeState: PetState? = nil) {
        guard !stopped else { return }
        if let trackedIDs, !trackedIDs.contains(input.id) { return }
        let ids = live?.requestIDs ?? []
        let key = [input.turnId ?? "", live?.turnStartMessageID ?? "", input.state, output.state,
            output.stateSource ?? "hook", ids.joined(separator: ","), (live?.waitingFlags ?? []).joined(separator: ",")].joined(separator: "|")
        guard keys[input.id] != key else { return }
        keys[input.id] = key
        if keys.count > 1024 { keys = [input.id: key] }
        var item: [String: Any] = ["atMs": Date().timeIntervalSince1970 * 1000,
            "sessionId": input.navigationSessionId, "client": input.client ?? input.source ?? "",
            "hookState": input.state, "displayState": output.state,
            "source": output.stateSource ?? "hook", "requestIds": ids]
        if let revision = live?.revision { item["revision"] = revision }
        if let live {
            item["requestMethods"] = live.requestMethods
            item["waitingFlags"] = live.waitingFlags
            if let turn = live.turnStartMessageID { item["nativeTurnMessageId"] = turn }
        }
        if let event = input.event { item["hookEvent"] = event }
        if let turn = input.turnId { item["turnId"] = turn }
        if let updated = output.updatedAtMs { item["stateChangedAtMs"] = updated }
        if let native = live?.state ?? nativeState { item["nativeState"] = native.rawValue }
        records.append(item)
        currentRecords[input.id] = item
        records = Array(records.suffix(256))
        persist()
    }
    /// Bounded metadata only: no Slack text, credentials, headers or API bodies.
    func recordSlack(_ snapshot: [String: Any]) {
        guard !stopped,
              let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]) else { return }
        let target = url.deletingLastPathComponent().appendingPathComponent("slack-current.json")
        queue.async {
            try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: target, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        }
    }
    private func persist() {
        let snapshots = [(url, records), (currentURL, Array(currentRecords.values))]
        queue.async {
            for (url, snapshot) in snapshots {
                guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]) else { continue }
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        }
    }
    func flush() { queue.sync {} }
    func stop() {
        stopped = true
        flush()
    }
}
