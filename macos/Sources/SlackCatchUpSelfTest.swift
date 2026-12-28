import Foundation

/// 가짜 Slack. 요청을 이 맥 안에서만 처리함.
private final class SlackCatchUpFixture: URLProtocol {
    static let lock = NSLock()
    static var requests: [(method: String, parameters: [String: String])] = []
    static var respond: (String, [String: String]) -> [String: Any] = { _, _ in ["ok": false, "error": "unexpected_method"] }
    static var limitedOnce: Set<String> = []
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "slack.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; body.append(contentsOf: buffer[0..<count]) }
        }
        var form = URLComponents(); form.percentEncodedQuery = String(data: body, encoding: .utf8)
        let parameters = Dictionary((form.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        let method = request.url!.lastPathComponent
        Self.lock.lock()
        Self.requests.append((method, parameters))
        let limited = Self.limitedOnce.remove(method) != nil
        let object = Self.respond(method, parameters)
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: limited ? 429 : 200, httpVersion: "HTTP/1.1", headerFields: ["Retry-After": "1"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: object))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func checkSlackCatchUp(_ check: (Bool, String) -> Void) {
    let legacy = Data(#"{"directMessages":true,"mentions":false,"channelIDs":["C1","C2"],"preview":false}"#.utf8)
    let decoded = try? JSONDecoder().decode(SlackPreferences.self, from: legacy)
    check(decoded?.channelIDs == ["C1", "C2"] && decoded?.mentions == false && decoded?.preview == false && decoded?.threadReplies == true,
          "settings saved before thread replies keep the chosen channels")
    var off = SlackPreferences(); off.threadReplies = false
    check((try? JSONDecoder().decode(SlackPreferences.self, from: JSONEncoder().encode(off)))?.threadReplies == false, "thread reply setting is saved")
    check(slackThreadIsMine(["user": "ME", "subscribed": false], userID: "ME") == false, "an unfollowed thread is not mine")
    check(slackThreadIsMine(["user": "A", "subscribed": true], userID: "ME"), "a followed thread is mine")
    check(slackThreadIsMine(["user": "A", "reply_users": ["ME"]], userID: "ME"), "a thread I answered is mine")
    check(!slackThreadIsMine(["user": "A", "reply_users": ["B"]], userID: "ME"), "someone else's thread is not mine")

    func wait(_ seconds: TimeInterval, until condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }
    let base = Date().timeIntervalSince1970
    func ts(_ minutesAgo: Double) -> String { String(format: "%.6f", base - minutesAgo * 60) }
    func text(_ minutesAgo: Double, _ user: String = "OTHER", _ body: String = "synthetic", thread: String? = nil, extra: [String: Any] = [:]) -> [String: Any] {
        var item: [String: Any] = ["type": "message", "user": user, "ts": ts(minutesAgo), "text": body]
        if let thread { item["thread_ts"] = thread }
        return item.merging(extra) { $1 }
    }
    let mineRoot = ts(100), followedOff = ts(101), foreign = ts(102)
    let mineParent = text(100, "ME", thread: mineRoot, extra: ["reply_count": 2, "latest_reply": ts(5), "last_read": ts(50), "subscribed": true])
    let history: [String: [[String: Any]]] = [
        "D1": [text(10), text(20), text(60 * 24 * 4)],
        "C_PICK": [text(30), text(28, "SECOND"), text(200), text(150, "OTHER", thread: ts(150), extra: ["reply_count": 1, "latest_reply": ts(6)]), text(35, "ME", "channel_join text", extra: ["subtype": "channel_join"])],
        "C_OTHER": [text(12, "OTHER", "plain"), text(13, "OTHER", "hey <@ME>"), mineParent,
                    text(101, "OTHER", thread: followedOff, extra: ["reply_count": 1, "latest_reply": ts(4), "subscribed": false]),
                    text(102, "OTHER", thread: foreign, extra: ["reply_count": 1, "latest_reply": ts(4), "reply_users": ["OTHER"]])],
        "C_REPLIED": [text(8, "ME"), text(9)],
        "C_NOMARK": [text(7, "OTHER", "hey <@ME>")]
    ]
    let marks = ["D1": ts(15), "C_PICK": ts(100), "C_OTHER": ts(90), "C_REPLIED": ts(300)]
    SlackCatchUpFixture.lock.lock()
    SlackCatchUpFixture.requests = []; SlackCatchUpFixture.limitedOnce = ["conversations.history"]
    SlackCatchUpFixture.respond = { method, parameters in
        let channel = parameters["channel"] ?? ""
        switch method {
        case "auth.test": return ["ok": true, "user_id": "ME", "team_id": "T1", "team": "Fixture"]
        case "users.info": return ["ok": true, "user": ["id": parameters["user"] ?? "", "name": "Fixture"]]
        case "users.conversations":
            return ["ok": true, "channels": [["id": "C_OTHER", "name": "other"], ["id": "C_PICK", "name": "pick"], ["id": "D1", "is_im": true],
                                             ["id": "C_GONE", "name": "gone"], ["id": "C_REPLIED", "name": "replied"], ["id": "C_NOMARK", "name": "nomark"]]]
        case "conversations.history" where channel == "C_GONE": return ["ok": false, "error": "channel_not_found"]
        case "conversations.history": return ["ok": true, "messages": history[channel] ?? []]
        case "conversations.info":
            var info: [String: Any] = ["id": channel, "name": channel]
            if let mark = marks[channel] { info["last_read"] = mark }
            return ["ok": true, "channel": info]
        case "conversations.replies":
            if parameters["ts"] == mineRoot {
                return ["ok": true, "messages": parameters["limit"] == "1" ? [mineParent]
                    : [mineParent, text(60, "OTHER", thread: mineRoot), text(5, "OTHER", "reply without a mention", thread: mineRoot)]]
            }
            if parameters["ts"] == ts(150) {
                return ["ok": true, "messages": [text(150, "OTHER", thread: ts(150)), text(6, "OTHER", "no read position", thread: ts(150))]]
            }
            return ["ok": true, "messages": [["ts": parameters["ts"] ?? "", "user": "OTHER", "subscribed": false]]]
        default: return ["ok": false, "error": "invalid_auth"]
        }
    }
    SlackCatchUpFixture.lock.unlock()
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [SlackCatchUpFixture.self]
    let session = URLSession(configuration: config)
    var preferences = SlackPreferences(); preferences.channelIDs = ["C_PICK", "C_REPLIED"]
    let saved = Set(UserDefaults.standard.stringArray(forKey: "RettoSlackDismissed") ?? [])
    let slack = SlackIntegration(session: session,
        loadCredentials: { SlackCredentials(userToken: "xoxp-synthetic-fixture", appToken: "xapp-synthetic-fixture") }, preferences: preferences)
    slack.restore()
    check(wait(3, until: { if case .failed = slack.connectionState { return true }; return false }), "catch-up fixture is signed in")
    func catchUp() -> Bool {
        var finished = false
        Task { @MainActor in await slack.catchUp(); finished = true }
        return wait(15, until: { finished })
    }
    check(catchUp(), "catch-up finishes")
    let expected: Set<String> = ["D1 " + ts(10), "C_PICK " + ts(30), "C_PICK " + ts(28), "C_OTHER " + ts(13), "C_OTHER " + ts(5)]
    func shown() -> Set<String> { Set(slack.notices.map { $0.channel + " " + $0.timestamp }) }
    check(shown() == expected, "only unread, wanted messages come back: \(shown().symmetricDifference(expected).count) different")
    check(slack.catchUpReport["restored"] == "5" && slack.catchUpReport["state"] == "partial" && slack.catchUpReport["noReadPosition"] == "1"
          && slack.catchUpReport["failures"] == "0" && slack.catchUpReport["skipped"] == "1", "a conversation without a read position is reported, not guessed")
    SlackCatchUpFixture.lock.lock(); let methods = SlackCatchUpFixture.requests.map(\.method); SlackCatchUpFixture.lock.unlock()
    check(methods.filter { $0 == "conversations.history" }.count == 7, "a rate limited request is retried once")
    check(!methods.contains { $0.contains("mark") || $0.contains("post") }, "catch-up never writes to Slack")
    check(slack.notices.first { $0.timestamp == ts(5) }?.isMyThread == true, "a reply in my thread is kept without a mention")
    check(catchUp() && shown() == expected, "a second catch-up adds nothing twice")

    // 레토에서 지운 것은 다시 켜도(새 받은 목록) 돌아오지 않음. 같은 채널의 다른 사람 글은 돌아옴.
    _ = slack.dismissNotices(Set(slack.groups.filter { $0.first.user == "SECOND" }.map(\.id)))
    slack.forgetInboxForTesting()
    check(catchUp() && shown() == expected.subtracting(["C_PICK " + ts(28)]), "clearing one sender keeps another sender's earlier message")

    // 채널 글이 상한을 넘겨도 나에게 온 것은 남음.
    var full = SlackInbox()
    func notice(_ index: Int, dm: Bool) -> SlackNotice {
        SlackNotice(team: "T1", channel: dm ? "D9" : "C9", timestamp: String(format: "1800000000.%06d", index), user: "OTHER", text: "", isDM: dm, isMention: false)
    }
    var loud = SlackPreferences(); loud.channelIDs = ["C9"]
    _ = full.accept(notice(1, dm: true), preferences: loud)
    for index in 2...150 { _ = full.accept(notice(index, dm: false), preferences: loud) }
    check(full.notices.count == 100 && full.notices.contains { $0.isDM }, "channel messages never push out an older DM")

    // 고르지 않은 채널의 실시간 답글: 내 스레드만 받음.
    func live(_ stamp: String, thread: String, parent: String? = nil) {
        var body: [String: Any] = ["type": "message", "channel": "C_OTHER", "channel_type": "channel", "user": "OTHER", "ts": stamp, "thread_ts": thread, "text": "synthetic secret body"]
        if let parent { body["parent_user_id"] = parent }
        slack.accept(["type": "event_callback", "team_id": "T1", "authorizations": [["user_id": "ME", "is_bot": false]], "event": body])
    }
    slack.forgetInboxForTesting()
    live(ts(2), thread: mineRoot, parent: "ME"); live(ts(1), thread: foreign)
    check(wait(3, until: { !slack.notices.isEmpty }), "a live reply in my thread arrives without choosing the channel")
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    check(slack.notices.map(\.timestamp) == [ts(2)], "a live reply in someone else's thread is ignored")
    // 내 스레드인지 확인하지 못하면 잠시 뒤 다시 묻고, 끝내 안 되면 다음 가져오기에 맡김.
    let answered = ts(3)
    SlackCatchUpFixture.lock.lock(); SlackCatchUpFixture.limitedOnce = ["conversations.replies"]; SlackCatchUpFixture.lock.unlock()
    slack.threadCheckDelays = [0.05]
    slack.forgetThreadsForTesting()
    live(answered, thread: mineRoot)
    check(wait(4, until: { slack.notices.contains { $0.timestamp == answered } }), "a failed thread check is retried")
    slack.threadCheckDelays = []
    slack.forgetThreadsForTesting(); slack.forgetInboxForTesting()
    SlackCatchUpFixture.lock.lock(); SlackCatchUpFixture.limitedOnce = ["conversations.replies"]; SlackCatchUpFixture.lock.unlock()
    live(ts(5), thread: mineRoot)
    check(wait(3, until: { slack.diagnosticsSnapshot["lastEventDisposition"] as? String == "thread-check-failed" }) && slack.notices.isEmpty,
          "an unresolved thread reply is not shown as mine")
    check(catchUp() && shown().contains("C_OTHER " + ts(5)), "an unresolved thread reply can still come back")
    slack.forgetInboxForTesting()
    live(ts(2), thread: mineRoot)
    _ = wait(3, until: { !slack.notices.isEmpty })
    if let group = slack.groups.first { slack.noteShown(groupID: group.id) }
    let entry = slack.eventLog.first { $0["timestamp"] == ts(2) }
    check(Set(slack.eventLog.map { ($0["channel"] ?? "") + ($0["timestamp"] ?? "") }).count == slack.eventLog.count, "each message is logged once")
    check(entry?["via"] == "live" && entry?["shownAt"] != nil && (Double(entry?["delaySeconds"] ?? "") ?? 0) > 100, "arrival delay and display time are recorded")
    let snapshot = String(data: (try? JSONSerialization.data(withJSONObject: slack.diagnosticsSnapshot)) ?? Data(), encoding: .utf8) ?? ""
    check(!snapshot.isEmpty && !snapshot.contains("synthetic") && !snapshot.contains("\"OTHER\"") && !snapshot.contains("SECOND"), "logs hold no message text or sender")
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("retto-slack-log-\(UUID().uuidString).json")
    try? Data(snapshot.utf8).write(to: log)
    let next = SlackIntegration(session: session, loadCredentials: { nil }, preferences: preferences)
    next.restoreLogs(from: log); try? FileManager.default.removeItem(at: log)
    check(next.eventLog.count == slack.eventLog.count && !next.eventLog.isEmpty, "arrival times survive a restart")
    check(next.notices.isEmpty, "messages themselves are never restored from disk")
    // 켜져 있는 레토와 설정을 같이 써서 시험 중에 값이 늘 수 있음. 가짜 자료가 섞이지 않고 있던 값이 남았는지를 봄.
    let after = Set(UserDefaults.standard.stringArray(forKey: "RettoSlackDismissed") ?? [])
    check(!after.contains { $0.hasPrefix("slack:T1:") } && saved.isSubset(of: after), "catch-up fixture leaves user settings alone")
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    slack.stop(); session.invalidateAndCancel()
}
