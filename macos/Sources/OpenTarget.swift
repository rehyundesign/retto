// 세션을 어디서 열지(VS Code · Claude 앱 · Codex · Orca)와 그 딥링크.

import AppKit
import CoreText
import Foundation

enum OpenApp {
    case vscode
    case claude
    case codex
    /// Orca 는 채팅을 고르는 딥링크가 없다. Orca 런타임에 탭을 고르라고 요청한다(`OrcaSessions.swift`).
    case orca

    var bundleIdentifier: String {
        switch self {
        case .vscode: return "com.microsoft.VSCode"
        case .claude: return "com.anthropic.claudefordesktop"
        case .codex: return "com.openai.codex"
        case .orca: return orcaBundleIdentifier
        }
    }

    var fallbackPath: String {
        switch self {
        case .vscode: return "/Applications/Visual Studio Code.app"
        case .claude: return "/Applications/Claude.app"
        case .codex: return "/Applications/ChatGPT.app"
        case .orca: return "/Applications/Orca.app"
        }
    }

    /// VS Code 는 세션이 사는 폴더 창을 먼저 앞으로 보내야 딥링크가 그 창에 배달된다.
    /// Claude 앱은 세션이 창 하나 안에 모여 있어서 그 단계가 없다.
    var needsWindowFocusFirst: Bool { self == .vscode }

    /// 세션 하나를 콕 집어 띄우는 딥링크가 있는가.
    ///
    /// Claude 데스크탑 앱에는 없다. 앱 번들(1.37937.3)을 뜯어 확인한 것이다.
    ///   `claude://resume?session=…`        CLI 세션을 앱으로 **가져오는** 길이다.
    ///                                      `importCliSession` → `adoptCliSession` 을 부르고,
    ///                                      이미 가져온 id 로 다시 부르면 "preserved session" 이라며 던진다.
    ///                                      그래서 처음 누를 때 사본이 새 창으로 뜨고 그다음부터는 조용히 실패한다.
    ///   `claude://code/continue?session=…` 검증이 `last` 또는 `/^local_[A-Za-z0-9-]{1,64}$/` 만 받는다.
    ///                                      우리가 가진 것은 Claude Code 세션 UUID 라 걸리지 않는다.
    ///
    /// 앱을 앞으로 보내는 것까지만 한다. 세션 목록은 앱이 스스로 보여 준다.
    var hasSessionDeepLink: Bool { self != .claude && self != .orca }
}

let aiSessionOpenMenuTitle = "기본 열기 방식"
let emptyClaudeSessionLabel = "Claude · 실행 중인 세션 없음"
let emptyCodexSessionLabel = "Codex · 실행 중인 task 없음"

/// Codex 훅의 등록 상태는 연결 메뉴에서만 보여 준다. task를 여는 앱은 개별 task 메뉴가 정한다.
func codexOpenTargetMenuLabel(isRegistered: Bool) -> String {
    isRegistered ? "Codex 연결 확인 · 실시간 연결됨" : "Codex 연결 확인 · 기본 표시 중"
}

/// 훅이 적어 둔 클라이언트를 앱으로 옮긴다. 모르면 VS Code — 훅이 이 값을 적기 전에 시작된 세션들이다.
/// 고른 앱이 깔려 있지 않으면 다른 쪽으로 보낸다.
///
/// 받는 사람이 Claude 앱만 쓰거나 VS Code 만 쓰는 경우가 있다. 예전에는 없는 앱을 열려다
/// 삐 소리만 났다. 둘 다 없으면 고른 것을 그대로 돌려준다 — 그때는 어차피 열 수 없다.
func installedOpenApp(preferred: OpenApp, isInstalled: (OpenApp) -> Bool) -> OpenApp {
    if isInstalled(preferred) { return preferred }
    let fallbacks: [OpenApp]
    switch preferred {
    case .vscode: fallbacks = [.claude, .codex]
    case .claude: fallbacks = [.vscode, .codex]
    case .codex: fallbacks = [.claude, .vscode]
    // Orca 가 없으면 그 세션을 열 곳이 없다. 다른 앱으로 보내면 엉뚱한 대화가 열린다.
    case .orca: fallbacks = []
    }
    return fallbacks.first(where: isInstalled) ?? preferred
}

func openApp(forClient client: String?) -> OpenApp {
    switch client {
    case "claude": return .claude
    case "codex": return .codex
    case "orca": return .orca
    default: return .vscode
    }
}

func sessionDeepLink(sessionId: String?, app: OpenApp) -> URL? {
    var components = URLComponents()
    switch app {
    case .vscode:
        components.scheme = "vscode"
        components.host = "anthropic.claude-code"
        components.path = "/open"
    case .claude:
        // 세션을 집어 띄우는 길이 없다 — `hasSessionDeepLink` 에 이유를 적어 두었다.
        return nil
    case .orca:
        return nil
    case .codex:
        guard let sessionId, !sessionId.isEmpty else { return nil }
        components.scheme = "codex"
        components.host = "threads"
        components.path = "/\(sessionId)"
    }
    if app == .vscode, let sessionId, !sessionId.isEmpty {
        components.queryItems = [URLQueryItem(name: "session", value: sessionId)]
    }
    return components.url
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 코덱스 배지가 쓰는 스프링 등장을 근사한다. 살짝 넘겼다가 제자리로 온다.

// MARK: - VS Code 창 고르기

/// 세션의 작업 폴더를 담은 VS Code 창을 `code` CLI 로 앞으로 보낼 때 넘길 경로.
///
/// VS Code 는 열어 둔 창을 `storage.json` 의 `windowsState` 에 적는다. 폴더 창은 `folder`,
/// 여러 폴더를 묶은 작업 영역 창은 `workspaceIdentifier.configURIPath`(작업 영역 파일)로 적힌다.
/// 예전에는 폴더 창만 봐서, 작업 영역 창에서 띄운 세션은 창을 못 찾고 딥링크가 앞에 있던 다른 창으로 갔다.
///
/// 폴더 창이면 그 폴더를, 작업 영역 창이면 작업 영역 파일을 돌려준다. `code` 는 작업 영역 파일을 받으면
/// 그 작업 영역을 연 창을 찾아 쓴다. 저장하지 않은 작업 영역(`Code/Workspaces/<id>/workspace.json`)도
/// 같다(VS Code 1.151 `isWorkspacePath` 가 저장 안 한 작업 영역 폴더도 작업 영역으로 본다. 소스로 확인,
/// 넘겼을 때 창이 새로 생기지 않는 것은 실제로 확인, 그 창이 맨 앞에 오는지는 미확인).
/// 여러 창이 담고 있으면 가장 깊은 폴더를 담은 창을 고른다. 못 찾으면 nil.
func vscodeWindowTarget(containing path: String, storage: Data, readFile: (URL) -> Data? = { try? Data(contentsOf: $0) }) -> String? {
    guard !path.isEmpty,
          let root = try? JSONSerialization.jsonObject(with: storage) as? [String: Any],
          let windows = root["windowsState"] as? [String: Any] else { return nil }
    let target = normalizedFolderPath(path)
    var candidates: [(root: String, open: String)] = []
    func collect(_ candidate: Any?) {
        guard let window = candidate as? [String: Any] else { return }
        if let folder = window["folder"] as? String, let url = URL(string: folder), url.isFileURL {
            candidates.append((normalizedFolderPath(url.path), url.path))
            return
        }
        guard let identifier = window["workspaceIdentifier"] as? [String: Any],
              let config = identifier["configURIPath"] as? String,
              let configURL = URL(string: config), configURL.isFileURL else { return }
        for folder in vscodeWorkspaceFolders(configURL: configURL, readFile: readFile) {
            candidates.append((folder, configURL.path))
        }
    }
    collect(windows["lastActiveWindow"])
    (windows["openedWindows"] as? [[String: Any]])?.forEach(collect)
    var best: (root: String, open: String)?
    for candidate in candidates where folderContains(candidate.root, target) {
        // 길이가 같으면 먼저 본 창(마지막으로 쓴 창)을 남긴다.
        if best == nil || candidate.root.count > best!.root.count { best = candidate }
    }
    return best?.open
}

/// 작업 영역 파일의 폴더 목록. 상대 경로는 작업 영역 파일이 있는 폴더 기준이다.
/// 직접 저장한 작업 영역 파일에는 주석과 끝 쉼표가 있을 수 있어 JSON5 로 읽는다. 원격 폴더(`uri`)는 뺀다.
func vscodeWorkspaceFolders(configURL: URL, readFile: (URL) -> Data?) -> [String] {
    guard let data = readFile(configURL),
          let object = try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed]) as? [String: Any],
          let folders = object["folders"] as? [[String: Any]] else { return [] }
    let base = configURL.deletingLastPathComponent()
    return folders.compactMap { folder in
        guard let path = folder["path"] as? String, !path.isEmpty else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : base.appendingPathComponent(expanded)
        return normalizedFolderPath(url.path)
    }
}

/// `/a/b/`·`/a/./b` 를 `/a/b` 로 맞춘다. 비교에만 쓴다.
func normalizedFolderPath(_ path: String) -> String {
    let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
    return standardized.count > 1 && standardized.hasSuffix("/") ? String(standardized.dropLast()) : standardized
}

/// `folder` 가 `path` 자신이거나 그 조상 폴더인가. `/a/b` 는 `/a/bc` 를 담지 않는다.
func folderContains(_ folder: String, _ path: String) -> Bool {
    path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
}

/// 경로가 폴더인가. 없거나 파일이면 false.
func isDirectory(_ path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
}
