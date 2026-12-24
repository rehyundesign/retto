import Foundation

// 예약 실행: 정해 둔 요일과 시각에 레토 대화 하나를 돌림(예: 매일 아침 PR 정리). Orca 의 자동화와 같은 쓰임.
// 앱이 켜져 있을 때만 돎. 그 시각에 꺼져 있었으면 같은 날 여섯 시간 안에 켜질 때 한 번 돎.

struct AssistantSchedule: Codable, Equatable {
    var id: String = UUID().uuidString
    /// 목록에 보일 이름. 비면 보낼 말 앞부분.
    var title: String = ""
    /// 보낼 말.
    var text: String
    var hour: Int
    var minute: Int
    /// 돌 요일(1 일요일 ... 7 토요일). 비면 매일.
    var weekdays: [Int] = []
    /// 이어서 보낼 대화. 비면 돌 때마다 새 대화.
    var conversationId: String? = nil
    /// 새 대화로 돌 때 고를 레포. 비면 자동.
    var repoPath: String? = nil
    var enabled: Bool = true
    /// 마지막으로 돈 때(초).
    var lastRun: Double? = nil

    var label: String {
        let base = title.isEmpty ? String(text.prefix(24)) : title
        let days = weekdays.isEmpty ? "매일" : weekdays.sorted().map { ["일", "월", "화", "수", "목", "금", "토"][max(0, min(6, $0 - 1))] }.joined(separator: ", ")
        return String(format: "%@, %@ %02d:%02d", base, days, hour, minute)
    }

    init(text: String, hour: Int, minute: Int, weekdays: [Int] = [], enabled: Bool = true) {
        self.text = text; self.hour = hour; self.minute = minute; self.weekdays = weekdays; self.enabled = enabled
    }

    /// 빠진 키는 기본값으로 읽음(필드를 늘려도 옛 파일이 그대로 읽히게).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        hour = try c.decodeIfPresent(Int.self, forKey: .hour) ?? 9
        minute = try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0
        weekdays = try c.decodeIfPresent([Int].self, forKey: .weekdays) ?? []
        conversationId = try c.decodeIfPresent(String.self, forKey: .conversationId)
        repoPath = try c.decodeIfPresent(String.self, forKey: .repoPath)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        lastRun = try c.decodeIfPresent(Double.self, forKey: .lastRun)
    }

    /// 지금 돌아야 하는지: 오늘 정한 시각이 지났고, 그 뒤로 아직 안 돌았고, 여섯 시간 안.
    func isDue(now: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let day = calendar.component(.weekday, from: now)
        guard weekdays.isEmpty || weekdays.contains(day),
              let slot = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else { return false }
        guard now >= slot, now.timeIntervalSince(slot) < 6 * 3600 else { return false }
        return (lastRun ?? 0) < slot.timeIntervalSince1970
    }
}

/// 예약 목록 저장(비서 폴더의 schedules.json).
struct AssistantScheduleStore {
    let url: URL
    init(root: URL) { url = root.appendingPathComponent("schedules.json") }

    /// 파일이 없으면 빈 목록, 읽지 못하면 nil(그때는 저장하지 말아야 예약이 지워지지 않음).
    func load() -> [AssistantSchedule]? {
        guard let data = try? Data(contentsOf: url) else { return FileManager.default.fileExists(atPath: url.path) ? nil : [] }
        return try? JSONDecoder().decode([AssistantSchedule].self, from: data)
    }

    /// 저장에 성공했는지 돌려줌. 실패하면 보낸 기록이 안 남으므로 부르는 쪽이 보내지 않아야 함.
    @discardableResult
    func save(_ list: [AssistantSchedule]) -> Bool {
        guard let data = try? JSONEncoder().encode(list) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: url, options: .atomic)) != nil
    }
}

/// "08:30" 같은 글을 (시, 분)으로. 틀리면 nil.
func assistantParseClock(_ text: String) -> (Int, Int)? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map { Int($0) }
    guard parts.count == 2, let hour = parts[0], let minute = parts[1], (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
    return (hour, minute)
}

func assistantScheduleSelfTest(temp: URL) -> Bool {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    // 2026-12-24 목요일 09:10
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 10))!
    var daily = AssistantSchedule(text: "PR 정리해 줘", hour: 9, minute: 0)
    let dueNow = daily.isDue(now: now, calendar: calendar)
    daily.lastRun = now.timeIntervalSince1970
    let doneToday = !daily.isDue(now: now, calendar: calendar)
    let weekend = !AssistantSchedule(text: "a", hour: 9, minute: 0, weekdays: [1, 7]).isDue(now: now, calendar: calendar)
    let later = !AssistantSchedule(text: "a", hour: 10, minute: 0).isDue(now: now, calendar: calendar)
    let tooLate = !AssistantSchedule(text: "a", hour: 1, minute: 0).isDue(now: now, calendar: calendar)
    let off = !AssistantSchedule(text: "a", hour: 9, minute: 0, enabled: false).isDue(now: now, calendar: calendar)
    let store = AssistantScheduleStore(root: temp.appendingPathComponent("schedule-test"))
    store.save([daily])
    let round = store.load() == [daily]
    // 옛 파일(키가 빠짐)도 읽힘. 깨진 파일은 nil.
    let old = (try? JSONDecoder().decode(AssistantSchedule.self, from: Data(#"{"text":"a"}"#.utf8)))?.hour == 9
    try? "{망가짐".write(to: store.url, atomically: true, encoding: .utf8)
    let broken = store.load() == nil
    return dueNow && doneToday && weekend && later && tooLate && off && round && old && broken
        && assistantParseClock("08:30")! == (8, 30) && assistantParseClock("25:00") == nil && assistantParseClock("x") == nil
}
