import AppKit

/// 레토가 뒤에서 카톡 방을 열거나 보내는 사이 카톡이 스스로 앞으로 나오면, 쓰던 앱으로 바로 돌려놓음.
/// 카톡이 왜 나오는지는 재현하지 못해, 나온 뒤에 되돌리는 방식임(2026-12-28).
/// 직접 고른 때는 그대로 둠: 카톡, Dock, 알림을 누름, ⌘Tab, Spotlight 같은 실행기에서 Enter.
final class KakaoFocusGuard {
    /// 방 하나를 여는 데 드는 시간. 파일 보내기처럼 오래 걸리는 일도 여기까지만 지킴.
    static let limit = 4.0, tail = 1.0, recent = 0.8, most = 3
    private var front: NSRunningApplication?
    private var until = Date.distantPast
    private var left = 0
    private var round = 0
    private var monitors: [Any] = []
    private var watcher: NSObjectProtocol?
    /// 직접 옮기는 손짓을 본 때.
    private var hand = Date.distantPast

    // 아래 값은 모두 메인에서만 씀.
    init() {
        watcher = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.moved(to: app)
        }
    }
    deinit {
        if let watcher { NSWorkspace.shared.notificationCenter.removeObserver(watcher) }
        monitors.forEach(NSEvent.removeMonitor)
    }

    /// 뒤쪽 큐에서 하는 일을 감쌈.
    func during<T>(_ work: () throws -> T) rethrows -> T {
        DispatchQueue.main.async { self.begin() }
        defer { DispatchQueue.main.async { self.until = min(self.until, Date().addingTimeInterval(Self.tail)) } }
        return try work()
    }
    /// "카톡에서 열기"처럼 일부러 앞으로 부를 때.
    func stop() { DispatchQueue.main.async { self.end() } }

    private func begin() {
        let now = NSWorkspace.shared.frontmostApplication
        front = now?.bundleIdentifier == KakaoApp.bundle ? nil : now
        until = Date().addingTimeInterval(Self.limit); left = Self.most; round += 1
        let mine = round
        if monitors.isEmpty {
            // 레토 밖에서 누른 것만 옴. 레토 안의 클릭과 Enter 는 여기로 오지 않아, 쓰던 자리를 누른 것과 헷갈리지 않음.
            if let away = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .keyDown, .flagsChanged], handler: { [weak self] event in
                if event.type == .leftMouseDown || (event.type == .keyDown && [36, 76].contains(event.keyCode)) || Self.command(event) { self?.hand = Date() }
            }) { monitors.append(away) }
            if let here = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
                if Self.command(event) { self?.hand = Date() }
                return event
            }) { monitors.append(here) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.limit + 0.5) { [weak self] in if let self, self.round == mine { self.end() } }
    }
    private func end() { front = nil; until = .distantPast; monitors.forEach(NSEvent.removeMonitor); monitors = [] }

    /// ⌘ 를 누르거나 뗀 것. ⌘Tab 은 떼는 순간 앱이 바뀜.
    private static func command(_ event: NSEvent) -> Bool { event.type == .flagsChanged && [54, 55].contains(event.keyCode) }

    private func moved(to app: NSRunningApplication) {
        guard Date() < until, let back = front, !back.isTerminated else { return }
        let chosen = Date().timeIntervalSince(hand) < Self.recent || CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
        guard app.bundleIdentifier == KakaoApp.bundle else {
            // 그사이 직접 다른 앱으로 옮겼으면 그 앱이 돌아갈 곳. 사진을 받을 때 Finder 처럼 저절로 나온 앱은 아님.
            if chosen { front = app }
            return
        }
        guard !chosen, left > 0 else { end(); return }
        left -= 1
        if back.processIdentifier == getpid() { NSApp.activate(ignoringOtherApps: true) }
        else {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(back.processIdentifier), "AXFrontmost" as CFString, kCFBooleanTrue)
            back.activate()
        }
    }
}
