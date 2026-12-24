// Retto / 레토
// 옆 보기 터미널 탭에서 도는 셸 하나. 진짜 터미널 장치(pty)에 붙여 vim, top, 비밀번호 입력까지 됨.
// 화면 그리기는 웹 쪽 xterm.js 가 함.

import Darwin
import Foundation

final class AssistantShell {
    let pid: pid_t
    private let master: Int32
    private let shellName: String
    /// master 를 닫는 일과 쓰기, 크기 바꾸기가 겹치지 않게 함.
    private let lock = NSCondition()
    private var closed = false
    /// 화면이 아직 못 그린 바이트. 많이 밀리면 읽기를 쉬어 명령이 기다리게 함.
    private var waiting = 0
    private static let waitingLimit = 1_000_000
    private let writer = DispatchQueue(label: "retto.shell.write", qos: .userInteractive)
    private(set) var isAlive = true
    /// 회수한 뒤에는 같은 번호를 다른 프로그램이 쓸 수 있어 신호를 보내지 않음.
    private var reaped = false
    /// end() 를 부를 때 앞에서 돌던 묶음. 장치를 닫은 뒤에는 알 수 없음.
    private var lastFront: pid_t = -1
    /// 아직 명령이 안 읽어 간 글. Ctrl+C 가 오면 앞엣것을 버림.
    private var typed = 0, pending = 0

    /// onData, onExit 는 main 에서 부름.
    init?(folder: String, environment: [String: String], columns: Int, rows: Int,
          onData: @escaping (Data) -> Void, onExit: @escaping (Int32) -> Void) {
        let fd = posix_openpt(O_RDWR | O_NOCTTY)
        guard fd >= 0 else { return nil }
        guard grantpt(fd) == 0, unlockpt(fd) == 0, let slave = ptsname(fd).map({ String(cString: $0) }) else { Darwin.close(fd); return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var size = Self.windowSize(columns, rows)
        let shell = environment["SHELL"].flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil } ?? "/bin/zsh"
        shellName = (shell as NSString).lastPathComponent

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addchdir_np(&actions, folder)
        posix_spawn_file_actions_addopen(&actions, 0, slave, O_RDWR, 0)
        posix_spawn_file_actions_adddup2(&actions, 0, 1)
        posix_spawn_file_actions_adddup2(&actions, 0, 2)
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // 앱이 무시하는 신호(SIGPIPE 등)를 셸이 물려받지 않게 기본값으로 되돌림.
        var defaults = sigset_t(), none = sigset_t()
        sigfillset(&defaults); sigdelset(&defaults, SIGKILL); sigdelset(&defaults, SIGSTOP)
        sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        // macOS 는 위 addopen 으로 연 터미널을 조종 터미널로 삼지 않아, 그대로면 Ctrl+C 가 명령에 안 감.
        // 새 세션이 된 bash 가 터미널을 한 번 더 열어 자기 것으로 만들고 바로 셸로 바뀜. 이름 앞에 "-" 를 붙이면 로그인 셸.
        let handOver = #"exec 0<>"$1" 1>&0 2>&0; exec -a "$2" "$3""#
        let argv: [UnsafeMutablePointer<CChar>?] = ["bash", "-p", "-c", handOver, "bash", slave, "-" + shellName, shell].map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var child: pid_t = 0
        // 셸이 처음부터 맞는 크기로 뜨게, 장치를 잠깐 열어 크기를 먼저 넣음.
        let hold = open(slave, O_RDWR | O_NOCTTY | O_CLOEXEC)
        _ = ioctl(fd, TIOCSWINSZ, &size)
        let failed = posix_spawn(&child, "/bin/bash", &actions, &attributes, argv, envp)
        if hold >= 0 { Darwin.close(hold) }
        guard failed == 0 else { Darwin.close(fd); return nil }
        master = fd
        pid = child
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        Thread.detachNewThread { [self] in readLoop(onData) }
        Thread.detachNewThread { [self] in
            var status: Int32 = 0
            // 먼저 끝난 것만 보고, 신호를 보내는 쪽과 겹치지 않게 잠근 채 회수함.
            var info = siginfo_t()
            while waitid(P_PID, id_t(child), &info, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
            lock.lock()
            while waitpid(child, &status, 0) < 0 && errno == EINTR {}
            reaped = true
            lock.unlock()
            let code = status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
            // 마지막 출력이 먼저 화면에 가게 조금 기다림.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
                isAlive = false
                close()
                onExit(code)
            }
        }
    }

    private static func windowSize(_ columns: Int, _ rows: Int) -> winsize {
        winsize(ws_row: UInt16(max(1, min(1000, rows))), ws_col: UInt16(max(2, min(1000, columns))), ws_xpixel: 0, ws_ypixel: 0)
    }

    private func readLoop(_ onData: @escaping (Data) -> Void) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            lock.lock()
            while waiting > Self.waitingLimit && !closed { lock.wait() }
            let stop = closed
            lock.unlock()
            if stop { break }
            var poller = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            let ready = poll(&poller, 1, 300)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            // 장치는 한 번에 조금씩 줌. 잠깐 모아 화면에 보내는 횟수를 줄임.
            var data = Data()
            var ended = ready < 0
            while !ended, data.count < 200_000 {
                let count = read(master, &buffer, buffer.count)
                if count > 0 { data.append(buffer, count: count); continue }
                if count < 0 && errno == EINTR { continue }
                if count < 0 && errno == EAGAIN {
                    var more = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
                    if poll(&more, 1, 4) > 0 { continue }
                    break
                }
                ended = true
            }
            if !data.isEmpty {
                lock.lock(); waiting += data.count; lock.unlock()
                DispatchQueue.main.async { onData(data) }
            }
            if ended { break }
        }
        // 닫힐 때까지 기다렸다가 장치를 놓음. 쓰는 중에 번호가 다른 파일로 바뀌지 않게 여기서만 닫음.
        lock.lock()
        while !closed { lock.wait() }
        Darwin.close(master)
        lock.unlock()
    }

    /// 화면이 그만큼 그림.
    func drew(_ count: Int) {
        lock.lock(); waiting = max(0, waiting - count); lock.broadcast(); lock.unlock()
    }
    /// 화면이 새로 떠서 밀린 양을 셀 수 없음.
    func screenReset() { drew(Int.max) }

    /// 사람이 친 글쇠나 붙여 넣은 글. 명령이 천천히 읽어도 앱은 멈추지 않음.
    func write(_ data: Data) {
        lock.lock()
        // 명령이 입력을 안 읽으면 장치가 약 1KB 에서 차 Ctrl+C 도 못 들어감. 신호 글쇠를 받는 상태면 밀린 글을 버림.
        var mode = termios()
        if pending > 0, !closed, data == Data([3]), tcgetattr(master, &mode) == 0, mode.c_lflag & tcflag_t(ISIG) != 0 {
            typed += 1
            var both = FREAD | FWRITE
            _ = ioctl(master, TIOCFLUSH, &both)
        }
        let turn = typed
        pending += 1
        lock.unlock()
        writer.async { [weak self] in
            defer { if let self { self.lock.lock(); self.pending -= 1; self.lock.unlock() } }
            var rest = data[...]
            while let self, !rest.isEmpty {
                self.lock.lock()
                guard !self.closed, self.typed == turn else { self.lock.unlock(); return }
                let count = rest.withUnsafeBytes { Darwin.write(self.master, $0.baseAddress, $0.count) }
                let reason = errno
                self.lock.unlock()
                if count > 0 { rest = rest.dropFirst(count) } else if count < 0 && reason == EAGAIN { usleep(5_000) } else if reason != EINTR { return }
            }
        }
    }

    func resize(columns: Int, rows: Int) {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { return }
        var size = Self.windowSize(columns, rows)
        _ = ioctl(master, TIOCSWINSZ, &size)
    }

    /// 지금 앞에서 도는 묶음. 셸 자신이면 명령을 기다리는 중.
    private var front: pid_t {
        lock.lock(); defer { lock.unlock() }
        return closed ? -1 : tcgetpgrp(master)
    }
    var isBusy: Bool { isAlive && front > 0 && front != pid }

    /// 셸이 줄 편집기로 명령을 기다림(`read` 같은 셸 내장 명령이 입력을 받는 중이면 아님).
    var isAtPrompt: Bool {
        guard !isBusy else { return false }
        lock.lock(); defer { lock.unlock() }
        var mode = termios()
        return !closed && tcgetattr(master, &mode) == 0 && mode.c_lflag & tcflag_t(ICANON) == 0
    }

    /// 셸이 지금 선 폴더(`cd` 반영).
    var folder: String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard isAlive, proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }

    /// 묶음에 이 셸의 세션 것이 있음. 파이프는 첫 명령이 먼저 끝나기도 해서 묶음 번호만으로는 모름.
    private func inSession(_ group: pid_t) -> Bool {
        var members = [pid_t](repeating: 0, count: 256)
        let bytes = proc_listpids(UInt32(PROC_PGRP_ONLY), UInt32(group), &members, Int32(members.count * MemoryLayout<pid_t>.size))
        guard bytes > 0 else { return false }
        return members.prefix(Int(bytes) / MemoryLayout<pid_t>.size).contains { $0 > 0 && getsid($0) == pid }
    }

    /// 셸과 앞 명령에 신호를 보냄. 앞 명령은 이 셸의 세션일 때만.
    private func signal(_ number: Int32, front running: pid_t) {
        lock.lock(); defer { lock.unlock() }
        if running > 0, running != pid, inSession(running) { kill(-running, number) }
        if !reaped { kill(-pid, number) }
    }

    /// 창을 닫은 것과 같은 신호(HUP)를 보내고, 무시하면 2초 뒤 강제로 끝냄.
    func end() {
        let running = front
        lastFront = running
        signal(SIGHUP, front: running)
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [self] in signal(SIGKILL, front: running) }
    }

    /// 앱을 끌 때. 최대 0.5초 기다린 뒤 남은 것을 강제로 끝냄.
    static func endNow(_ shells: [AssistantShell]) {
        let list = shells.map { ($0, $0.lastFront > 0 ? $0.lastFront : $0.front) }
        list.forEach { $0.signal(SIGHUP, front: $1) }
        let limit = Date().addingTimeInterval(0.5)
        while Date() < limit, list.contains(where: { !$0.0.isReaped || ($0.1 > 0 && kill(-$0.1, 0) == 0) }) { usleep(20_000) }
        list.forEach { $0.signal(SIGKILL, front: $1) }
    }
    private var isReaped: Bool { lock.lock(); defer { lock.unlock() }; return reaped }

    private func close() {
        lock.lock(); closed = true; lock.broadcast(); lock.unlock()
    }
}

/// xterm.js 와 더할 기능 셋, 모양. 앱 자산(assets/xterm)에서 읽음. 터미널을 처음 열 때만 화면에 넣음.
func assistantTerminalScript() -> String? {
    func file(_ name: String) -> String? {
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("xterm/\(name)") else { return nil }
        return try? String(contentsOf: base, encoding: .utf8)
    }
    let scripts = ["xterm.js", "addon-fit.js", "addon-search.js", "addon-web-links.js"].compactMap(file)
    guard scripts.count == 4, let css = file("xterm.css"),
          let data = try? JSONSerialization.data(withJSONObject: css, options: .fragmentsAllowed),
          let quoted = String(data: data, encoding: .utf8) else { return nil }
    return scripts.joined(separator: "\n;\n")
        + "\n;(()=>{const s=document.createElement('style');s.textContent=\(quoted);document.head.append(s)})();R.termReady();0"
}
