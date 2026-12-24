// Retto / 레토
// 대화 창 기본 단축키 표. 메뉴와 설정의 "단축키" 목록이 이 표 하나를 같이 씀.
// 키는 Orca 의 맥 기본값에 맞춤. 레토에 없는 기능의 키는 넣지 않음.

import AppKit

struct AssistantShortcut {
    /// 화면(R.key)이나 앱이 알아듣는 이름.
    let name: String
    let title: String
    let key: String
    let mods: NSEvent.ModifierFlags
    /// 설정 목록에 보일 글자. 비면 같은 동작의 다른 키라 목록에 넣지 않음.
    let shown: String
}

let assistantTabShortcuts: [AssistantShortcut] = [
    AssistantShortcut(name: "close", title: "닫기 (옆 보기 탭, 대화 탭, 창 순서)", key: "w", mods: .command, shown: "⌘ W"),
    AssistantShortcut(name: "closeAll", title: "옆 보기 탭 모두 닫기", key: "w", mods: [.command, .option], shown: "⌘ ⌥ W"),
    AssistantShortcut(name: "reopen", title: "닫은 탭 다시 열기", key: "t", mods: [.command, .shift], shown: "⌘ ⇧ T"),
    AssistantShortcut(name: "next", title: "다음 탭", key: "]", mods: [.command, .shift], shown: "⌘ ⇧ ]  ⌃ Tab"),
    AssistantShortcut(name: "prev", title: "이전 탭", key: "[", mods: [.command, .shift], shown: "⌘ ⇧ [  ⌃ ⇧ Tab"),
    AssistantShortcut(name: "next", title: "다음 탭", key: "\t", mods: .control, shown: ""),
    AssistantShortcut(name: "prev", title: "이전 탭", key: "\t", mods: [.control, .shift], shown: ""),
    // 시프트를 누르면 글쇠가 { } 로 들어오므로 그 글자로도 받음.
    AssistantShortcut(name: "next", title: "다음 탭", key: "}", mods: .command, shown: ""),
    AssistantShortcut(name: "prev", title: "이전 탭", key: "{", mods: .command, shown: ""),
    AssistantShortcut(name: "side", title: "옆 보기 접기, 펴기", key: "l", mods: .command, shown: "⌘ L"),
    AssistantShortcut(name: "term", title: "터미널 열기", key: "t", mods: .command, shown: "⌘ T"),
    AssistantShortcut(name: "split", title: "다른 대화 나란히 보기", key: "d", mods: .command, shown: "⌘ D"),
    AssistantShortcut(name: "symbols", title: "이 파일의 기호로 가기", key: "o", mods: [.command, .shift], shown: "⌘ ⇧ O"),
    AssistantShortcut(name: "focusSide", title: "옆 보기로 옮기기", key: "\u{F703}", mods: [.command, .option], shown: "⌘ ⌥ →"),
    AssistantShortcut(name: "focusMain", title: "왼쪽 입력칸으로 옮기기", key: "\u{F702}", mods: [.command, .option], shown: "⌘ ⌥ ←"),
    AssistantShortcut(name: "dictate", title: "음성 입력", key: "e", mods: .command, shown: "⌘ E"),
    AssistantShortcut(name: "rename", title: "대화 이름 바꾸기", key: "r", mods: .command, shown: "⌘ R"),
    AssistantShortcut(name: "save", title: "옆 보기 파일 저장", key: "s", mods: .command, shown: "⌘ S"),
    AssistantShortcut(name: "findNext", title: "다음 찾은 곳", key: "g", mods: .command, shown: "⌘ G"),
]

let assistantWindowShortcuts: [AssistantShortcut] = [
    AssistantShortcut(name: "bigger", title: "글자 크게", key: "=", mods: .command, shown: "⌘ +"),
    AssistantShortcut(name: "bigger", title: "글자 크게", key: "+", mods: .command, shown: ""),
    AssistantShortcut(name: "smaller", title: "글자 작게", key: "-", mods: .command, shown: "⌘ -"),
    AssistantShortcut(name: "normal", title: "글자 원래 크기", key: "0", mods: .command, shown: "⌘ 0"),
    AssistantShortcut(name: "fullscreen", title: "전체 화면", key: "f", mods: [.command, .control], shown: "⌃ ⌘ F"),
    AssistantShortcut(name: "minimize", title: "창 최소화", key: "m", mods: .command, shown: "⌘ M"),
    AssistantShortcut(name: "hide", title: "대화 창 숨기기", key: "h", mods: .command, shown: "⌘ H"),
    AssistantShortcut(name: "quit", title: "레토 종료", key: "q", mods: .command, shown: "⌘ Q"),
]

/// 시프트가 붙은 글자는 대문자로 등록함. 소문자로 두면 AppKit 이 시프트를 느슨하게 비교해 ⌘⇧T 가 ⌘T 를 가로챔.
/// 표를 메뉴로 만듦. 같은 동작의 둘째 키는 메뉴에서 숨기되 키는 먹게 둠.
func assistantShortcutMenu(_ title: String, _ list: [AssistantShortcut], target: AnyObject, action: Selector) -> NSMenuItem {
    let menu = NSMenu(title: title)
    for shortcut in list {
        let item = menu.addItem(withTitle: shortcut.title, action: action, keyEquivalent: shortcut.mods.contains(.shift) ? shortcut.key.uppercased() : shortcut.key)
        item.keyEquivalentModifierMask = shortcut.mods
        item.representedObject = shortcut.name
        item.target = target
        if shortcut.shown.isEmpty {
            item.isHidden = true
            item.allowsKeyEquivalentWhenHidden = true
        }
    }
    let holder = NSMenuItem()
    holder.submenu = menu
    return holder
}

/// 설정 "단축키" 목록에 넣을 줄.
func assistantShortcutRows() -> [[String: String]] {
    (assistantTabShortcuts + assistantWindowShortcuts).filter { !$0.shown.isEmpty }.map { ["t": $0.title, "key": $0.shown] }
        + [["t": "1번째부터 9번째 탭", "key": "⌃ 1 ~ ⌃ 9"]]
}

func assistantNextTextSize(_ now: String, _ name: String) -> String {
    let sizes = ["small", "normal", "large"]
    guard name != "normal", let at = sizes.firstIndex(of: now) else { return "normal" }
    return sizes[max(0, min(sizes.count - 1, at + (name == "bigger" ? 1 : -1)))]
}
