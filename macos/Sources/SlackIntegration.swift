// Slack 공식 Events API. 토큰은 키체인, 메시지는 실행 중 메모리에만 보관한다.
import AppKit
import Foundation
import Security

struct SlackPreferences: Codable {
    var directMessages = true
    var mentions = true
    /// 내가 쓴 글이나 참여한 스레드의 답글. 채널을 고르지 않아도 알림.
    var threadReplies = true
    var preview = true
    var channelIDs: Set<String> = []
    private enum CodingKeys: String, CodingKey { case directMessages, mentions, threadReplies, preview, channelIDs }
    static func load() -> SlackPreferences {
        guard let data = UserDefaults.standard.data(forKey: "RettoSlackPreferences"),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "RettoSlackPreferences") }
    }
}

extension SlackPreferences {
    /// 새 항목이 없는 예전 설정도 그대로 읽음. 하나라도 빠졌다고 실패하면 골라 둔 채널이 모두 사라짐.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        directMessages = try values.decodeIfPresent(Bool.self, forKey: .directMessages) ?? directMessages
        mentions = try values.decodeIfPresent(Bool.self, forKey: .mentions) ?? mentions
        threadReplies = try values.decodeIfPresent(Bool.self, forKey: .threadReplies) ?? threadReplies
        preview = try values.decodeIfPresent(Bool.self, forKey: .preview) ?? preview
        channelIDs = try values.decodeIfPresent(Set<String>.self, forKey: .channelIDs) ?? channelIDs
    }
}

struct SlackCredentials: Codable {
    let userToken: String
    let appToken: String
    func updating(userToken: String, appToken: String) -> SlackCredentials {
        let user = userToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let app = appToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return SlackCredentials(userToken: user.isEmpty ? self.userToken : user, appToken: app.isEmpty ? self.appToken : app)
    }
}

enum SlackKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.luxia.retto.slack",
         kSecAttrAccount as String: "connection"]
    }
    static func read() throws -> SlackCredentials? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let value = try? JSONDecoder().decode(SlackCredentials.self, from: data) else { throw SlackFailure.keychain }
        return value
    }
    static func write(_ value: SlackCredentials) throws {
        let data = try JSONEncoder().encode(value)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var entry = query
            entry[kSecValueData as String] = data
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw SlackFailure.keychain }
        } else if status != errSecSuccess { throw SlackFailure.keychain }
    }
    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SlackFailure.keychain }
    }
}

enum SlackFailure: Error, LocalizedError {
    case keychain, invalidTokens, response, api(String), rateLimit(Double)
    var errorDescription: String? {
        switch self {
        case .keychain: return "키체인에 접근하지 못했습니다. 맥을 잠금 해제한 뒤 다시 시도해 주세요."
        case .invalidTokens: return "같은 Slack 앱에서 발급한 사용자 토큰(xoxp-)과 앱 토큰(xapp-)을 입력해 주세요."
        case .response: return "Slack 응답을 확인하지 못했습니다. 연결 상태를 확인해 주세요."
        case .rateLimit: return "Slack 요청 한도에 도달했습니다. 잠시 후 자동으로 다시 연결합니다."
        case .api(let code):
            switch code {
            case "invalid_auth", "token_revoked", "token_expired", "account_inactive", "not_authed":
                return "Slack 인증이 만료되었거나 해제되었습니다. 새 토큰으로 연결해 주세요."
            case "missing_scope", "not_allowed_token_type": return "Slack 권한이 부족합니다. 연결 안내의 사용자 권한과 앱 토큰을 확인해 주세요."
            case "not_allowed": return "Slack에서 연결을 허용하지 않았습니다. Socket Mode 설정과 관리자 승인을 확인해 주세요."
            default: return "Slack 요청을 처리하지 못했습니다. 연결 안내와 앱 설정을 확인해 주세요."
            }
        }
    }
    var retryDelay: Double? {
        switch self {
        case .api(let code) where ["invalid_auth", "token_revoked", "token_expired", "account_inactive", "not_authed", "missing_scope", "not_allowed_token_type", "not_allowed"].contains(code): return nil
        case .invalidTokens, .keychain: return nil
        case .rateLimit(let seconds): return max(1, seconds)
        default: return 5
        }
    }
}

struct SlackChannel: Equatable {
    let id: String
    let name: String
}

// Slack ts는 소수점 아래 6자리까지 메시지를 구분한다. Double 반올림으로
// 바로 다음 메시지를 읽음 처리하지 않도록 Decimal로 비교한다.
func slackTimestamp(_ value: String) -> Decimal? {
    guard value.range(of: "^[0-9]{1,12}\\.[0-9]{1,6}$", options: .regularExpression) != nil else { return nil }
    return Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))
}

struct SlackReadTarget: Hashable {
    let team: String
    let channel: String
    let thread: String?

    var method: String { thread == nil ? "conversations.info" : "conversations.replies" }
    var parameters: [String: String] {
        if let thread { return ["channel": channel, "ts": thread, "limit": "1"] }
        return ["channel": channel]
    }
    func marker(in response: [String: Any]) -> String? {
        if let thread {
            return (response["messages"] as? [[String: Any]])?
                .first(where: { $0["ts"] as? String == thread })?["last_read"] as? String
        }
        guard let conversation = response["channel"] as? [String: Any],
              conversation["id"] as? String == channel else { return nil }
        return conversation["last_read"] as? String
    }
}

// 같은 대상은 15초 뒤에 재확인한다. 전체 HTTP 조회는 2초 간격이며,
// 스레드도 순환 조회한다. 실제 429 응답은 메서드별 Retry-After를 따른다.
struct SlackReadSchedule {
    private var nextChecks: [SlackReadTarget: Double] = [:]
    private var lastPrioritizedAt: [SlackReadTarget: Double] = [:]
    private var methodRetryAt: [String: Double] = [:]

    mutating func next(in targets: Set<SlackReadTarget>, now: Double) -> SlackReadTarget? {
        nextChecks = nextChecks.filter { targets.contains($0.key) }
        lastPrioritizedAt = lastPrioritizedAt.filter { targets.contains($0.key) }
        let eligible = targets.filter { (nextChecks[$0] ?? 0) <= now && (methodRetryAt[$0.method] ?? 0) <= now }
        let target = eligible.sorted {
            let left = nextChecks[$0] ?? 0, right = nextChecks[$1] ?? 0
            if left != right { return left < right }
            return ($0.channel + ":" + ($0.thread ?? "")) < ($1.channel + ":" + ($1.thread ?? ""))
        }.first
        guard let target else { return nil }
        nextChecks[target] = now + 15
        methodRetryAt[target.method] = now + 2
        return target
    }
    mutating func prioritize(_ targets: Set<SlackReadTarget>, now: Double) {
        for target in targets where now - (lastPrioritizedAt[target] ?? -.greatestFiniteMagnitude) >= 5 {
            // Prioritize one ordinary read request; never bypass method Retry-After.
            lastPrioritizedAt[target] = now
            nextChecks[target] = -1
        }
    }
    mutating func retry(_ target: SlackReadTarget, after delay: Double, now: Double, rateLimited: Bool) {
        nextChecks[target] = max(nextChecks[target] ?? 0, now + delay)
        if rateLimited { methodRetryAt[target.method] = max(methodRetryAt[target.method] ?? 0, now + delay) }
    }
}

struct SlackNotice {
    let team: String
    let channel: String
    let timestamp: String
    let user: String
    let text: String
    let isDM: Bool
    let isMention: Bool
    var senderName: String? = nil
    var isGroupDM: Bool = false
    var threadTimestamp: String? = nil
    var revisionTimestamp: String? = nil
    var isMyThread: Bool = false
    var isPersonal: Bool { isDM || isMention || isMyThread }
    var id: String { "slack:\(team):\(channel):\(timestamp)" }
    var notificationGroupID: String { "slack-group:\(team):\(channel):\(user):\(readTarget.thread ?? "channel")" }
    var readTarget: SlackReadTarget {
        SlackReadTarget(team: team, channel: channel,
                        thread: threadTimestamp == timestamp ? nil : threadTimestamp)
    }

    static func authorizedEvent(_ payload: [String: Any], userID: String, teamID: String) -> [String: Any]? {
        guard payload["type"] as? String == "event_callback",
              payload["team_id"] as? String == teamID,
              let authorizations = payload["authorizations"] as? [[String: Any]],
              authorizations.contains(where: { $0["user_id"] as? String == userID && $0["is_bot"] as? Bool == false }),
              let event = payload["event"] as? [String: Any], event["type"] as? String == "message" else { return nil }
        return event
    }
    static func parse(_ payload: [String: Any], userID: String, teamID: String, allowingOwnMessage: Bool = false) -> SlackNotice? {
        guard let event = authorizedEvent(payload, userID: userID, teamID: teamID) else { return nil }
        return message(event, userID: userID, teamID: teamID, allowingOwnMessage: allowingOwnMessage)
    }
    /// 메시지 본체를 알림으로 바꿈. 실시간 이벤트와 다시 가져온 기록이 같은 규칙을 씀.
    static func message(_ event: [String: Any], userID: String, teamID: String, allowingOwnMessage: Bool = false) -> SlackNotice? {
        guard event["hidden"] as? Bool != true,
              event["subtype"] == nil || ["file_share", "bot_message", "thread_broadcast", "me_message"].contains(event["subtype"] as? String ?? ""),
              let channel = event["channel"] as? String,
              let ts = event["ts"] as? String, ts.range(of: "^[0-9]{1,12}\\.[0-9]{1,6}$", options: .regularExpression) != nil,
              let text = event["text"] as? String else { return nil }
        let user = event["user"] as? String ?? event["bot_id"] as? String ?? ""
        guard !user.isEmpty, user != userID || allowingOwnMessage else { return nil }
        return SlackNotice(team: teamID, channel: channel, timestamp: ts, user: user,
                           text: text, isDM: ["im", "mpim"].contains(event["channel_type"] as? String ?? ""),
                           isMention: text.contains("<@\(userID)>"),
                           senderName: event["username"] as? String, isGroupDM: event["channel_type"] as? String == "mpim",
                           threadTimestamp: event["thread_ts"] as? String,
                           revisionTimestamp: (event["edited"] as? [String: Any])?["ts"] as? String)
    }
    /// 내가 Slack에 직접 쓴 메시지. Slack은 글을 쓴 대화·스레드의 읽음 위치를 그 글로 옮기므로
    /// 같은 대상의 이전 알림을 읽은 것으로 본다. API 읽음 위치가 늦거나 없을 때도 답장한 알림은 해제된다.
    static func ownMessageRead(_ payload: [String: Any], userID: String, teamID: String) -> (target: SlackReadTarget, timestamp: String)? {
        guard !userID.isEmpty,
              let own = parse(payload, userID: userID, teamID: teamID, allowingOwnMessage: true), own.user == userID else { return nil }
        return (own.readTarget, own.timestamp)
    }
    func matches(_ preferences: SlackPreferences) -> Bool {
        (isDM && preferences.directMessages) || (isMention && preferences.mentions)
            || (isMyThread && preferences.threadReplies) || preferences.channelIDs.contains(channel)
    }
    var nativeMessageURL: URL? {
        guard team.range(of: "^[TE][A-Z0-9]+$", options: .regularExpression) != nil,
              channel.range(of: "^[CDG][A-Z0-9]+$", options: .regularExpression) != nil,
              timestamp.range(of: "^[0-9]{1,12}\\.[0-9]{1,6}$", options: .regularExpression) != nil else { return nil }
        var components = URLComponents()
        components.scheme = "slack"
        components.host = "channel"
        components.queryItems = [URLQueryItem(name: "team", value: team), URLQueryItem(name: "id", value: channel),
                                 URLQueryItem(name: "message", value: timestamp)]
        if let threadTimestamp,
           threadTimestamp.range(of: "^[0-9]{1,12}\\.[0-9]{1,6}$", options: .regularExpression) != nil {
            components.queryItems?.append(URLQueryItem(name: "thread_ts", value: threadTimestamp))
        }
        return components.url
    }
    func payload(preferences: SlackPreferences, channels: [SlackChannel], userNames: [String: String] = [:],
                 sessionID: String? = nil, messageCount: Int = 1) -> StatePayload? {
        let channelName = channels.first { $0.id == channel }?.name
        let sender = userNames[user] ?? senderName ?? user
        var title = isGroupDM ? "그룹 DM" : (isDM ? "DM · " + sender : channelName.map { "#" + $0 } ?? "#" + channel)
        if sessionID != nil, !isDM || isGroupDM { title += " · " + sender }
        if messageCount > 1 { title += " +\(messageCount)" }
        var content = text
        for (id, name) in userNames { content = content.replacingOccurrences(of: "<@" + id + ">", with: "@" + name) }
        content = content.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
        let hiddenBody = messageCount > 1 ? "Slack에 새 메시지 \(messageCount)개가 도착했어요" : "Slack에 새 메시지가 도착했어요"
        let body = preferences.preview ? "@" + sender + " " + String(content.prefix(3000)) : hiddenBody
        let object: [String: Any] = ["state": "waving", "source": "slack", "sessionId": sessionID ?? id,
            "projectName": "Slack", "sessionTitle": title, "senderName": sender, "lastAssistantMessage": body,
            "updatedAtMs": (Double(timestamp) ?? 0) * 1000, "attention": true]
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(StatePayload.self, from: data)
    }
}

// 표시만 묶는다. 개별 메시지의 읽음 위치·삭제·수정과 중복 검사는 그대로 유지한다.
struct SlackNoticeGroup {
    let messages: [SlackNotice]
    private init(messages: [SlackNotice]) { self.messages = messages }
    var first: SlackNotice { messages[0] }
    var latest: SlackNotice { messages[messages.count - 1] }
    var id: String { latest.notificationGroupID }
    var messageIDs: Set<String> { Set(messages.map(\.id)) }
    static func grouped(_ notices: [SlackNotice]) -> [SlackNoticeGroup] {
        Dictionary(grouping: notices, by: \.notificationGroupID).values.map {
            SlackNoticeGroup(messages: $0.sorted { (slackTimestamp($0.timestamp) ?? 0) < (slackTimestamp($1.timestamp) ?? 0) })
        }.sorted {
            let left = slackTimestamp($0.latest.timestamp) ?? 0, right = slackTimestamp($1.latest.timestamp) ?? 0
            return left == right ? $0.id < $1.id : left > right
        }
    }
    func payload(preferences: SlackPreferences, channels: [SlackChannel], userNames: [String: String] = [:]) -> StatePayload? {
        latest.payload(preferences: preferences, channels: channels, userNames: userNames,
                       sessionID: id, messageCount: messages.count)
    }
}

// 수신 순서와 재전송 여부를 분리한다. 설정에 맞지 않는 이벤트도 재전송 중복에서 제외한다.
struct SlackInbox {
    private(set) var notices: [SlackNotice] = []
    private var seenIDs: Set<String> = []
    private var seenOrder: [String] = []
    private var readMarkers: [SlackReadTarget: Decimal] = [:]
    private mutating func remember(_ id: String) -> Bool {
        guard seenIDs.insert(id).inserted else { return false }
        seenOrder.append(id)
        if seenOrder.count > 2000 { seenIDs.remove(seenOrder.removeFirst()) }
        return true
    }
    mutating func accept(_ notice: SlackNotice, preferences: SlackPreferences) -> Bool {
        guard remember(notice.id) else { return false }
        guard notice.matches(preferences) else { return false }
        if let marker = readMarkers[notice.readTarget], let timestamp = slackTimestamp(notice.timestamp), timestamp <= marker { return false }
        notices.append(notice)
        notices.sort { (Double($0.timestamp) ?? 0) < (Double($1.timestamp) ?? 0) }
        // 채널의 새 글이 많아도 나에게 온 DM, 멘션, 내 스레드 답글은 밀려나지 않게 채널 글부터 오래된 순서로 버림.
        while notices.count > 100 { notices.remove(at: notices.firstIndex { !$0.isPersonal } ?? 0) }
        return true
    }
    mutating func filter(preferences: SlackPreferences) { notices.removeAll { !$0.matches(preferences) } }
    @discardableResult
    mutating func dismiss(_ ids: Set<String>) -> Bool {
        let count = notices.count
        notices.removeAll { ids.contains($0.id) }
        return notices.count != count
    }
    mutating func dismissNotifications(_ ids: Set<String>) -> Bool {
        let messageIDs = SlackNoticeGroup.grouped(notices).filter { ids.contains($0.id) }
            .reduce(into: ids) { $0.formUnion($1.messageIDs) }
        return dismiss(messageIDs)
    }
    mutating func applyMessageChange(_ payload: [String: Any], userID: String, teamID: String,
                                    preferences: SlackPreferences) -> Bool {
        guard let event = SlackNotice.authorizedEvent(payload, userID: userID, teamID: teamID),
              let channel = event["channel"] as? String else { return false }
        if event["subtype"] as? String == "message_deleted",
           let timestamp = event["deleted_ts"] as? String, slackTimestamp(timestamp) != nil {
            let id = "slack:\(teamID):\(channel):\(timestamp)"
            // 삭제가 먼저 도착해도 뒤늦게 받은 원문을 다시 표시하지 않는다.
            _ = remember(id)
            return dismiss([id])
        }
        guard event["subtype"] as? String == "message_changed",
              let message = event["message"] as? [String: Any],
              let timestamp = message["ts"] as? String, slackTimestamp(timestamp) != nil,
              let index = notices.firstIndex(where: { $0.team == teamID && $0.channel == channel && $0.timestamp == timestamp }),
              let text = message["text"] as? String else { return false }
        let previous = notices[index]
        let revision = event["event_ts"] as? String ?? (message["edited"] as? [String: Any])?["ts"] as? String ?? event["ts"] as? String
        guard let revision, let version = slackTimestamp(revision),
              version > (slackTimestamp(previous.revisionTimestamp ?? previous.timestamp) ?? 0) else { return false }
        if let author = message["user"] as? String, author != previous.user { return false }
        var updated = SlackNotice(team: previous.team, channel: previous.channel, timestamp: previous.timestamp,
                                  user: previous.user, text: text, isDM: previous.isDM,
                                  isMention: text.contains("<@\(userID)>"), senderName: previous.senderName,
                                  isGroupDM: previous.isGroupDM, threadTimestamp: previous.threadTimestamp)
        updated.revisionTimestamp = revision
        updated.isMyThread = previous.isMyThread
        if updated.matches(preferences) { notices[index] = updated }
        else { notices.remove(at: index) }
        return true
    }
    @discardableResult
    mutating func applyReadMarker(_ value: String, for target: SlackReadTarget) -> Bool {
        guard let marker = slackTimestamp(value) else { return false }
        if let previous = readMarkers[target], marker <= previous { return false }
        // 읽은 대상의 기록은 수신한 ID와 같은 상한으로 보관한다.
        if readMarkers.count >= 2000, readMarkers[target] == nil { readMarkers.removeAll() }
        readMarkers[target] = marker
        let count = notices.count
        notices.removeAll { $0.readTarget == target && slackTimestamp($0.timestamp).map { $0 <= marker } == true }
        return count != notices.count
    }
}

func slackVisibleConversationNoticeIDs(_ notices: [SlackNotice], windowTitle: String, team: String,
                                      workspace: String, channels: [SlackChannel], userNames: [String: String]) -> Set<String> {
    let candidates = notices.filter { $0.team == team && $0.readTarget.thread == nil }
    let matches = candidates.filter { notice in
        let name = notice.isDM
            ? (userNames[notice.user] ?? notice.senderName ?? "")
            : (channels.first { $0.id == notice.channel }?.name ?? "")
        guard !notice.isGroupDM else { return false }
        return slackWindowShowsConversation(windowTitle, name: name, workspace: workspace, isDM: notice.isDM)
    }
    // Names may collide. Never clear two distinct conversations from one title.
    guard Set(matches.map(\.channel)).count == 1 else { return [] }
    return Set(matches.map(\.id))
}

/// An explicit, one-message, three-minute self-DM probe for real read-cursor QA.
/// Normal launches never enable this; no credential or server read state is changed.
struct SlackReadProbe {
    let channel: String
    let text: String
    let expiresAt: TimeInterval
    private(set) var consumed = false
    static func fromArguments(_ args: [String], now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Self? {
        guard let flag = args.firstIndex(of: "--slack-read-probe"), args.count > flag + 2,
              args[flag + 1].range(of: "^D[A-Z0-9]{3,30}$", options: .regularExpression) != nil,
              let nonce = UUID(uuidString: args[flag + 2]) else { return nil }
        return Self(channel: args[flag + 1], text: "[Retto 읽음 테스트 \(nonce.uuidString.lowercased())]", expiresAt: now + 180)
    }
    func isActive(now: TimeInterval) -> Bool { !consumed && now <= expiresAt }
    mutating func consume(_ payload: [String: Any], userID: String, now: TimeInterval) -> Bool {
        guard isActive(now: now), !userID.isEmpty, let event = payload["event"] as? [String: Any],
              event["user"] as? String == userID, event["channel"] as? String == channel,
              event["channel_type"] as? String == "im", event["subtype"] == nil,
              (event["text"] as? String)?.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) == text else { return false }
        consumed = true
        return true
    }
}

// 상태와 수신 처리는 메인 큐에서만 변경한다. 재연결 전의 비동기 결과는 generation으로 제외한다.
final class SlackIntegration {
    var onChange: (() -> Void)?
    var onDiagnosticsChange: (() -> Void)?
    private var receivedEvents = 0
    private var acceptedEvents = 0
    private var lastEventDisposition = "none"
    private var lastReadEvidence: [String: String] = [:]
    /// 알림이 왜 남았는지·어떻게 해제됐는지 나중에 확인할 수 있게 최근 판정 20건을 남긴다. 본문은 넣지 않는다.
    private(set) var readHistory: [[String: String]] = []
    var diagnosticsSnapshot: [String: Any] {
        ["connection": String(describing: connectionState), "hasCredentials": hasCredentials,
         "receivedEvents": receivedEvents, "acceptedEvents": acceptedEvents,
         "selfReadProbeActive": readProbe?.isActive(now: ProcessInfo.processInfo.systemUptime) == true,
         "credentialRestorePending": restoringCredentials, "credentialRestoreTimedOut": credentialRestoreTimedOut,
         "lastEventDisposition": lastEventDisposition, "lastReadEvidence": lastReadEvidence, "readHistory": readHistory,
         "readIssue": readSyncIssue ?? "", "pending": notices.map {
             ["id": $0.id, "channel": $0.channel, "timestamp": $0.timestamp, "thread": $0.readTarget.thread ?? ""]
         }, "eventLog": eventLog, "connectionLog": connectionLog, "catchUp": catchUpReport]
    }
    /// 메시지마다 보낸 시각, 받은 시각, 레토에 처음 보인 시각. 본문과 보낸 사람은 넣지 않음. 늦게 뜬 원인을 찾는 데 씀.
    private(set) var eventLog: [[String: String]] = []
    /// 켤 때마다 토큰을 꺼내는 데 걸린 시간과 연결된 시각.
    private(set) var connectionLog: [[String: String]] = []
    private(set) var catchUpReport: [String: String] = [:]
    private var catchUpWorker: Task<Void, Never>?
    private var threadOwnership: [SlackReadTarget: (mine: Bool, at: Date)] = [:]
    private var dismissed: Set<String> = []
    private let persistsDismissals: Bool
    /// 내 스레드인지 확인하지 못했을 때 다시 묻기까지 쉬는 초.
    var threadCheckDelays: [Double] = [2, 15, 60]
    private static let dismissalsKey = "RettoSlackDismissed"
    private(set) var status = "연결되지 않음"
    private(set) var connectionState: IntegrationConnectionState = .disabled
    var connectionIssue: String? { connectionState.notice(service: "Slack") ?? readSyncIssue }
    var readSyncIssue: String? { readSyncIssues.values.sorted().first }
    private(set) var channels: [SlackChannel] = []
    private var inbox = SlackInbox()
    var notices: [SlackNotice] { inbox.notices }
    var groups: [SlackNoticeGroup] { SlackNoticeGroup.grouped(notices) }
    private(set) var userID = ""
    private(set) var teamID = ""
    private var workspaceName = ""
    private var userNames: [String: String] = [:]
    private var metadataPending: Set<String> = []
    private var metadataRetryAt: [String: Date] = [:]
    private var credentials: SlackCredentials?
    private var socket: URLSessionWebSocketTask?
    private var worker: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var readSyncWorker: Task<Void, Never>?
    private var readSchedule = SlackReadSchedule()
    private var readSyncIssues: [SlackReadTarget: String] = [:]
    private var generation = UUID()
    private let session: URLSession
    private let loadCredentials: () throws -> SlackCredentials?
    private var readProbe: SlackReadProbe?
    private var restoringCredentials = false
    private var credentialRestoreTimedOut = false
    private var credentialRestoreDeadline: DispatchWorkItem?
    private let credentialRestoreTimeout: TimeInterval
    var preferences = SlackPreferences.load() {
        didSet { preferences.save(); inbox.filter(preferences: preferences); onChange?() }
    }
    var payloads: [StatePayload] { groups.compactMap { $0.payload(preferences: preferences, channels: channels, userNames: userNames) } }
    var hasCredentials: Bool { credentials != nil }
    @discardableResult
    func dismissNotices(_ ids: Set<String>, reason: String = "dismissed") -> Bool {
        let before = notices
        guard inbox.dismissNotifications(ids) else { return false }
        let remaining = Set(notices.map(\.id))
        rememberDismissed(before.filter { !remaining.contains($0.id) })
        for target in Set(before.filter { !remaining.contains($0.id) }.map(\.readTarget)) {
            recordRead(target, result: reason, cleared: before.filter { $0.readTarget == target && !remaining.contains($0.id) }.count)
        }
        readSyncIssues = readSyncIssues.filter { target, _ in notices.contains { $0.readTarget == target } }
        onChange?()
        return true
    }
    /// 같은 대상·결과가 이어지면 한 줄로 합쳐 횟수만 늘린다. 막힌 알림이 기록 20건을 채우지 않게 한다.
    private func recordRead(_ target: SlackReadTarget, result: String, marker: String? = nil, cleared: Int = 0) {
        var entry = ["at": ISO8601DateFormatter().string(from: Date()), "channel": target.channel,
                     "thread": target.thread ?? "", "result": result, "cleared": String(cleared)]
        if let marker { entry["marker"] = marker }
        if cleared == 0, var last = readHistory.last,
           ["channel", "thread", "result", "marker"].allSatisfy({ last[$0] == entry[$0] }), last["cleared"] == "0" {
            last["at"] = entry["at"]; last["repeat"] = String((Int(last["repeat"] ?? "1") ?? 1) + 1)
            readHistory[readHistory.count - 1] = last
        } else {
            readHistory.append(entry)
            if readHistory.count > 20 { readHistory.removeFirst(readHistory.count - 20) }
        }
    }
    init(session: URLSession = .shared, loadCredentials: @escaping () throws -> SlackCredentials? = SlackKeychain.read,
         preferences: SlackPreferences? = nil, credentialRestoreTimeout: TimeInterval = 10, readProbe: SlackReadProbe? = nil) {
        self.session = session
        self.loadCredentials = loadCredentials
        self.credentialRestoreTimeout = max(0.05, credentialRestoreTimeout)
        self.readProbe = readProbe
        persistsDismissals = preferences == nil
        if persistsDismissals { dismissed = Set(UserDefaults.standard.stringArray(forKey: Self.dismissalsKey) ?? []) }
        if let preferences { self.preferences = preferences }
    }
    /// 지난 실행의 시각 기록을 이어 씀. 레토를 자주 다시 켜도 늦은 원인을 찾을 수 있게 함.
    func restoreLogs(from url: URL) {
        guard let data = try? Data(contentsOf: url), data.count <= 512 * 1024,
              let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        eventLog = Array((old["eventLog"] as? [[String: String]] ?? []).suffix(Self.eventLogLimit))
        connectionLog = Array((old["connectionLog"] as? [[String: String]] ?? []).suffix(Self.connectionLogLimit))
    }
    private static let eventLogLimit = 100
    private static let connectionLogLimit = 20
    private static func stamp(_ date: Date = Date()) -> String { ISO8601DateFormatter().string(from: date) }
    private func logConnection(_ values: [String: String], new: Bool = false) {
        if new || connectionLog.isEmpty { connectionLog.append(["startedAt": Self.stamp()]) }
        connectionLog[connectionLog.count - 1].merge(values) { $1 }
        connectionLog = Array(connectionLog.suffix(Self.connectionLogLimit))
    }
    private func logEvent(_ notice: SlackNotice, via: String) {
        // 다시 켤 때마다 같은 메시지를 또 적으면 처음 받은 기록이 밀려남.
        guard !eventLog.contains(where: { $0["channel"] == notice.channel && $0["timestamp"] == notice.timestamp }) else { return }
        let delay = Date().timeIntervalSince1970 - (Double(notice.timestamp) ?? 0)
        eventLog.append(["channel": notice.channel, "timestamp": notice.timestamp, "via": via,
                         "receivedAt": Self.stamp(), "delaySeconds": String(format: "%.1f", delay)])
        if eventLog.count > Self.eventLogLimit { eventLog.removeFirst(eventLog.count - Self.eventLogLimit) }
    }
    /// 시험용. 레토를 다시 켠 것처럼 받은 목록만 비움. 지운 기록은 남음.
    func forgetInboxForTesting() { inbox = SlackInbox() }
    func forgetThreadsForTesting() { threadOwnership = [:] }
    /// 레토 말풍선에 이 묶음이 보였음.
    func noteShown(groupID: String) {
        guard let group = groups.first(where: { $0.id == groupID }) else { return }
        let keys = Set(group.messages.map { $0.channel + ":" + $0.timestamp })
        var changed = false
        for index in eventLog.indices where eventLog[index]["shownAt"] == nil
            && keys.contains((eventLog[index]["channel"] ?? "") + ":" + (eventLog[index]["timestamp"] ?? "")) {
            eventLog[index]["shownAt"] = Self.stamp(); changed = true
        }
        if changed { onDiagnosticsChange?() }
    }

    /// 레토에서 지운 알림은 Slack 에서 안 읽음이어도 다시 켤 때 되살리지 않음. 메시지 ID(대화 ID 와 시각)만 7일 보관함.
    /// 채널별 마지막 시각으로 기억하면 한 사람 것을 지울 때 같은 채널의 다른 사람 글까지 가려짐.
    private func rememberDismissed(_ removed: [SlackNotice]) {
        guard !removed.isEmpty else { return }
        let cutoff = Date().timeIntervalSince1970 - 7 * 86400
        dismissed = dismissed.union(removed.map(\.id)).filter { (Double($0.split(separator: ":").last ?? "") ?? 0) >= cutoff }
        if persistsDismissals { UserDefaults.standard.set(dismissed.sorted(), forKey: Self.dismissalsKey) }
    }

    func restore() {
        guard !restoringCredentials else { return }
        restoringCredentials = true; credentialRestoreTimedOut = false
        let current = generation
        let load = loadCredentials
        let asked = Date()
        logConnection([:], new: true)
        connectionState = .connecting
        status = "Slack 키체인 확인 중…"
        onChange?()
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.generation == current, self.restoringCredentials else { return }
            self.credentialRestoreTimedOut = true
            self.connectionState = .failed
            self.status = "Slack 키체인 확인이 지연되고 있습니다. macOS의 키체인 접근 대화상자와 맥 잠금 상태를 확인해 주세요. 기존 요청을 기다리는 중이며 중복 요청하지 않습니다."
            self.onChange?()
        }
        credentialRestoreDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + credentialRestoreTimeout, execute: deadline)
        // 앱 업데이트 후 키체인 승인을 기다려도 Codex 상태 감시와 화면은 계속 동작한다.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try load() }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current else { return }
                self.restoringCredentials = false; self.credentialRestoreTimedOut = false
                self.credentialRestoreDeadline?.cancel(); self.credentialRestoreDeadline = nil
                self.logConnection(["keychainSeconds": String(format: "%.1f", Date().timeIntervalSince(asked))])
                switch result {
                case .success(let saved):
                    self.credentials = saved
                    if saved != nil { self.start() }
                    else { self.connectionState = .disabled; self.status = "연결되지 않음"; self.onChange?() }
                case .failure(let error):
                    self.status = error.localizedDescription
                    self.connectionState = .failed
                    self.onChange?()
                }
            }
        }
    }
    func reconnect() {
        if credentials != nil { start() } else { restore() }
    }
    func connect(userToken: String, appToken: String) throws {
        let value = (credentials ?? SlackCredentials(userToken: "", appToken: "")).updating(userToken: userToken, appToken: appToken)
        guard value.userToken.hasPrefix("xoxp-"), value.appToken.hasPrefix("xapp-"),
              !value.userToken.contains(where: { $0.isWhitespace }), !value.appToken.contains(where: { $0.isWhitespace }) else { throw SlackFailure.invalidTokens }
        try SlackKeychain.write(value)
        stop()
        credentials = value
        inbox = SlackInbox(); channels = []; userNames = [:]; readHistory = []
        start()
    }
    func disconnect() throws {
        try SlackKeychain.delete()
        stop()
        credentials = nil
        dismissed = []; threadOwnership = [:]
        if persistsDismissals { UserDefaults.standard.removeObject(forKey: Self.dismissalsKey) }
        inbox = SlackInbox(); channels = []; userNames = [:]; userID = ""; teamID = ""; readHistory = []
        connectionState = .disabled
        status = "연결 해제됨 · 이 맥에 저장한 토큰을 삭제했습니다"
        onChange?()
    }
    func stop() {
        generation = UUID()
        restoringCredentials = false; credentialRestoreTimedOut = false
        credentialRestoreDeadline?.cancel(); credentialRestoreDeadline = nil
        metadataPending = []; metadataRetryAt = [:]
        catchUpWorker?.cancel(); catchUpWorker = nil
        worker?.cancel(); heartbeat?.cancel(); readSyncWorker?.cancel(); readSyncWorker = nil
        readSchedule = SlackReadSchedule(); readSyncIssues = [:]
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }
    func start() {
        stop()
        guard let credentials else { return }
        let current = generation
        connectionState = .connecting
        status = "Slack 연결 중…"; onChange?()
        worker = Task { @MainActor [weak self] in
            guard let self else { return }
            var delay: Double = 1
            while !Task.isCancelled && self.generation == current {
                do {
                    let auth = try await self.call("auth.test", token: credentials.userToken)
                    guard self.generation == current, !Task.isCancelled else { return }
                    guard let user = auth["user_id"] as? String, let team = auth["team_id"] as? String else { throw SlackFailure.response }
                    self.userID = user; self.teamID = team
                    self.workspaceName = auth["team"] as? String ?? ""
                    // Read-only HTTP sync remains alive while Socket Mode reconnects.
                    if self.readSyncWorker == nil { self.startReadSync(generation: current) }
                    // 먼저 이벤트 수신을 시작한다. 채널 목록은 별도 요청으로 갱신한다.
                    let connection = try await self.call("apps.connections.open", token: credentials.appToken)
                    guard self.generation == current, !Task.isCancelled else { return }
                    guard let rawURL = connection["url"] as? String, let url = URL(string: rawURL),
                          url.scheme == "wss", let host = url.host, host == "wss.slack.com" || host.hasSuffix(".slack.com") else { throw SlackFailure.response }
                    let ws = self.session.webSocketTask(with: url)
                    self.socket = ws; ws.resume()
                    self.heartbeat = Task { @MainActor [weak self, weak ws] in
                        while !Task.isCancelled {
                            do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { return }
                            guard !Task.isCancelled, let self, self.generation == current, let ws else { return }
                            ws.sendPing { error in
                                if error != nil { ws.cancel(with: .goingAway, reason: nil) }
                            }
                        }
                    }
                    while !Task.isCancelled && self.generation == current {
                        let frame = try await ws.receive()
                        guard self.generation == current, !Task.isCancelled else { return }
                        let data: Data
                        switch frame { case .string(let value): data = Data(value.utf8); case .data(let value): data = value; @unknown default: continue }
                        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                        if let envelope = object["envelope_id"] as? String {
                            let ack = try JSONSerialization.data(withJSONObject: ["envelope_id": envelope])
                            try await ws.send(.data(ack))
                            guard self.generation == current, !Task.isCancelled else { return }
                        }
                        switch object["type"] as? String {
                        case "hello":
                            delay = 1
                            self.connectionState = .connected
                            self.status = "연결됨 · \(auth["team"] as? String ?? "Slack") · 새 메시지 수신 대기"
                            self.logConnection([self.connectionLog.last?["connectedAt"] == nil ? "connectedAt" : "reconnectedAt": Self.stamp()])
                            self.onChange?()
                            Task { @MainActor [weak self] in await self?.refreshChannels() }
                            // 꺼져 있거나 끊긴 동안 온 메시지를 가져옴. 이제부터 오는 것은 소켓이 받으므로 빈틈이 없음.
                            self.catchUpWorker?.cancel()
                            self.catchUpWorker = Task { @MainActor [weak self] in await self?.catchUpUntilDone() }
                        case "disconnect": throw SlackFailure.response
                        case "events_api":
                            if let payload = object["payload"] as? [String: Any] { self.accept(payload) }
                        default: break
                        }
                    }
                } catch {
                    guard self.generation == current, !Task.isCancelled else { return }
                    self.heartbeat?.cancel()
                    self.socket?.cancel(with: .goingAway, reason: nil); self.socket = nil
                    let failure = error as? SlackFailure
                    self.connectionState = failure?.retryDelay == nil && failure != nil ? .failed : .reconnecting
                    self.status = failure?.localizedDescription ?? "Slack 연결이 끊겼습니다. 자동으로 다시 연결합니다."
                    self.onChange?()
                    if let failure, failure.retryDelay == nil { return }
                    let wait = max(delay, failure?.retryDelay ?? 5)
                    do { try await Task.sleep(nanoseconds: UInt64(min(wait, 3600) * 1_000_000_000)) } catch { return }
                    delay = min(delay * 2, 60)
                }
            }
        }
    }
    func accept(_ payload: [String: Any]) {
        receivedEvents += 1
        defer { onDiagnosticsChange?() }
        if inbox.applyMessageChange(payload, userID: userID, teamID: teamID, preferences: preferences) {
            lastEventDisposition = "message-update"
            onChange?()
            return
        }
        lastEventDisposition = "filtered-or-duplicate"
        if let event = payload["event"] as? [String: Any], event["user"] as? String == userID {
            lastEventDisposition = "own-message-excluded"
        }
        let authorized = SlackNotice.authorizedEvent(payload, userID: userID, teamID: teamID) != nil
        let probe = authorized ? (readProbe?.consume(payload, userID: userID, now: ProcessInfo.processInfo.systemUptime) ?? false) : false
        if !probe, let own = SlackNotice.ownMessageRead(payload, userID: userID, teamID: teamID) {
            // 내가 쓴 글과 답한 스레드는 이제부터 내 스레드.
            rememberThread(SlackReadTarget(team: teamID, channel: own.target.channel, thread: own.target.thread ?? own.timestamp), mine: true)
            let before = notices.count
            if inbox.applyReadMarker(own.timestamp, for: own.target) {
                recordRead(own.target, result: "own-message", marker: own.timestamp, cleared: before - notices.count)
                readSyncIssues = readSyncIssues.filter { target, _ in notices.contains { $0.readTarget == target } }
                onChange?()
            }
            return
        }
        guard var notice = SlackNotice.parse(payload, userID: userID, teamID: teamID, allowingOwnMessage: probe) else { return }
        // 받은 시점의 연결 세대로 조회한다. 그 사이 연결을 끊거나 다시 이었으면 이전 메시지의 조회를 하지 않는다.
        let current = generation
        if notice.readTarget.thread != nil {
            if notice.isMention { rememberThread(notice.readTarget, mine: true) }
            if let known = threadOwnership[notice.readTarget], Date().timeIntervalSince(known.at) < 600 { notice.isMyThread = known.mine }
            else if !notice.matches(preferences), preferences.threadReplies {
                let startedByMe = (payload["event"] as? [String: Any])?["parent_user_id"] as? String == userID
                lastEventDisposition = "checking-thread"
                Task { @MainActor [weak self] in
                    await self?.acceptThreadReply(notice, startedByMe: startedByMe, generation: current)
                }
                return
            }
        }
        deliver(notice, probe: probe, generation: current)
    }
    private func deliver(_ notice: SlackNotice, probe: Bool = false, generation current: UUID) {
        guard inbox.accept(notice, preferences: preferences) else { return }
        acceptedEvents += 1; lastEventDisposition = probe ? "accepted-read-probe" : "accepted"
        logEvent(notice, via: "live")
        onChange?()
        Task { @MainActor [weak self] in await self?.resolveMetadata(for: notice, generation: current) }
    }
    private func rememberThread(_ target: SlackReadTarget, mine: Bool) {
        if threadOwnership.count >= 1000 { threadOwnership.removeAll() }
        threadOwnership[target] = (mine, Date())
    }
    /// 고르지 않은 채널의 스레드 답글. 내 스레드인지 Slack 에 물어본 뒤 받음.
    /// 끝내 확인하지 못한 답글은 "본 것" 으로 적지 않음. 다음 연결 때 다시 가져올 수 있어야 함.
    @MainActor
    private func acceptThreadReply(_ notice: SlackNotice, startedByMe: Bool, generation current: UUID) async {
        guard let credentials, let thread = notice.readTarget.thread else { return }
        var mine: Bool? = nil
        for attempt in 0..<threadCheckDelays.count + 1 where mine == nil {
            guard generation == current else { return }
            if let known = threadOwnership[notice.readTarget], Date().timeIntervalSince(known.at) < 600 { mine = known.mine; break }
            do {
                let page = try await call("conversations.replies", token: credentials.userToken, parameters: notice.readTarget.parameters)
                guard let parent = (page["messages"] as? [[String: Any]])?.first(where: { $0["ts"] as? String == thread }) else { break }
                mine = slackThreadIsMine(parent, userID: userID)
            } catch {
                guard attempt < threadCheckDelays.count else { break }
                var wait = threadCheckDelays[attempt]
                if case .rateLimit(let seconds)? = error as? SlackFailure { wait = max(wait, min(seconds, 120)) }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
        guard generation == current else { return }
        if let mine { rememberThread(notice.readTarget, mine: mine) }
        else if !startedByMe {
            lastEventDisposition = "thread-check-failed"
            onDiagnosticsChange?()
            return
        }
        var resolved = notice
        resolved.isMyThread = mine ?? true
        deliver(resolved, generation: current)
        onDiagnosticsChange?()
    }

    /// 실패한 대화가 있으면 조금 뒤 다시 돎. 이미 가져온 것은 중복으로 걸러짐.
    @MainActor
    private func catchUpUntilDone() async {
        for wait in [0, 60, 300] as [Double] {
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            await catchUp()
            if (Int(catchUpReport["failures"] ?? "") ?? 0) == 0 { return }
        }
    }

    /// 안 읽은 메시지를 다시 가져옴. 연결될 때마다 한 번 돎. 메시지는 메모리에만 두고 Slack 의 읽음 상태는 바꾸지 않음.
    @MainActor
    func catchUp() async {
        guard let credentials, !userID.isEmpty else { return }
        let current = generation, me = userID, team = teamID, began = Date()
        let now = began.timeIntervalSince1970
        let oldest = String(format: "%.6f", now - slackCatchUpMessageAge)
        let oldestParent = String(format: "%.6f", now - slackCatchUpThreadAge)
        let latest = String(format: "%.6f", now + 60)
        var requests = 0, restored = 0, failures = 0, checked = 0, unknown = 0, skipped = 0, threadCount = 0, lastError = ""
        // 처음 30번은 바로 묻고, 그 뒤로는 메서드별 분당 한도(50회) 안에서 천천히 물음. 429 면 Slack 이 알려 준 만큼 쉼.
        func ask(_ method: String, _ parameters: [String: String]) async throws -> [String: Any] {
            for attempt in 0..<3 {
                try Task.checkCancellation()
                requests += 1
                try await Task.sleep(nanoseconds: requests <= 30 ? 50_000_000 : 1_300_000_000)
                guard generation == current else { throw CancellationError() }
                do {
                    let result = try await call(method, token: credentials.userToken, parameters: parameters)
                    guard generation == current else { throw CancellationError() }
                    return result
                } catch SlackFailure.rateLimit(let seconds) where attempt < 2 {
                    try await Task.sleep(nanoseconds: UInt64(min(max(1, seconds), 120) * 1_000_000_000))
                } catch is URLError where attempt < 2 && !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
            throw SlackFailure.response
        }
        /// 200개를 넘으면 세 쪽까지 이어 읽음. 어느 쪽부터 주든 빠지지 않게 함.
        func messages(_ method: String, _ parameters: [String: String]) async throws -> [[String: Any]] {
            var all: [[String: Any]] = [], cursor = ""
            for _ in 0..<3 {
                let page = try await ask(method, parameters.merging(["limit": "200", "latest": latest, "cursor": cursor]) { $1 })
                all += page["messages"] as? [[String: Any]] ?? []
                cursor = (page["response_metadata"] as? [String: Any])?["next_cursor"] as? String ?? ""
                if cursor.isEmpty { break }
            }
            return all
        }
        func report(_ state: String) {
            catchUpReport = ["state": state, "at": Self.stamp(began), "seconds": String(format: "%.1f", Date().timeIntervalSince(began)),
                             "conversations": String(checked), "requests": String(requests), "restored": String(restored), "failures": String(failures),
                             "threads": String(threadCount), "noReadPosition": String(unknown), "skipped": String(skipped), "error": lastError]
            onDiagnosticsChange?()
        }
        do {
            report("running")
            var conversations: [SlackConversation] = []
            var cursor = "", types = "public_channel,private_channel,im,mpim"
            repeat {
                let page: [String: Any]
                do { page = try await ask("users.conversations", ["types": types, "exclude_archived": "true", "limit": "200", "cursor": cursor]) }
                catch SlackFailure.api("missing_scope") where types.contains("im") {
                    // DM 읽기 권한 없이 만든 예전 연결. 채널만이라도 확인함.
                    types = "public_channel,private_channel"; cursor = ""; conversations = []; lastError = "missing_scope"
                    page = try await ask("users.conversations", ["types": types, "exclude_archived": "true", "limit": "200"])
                }
                conversations += (page["channels"] as? [[String: Any]] ?? []).compactMap(SlackConversation.init)
                cursor = (page["response_metadata"] as? [String: Any])?["next_cursor"] as? String ?? ""
            } while !cursor.isEmpty && conversations.count < 1000
            let ordered = SlackConversation.ordered(conversations, preferences: preferences)
            skipped = max(0, ordered.count - 300)
            for conversation in ordered.prefix(300) {
                do {
                    let history: [[String: Any]]
                    do { history = try await messages("conversations.history", ["channel": conversation.id, "oldest": oldestParent]) }
                    catch SlackFailure.api("channel_not_found") {
                        // 목록에는 있지만 열 수 없는 대화. 다시 물어도 같으므로 실패로 세지 않음.
                        skipped += 1
                        continue
                    }
                    checked += 1
                    let roots = slackUnreadCandidates(history, in: conversation, thread: nil, userID: me, teamID: team, oldest: oldest)
                        .filter { $0.matches(preferences) }
                    let threads = history.filter { parent in
                        guard let latest = slackTimestamp(parent["latest_reply"] as? String ?? ""), latest > (slackTimestamp(oldest) ?? 0) else { return false }
                        if let read = slackTimestamp(parent["last_read"] as? String ?? ""), read >= latest { return false }
                        return conversation.isDM || preferences.channelIDs.contains(conversation.id) || slackThreadMayBeMine(parent, userID: me)
                    }
                    guard !roots.isEmpty || !threads.isEmpty else { continue }
                    let target = SlackReadTarget(team: team, channel: conversation.id, thread: nil)
                    // 읽음 위치를 모르면 이미 읽은 것까지 띄우게 되므로 건너뜀.
                    guard let read = target.marker(in: try await ask(target.method, target.parameters)) else { unknown += 1; continue }
                    var found = slackUnread(roots, messages: history, marker: read, dismissed: dismissed, userID: me)
                    for parent in threads {
                        guard let thread = parent["ts"] as? String else { continue }
                        threadCount += 1
                        let threadTarget = SlackReadTarget(team: team, channel: conversation.id, thread: thread)
                        let since = parent["last_read"] as? String ?? read
                        let from = (slackTimestamp(since) ?? 0) > (slackTimestamp(oldest) ?? 0) ? since : oldest
                        let replies = try await messages("conversations.replies", ["channel": conversation.id, "ts": thread, "oldest": from])
                        let head = replies.first { $0["ts"] as? String == thread } ?? parent
                        let mine = slackThreadIsMine(head, userID: me)
                        rememberThread(threadTarget, mine: mine)
                        // 팔로우하지 않는 스레드는 Slack 이 읽음 위치를 주지 않음. 이미 본 답글이 켤 때마다 다시 뜨므로 가져오지 않음.
                        guard let threadRead = head["last_read"] as? String ?? parent["last_read"] as? String else {
                            if mine { unknown += 1 }
                            continue
                        }
                        let candidates = slackUnreadCandidates(replies, in: conversation, thread: thread, userID: me, teamID: team, oldest: oldest)
                            .map { reply -> SlackNotice in var reply = reply; reply.isMyThread = mine; return reply }
                            .filter { $0.matches(preferences) }
                        found += slackUnread(candidates, messages: replies, marker: threadRead,
                                             dismissed: dismissed, userID: me)
                    }
                    let accepted = found.filter { inbox.accept($0, preferences: preferences) }
                    // 상한 100개를 넘어 바로 버려진 것은 가져온 수에 넣지 않음.
                    let kept = Set(notices.map(\.id)), added = accepted.filter { kept.contains($0.id) }
                    skipped += accepted.count - added.count
                    guard !added.isEmpty else { continue }
                    restored += added.count
                    for notice in added { logEvent(notice, via: "catch-up") }
                    report("running")
                    onChange?()
                    for notice in added { Task { @MainActor [weak self] in await self?.resolveMetadata(for: notice, generation: current) } }
                } catch let failure as SlackFailure {
                    failures += 1
                    if case .api(let code) = failure {
                        lastError = code
                        if code != "missing_scope", failure.retryDelay == nil { throw failure }
                    } else { lastError = "response" }
                } catch let failure as URLError where !Task.isCancelled {
                    // 대화 하나가 실패해도 나머지는 계속 봄. 잠시 뒤 다시 돌 때 채움.
                    failures += 1; lastError = "network \(failure.code.rawValue)"
                }
            }
            guard generation == current else { return }
            report(failures == 0 && unknown == 0 && skipped == 0 && lastError.isEmpty ? "done" : "partial")
        } catch {
            guard generation == current, !Task.isCancelled else { return }
            failures += 1
            if case .api(let code)? = error as? SlackFailure { lastError = code } else if lastError.isEmpty { lastError = "network" }
            report("failed")
        }
    }
    func visibleConversationNoticeIDs(windowTitle: String) -> Set<String> {
        slackVisibleConversationNoticeIDs(notices, windowTitle: windowTitle, team: teamID,
                                          workspace: workspaceName, channels: channels, userNames: userNames)
    }
    /// 정확히 식별한 DM 창을 확인한 시점의 메시지만 해제한다. 서버 읽음 위치는 변경하지 않는다.
    @discardableResult
    func acknowledgeVisibleDirectMessages(_ noticeIDs: Set<String>) -> Bool {
        let ids = Set(notices.filter {
            noticeIDs.contains($0.id) && $0.team == teamID && $0.isDM && !$0.isGroupDM && $0.readTarget.thread == nil
        }.map(\.id))
        return dismissNotices(ids, reason: "window-title")
    }
    func prioritizeReadSync(_ noticeIDs: Set<String>) {
        let targets = Set(notices.filter { noticeIDs.contains($0.id) && $0.team == teamID }.map(\.readTarget))
        readSchedule.prioritize(targets, now: ProcessInfo.processInfo.systemUptime)
    }
    private func startReadSync(generation current: UUID) {
        readSyncWorker?.cancel()
        readSyncWorker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.generation == current else { return }
                await self.refreshReadState()
                // 읽음 동기화 요청은 분당 최대 30회로 제한한다.
                do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            }
        }
    }
    @MainActor
    private func refreshReadState() async {
        guard let credentials, !userID.isEmpty else { return }
        let current = generation
        let previousIssue = readSyncIssue
        let targets = Set(notices.filter { $0.team == teamID }.map(\.readTarget))
        readSyncIssues = readSyncIssues.filter { targets.contains($0.key) }
        guard let target = readSchedule.next(in: targets, now: ProcessInfo.processInfo.systemUptime) else {
            if previousIssue != readSyncIssue { onChange?() }
            return
        }
        var changed = false
        lastReadEvidence = ["channel": target.channel, "thread": target.thread ?? "", "result": "requested"]
        onDiagnosticsChange?()
        do {
            let result = try await call(target.method, token: credentials.userToken, parameters: target.parameters)
            guard generation == current, !Task.isCancelled else { return }
            if let marker = target.marker(in: result), slackTimestamp(marker) != nil {
                let before = notices.count
                changed = inbox.applyReadMarker(marker, for: target)
                lastReadEvidence["result"] = "read-marker"; lastReadEvidence["marker"] = marker
                recordRead(target, result: "read-marker", marker: marker, cleared: before - notices.count)
                readSyncIssues.removeValue(forKey: target)
            } else {
                lastReadEvidence["result"] = "missing-marker"
                recordRead(target, result: "missing-marker")
                readSyncIssues[target] = "Slack에서 읽음 위치를 제공하지 않아 일부 알림을 유지합니다."
            }
        } catch {
            guard generation == current, !Task.isCancelled else { return }
            lastReadEvidence["result"] = "read-error"
            let failure = error as? SlackFailure
            if case .api(let code)? = failure { recordRead(target, result: "read-error:" + code) }
            else { recordRead(target, result: failure == nil ? "read-error:network" : "read-error") }
            let limited: Bool
            if case .rateLimit? = failure { limited = true } else { limited = false }
            let delay = failure?.retryDelay ?? 300
            readSchedule.retry(target, after: max(15, delay), now: ProcessInfo.processInfo.systemUptime, rateLimited: limited)
            if case .api("missing_scope")? = failure {
                readSyncIssues[target] = "Slack 읽음 동기화 권한이 부족합니다. 연결 안내의 im:read·mpim:read 등을 추가하고 Slack 앱을 다시 설치해 주세요."
            } else {
                readSyncIssues[target] = "Slack 읽음 상태를 확인하지 못했습니다. 알림을 유지하며 다시 확인합니다."
            }
        }
        onDiagnosticsChange?()
        if changed || previousIssue != readSyncIssue { onChange?() }
    }
    @MainActor
    private func resolveMetadata(for notice: SlackNotice, generation current: UUID) async {
        guard let credentials, generation == current else { return }
        var requests: [(String, String, [String: String])] = []
        var ids: Set<String> = [notice.user]
        if let regex = try? NSRegularExpression(pattern: "<@([A-Z0-9]+)>") {
            let range = NSRange(notice.text.startIndex..., in: notice.text)
            for match in regex.matches(in: notice.text, range: range).prefix(10) {
                if let range = Range(match.range(at: 1), in: notice.text) { ids.insert(String(notice.text[range])) }
            }
        }
        for id in ids where userNames[id] == nil && !id.hasPrefix("B") {
            requests.append(("user:" + id, "users.info", ["user": id]))
        }
        if !notice.isDM && !channels.contains(where: { $0.id == notice.channel }) {
            requests.append(("channel:" + notice.channel, "conversations.info", ["channel": notice.channel]))
        }
        for (key, method, parameters) in requests {
            guard generation == current else { return }
            if metadataPending.contains(key) || (metadataRetryAt[key] ?? .distantPast) > Date() { continue }
            metadataPending.insert(key)
            do {
                let result = try await call(method, token: credentials.userToken, parameters: parameters)
                guard generation == current else { return }
                if method == "users.info", let user = result["user"] as? [String: Any], let id = user["id"] as? String {
                    let profile = user["profile"] as? [String: Any] ?? [:]
                    let names = [profile["display_name"], profile["real_name"], user["name"]].compactMap { $0 as? String }
                    if let name = names.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                        if userNames.count >= 1000 { userNames.removeAll() }
                        userNames[id] = name
                    }
                } else if let channel = result["channel"] as? [String: Any], let id = channel["id"] as? String, let name = channel["name"] as? String,
                          !channels.contains(where: { $0.id == id }) {
                    channels.append(SlackChannel(id: id, name: name))
                }
                metadataPending.remove(key)
                onChange?()
            } catch {
                guard generation == current else { return }
                metadataPending.remove(key)
                let wait = (error as? SlackFailure)?.retryDelay ?? 300
                metadataRetryAt[key] = Date().addingTimeInterval(max(60, wait))
            }
        }
    }
    @MainActor
    func refreshChannels() async {
        guard let credentials, !userID.isEmpty else { return }
        let current = generation
        do {
            var cursor = ""
            var result: [SlackChannel] = []
            repeat {
                let page = try await call("users.conversations", token: credentials.userToken,
                    parameters: ["types": "public_channel,private_channel", "exclude_archived": "true", "limit": "200", "cursor": cursor])
                guard generation == current, !Task.isCancelled else { return }
                for item in page["channels"] as? [[String: Any]] ?? [] {
                    if let id = item["id"] as? String, let name = item["name"] as? String { result.append(SlackChannel(id: id, name: name)) }
                }
                cursor = (page["response_metadata"] as? [String: Any])?["next_cursor"] as? String ?? ""
            } while !cursor.isEmpty
            channels = result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            onChange?()
        } catch {
            guard generation == current else { return }
            status = "채널 목록을 불러오지 못했습니다. DM·멘션 수신은 유지됩니다. 권한을 확인하고 목록을 새로고침해 주세요."
            onChange?()
        }
    }
    func nativeMessageURL(for notice: SlackNotice) throws -> URL {
        guard notice.team == teamID, let url = notice.nativeMessageURL else { throw SlackFailure.response }
        return url
    }
    private func call(_ method: String, token: String, parameters: [String: String] = [:]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://slack.com/api/" + method)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SlackFailure.response }
        if http.statusCode == 429 { throw SlackFailure.rateLimit(Double(http.value(forHTTPHeaderField: "Retry-After") ?? "30") ?? 30) }
        guard http.statusCode == 200, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw SlackFailure.response }
        guard object["ok"] as? Bool == true else { throw SlackFailure.api(object["error"] as? String ?? "unknown") }
        return object
    }
}
