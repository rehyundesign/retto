// Orca 에서 띄운 세션을 알아보고, 누르면 Orca 의 그 탭으로 데려간다.
//
// Orca 는 Claude Code·Codex 를 자기 채팅 탭이나 터미널 탭 안에서 띄운다. 레토는 예전부터 그 소식을
// 받고 있었지만 어디서 왔는지 몰라서, Claude 채팅은 Claude 앱으로, Codex 채팅은 Codex 앱으로 보냈다.
//
// 어떻게 알아보나
//   Claude 채팅  훅이 `CLAUDE_CODE_ENTRYPOINT=orca` 와 `ORCA_AGENT_SESSION_ID` 를 받아 적는다.
//   터미널 탭    훅이 `ORCA_TERMINAL_HANDLE` 을 받아 적는다.
//   Codex 채팅   Orca 는 자기가 띄운 Codex 의 `~/.codex/hooks.json` 훅을 끈다(`-c hooks.state=…`).
//                그래서 롤아웃 첫 줄(session_meta)의 `originator: "orca_desktop"` 으로 판정한다.
//
// 어떻게 데려가나
//   `orca://` 링크는 페어링·플러그인용뿐이고, `orca` CLI 에도 채팅 탭을 고르는 명령이 없다.
//   CLI 가 쓰는 런타임 클라이언트로 Orca 에 직접 요청한다 — 탭 목록(`session.tabs.listAll`)에서
//   그 채팅을 찾고, 워크스페이스를 연 뒤(`worktree.activate`) 탭을 고른다(`session.tabs.activate`).
//   터미널 탭과 워크스페이스는 공개 CLI(`terminal switch`·`worktree activate`)를 쓴다.
//   Orca 내부 모듈이라 업데이트로 바뀔 수 있다. 실패하면 워크스페이스까지만 열고, 그것도 안 되면
//   Orca 를 앞으로 가져오는 것으로 끝낸다.

import AppKit
import Foundation
import SQLite3

let orcaBundleIdentifier = "com.stablyai.orca"
/// Orca 의 기본 사용자 데이터 폴더. 세션 기록 DB 가 여기 있다.
let orcaUserDataURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/orca")

/// Orca 세션 기록 DB. 1.4.269(2026-11-21 설치 확인)부터 `agent-session-domain.db` 에 쓴다.
/// 예전 `agent-session-journal.db` 의 기록 124개도 새 DB 에 모두 옮겨져 있다(2026-11-24 확인).
/// 새 세션(ID 가 UUID)은 새 DB 에만 있다. 새 DB 가 없는 예전 Orca 만 예전 DB 를 읽는다.
func orcaSessionDatabaseURL(userData: URL = orcaUserDataURL) -> URL {
    let domain = userData.appendingPathComponent("agent-session-domain.db")
    if FileManager.default.fileExists(atPath: domain.path) { return domain }
    return userData.appendingPathComponent("agent-session-journal.db")
}

/// Orca 세션 기록에서 Codex 채팅을 고르는 SQL 조건. 예전 ID 는 `codex_…`, 1.4.269 부터는 UUID 라
/// ID 만으로는 못 고른다. 기록 최상위의 provider 로도 고른다. 핸들 안의 provider 까지 보면 Codex 를 이어 붙인
/// Claude 기록이 섞인다. 깨진 JSON 한 줄이 조회 전체를 멈추지 않게 json_valid 로 먼저 거른다.
/// Orca 스크립트(orcaChatStatusScript)에도 같은 조건을 글자 그대로 쓴다.
let orcaCodexRecordFilter = "session_id LIKE 'codex%' OR (CASE WHEN json_valid(record_json) THEN json_extract(record_json, '$.provider') END) = 'codex'"

/// Orca 런타임 클라이언트 모듈. 1.4.269 에서 `out/cli/runtime-client.js` 가 `out/cli/runtime/client.js` 로 옮겨졌다.
/// 둘 다 없으면 nil. 경고 없이 넘어가면 탭 이동과 대기 확인이 함께 멈추므로 navigator.log 에 남긴다.
func orcaRuntimeClientPath(appURL: URL) -> String? {
    let unpacked = appURL.appendingPathComponent("Contents/Resources/app.asar.unpacked/out/cli")
    for relative in ["runtime/client.js", "runtime-client.js"] {
        let path = unpacked.appendingPathComponent(relative).path
        if FileManager.default.fileExists(atPath: path) { return path }
    }
    ClaudeAppNavigator.log("Orca 런타임 클라이언트 없음: \(unpacked.path)")
    return nil
}

/// Codex 롤아웃 첫 줄이 Orca 채팅이 띄운 스레드의 것인가.
func codexSessionMetaIsFromOrca(_ firstLine: String) -> Bool {
    guard let data = firstLine.data(using: .utf8),
          let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let payload = record["payload"] as? [String: Any] else { return false }
    return payload["originator"] as? String == "orca_desktop"
}

/// 롤아웃 경로마다 한 번만 첫 줄을 읽는다. originator 는 스레드가 생길 때 정해지고 바뀌지 않는다.
final class OrcaCodexOriginReader {
    private var cache: [String: Bool] = [:]

    func isFromOrca(transcriptPath path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        if let cached = cache[path] { return cached }
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        // session_meta 첫 줄에는 기본 지시문이 함께 들어가 16KB 를 넘는다. 롤아웃 탐색과 같은 범위를 읽는다.
        guard let data = try? handle.read(upToCount: 512 * 1024),
              let text = String(data: data, encoding: .utf8),
              let firstLine = text.split(separator: "\n", maxSplits: 1).first else { return false }
        let result = codexSessionMetaIsFromOrca(String(firstLine))
        if cache.count >= 1024 { cache.removeAll(keepingCapacity: true) }
        cache[path] = result
        return result
    }
}

/// Orca 에 무엇을 열어 달라고 할지.
struct OrcaOpenRequest: Equatable {
    /// Orca 채팅 세션 ID(`claude_…`·`codex_…`). 탭 ID 는 `agent-session:` 을 앞에 붙인 값이다.
    var sessionId: String?
    var terminalHandle: String?
    /// 세션의 작업 폴더. 채팅 ID 를 모를 때(훅 없는 Codex) 그 워크스페이스의 채팅 탭을 찾는 데 쓴다.
    var workspacePath: String?
    /// `claude` · `codex`. 한 워크스페이스에 두 종류 채팅이 있으면 맞는 쪽만 고른다.
    var agent: String
    /// 훅 없는 Orca Codex 채팅의 스레드 ID. 채팅 ID 를 모를 때 Orca 세션 기록으로 그 탭을 찾는다.
    var codexThreadId: String? = nil
}

func orcaOpenRequest(for payload: StatePayload) -> OrcaOpenRequest? {
    guard payload.isOrca, payload.source != "slack" else { return nil }
    func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
    return OrcaOpenRequest(
        sessionId: nonEmpty(payload.orcaSessionId),
        terminalHandle: nonEmpty(payload.orcaTerminalHandle),
        workspacePath: nonEmpty(payload.cwd),
        agent: payload.source == "codex" || payload.client == "codex" ? "codex" : "claude",
        codexThreadId: payload.orcaHosted == true ? nonEmpty(payload.navigationSessionId) : nil
    )
}

enum OrcaOpenOutcome: String {
    case chat
    case terminal
    case workspace
    /// Orca 를 앞으로 가져오기만 했다.
    case app
    case unavailable
}

/// Orca 의 Electron 을 node 로 띄워 돌리는 짧은 스크립트. 요청은 환경변수 `RETTO_ORCA_REQUEST` 로 받고,
/// 결과를 JSON 한 줄(`{"opened":"chat"}` 등)로 출력한다. 화면을 바꾸는 요청만 보내고 대화 내용은 읽지 않는다.
let orcaRevealScript = #"""
const request = JSON.parse(process.env.RETTO_ORCA_REQUEST || '{}');
const print = (value) => process.stdout.write(JSON.stringify(value) + '\n');
const pathOf = (worktree) => String(worktree || '').split('::').slice(1).join('::');
const trim = (path) => { const value = String(path || ''); return value.length > 1 && value.endsWith('/') ? value.slice(0, -1) : value; };
// 세션 폴더를 담은 워크스페이스들. 깊은 것부터. 세션이 워크스페이스의 하위 폴더에서 시작했어도 찾는다.
// 열기가 실패하면 다음 후보로 넘어간다.
const workspacesFor = (snapshots, path) => {
  const target = trim(path);
  if (!target) return [];
  return snapshots
    .map((snapshot) => ({ snapshot, root: trim(pathOf(snapshot.worktree)) }))
    .filter(({ root }) => root && (target === root || target.startsWith(root === '/' ? '/' : root + '/')))
    .sort((a, b) => b.root.length - a.root.length)
    .map(({ snapshot }) => snapshot);
};
(async () => {
  const { RuntimeClient } = require(request.clientPath);
  const client = new RuntimeClient(undefined, undefined, null, null);
  const call = async (method, params) => {
    const response = await client.call(method, params);
    if (!response || response.ok === false) throw new Error(method);
    return response.result;
  };
  const snapshots = ((await call('session.tabs.listAll', {})) || {}).snapshots || [];
  // 탭 목록에는 지운 워크트리도 남는다(2026-12-21, Orca 1.4.311 에서 23개 중 8개). 폴더가 디스크에 있는 것만
  // 워크스페이스 후보로 쓴다. 워크트리 목록(worktree.list)으로 거르면 폴더만 연 워크스페이스가 빠질 수 있다.
  const exists = (snapshot) => { try { return require('node:fs').existsSync(pathOf(snapshot.worktree)); } catch { return true; } };
  const chats = [];
  for (const snapshot of snapshots) {
    for (const tab of snapshot.tabs || []) {
      if (tab.type === 'agent-session' && tab.sessionId) {
        chats.push({ worktree: snapshot.worktree, tabId: tab.id, sessionId: tab.sessionId, agent: tab.agent });
      }
    }
  }
  let chat = request.sessionId ? chats.find((item) => item.sessionId === request.sessionId) : undefined;
  if (!chat && !request.sessionId && request.codexThreadId && request.journalPath) {
    // 훅 없는 Codex 채팅. Orca 세션 기록에서 그 스레드를 마지막으로 연 채팅을 찾는다. 못 찾으면 아래 방법으로 간다.
    try {
      const { DatabaseSync } = require('node:sqlite');
      const db = new DatabaseSync(request.journalPath, { readOnly: true });
      try {
        const query = db.prepare('SELECT record_json FROM agent_session_records WHERE session_id = ?');
        const owners = chats.filter((item) => item.agent === 'codex').filter((item) => {
          try {
            const row = query.get(item.sessionId);
            const chain = (row && JSON.parse(row.record_json) || {}).providerHandleChain || [];
            const handle = [...chain].reverse().map((link) => link && link.handle)
              .find((value) => value && value.provider === 'codex' && value.threadId);
            return handle && handle.threadId === request.codexThreadId;
          } catch { return false; }
        });
        if (owners.length === 1) chat = owners[0];
      } finally {
        db.close();
      }
    } catch {}
  }
  const homes = workspacesFor(snapshots.filter(exists), request.workspacePath);
  // ID 없는 채팅은 폴더가 정확히 같은 워크스페이스에서만 고른다. 상위 워크스페이스의 다른 채팅으로 가지 않게.
  if (!chat && !request.sessionId && homes.length && trim(pathOf(homes[0].worktree)) === trim(request.workspacePath)) {
    const candidates = chats.filter((item) => item.worktree === homes[0].worktree
      && (!request.agent || item.agent === request.agent));
    // 같은 워크스페이스에 같은 종류 채팅이 여럿이면 어느 것인지 모른다. 워크스페이스까지만 연다.
    if (candidates.length === 1) chat = candidates[0];
  }
  if (!chat) {
    // 탭을 닫았거나 못 찾은 세션. 세션 폴더를 담은 워크스페이스까지만 연다.
    for (const home of homes) {
      try {
        await call('worktree.activate', { worktree: 'id:' + home.worktree, navigation: 'host' });
        return print({ opened: 'workspace' });
      } catch {}
    }
    return print({ opened: 'none' });
  }
  const worktree = 'id:' + chat.worktree;
  await call('worktree.activate', { worktree, navigation: 'host' });
  await call('session.tabs.activate', { worktree, tabId: chat.tabId, navigation: 'host', intent: 'user' });
  print({ opened: 'chat' });
})().catch((error) => {
  print({ opened: 'error', message: String((error && error.message) || error).slice(0, 200) });
  process.exitCode = 1;
}).finally(() => setTimeout(() => process.exit(), 20));
"""#

final class OrcaNavigator {
    private let queue = DispatchQueue(label: "retto.orca-navigator", qos: .userInitiated)

    var appURL: URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: orcaBundleIdentifier) { return url }
        let fallback = URL(fileURLWithPath: OpenApp.orca.fallbackPath)
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    /// Orca 를 앞으로 가져오고 그 세션의 탭을 고른다. completion 은 메인 스레드에서 부른다.
    func open(_ request: OrcaOpenRequest, completion: @escaping (OrcaOpenOutcome) -> Void) {
        guard let appURL else {
            completion(.unavailable)
            return
        }
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: orcaBundleIdentifier).isEmpty
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
            guard let self else { return }
            if error != nil {
                DispatchQueue.main.async { completion(.unavailable) }
                return
            }
            // 막 켠 Orca 는 런타임이 뜰 때까지 요청을 받지 못한다.
            self.queue.asyncAfter(deadline: .now() + (wasRunning ? 0 : 4)) {
                let outcome = self.navigate(request, appURL: appURL)
                DispatchQueue.main.async { completion(outcome) }
            }
        }
    }

    private func navigate(_ request: OrcaOpenRequest, appURL: URL) -> OrcaOpenOutcome {
        let resources = appURL.appendingPathComponent("Contents/Resources")
        let cli = resources.appendingPathComponent("bin/orca")
        if let handle = request.terminalHandle,
           run(cli, ["terminal", "switch", "--terminal", handle, "--json"]) != nil {
            return .terminal
        }
        if request.sessionId != nil || request.workspacePath != nil || request.codexThreadId != nil,
           let clientPath = orcaRuntimeClientPath(appURL: appURL) {
            var body: [String: String] = ["clientPath": clientPath, "agent": request.agent]
            if let sessionId = request.sessionId { body["sessionId"] = sessionId }
            if let thread = request.codexThreadId {
                body["codexThreadId"] = thread
                body["journalPath"] = orcaSessionDatabaseURL().path
            }
            if let path = request.workspacePath { body["workspacePath"] = path }
            if let json = try? JSONSerialization.data(withJSONObject: body),
               let encoded = String(data: json, encoding: .utf8),
               let output = run(appURL.appendingPathComponent("Contents/MacOS/Orca"), ["-e", orcaRevealScript],
                                extraEnvironment: ["ELECTRON_RUN_AS_NODE": "1", "RETTO_ORCA_REQUEST": encoded]),
               let opened = orcaRevealOutcome(output) {
                return opened
            }
        }
        // 내부 요청이 안 되면 공개 CLI 로 워크스페이스까지만 연다.
        if let path = request.workspacePath,
           run(cli, ["worktree", "activate", "--worktree", "path:\(path)", "--json"]) != nil {
            return .workspace
        }
        return .app
    }

    private func run(_ executable: URL, _ arguments: [String], extraEnvironment: [String: String] = [:]) -> String? {
        runOrcaProcess(executable, arguments, extraEnvironment: extraEnvironment)
    }
}

/// 끝나면 표준 출력을, 실패하거나 제한 시간 안에 끝나지 않으면 nil 을 돌려준다.
func runOrcaProcess(_ executable: URL, _ arguments: [String], extraEnvironment: [String: String] = [:],
                    timeout: TimeInterval = 8) -> String? {
    guard FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    // 레토를 Orca 터미널에서 켰더라도 원격 Orca 나 다른 프로필로 가지 않게 Orca 변수는 넘기지 않는다.
    var environment = ProcessInfo.processInfo.environment.filter {
        !$0.key.hasPrefix("ORCA_") && $0.key != "NODE_OPTIONS" && $0.key != "ELECTRON_RUN_AS_NODE"
    }
    if environment["PATH"] == nil { environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
    for (key, value) in extraEnvironment { environment[key] = value }
    process.environment = environment
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    do { try process.run() } catch { return nil }
    // 출력이 파이프 버퍼를 넘어도 막히지 않게 끝날 때까지 읽는다.
    var data = Data()
    let reader = DispatchQueue(label: "retto.orca-process.read")
    reader.async { data = output.fileHandleForReading.readDataToEndOfFile() }
    if finished.wait(timeout: .now() + timeout) == .timedOut {
        process.terminate()
        return nil
    }
    reader.sync {}
    guard process.terminationStatus == 0 else { return nil }
    return String(data: data, encoding: .utf8) ?? ""
}

/// 스크립트가 마지막 줄에 출력한 결과를 읽는다. 아무것도 못 열었으면 nil.
func orcaRevealOutcome(_ output: String) -> OrcaOpenOutcome? {
    guard let line = output.split(separator: "\n").last,
          let data = line.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    switch object["opened"] as? String {
    case "chat": return .chat
    case "workspace": return .workspace
    default: return nil
    }
}

// MARK: - Orca 의 Codex 채팅이 내 답을 기다리는지
//
// Orca 는 자기가 띄운 Codex 의 훅을 끄므로 레토 훅으로는 승인·질문 대기를 알 수 없다. 롤아웃에도
// 승인 요청은 남지 않는다(도구 호출만 남고 결과가 안 붙은 채로 멈춰 있어 오래 걸리는 명령과 구분이 안 된다).
// 대신 Orca 가 그 채팅 탭에 붙여 두는 상태(`session.tabs.listAll` 의 `chatStatus`)를 읽는다.
// Orca 1.4.257 은 승인·질문이 걸려 있거나 턴이 사용자 답을 기다리며 끝나면 `blocked` 를,
// 터미널 훅 경로에서는 `waiting` 을 쓴다. 실패는 `done` + `outcome: failure` 라 `blocked` 와 겹치지 않는다
// (2026-11-13 실측: 「ask」 권한 채팅에서 권한 상승 명령을 시키자 `working` → `blocked`).
//
// 탭에는 Codex 스레드 ID 가 없어서, Orca 세션 기록(`orcaSessionDatabaseURL` 의 `providerHandleChain`)을
// 읽기 전용으로 열어 Orca 세션 ID 와 잇는다. 이을 수 없는 채팅은 추측하지 않고 버린다 — 다른 스레드를
// 파랗게 칠하는 것보다 대기를 놓치는 편이 낫다. 탭 상태를 읽기 전후의 스레드가 다르면 그 조회는 버린다.
// 기록을 쓰거나 응답을 보내지 않는다.

/// Orca 채팅 탭 하나의 상태. `threadId` 는 Codex 스레드(= 롤아웃 파일 이름의 UUID)다.
struct OrcaChatStatus: Equatable {
    let orcaSessionId: String
    let threadId: String
    /// Orca 가 이 채팅을 내 답을 기다리는 상태로 표시했나.
    let needsInput: Bool
    /// 지금 상태가 시작된 시각(ms).
    let sinceMs: Double
    /// 마지막 턴이 실패로 끝났나(`done` + `outcome: failure`). 롤아웃에는 실패 표시가 없다.
    var failed: Bool = false
    /// 마지막 턴을 사용자가 멈췄나(`done` + `outcome: cancellation`). 롤아웃만으로는 끝난 줄 모른다.
    var cancelled: Bool = false
}

let orcaChatStatusScript = #"""
const request = JSON.parse(process.env.RETTO_ORCA_REQUEST || '{}');
const print = (value) => process.stdout.write(JSON.stringify(value) + '\n');
(async () => {
  const runtime = require(request.clientPath);
  const client = new runtime.RuntimeClient(undefined, undefined, null, null);
  // Orca 세션 ID → 마지막 Codex 스레드 ID. 기록 하나가 깨져도 나머지는 읽는다.
  const readThreads = () => {
    const { DatabaseSync } = require('node:sqlite');
    const db = new DatabaseSync(request.databasePath, { readOnly: true });
    const threads = {};
    try {
      for (const row of db.prepare(`SELECT session_id, record_json FROM agent_session_records WHERE session_id LIKE 'codex%' OR (CASE WHEN json_valid(record_json) THEN json_extract(record_json, '$.provider') END) = 'codex'`).all()) {
        try {
          const chain = (JSON.parse(row.record_json) || {}).providerHandleChain || [];
          const handle = [...chain].reverse().map((link) => link && link.handle)
            .find((value) => value && value.provider === 'codex' && value.threadId);
          if (handle) threads[row.session_id] = handle.threadId;
        } catch {}
      }
    } finally {
      db.close();
    }
    return threads;
  };
  // 탭 상태를 읽는 사이에 채팅이 다른 스레드로 넘어가면 상태와 스레드가 어긋난다. 앞뒤로 읽어 같을 때만 쓴다.
  const before = readThreads();
  const response = await client.call('session.tabs.listAll', {});
  if (!response || response.ok === false) throw new Error('session.tabs.listAll');
  const chats = [];
  for (const snapshot of (response.result || {}).snapshots || []) {
    for (const tab of snapshot.tabs || []) {
      if (tab.type === 'agent-session' && tab.agent === 'codex' && tab.sessionId && tab.chatStatus) {
        chats.push({ sessionId: tab.sessionId, status: tab.chatStatus });
      }
    }
  }
  const after = readThreads();
  print({ chats: chats.map(({ sessionId, status }) => {
    const main = status.mainAgent || {};
    return {
      sessionId,
      threadId: before[sessionId] && before[sessionId] === after[sessionId] ? before[sessionId] : null,
      state: status.state,
      outcome: status.state === 'done' && main.state === 'done' ? (main.outcome || null) : null,
      since: main.state === status.state && main.stateStartedAt ? main.stateStartedAt : status.updatedAt,
    };
  }) });
})().catch((error) => {
  print({ error: String((error && error.message) || error).slice(0, 200) });
  process.exitCode = 1;
}).finally(() => setTimeout(() => process.exit(), 20));
"""#

/// 스크립트 출력에서 Codex 스레드별 상태를 고른다. 출력을 못 읽으면 nil — 「대기 없음」과 구분한다.
func orcaChatStatuses(fromOutput output: String) -> [String: OrcaChatStatus]? {
    guard let line = output.split(separator: "\n").last,
          let data = line.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let chats = object["chats"] as? [[String: Any]] else { return nil }
    func identifier(_ value: Any?) -> String? {
        guard let text = value as? String,
              text.range(of: "^[A-Za-z0-9_:.-]{1,128}$", options: .regularExpression) != nil else { return nil }
        return text
    }
    var result: [String: OrcaChatStatus] = [:]
    for chat in chats {
        guard let sessionId = identifier(chat["sessionId"]), let threadId = identifier(chat["threadId"]),
              let state = chat["state"] as? String else { continue }
        let status = OrcaChatStatus(orcaSessionId: sessionId, threadId: threadId,
                                    needsInput: state == "blocked" || state == "waiting",
                                    sinceMs: (chat["since"] as? Double) ?? 0,
                                    failed: state == "done" && chat["outcome"] as? String == "failure",
                                    cancelled: state == "done" && chat["outcome"] as? String == "cancellation")
        // 한 스레드를 두 탭이 가리키면(포크 직후 등) 어느 쪽인지 모른다. 둘 다 버린다.
        if result[threadId] != nil {
            result[threadId] = OrcaChatStatus(orcaSessionId: "", threadId: threadId, needsInput: false, sinceMs: 0)
        } else {
            result[threadId] = status
        }
    }
    return result.filter { !$0.value.orcaSessionId.isEmpty }
}

/// Orca 가 알려 준 채팅 상태를 화면 상태에 겹친다. 대기·실패·취소가 아니면 롤아웃이 정한 상태를 그대로 둔다.
///
/// `turnStartedAtMs` 는 롤아웃의 마지막 사용자 요청 시각이다. 실패·취소 뒤 새 턴이 시작됐는지 이것으로 본다 —
/// 롤아웃 파일 시각은 실패·취소 기록을 쓰는 순간에도 바뀌어 새 턴의 근거가 되지 못한다.
func applyOrcaChatStatus(_ chat: OrcaChatStatus?, to payload: StatePayload, turnStartedAtMs: Double? = nil) -> StatePayload {
    guard let chat else { return payload }
    var result = payload
    if (result.orcaSessionId ?? "").isEmpty { result.orcaSessionId = chat.orcaSessionId }
    let newTurn = (turnStartedAtMs ?? 0) > chat.sinceMs
    if chat.cancelled {
        // 멈춘 턴은 롤아웃에 완료가 남지 않아 작업 중으로 보인다. 쉬는 중으로 내린다.
        guard !newTurn, [.running, .review, .waiting].contains(result.petState) else { return result }
        result.state = PetState.idle.rawValue
        result.attention = false
        if chat.sinceMs > 0 { result.updatedAtMs = chat.sinceMs }
        result.stateSource = "orca"
        return result
    }
    if chat.failed {
        // 실패 뒤 새 턴이 시작됐으면 지난 실패를 다시 띄우지 않는다.
        if newTurn { return result }
        result.state = PetState.failed.rawValue
        result.attention = true
        if chat.sinceMs > 0 { result.updatedAtMs = chat.sinceMs }
        result.stateSource = "orca"
        return result
    }
    // 롤아웃 완료가 더 새로워도 대기를 버리지 않는다. Orca 는 내 답을 기다리며 끝난 턴도 `blocked` 로 낸다.
    // 승인이 끝난 뒤의 지난 대기는 다음 조회(3초 안)에서 풀린다.
    guard chat.needsInput else { return result }
    result.state = PetState.waiting.rawValue
    result.attention = true
    if chat.sinceMs > 0 { result.updatedAtMs = chat.sinceMs }
    result.stateSource = "orca"
    return result
}

/// Orca 에 상태를 물어볼 채팅인가. 화면 상태(오래 소식 없으면 회색)로 고르면, 조회가 한 번 실패한 사이
/// 승인 대기 중인 채팅이 회색으로 내려가 다시 묻지 않게 된다. 그래서 원래 상태와 마지막 활동 시각으로 고른다.
/// - 작업 중·대기 중: 마지막 활동 뒤 2시간까지. 끝나지 않은 채 버려진 롤아웃을 끝없이 묻지 않는다
/// - 완료: 끝난 뒤 10분까지. Orca 는 내 답을 기다리며 끝난 턴을 `blocked` 로 낸다
func orcaChatNeedsWatching(state: PetState, lastActivityMs: Double?, nowMs: Double) -> Bool {
    guard let lastActivityMs, lastActivityMs > 0 else { return false }
    let age = nowMs - lastActivityMs
    switch state {
    case .running, .review, .waiting, .jumping: return age <= 2 * 60 * 60 * 1000
    case .waving: return age <= 10 * 60 * 1000
    default: return false
    }
}

/// 지켜보는 Orca 의 Codex 채팅 하나. `unfinished` 는 화면에 턴 도중이나 대기로 보이는 채팅.
struct OrcaWatchedChat: Equatable {
    let transcriptPath: String
    let unfinished: Bool
}

/// Orca 에 지금 물어볼 차례인가.
///
/// 한 번 물을 때마다 Orca 실행 파일을 새로 띄움. 예전에는 변화가 없어도 3초마다 띄웠음(2026-12-24).
/// 승인을 기다리는 동안에는 롤아웃 기록이 멈춤. 그래서 대기 중이거나 턴 도중에 기록이 멈춘 채팅이 있으면 예전처럼
/// 3초마다 묻고, 기록이 계속 쓰이는 채팅과 이미 끝난 채팅만 있으면 9초마다 물음. 막 끝난 채팅은 실패인지 보려고 3초마다 물음.
func orcaChatPollIsDue(nowMs: Double, lastPollMs: Double?, chats: [(lastWriteMs: Double, unfinished: Bool)],
                       hasWaiting: Bool = false) -> Bool {
    guard let lastPollMs else { return true }
    let elapsed = nowMs - lastPollMs
    // 1초 타이머가 살짝 일찍 울려도 한 박자 밀리지 않게 0.1초 여유를 둠.
    if elapsed < 0 || elapsed >= 8900 { return true }
    guard elapsed >= 2900 else { return false }
    return hasWaiting || chats.contains { chat in
        let quiet = nowMs - chat.lastWriteMs
        return quiet >= 1000 && (chat.unfinished || quiet <= 12000)
    }
}

/// 일하는 중인 Orca 의 Codex 채팅만 몇 초마다 Orca 에 물어본다. 묻는 동안 Orca 를 켜지 않는다.
/// 한 번에 Orca 의 Electron 을 node 로 0.3초쯤 띄운다(2026-11-13 측정: 0.29초, 최대 메모리 89MB).
final class OrcaChatStatusReader {
    /// 물어볼 차례인지 보는 간격. 파일 시각만 보므로 가벼움. 실제로 묻는 간격은 orcaChatPollIsDue 가 정함.
    static let interval: TimeInterval = 1
    /// Codex 스레드 ID → 상태. 메인 스레드에서만 읽고 쓴다.
    private(set) var statuses: [String: OrcaChatStatus] = [:]
    /// 실패·취소로 끝난 스레드. 끝난 채팅은 더 묻지 않으므로(추적 밖) 따로 기억해 두고,
    /// Orca 가 그 스레드를 실패 아닌 상태로 다시 알려 주면 지운다. 조회가 실패해도 지우지 않는다 — 지난 사실이다.
    private(set) var failures: [String: OrcaChatStatus] = [:]

    /// 화면에 겹칠 상태. 지금 묻고 있는 값이 먼저다.
    func status(for threadId: String) -> OrcaChatStatus? { statuses[threadId] ?? failures[threadId] }
    var onChange: (() -> Void)?
    private let queue = DispatchQueue(label: "retto.orca-chat-status", qos: .utility)
    private var timer: Timer?
    private var inFlight = false
    private var tracked: [String: OrcaWatchedChat] = [:]
    private var lastPollMs: Double?

    /// 지켜볼 Codex 스레드를 바꾼다. 비면 묻기를 멈춘다.
    func track(_ threads: [String: OrcaWatchedChat]) {
        // 새로 지켜볼 채팅이 생기면 기다리지 않고 바로 묻는다.
        if threads.keys.contains(where: { tracked[$0] == nil }) { lastPollMs = nil }
        tracked = threads
        guard !threads.isEmpty else {
            stop()
            publish([:])
            return
        }
        publish(statuses.filter { threads[$0.key] != nil })
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard !inFlight else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        guard orcaChatPollIsDue(nowMs: nowMs, lastPollMs: lastPollMs,
                                chats: tracked.values.map {
                                    (transcriptModifiedAtMs(path: $0.transcriptPath) ?? 0, $0.unfinished) },
                                hasWaiting: statuses.values.contains(where: \.needsInput)) else { return }
        lastPollMs = nowMs
        guard let appURL = NSRunningApplication.runningApplications(withBundleIdentifier: orcaBundleIdentifier)
            .first?.bundleURL else {
            publish([:])
            return
        }
        inFlight = true
        queue.async { [weak self] in
            let result = Self.fetch(appURL: appURL)
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                if let result { self.remember(result) }
                // 못 읽었으면 지난 값을 들고 있지 않는다. 승인이 끝났는데 파란색이 남는 것보다 롤아웃 상태로 돌아가는 편이 낫다.
                self.publish((result ?? [:]).filter { self.tracked[$0.key] != nil })
            }
        }
    }

    private func remember(_ result: [String: OrcaChatStatus]) {
        var next = failures
        for (thread, status) in result {
            if status.failed || status.cancelled { next[thread] = status } else { next[thread] = nil }
        }
        if next.count > 256 {
            next = Dictionary(uniqueKeysWithValues: next.sorted { $0.value.sinceMs > $1.value.sinceMs }.prefix(256).map { ($0.key, $0.value) })
        }
        guard next != failures else { return }
        failures = next
        onChange?()
    }

    private func publish(_ next: [String: OrcaChatStatus]) {
        guard next != statuses else { return }
        statuses = next
        onChange?()
    }

    private static func fetch(appURL: URL) -> [String: OrcaChatStatus]? {
        guard let clientPath = orcaRuntimeClientPath(appURL: appURL) else { return nil }
        guard let json = try? JSONSerialization.data(withJSONObject: ["clientPath": clientPath,
                                                                      "databasePath": orcaSessionDatabaseURL().path]),
              let encoded = String(data: json, encoding: .utf8),
              let output = runOrcaProcess(appURL.appendingPathComponent("Contents/MacOS/Orca"), ["-e", orcaChatStatusScript],
                                          extraEnvironment: ["ELECTRON_RUN_AS_NODE": "1", "RETTO_ORCA_REQUEST": encoded],
                                          timeout: 5) else { return nil }
        return orcaChatStatuses(fromOutput: output)
    }
}

// MARK: - Orca 의 Codex 채팅 제목
//
// 레토는 제목 없는 Codex task 를 내부 세션으로 보고 숨긴다(`isRettoVisibleTask`). 그런데 Orca 가 띄운
// Codex 스레드는 `~/.codex/session_index.jsonl` 에 제목이 남지 않는다(2026-11-13 확인: 최근 Orca 스레드 8개 모두).
// 제목은 Orca 세션 기록(`agent_session_records.record_json` 의 `conversationName`)에만 있다.
// 그래서 Orca 의 Codex 채팅은 레토에 아예 뜨지 않았다. 이 기록을 읽기 전용으로 열어 제목과 Orca 세션 ID 를 얻는다.

struct OrcaCodexThread: Equatable {
    let orcaSessionId: String
    let title: String?
}

/// `record_json` 하나에서 마지막 Codex 스레드 ID 와 제목을 꺼낸다.
func orcaCodexThread(fromRecord json: String, sessionId: String) -> (threadId: String, thread: OrcaCodexThread)? {
    guard let data = json.data(using: .utf8),
          let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let chain = record["providerHandleChain"] as? [[String: Any]] else { return nil }
    let threadId = chain.reversed().compactMap { link -> String? in
        guard let handle = link["handle"] as? [String: Any], handle["provider"] as? String == "codex" else { return nil }
        return handle["threadId"] as? String
    }.first
    guard let threadId, threadId.range(of: "^[A-Za-z0-9_:.-]{1,128}$", options: .regularExpression) != nil else { return nil }
    let name = (record["conversationName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    let title = name.flatMap { $0.isEmpty ? nil : String($0.prefix(200)) }
    return (threadId, OrcaCodexThread(orcaSessionId: sessionId, title: title))
}

/// Codex 스레드 ID → Orca 채팅. 기록 파일이 바뀌었을 때만, 2초에 한 번까지 다시 읽는다.
final class OrcaCodexThreadIndex {
    private(set) var threads: [String: OrcaCodexThread] = [:]
    private var stamp: [Double] = []
    private var checkedAt: TimeInterval = 0

    private let fixedURL: URL?
    private var url: URL { fixedURL ?? orcaSessionDatabaseURL() }

    init(url: URL? = nil) { fixedURL = url }

    func refresh(now: TimeInterval = Date().timeIntervalSince1970) {
        guard now - checkedAt >= 2 else { return }
        checkedAt = now
        let paths = [url.path, url.path + "-wal"]
        let next = paths.map { path -> Double in
            var info = stat()
            guard stat(path, &info) == 0 else { return 0 }
            return Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9 + Double(info.st_size)
        }
        guard next != stamp else { return }
        // 못 읽으면 다음 변경 때 다시 읽는다. 지난 목록은 그대로 둔다 — 제목은 잠깐 못 읽어도 바뀌지 않는다.
        guard let read = read(url) else { return }
        stamp = next
        threads = read
    }

    /// 채팅마다 마지막으로 해석한 기록. Orca 가 일하는 동안 DB 는 계속 바뀌지만 채팅 기록은 대부분 그대로임.
    private var parsed: [String: (json: String, found: (threadId: String, thread: OrcaCodexThread)?)] = [:]

    private func read(_ url: URL) -> [String: OrcaCodexThread]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        var statement: OpaquePointer?
        let sql = "SELECT session_id, record_json FROM agent_session_records WHERE \(orcaCodexRecordFilter)"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        var result: [String: OrcaCodexThread] = [:]
        var owners: [String: Int] = [:]
        var next: [String: (json: String, found: (threadId: String, thread: OrcaCodexThread)?)] = [:]
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { return nil }
            guard let idText = sqlite3_column_text(statement, 0), let jsonText = sqlite3_column_text(statement, 1) else { continue }
            let sessionId = String(cString: idText)
            let json = String(cString: jsonText)
            let known = parsed[sessionId].flatMap { $0.json == json ? $0 : nil } ?? (json: json, found: orcaCodexThread(fromRecord: json, sessionId: sessionId))
            next[sessionId] = known
            guard let found = known.found else { continue }
            owners[found.threadId, default: 0] += 1
            result[found.threadId] = found.thread
        }
        parsed = next
        // 한 스레드를 두 채팅이 가리키면 어느 탭인지 모른다. 제목은 남기고 탭 ID 만 비운다.
        for (thread, count) in owners where count > 1 {
            result[thread] = OrcaCodexThread(orcaSessionId: "", title: result[thread]?.title)
        }
        return result
    }
}

/// Orca 기록에 있는 Codex 롤아웃 task 를 Orca 채팅으로 표시하고 탭 ID 를 붙인다.
/// 롤아웃이 Orca 가 띄운 것(`originator: orca_desktop`)일 때만 부른다.
func linkOrcaCodexTask(_ task: StatePayload, thread: OrcaCodexThread?) -> StatePayload {
    guard let thread, task.source == "codex" || task.client == "codex" else { return task }
    var result = task
    result.orcaHosted = true
    if !thread.orcaSessionId.isEmpty, (result.orcaSessionId ?? "").isEmpty { result.orcaSessionId = thread.orcaSessionId }
    return result
}
