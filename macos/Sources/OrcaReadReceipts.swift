// Orca 에서 이미 확인한 채팅을 레토에서도 읽음으로 넘김.
//
// 레토는 창 제목으로 "그 세션을 보고 있는지" 를 판단했음. 창 제목은 손쉬운 사용이나 화면 기록 권한이 있어야 읽히고,
// Orca 창 제목에는 채팅 이름도 없음. 그래서 Orca 에서 직접 열어 본 채팅이 레토에는 안 읽음으로 남고,
// 눌러 가면 이미 본 답이 다시 열렸음(2026-12-24 기록: 끝난 Orca 채팅 72개 중 7개).
//
// Orca 는 채팅을 확인한 시각을 프로필 DB 의 `ui` 문서에 적음(`acknowledgedAgentsByPaneKey`).
// 그 값만 읽기 전용으로 읽음. Orca 내부 형식이라 바뀔 수 있고, 못 읽으면 예전처럼 눌러야 읽음이 됨.

import Foundation
import SQLite3

struct OrcaReadReceipts: Equatable {
    /// Orca 채팅 ID → 마지막으로 확인한 시각(ms).
    var acknowledgedAtMs: [String: Double] = [:]
    /// 사용자가 Orca 에서 "안 읽음" 으로 다시 표시한 채팅.
    var markedUnread: Set<String> = []
}

private let orcaChatPanePrefix = "structured-agent-session-"

/// `structured-agent-session-<채팅 ID>:<칸 ID>` 에서 채팅 ID. 터미널 칸이면 nil.
func orcaChatSessionId(fromPaneKey key: String) -> String? {
    guard key.hasPrefix(orcaChatPanePrefix), let colon = key.lastIndex(of: ":") else { return nil }
    let start = key.index(key.startIndex, offsetBy: orcaChatPanePrefix.count)
    guard start < colon else { return nil }
    return String(key[start..<colon])
}

/// `ui` 문서에서 확인 시각만 꺼냄. 형식이 다르면 nil.
func orcaReadReceipts(fromUI json: String) -> OrcaReadReceipts? {
    guard let ui = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
          let acknowledged = ui["acknowledgedAgentsByPaneKey"] as? [String: Any] else { return nil }
    var result = OrcaReadReceipts()
    for (key, value) in acknowledged {
        guard let id = orcaChatSessionId(fromPaneKey: key), let at = (value as? NSNumber)?.doubleValue else { continue }
        result.acknowledgedAtMs[id] = max(result.acknowledgedAtMs[id] ?? 0, at)
    }
    for key in (ui["manuallyUnreadTurnsByPaneKey"] as? [String: Any] ?? [:]).keys {
        if let id = orcaChatSessionId(fromPaneKey: key) { result.markedUnread.insert(id) }
    }
    return result
}

/// 보고 있던 채팅이 끝나면 Orca 는 끝난 시각을 그대로 확인 시각으로 적음. 레토 훅은 그보다 몇십 ms 늦게 돌아
/// 확인 시각이 완료 시각보다 살짝 앞섬(실측 최대 32ms). 그 차이만 봐줌.
let orcaReadClockSkewMs: Double = 200

/// Orca 가 이 완료·실패 알림을 확인했다고 적었나. 입력 대기는 답할 때까지 남기므로 해당하지 않음.
func orcaConfirmsRead(_ receipts: OrcaReadReceipts, payload: StatePayload) -> Bool {
    guard payload.isOrca, [.waving, .failed].contains(payload.petState),
          let id = payload.orcaSessionId, !id.isEmpty, !receipts.markedUnread.contains(id),
          let updated = payload.updatedAtMs, updated > 0,
          let acknowledged = receipts.acknowledgedAtMs[id] else { return false }
    return acknowledged + orcaReadClockSkewMs >= updated
}

/// 지금 쓰는 Orca 프로필의 DB. 프로필 목록을 못 읽으면 nil.
func orcaProfileDatabaseURL(userData: URL = orcaUserDataURL) -> URL? {
    guard let data = try? Data(contentsOf: userData.appendingPathComponent("orca-profile-index.json")),
          let index = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let id = index["activeProfileId"] as? String,
          id.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil else { return nil }
    return userData.appendingPathComponent("profiles/\(id)/profile-state.db")
}

/// 안 읽은 Orca 채팅이 있을 때만 부름. 2초에 한 번까지, DB 가 바뀌었을 때만 다시 읽음.
final class OrcaReadReceiptReader {
    private(set) var receipts = OrcaReadReceipts()
    private let userData: URL
    private var stamp: [Double] = []
    private var checkedAt: TimeInterval = 0

    init(userData: URL = orcaUserDataURL) { self.userData = userData }

    func refresh(now: TimeInterval = Date().timeIntervalSince1970) {
        guard abs(now - checkedAt) >= 2 else { return }
        checkedAt = now
        guard let url = orcaProfileDatabaseURL(userData: userData) else { return }
        let next = [url.path, url.path + "-wal"].map { transcriptModifiedAtMs(path: $0) ?? 0 }
        guard next != stamp, let json = Self.readUI(url), let read = orcaReadReceipts(fromUI: json) else { return }
        stamp = next
        receipts = read
    }

    private static func readUI(_ url: URL) -> String? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 50)
        var statement: OpaquePointer?
        let sql = "SELECT payload FROM profile_state_documents WHERE domain = 'ui'"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: text)
    }
}
