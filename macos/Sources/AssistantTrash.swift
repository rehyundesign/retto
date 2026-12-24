import AppKit

// 레토와 대화에서 앱을 휴지통으로 옮기는 기능.
// AI 는 `retto-trash-app <앱 경로>` 로 부탁 파일만 쓰고, 실제로 옮기는 일은 레토 앱이 한다.
// Codex 샌드박스는 응용 프로그램 폴더에 못 쓰기 때문에 두 엔진 모두 이 길을 쓴다.
// 완전 삭제와 휴지통 비우기는 하지 않는다.

/// 대화 한 턴의 부탁 파일을 두는 폴더를 넘기는 환경 변수.
let assistantTrashVariable = "RETTO_TRASH_REQUESTS"

/// `retto-trash-app`: 부탁 파일을 쓰고 레토 앱의 답을 기다린다. 답 첫 줄은 ok 나 fail, 나머지는 설명.
func assistantTrashScript(waitSeconds: Int = 100) -> String {
    """
    #!/bin/sh
    # 레토와 대화 전용: 앱 하나를 휴지통으로 옮겨 달라고 레토 앱에 부탁한다.
    if [ "$#" -ne 1 ]; then
      echo "쓰는 법: retto-trash-app </Applications/이름.app>" >&2
      exit 2
    fi
    if [ -z "$\(assistantTrashVariable)" ] || [ ! -d "$\(assistantTrashVariable)" ]; then
      echo "지금은 앱을 지울 수 없어요. 읽기만 하는 설정인지 확인해 주세요." >&2
      exit 1
    fi
    slot="$\(assistantTrashVariable)/$$"
    rm -f "$slot.result"
    printf '%s' "$1" > "$slot.tmp" && mv "$slot.tmp" "$slot.request" || exit 1
    left=\(waitSeconds * 2)
    while [ ! -f "$slot.result" ]; do
      if [ "$left" -le 0 ]; then
        rm -f "$slot.request"
        : > "$slot.late"
        echo "아직 끝나지 않았어요. 맥 암호 창이 떠 있는지 보고, 앱이 남아 있는지 확인해 주세요." >&2
        exit 3
      fi
      left=$((left - 1))
      sleep 0.5
    done
    state=$(head -n 1 "$slot.result")
    tail -n +2 "$slot.result"
    rm -f "$slot.result"
    [ "$state" = ok ]

    """
}

/// 앱을 지워도 되는 폴더. 바로 아래에 있는 앱만 받는다.
let assistantAppFolders = ["/Applications", NSHomeDirectory() + "/Applications"]

/// 옮겨도 되는 앱이면 nil, 아니면 거절하는 까닭.
func assistantTrashRefusal(_ path: String, folders: [String] = assistantAppFolders,
                           ownPath: String = Bundle.main.bundlePath) -> String? {
    let url = URL(fileURLWithPath: path)
    guard path.hasPrefix("/"), !url.pathComponents.contains(".."), url.pathExtension.lowercased() == "app",
          folders.contains(url.deletingLastPathComponent().path) else {
        return "응용 프로그램 폴더 바로 아래에 있는 앱만 지울 수 있어요: \(path)"
    }
    // 링크를 따라가지 않고 본다. Safari 처럼 맥에 딸린 앱은 링크라서 여기서 걸린다.
    guard let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType else {
        return "앱을 찾지 못했어요: \(path)"
    }
    // 맥 디스크는 대소문자를 구분하지 않는다. 글자까지 같은 이름만 받아야 켜져 있는 앱을 놓치지 않는다.
    let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
    guard names.contains(url.lastPathComponent) else {
        return "앱 이름의 대소문자가 달라요. 폴더에 보이는 이름 그대로 넘겨 주세요: \(path)"
    }
    guard type == .typeDirectory else { return "맥에 딸린 앱이나 링크는 지울 수 없어요: \(path)" }
    let isRetto = url.path == ownPath || Bundle(url: url)?.bundleIdentifier == "com.luxia.retto"
    return isRetto ? "레토는 대화에서 지울 수 없어요. 발바닥 메뉴에서 지워 주세요." : nil
}

/// 한 턴이 도는 동안 부탁 파일을 보고 앱을 휴지통으로 옮긴다. 메인 스레드에서만 쓴다.
final class AssistantTrashBroker {
    typealias Reply = (_ ok: Bool, _ message: String) -> Void

    let directory: URL
    private let refusal: (String) -> String?
    private let move: (URL, @escaping () -> Bool, @escaping Reply) -> Void
    private let isCancelled: () -> Bool
    private let onLate: (String) -> Void
    private var stopped = false
    private var timer: Timer?

    init?(home: URL, refusal: @escaping (String) -> String? = { assistantTrashRefusal($0) },
          move: @escaping (URL, @escaping () -> Bool, @escaping Reply) -> Void = AssistantTrashBroker.quitAndRecycle,
          isCancelled: @escaping () -> Bool = { false }, onLate: @escaping (String) -> Void = { _ in }) {
        directory = home.appendingPathComponent(".trash-requests/\(UUID().uuidString)")
        self.refusal = refusal
        self.move = move
        self.isCancelled = isCancelled
        self.onLate = onLate
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return nil }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 턴이 끝나면 부른다. 아직 옮기기 전인 부탁은 취소된다.
    func stop() {
        stopped = true
        timer?.invalidate()
        timer = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func poll() {
        guard !isCancelled() else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "request" {
            let path = try? String(contentsOf: file, encoding: .utf8)
            // 먼저 치워서 같은 부탁을 두 번 하지 않는다.
            guard (try? FileManager.default.removeItem(at: file)) != nil, let path else { continue }
            let result = file.deletingPathExtension().appendingPathExtension("result")
            let late = file.deletingPathExtension().appendingPathExtension("late")
            let cancelled = { self.stopped || self.isCancelled() }
            let reply: Reply = { ok, message in
                // 멈췄거나 턴이 끝났거나 AI 가 더 기다리지 않으면 답을 읽을 곳이 없다. 옮긴 사실은 대화에 직접 남긴다.
                if cancelled() || FileManager.default.fileExists(atPath: late.path) {
                    if ok { self.onLate(message) }
                    return
                }
                try? "\(ok ? "ok" : "fail")\n\(message)\n".write(to: result, atomically: true, encoding: .utf8)
            }
            if let reason = refusal(path) { reply(false, reason) } else { move(URL(fileURLWithPath: path), cancelled, reply) }
        }
    }

    /// 켜져 있으면 종료를 부탁하고, 꺼진 뒤 휴지통으로 옮긴다. 강제 종료는 하지 않는다(저장 안 한 내용 보호).
    /// 옮기기 직전까지는 취소할 수 있다.
    static func quitAndRecycle(_ app: URL, cancelled: @escaping () -> Bool, reply: @escaping Reply) {
        let name = app.deletingPathExtension().lastPathComponent
        func running() -> [NSRunningApplication] {
            NSWorkspace.shared.runningApplications.filter {
                guard let path = $0.bundleURL?.path else { return false }
                return path == app.path || path.hasPrefix(app.path + "/")
            }
        }
        func recycle() {
            // 관리자 소유 앱이면 여기서 맥이 암호를 물을 수 있다.
            NSWorkspace.shared.recycle([app]) { _, error in
                DispatchQueue.main.async {
                    if FileManager.default.fileExists(atPath: app.path) {
                        reply(false, "\(name) 앱을 휴지통으로 옮기지 못했어요: \(error?.localizedDescription ?? "까닭을 알 수 없음")")
                    } else {
                        reply(true, "\(name) 앱을 휴지통으로 옮겼어요. 휴지통에서 다시 꺼낼 수 있어요.")
                    }
                }
            }
        }
        func waitForQuit(_ left: Int) {
            if cancelled() { return reply(false, "멈춤을 눌러서 \(name) 앱을 옮기지 않았어요.") }
            if running().isEmpty { return recycle() }
            guard left > 0 else {
                return reply(false, "\(name) 앱이 꺼지지 않아서 옮기지 않았어요. 저장할 내용이 있는지 보고 직접 종료해 주세요.")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { waitForQuit(left - 1) }
        }
        running().forEach { $0.terminate() }
        waitForQuit(30)
    }
}

/// 임시 폴더의 가짜 앱으로 거절 기준과 부탁, 답 왕복을 본다. 실제 앱은 건드리지 않는다.
func assistantTrashSelfTest(temp: URL) -> Bool {
    let fm = FileManager.default
    let folder = temp.appendingPathComponent("TrashApps")
    let app = folder.appendingPathComponent("가짜 앱.app")
    let own = folder.appendingPathComponent("Own.app")
    let link = folder.appendingPathComponent("Link.app")
    try? fm.createDirectory(at: app.appendingPathComponent("Inner.app"), withIntermediateDirectories: true)
    try? fm.createDirectory(at: own, withIntermediateDirectories: true)
    try? fm.createSymbolicLink(at: link, withDestinationURL: app)
    func refused(_ path: String) -> Bool {
        assistantTrashRefusal(path, folders: [folder.path], ownPath: own.path) != nil
    }
    let rulesOK = !refused(app.path) && refused(own.path) && refused(link.path) && refused(folder.path)
        && refused(app.path + "/Inner.app") && refused(folder.path + "/../TrashApps/가짜 앱.app")
        && refused(folder.path + "/없음.app") && refused(folder.path + "/own.APP") && refused(folder.path + "/가짜 앱.APP") && refused("가짜 앱.app")

    var moved: [String] = []
    var lateNotes: [String] = []
    var held: (cancelled: () -> Bool, reply: AssistantTrashBroker.Reply)?
    var userStopped = false
    guard let broker = AssistantTrashBroker(home: temp, refusal: { refused($0) ? "거절" : nil },
                                            move: { url, cancelled, reply in
                                                moved.append(url.path)
                                                held = (cancelled, reply)
                                                reply(true, "옮김")
                                            },
                                            isCancelled: { userStopped }, onLate: { lateNotes.append($0) }) else { return false }
    defer { broker.stop() }
    let script = temp.appendingPathComponent("retto-trash-app")
    try? assistantTrashScript(waitSeconds: 10).write(to: script, atomically: true, encoding: .utf8)
    func ask(_ arguments: [String], enabled: Bool = true) -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path] + arguments
        process.environment = ["PATH": "/usr/bin:/bin"].merging(enabled ? [assistantTrashVariable: broker.directory.path] : [:]) { $1 }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (-1, "") }
        while process.isRunning { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        let text = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (process.terminationStatus, text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    let good = ask([app.path])
    let bad = ask([own.path])
    let asksOK = good == (0, "옮김") && bad == (1, "거절") && moved == [app.path]
        && ask([]).0 == 2 && ask([app.path], enabled: false).0 == 1

    // 멈춤을 누르면 바로 취소로 보이고, 꺼지지 않은 진짜 옮기기 길도 앱을 남겨 둔다.
    guard let held, !held.cancelled() else { return false }
    userStopped = true
    var cancelReply: Bool?
    AssistantTrashBroker.quitAndRecycle(app, cancelled: held.cancelled) { ok, _ in cancelReply = ok }
    let cancelOK = held.cancelled() && cancelReply == false && fm.fileExists(atPath: app.path)
    // 멈춤을 누른 뒤나 턴이 끝난 뒤 옮기기가 끝나면 대화에 남길 말로 온다.
    held.reply(true, "멈춘 뒤 옮김")
    userStopped = false
    broker.stop()
    held.reply(true, "늦게 옮김")
    return rulesOK && asksOK && cancelOK && held.cancelled() && lateNotes == ["멈춘 뒤 옮김", "늦게 옮김"]
}
