import Foundation
import Darwin

func checkNativeTaskStatus(_ check: (Bool, String) -> Void) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("retto-native-status-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    func write(_ id: String, _ status: String, time: Double = 100, pid: Int32 = 1,
               entrypoint: String = "claude-desktop", kind: String = "interactive", start: String = "fixture", fileName: String? = nil) {
        let value: [String: Any] = ["pid": pid, "sessionId": id, "status": status, "statusUpdatedAt": time,
            "kind": kind, "entrypoint": entrypoint, "pidDomain": "darwin", "procStart": start,
            "name": "never-log-title", "messagingSocketPath": "never-connect-socket"]
        try! JSONSerialization.data(withJSONObject: value).write(to: directory.appendingPathComponent("\(fileName ?? id).json"))
    }
    write("desktop", "waiting")
    write("vscode", "busy", entrypoint: "claude-vscode")
    write("idle", "idle")
    write("dead", "waiting", pid: 2)
    write("reused", "waiting", start: "wrong-start")
    write("worker", "waiting", kind: "subagent")
    write("unsupported", "new-status")
    write("future", "waiting", time: 100_000)
    let reader = ClaudeNativeStatusReader(directory: directory, processMatches: { $0 == 1 && $1 == "fixture" })
    reader.refresh(now: Date(timeIntervalSince1970: 1))
    check(reader.statuses.count == 3, "native reader rejects dead/reused PIDs, workers, future and unsupported records")
    check(reader.statuses["desktop"]?.state == .waiting, "Claude Desktop uses native waiting")
    check(reader.statuses["vscode"]?.state == .running, "VS Code uses native busy")
    // Orca 채팅은 entrypoint `orca` 로 남는다. 예전에는 모르는 값으로 건너뛰어 입력 대기를 놓쳤다.
    let orcaDirectory = directory.appendingPathComponent("orca")
    try! FileManager.default.createDirectory(at: orcaDirectory, withIntermediateDirectories: true)
    let orcaRecord: [String: Any] = ["pid": 1, "sessionId": "orca-chat", "status": "waiting", "statusUpdatedAt": 100,
        "kind": "interactive", "entrypoint": "orca", "pidDomain": "darwin", "procStart": "fixture"]
    try! JSONSerialization.data(withJSONObject: orcaRecord).write(to: orcaDirectory.appendingPathComponent("orca-chat.json"))
    let orcaReader = ClaudeNativeStatusReader(directory: orcaDirectory, processMatches: { $0 == 1 && $1 == "fixture" })
    orcaReader.refresh(now: Date(timeIntervalSince1970: 1))
    let orcaChat = try! JSONDecoder().decode(StatePayload.self,
        from: "{\"sessionId\":\"orca-chat\",\"state\":\"running\",\"source\":\"claude\",\"client\":\"orca\"}".data(using: .utf8)!)
    check(orcaReader.status(for: orcaChat)?.state == .waiting, "Orca chat uses native waiting")
    func payload(_ state: String, source: String = "claude", event: String = "PermissionRequest") -> StatePayload {
        let object: [String: Any] = ["sessionId": "desktop", "state": state, "source": source,
            "client": source == "codex" ? "codex" : "claude", "event": event, "updatedAtMs": 500, "attention": true]
        return try! JSONDecoder().decode(StatePayload.self, from: JSONSerialization.data(withJSONObject: object))
    }
    let busy = ClaudeNativeStatus(state: .running, changedAtMs: 100)
    check(displayState(state: .running, updatedAtMs: 100, seenAtMs: nil, transcriptModifiedAtMs: nil,
                       nowMs: 99_000_000, stateSource: "live") == .running,
          "confirmed native busy remains visible after ten minutes")
    check(displayState(state: .running, updatedAtMs: 100, seenAtMs: nil, transcriptModifiedAtMs: nil,
                       nowMs: 99_000_000) == .idle,
          "unconfirmed stale hooks still expire")
    check(applyClaudeNativeStatus(busy, to: payload("waiting")).petState == .running,
          "late Claude permission hook cannot override current native busy")
    let readPinned = payload("idle")
    let runningTask = payload("running", source: "codex")
    let taskPriority: (StatePayload) -> Int = { selectionPriority(state: $0.petState, isClosed: $0.isClosed, source: $0.source) }
    check(preferredPinnedSession(readPinned, attention: [], active: [runningTask], priority: taskPriority,
          needsAttention: { $0.needsAttention }).source == "codex", "read pinned notice yields to active task")
    check(preferredPinnedSession(readPinned, attention: [], priority: taskPriority,
          needsAttention: { $0.needsAttention }) == readPinned, "pin remains when no active task exists")
    check(preferredPinnedSession(readPinned, attention: [payload("waiting")], active: [runningTask], priority: taskPriority,
          needsAttention: { $0.needsAttention }).petState == .waiting, "input request still overrides active work")
    let idle = ClaudeNativeStatus(state: .idle, changedAtMs: 100)
    check(applyClaudeNativeStatus(idle, to: payload("waiting")).petState == .idle,
          "native idle clears stale Claude waiting")
    check(applyClaudeNativeStatus(reader.statuses["desktop"], to: payload("running")).petState == .waiting,
          "native Claude waiting is not cleared by unrelated tool activity")
    check(applyClaudeNativeStatus(nil, to: payload("waiting")).stateSource == "unavailable",
          "missing Claude native status is unknown instead of a blue hook fallback")
    check(applyClaudeNativeStatus(idle, to: payload("waving")).petState == .waving,
          "native idle preserves completed notification")
    check(applyClaudeNativeStatus(busy, to: payload("waving")).petState == .running,
          "native busy clears stale completion")
    check(applyClaudeNativeStatus(busy, to: payload("waiting", source: "codex")).petState == .waiting,
          "Claude native reader does not alter Codex")
    let completed = reconcileCodexTask(payload: payload("waiting", source: "codex"), indexTitle: nil,
        transcriptStatus: CodexTranscriptStatus(completedAtMs: 600, latestPromptAtMs: 400))
    let disconnectedCompletion = unavailableCodexTask(completed)
    check(disconnectedCompletion.state == .waving && disconnectedCompletion.needsAttention
        && disconnectedCompletion.source == .rollout,
          "unavailable live owner preserves transcript-confirmed unread completion")
    let failure = ReconciledCodexTask(state: .failed, observedAtMs: 600,
        needsAttention: true, title: nil, source: .hook)
    check(unavailableCodexTask(failure).state == .failed && unavailableCodexTask(failure).needsAttention,
          "transport loss preserves independently reported failure alerts")
    for state in [PetState.waiting, .running] {
        let uncertain = unavailableCodexTask(ReconciledCodexTask(state: state, observedAtMs: 500,
            needsAttention: true, title: nil, source: .hook))
        check(uncertain.state == .idle && !uncertain.needsAttention && uncertain.source == .unavailable,
              "unavailable live state does not preserve an unconfirmed \(state.rawValue) hook")
    }
    let working = ReconciledCodexTask(state: .running, observedAtMs: 500, needsAttention: false, title: nil, source: .hook)
    let active = unavailableCodexTask(working, transcriptModifiedAtMs: 100_000, nowMs: 100_000 + codexTranscriptActiveWindowMs)
    check(active.state == .running && !active.needsAttention,
          "unavailable live state keeps running while the rollout is still being written")
    check(unavailableCodexTask(working, transcriptModifiedAtMs: 100_000, nowMs: 100_001 + codexTranscriptActiveWindowMs).state == .idle,
          "unavailable live state drops running once the rollout stops")
    check(unavailableCodexTask(ReconciledCodexTask(state: .waiting, observedAtMs: 500, needsAttention: true, title: nil, source: .hook),
                               transcriptModifiedAtMs: 100_000, nowMs: 100_000).state == .idle,
          "a fresh rollout does not confirm an unconfirmed input request")
    write("desktop", "busy", time: 200)
    reader.refresh(now: Date(timeIntervalSince1970: 2))
    check(reader.statuses["desktop"]?.state == .running, "approval completion updates before the tool finishes")
    try! FileManager.default.removeItem(at: directory.appendingPathComponent("desktop.json"))
    reader.refresh(now: Date(timeIntervalSince1970: 3))
    check(reader.statuses["desktop"] == nil, "removed native records do not leave cached waiting")
    check(!ClaudeNativeStatusReader.sameProcess(getpid(), "invalid-process-start"), "real process check rejects a mismatched creation time")
    var own = proc_bsdinfo()
    _ = proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &own, Int32(MemoryLayout<proc_bsdinfo>.size))
    let startText = DateFormatter()
    startText.locale = Locale(identifier: "en_US_POSIX"); startText.dateFormat = "EEE MMM d HH:mm:ss yyyy"
    let started = Date(timeIntervalSince1970: Double(own.pbi_start_tvsec))
    for zone in [TimeZone.current, TimeZone(secondsFromGMT: 0)!] {
        startText.timeZone = zone
        let text = startText.string(from: started), late = startText.string(from: started.addingTimeInterval(5))
        // 두 번째는 기억해 둔 시각으로 답함.
        check((1...2).allSatisfy { _ in ClaudeNativeStatusReader.sameProcess(getpid(), text) && !ClaudeNativeStatusReader.sameProcess(getpid(), late) },
              "process start is matched in \(zone.identifier) with and without the remembered time")
    }
    let unknown = applyClaudeNativeStatus(nil, to: payload("waiting"))
    check(taskConnectionNotice(for: unknown, unreadablePaths: [], slackNotice: nil) != nil,
          "unconfirmed input state has an explicit connection notice")
    let log = directory.appendingPathComponent("diagnostic.json")
    let diagnostics = TaskStatusDiagnostics(url: log)
    let input = payload("waiting")
    diagnostics.record(input: input, output: unknown, live: nil)
    diagnostics.record(input: input, output: unknown, live: nil)
    diagnostics.flush()
    let records = try! JSONSerialization.jsonObject(with: Data(contentsOf: log)) as! [[String: Any]]
    check(records.count == 1 && records[0]["source"] as? String == "unavailable", "diagnostics record a transition once")
    let currentLog = directory.appendingPathComponent("status-current.json")
    let current = try! JSONSerialization.jsonObject(with: Data(contentsOf: currentLog)) as! [[String: Any]]
    check(current.count == 1 && current[0]["displayState"] as? String == "idle", "current state is inspectable independently of bounded transition history")
    check(Set(records[0].keys).isSubset(of: ["atMs", "sessionId", "client", "hookState", "displayState", "source", "requestIds", "requestMethods", "waitingFlags", "nativeTurnMessageId", "revision", "hookEvent", "turnId", "stateChangedAtMs", "nativeState"]),
          "diagnostic output contains only state metadata, never titles, prompts, arguments or sockets")
    write("vscode", "waiting", time: 250, entrypoint: "claude-vscode")
    reader.refresh(now: Date(timeIntervalSince1970: 1))
    check(reader.statuses["vscode"]?.state == .waiting, "wall clock rollback re-reads native state rather than retaining cached working or waiting")
    write("desktop", "waiting", time: 300, fileName: "shared-desktop")
    write("desktop", "busy", time: 400, entrypoint: "claude-vscode", fileName: "shared-vscode")
    reader.refresh(now: Date(timeIntervalSince1970: 4))
    check(reader.statuses["desktop"] == nil, "ambiguous clients do not produce a session-only native fallback")
    let desktopPayload = payload("running")
    let vscodePayload = try! JSONDecoder().decode(StatePayload.self, from: Data(#"{"sessionId":"desktop","state":"waiting","source":"claude","client":"vscode"}"#.utf8))
    check(reader.status(for: desktopPayload)?.state == .waiting, "Desktop uses its own native waiting when VS Code holds the same session")
    check(reader.status(for: vscodePayload)?.state == .running, "VS Code does not inherit Desktop waiting for the same session")
    check(applyClaudeNativeStatus(reader.status(for: desktopPayload), to: vscodePayload).stateSource == "unavailable", "a mismatched native client cannot turn another app's task blue")
    write("desktop", "idle", time: 500, fileName: "second-desktop")
    reader.refresh(now: Date(timeIntervalSince1970: 5))
    check(reader.status(for: desktopPayload) == nil, "conflicting live holders in one app are unconfirmed instead of chosen by timestamp")
    try! Data("{truncated".utf8).write(to: directory.appendingPathComponent("shared-vscode.json"))
    reader.refresh(now: Date(timeIntervalSince1970: 6))
    check(reader.status(for: vscodePayload) == nil && reader.statuses["idle"]?.state == .idle,
          "a malformed native record does not retain its old state or erase another healthy session")
    // 답은 끝났지만 뒤에서 도는 작업이 남은 세션.
    func finished(_ count: Int, state: String = "waving", closed: Bool = false) -> StatePayload {
        try! JSONDecoder().decode(StatePayload.self, from: Data(
            "{\"sessionId\":\"bg\",\"state\":\"\(state)\",\"source\":\"claude\",\"client\":\"orca\",\"attention\":true,\"closed\":\(closed),\"updatedAtMs\":1000,\"backgroundTaskCount\":\(count)}".utf8))
    }
    let minute = 60_000.0
    let keepsWorking = applyBackgroundWork(to: finished(1), processAlive: true, transcriptModifiedAtMs: nil, nowMs: 1000 + 20 * minute)
    check(keepsWorking.petState == .running && !keepsWorking.needsAttention, "a finished answer with background work is still working and raises no alert")
    check(displayState(state: keepsWorking.petState, updatedAtMs: keepsWorking.updatedAtMs, seenAtMs: nil, transcriptModifiedAtMs: nil,
                       nowMs: 1000 + 20 * minute, stateSource: keepsWorking.stateSource) == .running, "quiet background work stays green past the ten minute limit")
    check(applyBackgroundWork(to: finished(0), processAlive: true, transcriptModifiedAtMs: nil, nowMs: 2000).petState == .waving, "no background work means done")
    let quiet = applyBackgroundWork(to: finished(1), processAlive: true, transcriptModifiedAtMs: nil, nowMs: 1000 + 31 * minute)
    check(quiet.petState == .waving && quiet.needsAttention, "background work silent for thirty minutes is announced as done")
    check(displayState(state: quiet.petState, updatedAtMs: quiet.updatedAtMs, seenAtMs: 1000 + 5 * minute, transcriptModifiedAtMs: nil,
                       nowMs: 1000 + 31 * minute, stateSource: quiet.stateSource) == .waving, "looking at it while green does not hide the later done alert")
    check(displayState(state: quiet.petState, updatedAtMs: quiet.updatedAtMs, seenAtMs: 1000 + 31 * minute, transcriptModifiedAtMs: nil,
                       nowMs: 1000 + 32 * minute, stateSource: quiet.stateSource) == .idle, "the done alert is raised only once")
    check(applyBackgroundWork(to: finished(1), processAlive: true, transcriptModifiedAtMs: 1000 + 10 * minute, nowMs: 1000 + 31 * minute).petState == .running,
          "new transcript activity keeps it working")
    check(applyBackgroundWork(to: finished(1), processAlive: false, transcriptModifiedAtMs: nil, nowMs: 2000).petState == .waving, "background work ends with its app")
    check(applyBackgroundWork(to: finished(1), processAlive: nil, transcriptModifiedAtMs: nil, nowMs: 2000).petState == .running, "a Retto chat without native state still counts its work")
    check(applyBackgroundWork(to: finished(1, state: "failed"), processAlive: true, transcriptModifiedAtMs: nil, nowMs: 2000).petState == .failed
          && applyBackgroundWork(to: finished(1, state: "waiting"), processAlive: true, transcriptModifiedAtMs: nil, nowMs: 2000).petState == .waiting,
          "failures and questions are never hidden by background work")
    check(applyBackgroundWork(to: finished(1, closed: true), processAlive: true, transcriptModifiedAtMs: nil, nowMs: 2000).petState == .waving, "a closed session is not revived")

    // 앱에 든 훅으로 바꾸기: 응용 프로그램 폴더의 앱만, 이미 설치된 훅만.
    let hooks = FileManager.default.temporaryDirectory.appendingPathComponent("retto-hook-refresh-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: hooks) }
    let bundle = hooks.appendingPathComponent("Apps/Retto.app"), pet = hooks.appendingPathComponent("pet"), installedHook = pet.appendingPathComponent("hook.cjs")
    try? FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents/Resources/hook"), withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(at: pet, withIntermediateDirectories: true)
    try? Data("new".utf8).write(to: bundle.appendingPathComponent("Contents/Resources/hook/hook.cjs"))
    let folders = [hooks.appendingPathComponent("Apps").path]
    check(!ClaudeIntegration.refreshInstalledHook(bundleURL: bundle, petDirectory: pet, appFolders: folders) && !FileManager.default.fileExists(atPath: installedHook.path),
          "refresh never installs a hook the user removed")
    try? Data("old".utf8).write(to: installedHook)
    let installedAt = Date(timeIntervalSince1970: 1_700_000_000)
    try? FileManager.default.setAttributes([.modificationDate: installedAt], ofItemAtPath: installedHook.path)
    check(!ClaudeIntegration.refreshInstalledHook(bundleURL: bundle, petDirectory: pet, appFolders: ["/elsewhere"])
          && (try? String(contentsOf: installedHook, encoding: .utf8)) == "old", "a test build outside Applications leaves the hook alone")
    check(ClaudeIntegration.refreshInstalledHook(bundleURL: bundle, petDirectory: pet, appFolders: folders)
          && (try? String(contentsOf: installedHook, encoding: .utf8)) == "new", "an outdated hook is replaced by the bundled one")
    check((try? FileManager.default.attributesOfItem(atPath: installedHook.path)[.modificationDate] as? Date) == installedAt, "the install time is kept")
    check(!ClaudeIntegration.refreshInstalledHook(bundleURL: bundle, petDirectory: pet, appFolders: folders), "an up to date hook is not rewritten")

    diagnostics.retain([])
    diagnostics.flush()
    let emptyCurrent = try! JSONSerialization.jsonObject(with: Data(contentsOf: currentLog)) as! [[String: Any]]
    check(emptyCurrent.isEmpty, "closed or untracked tasks do not leave current diagnostic state behind")
    diagnostics.stop()
    try! FileManager.default.removeItem(at: log)
    try! FileManager.default.removeItem(at: currentLog)
    diagnostics.retain([input.id])
    diagnostics.record(input: input, output: unknown, live: nil)
    diagnostics.flush()
    check(!FileManager.default.fileExists(atPath: log.path) && !FileManager.default.fileExists(atPath: currentLog.path),
          "late callbacks after diagnostics stop cannot recreate removed state files")
}
