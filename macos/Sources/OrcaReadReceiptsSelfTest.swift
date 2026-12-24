import Foundation
import SQLite3

func checkOrcaReadReceipts(_ check: (Bool, String) -> Void) {
    func payload(_ state: String, updated: Double, orca: String = "chat-1", client: String = "orca") -> StatePayload {
        try! JSONDecoder().decode(StatePayload.self, from: Data(
            "{\"state\":\"\(state)\",\"sessionId\":\"s\",\"client\":\"\(client)\",\"orcaSessionId\":\"\(orca)\",\"updatedAtMs\":\(updated)}".utf8))
    }
    let ui = #"{"acknowledgedAgentsByPaneKey":{"structured-agent-session-chat-1:pane":100000,"structured-agent-session-chat-2:pane":100000,"tab:leaf":999999},"manuallyUnreadTurnsByPaneKey":{"structured-agent-session-chat-2:pane":90000}}"#
    let receipts = orcaReadReceipts(fromUI: ui)
    check(receipts?.acknowledgedAtMs == ["chat-1": 100000, "chat-2": 100000], "Orca acknowledgements are keyed by chat and skip terminals")
    let known = receipts ?? OrcaReadReceipts()
    check(orcaConfirmsRead(known, payload: payload("waving", updated: 99000)), "a chat read in Orca is read in Retto")
    check(orcaConfirmsRead(known, payload: payload("failed", updated: 100032)), "hook delay after a watched turn still counts as read")
    check(!orcaConfirmsRead(known, payload: payload("waving", updated: 100500)), "a newer answer stays unread")
    check(!orcaConfirmsRead(known, payload: payload("waiting", updated: 99000)), "pending input is never cleared by reading")
    check(!orcaConfirmsRead(known, payload: payload("waving", updated: 99000, orca: "chat-2")), "a chat marked unread in Orca stays unread")
    check(!orcaConfirmsRead(known, payload: payload("waving", updated: 99000, orca: "chat-3")), "an unknown chat stays unread")
    check(orcaReadReceipts(fromUI: "{}") == nil && orcaReadReceipts(fromUI: "x") == nil, "an unexpected Orca format is ignored")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("retto-orca-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let profile = root.appendingPathComponent("profiles/p1")
    try? FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
    let reader = OrcaReadReceiptReader(userData: root)
    reader.refresh(now: 10)
    check(reader.receipts == OrcaReadReceipts(), "missing Orca data leaves everything unread")
    try? Data(#"{"activeProfileId":"p1"}"#.utf8).write(to: root.appendingPathComponent("orca-profile-index.json"))
    var db: OpaquePointer?
    sqlite3_open(profile.appendingPathComponent("profile-state.db").path, &db)
    sqlite3_exec(db, "CREATE TABLE profile_state_documents(domain TEXT, payload TEXT); INSERT INTO profile_state_documents VALUES('ui','\(ui)')", nil, nil, nil)
    sqlite3_close(db)
    reader.refresh(now: 20)
    check(reader.receipts == known, "acknowledgements load from the active Orca profile")

    func due(after seconds: Double, quiet: Double, unfinished: Bool, waiting: Bool = false) -> Bool {
        orcaChatPollIsDue(nowMs: 1_000_000, lastPollMs: 1_000_000 - seconds * 1000,
                          chats: [(1_000_000 - quiet * 1000, unfinished)], hasWaiting: waiting)
    }
    check(orcaChatPollIsDue(nowMs: 0, lastPollMs: nil, chats: []), "first poll is immediate")
    check(!due(after: 2, quiet: 5, unfinished: true, waiting: true), "polls stay three seconds apart")
    check(due(after: 3, quiet: 2, unfinished: true), "a turn that just went quiet is checked")
    check(due(after: 3, quiet: 600, unfinished: true), "a long silent turn may ask for approval any time and keeps the three second poll")
    check(!due(after: 3, quiet: 0.2, unfinished: true), "a turn still writing is not waiting")
    check(due(after: 3, quiet: 0.2, unfinished: true, waiting: true), "an answered request is cleared quickly")
    check(due(after: 3, quiet: 5, unfinished: false), "a turn that just ended is checked for failure")
    check(!due(after: 3, quiet: 60, unfinished: false), "a finished chat is checked less often")
    check(due(after: 9, quiet: 60, unfinished: false), "every tracked chat is checked within nine seconds")
}
