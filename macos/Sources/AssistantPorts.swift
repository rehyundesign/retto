import Foundation

// 열린 포트: 이 대화 작업 폴더(또는 터미널 시작 폴더)에서 돌고 있는 개발 서버가 듣는 TCP 포트.
// Orca 의 "Ports" 처럼, 누르면 옆 보기 웹으로 http://localhost:<포트> 를 엶.

struct AssistantPort: Equatable {
    let port: Int
    let pid: Int32
    let command: String
    let cwd: String
}

/// `lsof -nP -iTCP -sTCP:LISTEN -Fpcn` 출력에서 (pid, 명령, 포트). 같은 pid 의 여러 주소는 포트마다 하나.
func assistantParseListen(_ text: String) -> [(pid: Int32, command: String, port: Int)] {
    var out: [(Int32, String, Int)] = []
    var pid: Int32 = 0
    var command = ""
    for line in text.split(separator: "\n") {
        guard let tag = line.first else { continue }
        let value = String(line.dropFirst())
        switch tag {
        case "p": pid = Int32(value) ?? 0
        case "c": command = value
        case "n":
            // 예: *:3000, 127.0.0.1:5173, [::1]:8080
            if let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]), pid > 0,
               !out.contains(where: { $0.0 == pid && $0.2 == port }) {
                out.append((pid, command, port))
            }
        default: break
        }
    }
    return out
}

/// `lsof -a -d cwd -p <pid,...> -Fpn` 출력에서 pid 마다 실행 폴더.
func assistantParseCwd(_ text: String) -> [Int32: String] {
    var out: [Int32: String] = [:]
    var pid: Int32 = 0
    for line in text.split(separator: "\n") {
        if line.hasPrefix("p") { pid = Int32(line.dropFirst()) ?? 0 }
        else if line.hasPrefix("n"), pid > 0 { out[pid] = String(line.dropFirst()) }
    }
    return out
}

/// roots 안에서 실행 중인 프로세스가 듣는 포트(작은 수부터). 뒤 스레드에서 부름(lsof 가 수십 ms 걸림).
func assistantListeningPorts(under roots: [String]) -> [AssistantPort] {
    guard !roots.isEmpty else { return [] }
    func run(_ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
    let listening = assistantParseListen(run(["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]))
    let pids = Array(Set(listening.map(\.pid)))
    guard !pids.isEmpty else { return [] }
    let cwds = assistantParseCwd(run(["-a", "-d", "cwd", "-p", pids.map(String.init).joined(separator: ","), "-Fpn"]))
    // lsof 는 링크를 푼 경로(/private/tmp 등)를 보여 주므로 둘 다 비교.
    let clean = roots.flatMap { root -> [String] in
        let url = URL(fileURLWithPath: root).standardizedFileURL
        // resolvingSymlinksInPath 는 /private 를 떼어 내서 realpath 로 품.
        guard let pointer = realpath(url.path, nil) else { return [url.path] }
        defer { free(pointer) }
        return [url.path, String(cString: pointer)]
    }
    var seen = Set<Int>()
    return listening.compactMap { item -> AssistantPort? in
        guard let cwd = cwds[item.pid], clean.contains(where: { cwd == $0 || cwd.hasPrefix($0 + "/") }), seen.insert(item.port).inserted else { return nil }
        return AssistantPort(port: item.port, pid: item.pid, command: item.command, cwd: cwd)
    }.sorted { $0.port < $1.port }
}

func assistantPortsSelfTest() -> Bool {
    let listen = "p100\ncnode\nn*:3000\nn[::1]:3000\np200\ncpython3\nn127.0.0.1:8000\n"
    let parsed = assistantParseListen(listen)
    let cwd = assistantParseCwd("p100\nfcwd\nn/tmp/a\np200\nfcwd\nn/tmp/b\n")
    return parsed.count == 2 && parsed[0].pid == 100 && parsed[0].port == 3000 && parsed[1].command == "python3" && parsed[1].port == 8000
        && cwd[100] == "/tmp/a" && cwd[200] == "/tmp/b"
}
