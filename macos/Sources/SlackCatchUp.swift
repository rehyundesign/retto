// 레토가 꺼져 있거나 연결이 끊긴 동안 온 Slack 메시지를 고르는 규칙.
//
// 받은 알림은 메모리에만 있어서 레토를 다시 켜면 모두 사라졌음. 2026-12-28 에는 새 버전을 설치하느라 하루에 12번 다시 켜져,
// 안 읽은 메시지가 Slack 에는 남아 있는데 레토에는 하나도 없었음. 요청은 SlackIntegration.catchUp 이 보내고 여기는 판단만 함.

import Foundation

/// 이보다 오래된 메시지는 안 읽었어도 가져오지 않음. 주말을 넘긴 월요일까지는 보임.
let slackCatchUpMessageAge: TimeInterval = 3 * 86400
/// 스레드를 찾을 때 거슬러 보는 첫 글의 나이.
let slackCatchUpThreadAge: TimeInterval = 7 * 86400

struct SlackConversation {
    let id: String
    let type: String
    var isDM: Bool { type != "channel" }

    init?(_ item: [String: Any]) {
        guard let id = item["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        type = item["is_im"] as? Bool == true ? "im" : item["is_mpim"] as? Bool == true ? "mpim" : "channel"
    }

    /// 알림이 나올 수 있는 대화만, 급한 것부터. DM, 고른 채널, 나머지 채널 순서.
    static func ordered(_ all: [SlackConversation], preferences: SlackPreferences) -> [SlackConversation] {
        func rank(_ item: SlackConversation) -> Int? {
            if preferences.channelIDs.contains(item.id) { return 1 }
            if item.isDM { return preferences.directMessages ? 0 : (preferences.mentions || preferences.threadReplies ? 2 : nil) }
            return preferences.mentions || preferences.threadReplies ? 2 : nil
        }
        return all.compactMap { item in rank(item).map { (item, $0) } }.sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }.map(\.0)
    }
}

/// 내 스레드인가. Slack 이 팔로우 여부를 주면 그대로 따름(알림을 끈 스레드는 빠짐). 없으면 내가 썼거나 답한 스레드.
func slackThreadIsMine(_ parent: [String: Any], userID: String) -> Bool {
    if let subscribed = parent["subscribed"] as? Bool { return subscribed }
    return parent["user"] as? String == userID || (parent["reply_users"] as? [String] ?? []).contains(userID)
}

/// 내 스레드일 수 있나. 기록에는 답한 사람이 몇 명만 적혀 와서, 다 적히지 않았으면 스레드를 직접 열어 확인함.
func slackThreadMayBeMine(_ parent: [String: Any], userID: String) -> Bool {
    if slackThreadIsMine(parent, userID: userID) { return true }
    guard parent["subscribed"] == nil else { return false }
    return (parent["reply_users_count"] as? Int ?? 0) > (parent["reply_users"] as? [String] ?? []).count
}

/// 기록에서 알림이 될 수 있는 다른 사람의 메시지. thread 가 nil 이면 대화 본문 글만, 있으면 그 스레드의 답글만.
func slackUnreadCandidates(_ messages: [[String: Any]], in conversation: SlackConversation, thread: String?,
                           userID: String, teamID: String, oldest: String) -> [SlackNotice] {
    messages.compactMap { item in
        var item = item
        item["channel"] = conversation.id
        item["channel_type"] = conversation.type
        guard let notice = SlackNotice.message(item, userID: userID, teamID: teamID), notice.readTarget.thread == thread,
              (slackTimestamp(notice.timestamp) ?? 0) > (slackTimestamp(oldest) ?? 0) else { return nil }
        return notice
    }
}

/// 읽음 위치와 같은 곳에 내가 마지막으로 쓴 글보다 뒤에 왔고, 레토에서 지우지 않은 것만 남김.
func slackUnread(_ candidates: [SlackNotice], messages: [[String: Any]], marker: String, dismissed: Set<String>, userID: String) -> [SlackNotice] {
    // 채널 기록에는 스레드 첫 글과 "채널에도 보내기" 답글이 섞임. 본문을 볼 때 내 스레드 답글은 읽은 근거로 쓰지 않음.
    let inThread = candidates.first?.readTarget.thread != nil
    let own = messages.filter { item in
        guard item["user"] as? String == userID else { return false }
        let thread = item["thread_ts"] as? String
        return inThread || thread == nil || thread == item["ts"] as? String
    }.compactMap { slackTimestamp($0["ts"] as? String ?? "") }.max() ?? 0
    let floor = max(slackTimestamp(marker) ?? 0, own)
    return candidates.filter { (slackTimestamp($0.timestamp) ?? 0) > floor && !dismissed.contains($0.id) }
}
