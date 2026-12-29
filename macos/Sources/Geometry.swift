// 레토와 말풍선의 크기·자리 계산. 배율 하나가 몸과 말풍선으로 갈리는 곳.

import AppKit
import CoreText
import Foundation

// 칸은 몸보다 넓다. 남는 좌우 여백은 스킨의 날개가 쓴다 — 여백이 없으면 날개를 달려고
// 고양이를 줄여야 했다. 여백은 투명이라 hitTest 가 클릭을 통과시킨다.
let cellWidth: CGFloat = 224
// 칸은 머리 위로도 여유를 둔다. 스킨의 후드 귀나 날개 끝이 여기로 들어간다.
let cellHeight: CGFloat = 320
let sheetWidth: CGFloat = 1792
let sheetHeight: CGFloat = 3840
let rettoHandwritingFontName = "NanumMiNiSonGeurSsi"
let rettoJuaFontName = "Jua-Regular"

/// 기본 스킨은 Retto가 쓰는 8×12 규격이다. 개인 v2 스킨은 Codex 펫 규격(8×11)을
/// 그대로 읽되, 레토 전용 잠자기 자세는 idle 행과 호흡 효과로 대신 표현한다.
struct SpriteSheetLayout: Equatable {
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let rows: Int
    let columns: Int

    init(cellWidth: CGFloat, cellHeight: CGFloat, rows: Int, columns: Int = 8) {
        self.cellWidth = cellWidth
        self.cellHeight = cellHeight
        self.rows = rows
        self.columns = columns
    }

    static let retto = SpriteSheetLayout(cellWidth: 224, cellHeight: 320, rows: 12)
    /// 고해상도 개인 스킨도 같은 8×12 프레임 수를 쓰고, 소스 이미지만 2배로 읽는다.
    static let retto2x = SpriteSheetLayout(cellWidth: 448, cellHeight: 640, rows: 12)
    static let retto16 = SpriteSheetLayout(cellWidth: 448, cellHeight: 640, rows: 12, columns: 16)
    static let codexV2 = SpriteSheetLayout(cellWidth: 192, cellHeight: 208, rows: 11)

    static func forImage(size: NSSize) -> SpriteSheetLayout? {
        if Int(size.width) == 1792, Int(size.height) == 3840 { return .retto }
        if Int(size.width) == 3584, Int(size.height) == 7680 { return .retto2x }
        if Int(size.width) == 7168, Int(size.height) == 7680 { return .retto16 }
        if Int(size.width) == 1536, Int(size.height) == 2288 { return .codexV2 }
        return nil
    }

    var sheetHeight: CGFloat { cellHeight * CGFloat(rows) }
}

/// 말풍선에 쓸 글꼴. 손글씨가 기본이고, 읽기 힘들면 시스템 서체로 바꾼다.
/// 끌고 갈 때 달리는 방향. 화면 기준이다.
enum DragRun {
    case right
    case left
}

/// 레토의 겉모습. 아틀라스 파일을 통째로 갈아 끼운다.
/// 스킨마다 칸 규격(224x320, 8x12)은 같아야 한다 — 그리는 자리 계산이 공용이다.
enum PetSkin: String, CaseIterable {
    case classic
    case howl
    case chocolatHeart
    case angelWings
    case bee
    case bunny
    case rilakkuma
    case rilakkumaCape
    case christmas
    case hana
    case amuRan
    case pichiPitch
    case jeanne
    case hachupingping

    static let selectableCases: [PetSkin] = [
        .classic, .rilakkuma, .bee, .bunny, .rilakkumaCape,
        .christmas, .jeanne, .amuRan, .chocolatHeart, .hana, .pichiPitch,
        .howl, .angelWings, .hachupingping,
    ]

    static func selection(rawValue: String?) -> PetSkin {
        guard let value = rawValue.flatMap(PetSkin.init(rawValue:)), selectableCases.contains(value) else { return .classic }
        return value
    }

    var label: String {
        switch self {
        case .chocolatHeart: return "쇼콜라 하트"
        case .howl: return "하울 · 캐스퍼"
        case .classic: return "기본"
        case .angelWings: return "천사 날개"
        case .bee: return "꿀벌"
        case .bunny: return "딸기 토끼"
        case .rilakkuma: return "리락쿠마"
        case .rilakkumaCape: return "리락쿠마 망토"
        case .christmas: return "크리스마스"
        case .amuRan: return "아무 · 란"
        case .hana: return "하나 · 토토"
        case .pichiPitch: return "피치핏치"
        case .hachupingping: return "하츄핑핑"
        case .jeanne: return "잔느 · 핀"
        }
    }

    /// 번들 안 리소스 이름. 확장자는 webp 로 고정이다.
    var resourceName: String {
        switch self {
        case .chocolatHeart: return "spritesheet-chocolat-heart"
        case .howl: return "howl-character"
        case .classic: return "spritesheet"
        case .angelWings: return "spritesheet-angel"
        case .bee: return "spritesheet-bee"
        case .bunny: return "spritesheet-bunny"
        case .rilakkuma: return "spritesheet-rilakkuma"
        case .rilakkumaCape: return "spritesheet-rilakkuma-cape"
        case .christmas: return "spritesheet-christmas-16-character"
        case .amuRan: return "spritesheet-amu-ran"
        case .hana: return "spritesheet-hana-16-character"
        case .pichiPitch: return "pichi-character"
        case .hachupingping: return "hachuping-character"
        case .jeanne: return "jeanne-character"
        }
    }

    /// 이 기기의 앱 번들에 아틀라스가 실제로 들어 있는지.
    var isAvailable: Bool {
        if self == .amuRan { return Bundle.main.url(forResource: resourceName, withExtension: "webp") != nil && AmuRanFrames.hasAllFrames }
        if self == .hachupingping { return HachupingSkin.available }
        if self == .howl { return HowlSkin.available }
        if self == .jeanne { return JeanneSkin.available }
        if self == .pichiPitch { return PichiSkin.available }
        if self == .chocolatHeart { return ChocolatHeart.available }
        return Bundle.main.url(forResource: resourceName, withExtension: "webp") != nil
    }
}

enum PetTypeface: String, CaseIterable {
    case handwriting
    case system

    var label: String {
        switch self {
        case .handwriting: return "손글씨체"
        case .system: return "기본 서체"
        }
    }
}

/// 채팅 글자 크기. 중간은 분리 전 보이던 크기를 유지한다.
enum ChatFontSize: String, CaseIterable {
    case extraSmall, small, medium, normal

    var label: String {
        switch self {
        case .extraSmall: return "더 작음"
        case .small: return "작음"
        case .medium: return "중간"
        case .normal: return "일반"
        }
    }

    var factor: CGFloat {
        switch self {
        case .extraSmall: return 0.75
        case .small: return 0.875
        case .medium: return 1
        case .normal: return 1.125
        }
    }
}

let chatScaleDefaultsKey = "RettoChatReferenceScale"
let chatFontSizeDefaultsKey = "RettoChatFontSize"

/// 기본 서체는 같은 pt 에서 손글씨보다 크게 보인다 — 속공간이 넓어서다. 4.5pt 낮춰 눈에 맞춘다.
let systemTypefaceDelta: CGFloat = -4.5

/// 손글씨 등록이 실패해도 시스템 서체로 떨어져 글자가 사라지지 않는다.
func petFont(_ typeface: PetTypeface, size: CGFloat, bold: Bool = false) -> NSFont {
    if typeface == .handwriting, let font = NSFont(name: rettoHandwritingFontName, size: size) {
        return font
    }
    let systemSize = max(1, size + systemTypefaceDelta)
    return bold ? NSFont.boldSystemFont(ofSize: systemSize) : NSFont.systemFont(ofSize: systemSize)
}

private let registeredJuaFont: Bool = {
    guard let fontURL = Bundle.main.url(forResource: rettoJuaFontName, withExtension: "ttf") else { return false }
    CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
    return NSFont(name: rettoJuaFontName, size: 13) != nil
}()

func petNameTagFont(size: CGFloat) -> NSFont {
    if registeredJuaFont, let font = NSFont(name: rettoJuaFontName, size: size) { return font }
    return NSFont.systemFont(ofSize: size, weight: .medium)
}

let nameTagAppFontSize: CGFloat = 13
let nameTagDetailFontSize: CGFloat = 11.5

// 레토 몸과 상태 리본은 따로 자란다. 몸은 고른 배율을 그대로 따르고,
// 리본은 글자가 읽히는 최소 배율(chromeScaleFloor) 아래로는 줄지 않는다.
// 창은 둘 중 넓은 쪽에 맞추므로 작은 배율에서는 몸보다 창이 넓어진다.
// 칸이 192 에서 224 로 넓어진 만큼 같이 키운다(252 × 224/192). 화면에 보이는 몸 크기는 그대로다.
let basePetWidth: CGFloat = 294
// 칸 자체가 좌우 16px 씩 여백을 갖게 되어 창 여백은 그만큼 줄인다. 창 폭 306 은 그대로다.
let petSideMargin: CGFloat = 6
let petBadgeHeadroom: CGFloat = 26
// 동물의 숲 대화창 비례. 이름표가 말풍선 위로 솟으므로 레토와 말풍선 사이를 띄운다.
let petRibbonOverlap: CGFloat = -4
let baseRibbonWidth: CGFloat = 280
// 본문 18pt 한 줄이 20.70pt(ascender 16.56 + descender 4.14). 줄간 0.875 로 두 줄이면 42.28pt,
// 상하 여백 30 을 더해 75 면 넉넉히 들어간다. 세 줄(63.9+30=94)은 안 들어가므로 두 줄에서 … 로 접힌다.
let baseRibbonHeight: CGFloat = 75
let ribbonSideInset: CGFloat = 13
let ribbonBottomInset: CGFloat = 12
// 말풍선·이름표·배지 배율. 레토 배율에 **항상** 비례해 커지되, 기울기를 눌러 글이 읽히는 크기를 지킨다.
//   chromeScaleAtMin = 가장 작은 프리셋(35%)에서의 말풍선 배율
//   chromeScaleSlope = 레토가 1 커질 때 말풍선이 커지는 정도
// max(배율, 하한) 로 두면 하한 아래 프리셋이 전부 같은 크기로 뭉개진다(65% 와 80% 가 같아짐).
// 두 점을 지나도록 잡았다 — 35%(초소형) 본문 16.9pt, 50% 본문 19.6pt.
let chromeScaleAtMin: CGFloat = 0.941
let chromeScaleSlope: CGFloat = 0.987

/// 곡선의 기준점. 프리셋 목록과 따로 둔다 — `supportedScales.first` 를 쓰면 초소형 프리셋만
/// 손봐도 기준이 따라 움직여 50%·65% 의 말풍선까지 덩달아 줄어든다.
let chromeScaleAnchor: CGFloat = 0.35

func chromeScale(for scale: CGFloat) -> CGFloat {
    min(2.4, chromeScaleAtMin + (scale - chromeScaleAnchor) * chromeScaleSlope)
}

/// 프리셋별로 글자만 따로 깎는 값(pt). 말풍선 크기·여백은 그대로 두고 글씨만 줄인다.
/// 곡선을 다시 맞추면 프리셋 여덟 개가 전부 따라 움직이므로, 한 프리셋만 손볼 때는 여기서 뺀다.
/// 50%: 본문 19.6pt·이름표 18.0pt 가 126pt 짜리 몸 옆에서 커 보인다. 1.5pt 씩 깎아 18.1pt·16.5pt 로 둔다.
let chromeTextDeltas: [(scale: CGFloat, delta: CGFloat)] = [(0.39, -0.5), (0.5, -1.5)]

func chromeTextDelta(for scale: CGFloat) -> CGFloat {
    chromeTextDeltas.first { abs($0.scale - scale) < 0.001 }?.delta ?? 0
}
/// 말풍선을 펼쳤을 때 본문에 더 주는 높이. 9.5pt 세 줄 + 여백.
let ribbonBodyHeight: CGFloat = 44
let ribbonExpandDelay: TimeInterval = 0.3
let nameTagSideInset: CGFloat = 18
let nameTagBadgeGap: CGFloat = 16
/// 이름표 높이 중 말풍선 안으로 들어가는 비율.
let namePillOverlap: CGFloat = 0.45
// 설정 키 접두사는 `RettoClaudePet` 그대로 둔다. 앱 이름은 Retto 로 바뀌었지만
// 이 문자열은 사람이 보는 곳이 아니고, 바꾸면 크기·위치를 또 한 번 옮겨야 한다.
let seenSessionsDefaultsKey = "RettoClaudePetSeenSessions"
let cornerDefaultsKey = "RettoClaudePetCorner"
let followClaudeDefaultsKey = "RettoPetFollowClaudeSession"
let accessibilityAskedDefaultsKey = "RettoPetAskedAccessibility"
let openTargetDefaultsKey = "RettoClaudePetOpenTarget"
let typefaceDefaultsKey = "RettoClaudePetTypeface"
let clickThroughNoticeDefaultsKey = "RettoClaudePetClickThroughNoticeSeen"
let skinDefaultsKey = "RettoClaudePetSkin"
// 말풍선 오른쪽 위에 놓이는 숫자 배지 지름.
let attentionBadgeSide: CGFloat = 26
func chromeStrokeWidth(_ scale: CGFloat) -> CGFloat { max(0.75, 1.1 * scale) }
// 초소형은 35% 였는데 레토가 너무 작아 39% 로 올렸다. 말풍선 기준점(chromeScaleAnchor)은
// 35% 에 그대로 두었으므로 다른 프리셋의 말풍선 크기는 변하지 않는다.
let supportedScales: [CGFloat] = [0.39, 0.5, 0.65, 0.8, 1.0, 1.2, 1.4]

struct PetLayout {
    let windowSize: NSSize
    let petRect: NSRect
    let ribbonRect: NSRect
    let petScale: CGFloat
    let chromeScale: CGFloat
    /// 이름표·본문 글자 크기에 더하는 pt. 말풍선 치수에는 쓰지 않는다.
    let textDelta: CGFloat
    let isExpanded: Bool
}

func petLayout(scale: CGFloat, width overrideWidth: CGFloat? = nil, expanded: Bool = false, chatScale: CGFloat? = nil, fontSize: ChatFontSize = .medium) -> PetLayout {
    let referenceScale = chatScale ?? scale
    let chromeScale = chromeScale(for: referenceScale)
    let petWidth = basePetWidth * scale
    let petHeight = petWidth * cellHeight / cellWidth
    // 펼치면 말풍선만 아래로 자란다. 레토와 배지의 자리는 그대로 둔다.
    let ribbonHeight = (baseRibbonHeight + (expanded ? ribbonBodyHeight : 0)) * chromeScale
    let canonicalWidth = max(petWidth + 2 * petSideMargin * scale, (baseRibbonWidth + 2 * ribbonSideInset) * chromeScale)
    let width = overrideWidth ?? canonicalWidth
    let petBottom = ribbonBottomInset * chromeScale + ribbonHeight - petRibbonOverlap * scale
    let windowHeight = petBottom + petHeight + petBadgeHeadroom * scale
    let petRect = NSRect(x: (width - petWidth) / 2, y: petBottom, width: petWidth, height: petHeight)
    let ribbonWidth = chatScale == nil ? width - 2 * ribbonSideInset * chromeScale : baseRibbonWidth * chromeScale
    return PetLayout(
        windowSize: NSSize(width: canonicalWidth, height: windowHeight),
        petRect: petRect,
        ribbonRect: NSRect(
            x: (width - ribbonWidth) / 2,
            y: ribbonBottomInset * chromeScale,
            width: ribbonWidth,
            height: ribbonHeight
        ),
        petScale: scale,
        chromeScale: chromeScale,
        textDelta: chromeTextDelta(for: referenceScale) + (18 * chromeScale + chromeTextDelta(for: referenceScale)) * (fontSize.factor - 1),
        isExpanded: expanded
    )
}

/// 배지는 말풍선 오른쪽 위에 고정으로 걸터앉는다. 왼쪽 이름표와 같은 높이·같은 겹침이라 좌우 대칭이다.
/// 이름표에 붙이면 세션 제목 길이에 따라 자리가 흔들려서 눈이 한 곳을 못 잡는다.
func attentionBadgeRect(ribbon: NSRect, scale: CGFloat) -> NSRect {
    let side = attentionBadgeSide * scale
    return NSRect(
        x: ribbon.maxX - 14 * scale - side,
        y: ribbon.maxY - side * namePillOverlap,
        width: side,
        height: side
    )
}

/// 배지가 없을 때도 같은 최대 폭을 사용해 이름표가 늘었다 줄었다 하지 않게 함.
func petNameTagMaxWidth(ribbon: NSRect, scale: CGFloat) -> CGFloat {
    let tagStart = ribbon.minX + nameTagSideInset * scale
    return attentionBadgeRect(ribbon: ribbon, scale: scale).minX - tagStart - nameTagBadgeGap * scale
}

enum PetClickTarget {
    case badge
    case body
    case ribbon
}

/// 창의 어느 지점이 무엇을 누른 것인지 정한다. 배지가 있을 때만 배지가 몸통보다 앞선다.
/// 코덱스 펫처럼 몸통 클릭은 반응(점프)으로 끝내고, 세션을 여는 건 말풍선과 배지가 맡는다.
func petClickTarget(layout: PetLayout, badgeFrame: NSRect, point: NSPoint, attentionCount: Int) -> PetClickTarget? {
    if attentionCount > 0 && !badgeFrame.isEmpty && badgeFrame.contains(point) { return .badge }
    if layout.ribbonRect.contains(point) { return .ribbon }
    if layout.petRect.contains(point) { return .body }
    return nil
}

/// 코덱스 펫은 idle·running·waving 에서만 시선을 따라간다. 나머지 상태에서는 자기 애니메이션을 지킨다.
let gazeStates: Set<PetState> = [.idle, .running, .waving]

/// 방향별 시선 칸은 정지 그림이므로, 이 시간 뒤 기본 모션으로 돌아간다.
let gazeHoldDuration: TimeInterval = 0.8

/// 시선 아틀라스는 위쪽부터 시계 방향으로 16개 머리 방향을 담는다.
let gazeDirectionCount = 16

/// 크리스마스 시선은 가장 짧은 경로로 인접 방향을 한 컷씩 표시한다.
let christmasGazeStepDuration: TimeInterval = 0.06

func nextGazeDirection(from current: Int, toward target: Int) -> Int {
    let clockwise = (target - current + gazeDirectionCount) % gazeDirectionCount
    guard clockwise != 0 else { return current }
    let step = clockwise <= gazeDirectionCount / 2 ? 1 : -1
    return (current + step + gazeDirectionCount) % gazeDirectionCount
}

/// 인접 방향의 경계에서 커서가 조금 흔들려도 고개가 매 이벤트마다 바뀌지 않게 남기는 여유 각도.
let gazeDirectionHysteresisDegrees: CGFloat = 4

/// 커서 위치를 시선 아틀라스의 열로 바꾼다. 기존 방향이 있으면 경계 바깥까지 그 방향을 유지한다.
func gazeDirection(dx: CGFloat, dy: CGFloat, previous: Int?) -> Int {
    let sectorDegrees = 360 / CGFloat(gazeDirectionCount)
    let halfSector = sectorDegrees / 2
    let degrees = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    let nearest = Int((degrees / sectorDegrees).rounded()) % gazeDirectionCount
    guard let previous else { return nearest }

    let previousCenter = CGFloat(previous) * sectorDegrees
    let offset = abs((degrees - previousCenter + 540).truncatingRemainder(dividingBy: 360) - 180)
    return offset <= halfSector + gazeDirectionHysteresisDegrees ? previous : nearest
}

/// 레토를 화면 어디에 둘지. 자유 위치는 끌어다 놓은 자리를 그대로 쓴다.
enum PetCorner: String, CaseIterable {
    case free
    case bottomRight
    case topRight
    case topLeft
    case bottomLeft

    var label: String {
        switch self {
        case .free: return "자유 위치 · 끌어서 옮기기"
        case .bottomRight: return "우측 하단 고정"
        case .topRight: return "우측 상단 고정"
        case .topLeft: return "좌측 상단 고정"
        case .bottomLeft: return "좌측 하단 고정"
        }
    }

    /// 아래쪽에 붙는 모서리인가. 말풍선이 펼쳐질 때 어느 변을 고정할지 정한다.
    var anchorsToBottom: Bool { self == .bottomRight || self == .bottomLeft }
}

/// 화면 가장자리에서 띄우는 간격.
let petCornerMargin: CGFloat = 24

/// 고정된 모서리에서의 창 왼쪽 아래 좌표. 자유 위치면 nil 이다.
func cornerOrigin(corner: PetCorner, size: NSSize, visible: NSRect) -> NSPoint? {
    guard corner != .free else { return nil }
    let x: CGFloat
    switch corner {
    case .topLeft, .bottomLeft: x = visible.minX + petCornerMargin
    default: x = visible.maxX - size.width - petCornerMargin
    }
    let y: CGFloat
    switch corner {
    case .topLeft, .topRight: y = visible.maxY - size.height - petCornerMargin
    default: y = visible.minY + petCornerMargin
    }
    return NSPoint(x: x, y: y)
}

/// 저장된 창 자리를 화면 안으로 옮긴 좌표. 가장 많이 겹친 화면의 보이는 영역 안에 창 전체가 들어가게 함.
/// 어느 화면과도 겹치지 않으면 nil. 호출하는 쪽이 기본 자리를 씀.
/// 조금만 걸쳐도 통과시키던 예전 검사로는 창이 화면 아래로 260pt 빠진 채 복원되어 레토가 안 보였음(2026-12-11).
func onScreenOrigin(for frame: NSRect, visibleFrames: [NSRect]) -> NSPoint? {
    func overlap(_ visible: NSRect) -> CGFloat {
        let shared = visible.intersection(frame)
        return shared.isNull ? 0 : shared.width * shared.height
    }
    guard let visible = visibleFrames.max(by: { overlap($0) < overlap($1) }), overlap(visible) > 0 else { return nil }
    let x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
    let y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
    return NSPoint(x: x, y: y)
}

/// 대화 창을 다른 모니터에서 열 때의 자리. 그 모니터에 뒀던 자리(saved)가 있으면 그대로,
/// 없으면 지금 모니터에서와 같은 비율의 자리. 어느 쪽이든 창 전체가 보이는 영역 안에 들어가게 함.
func chatFrame(_ frame: NSRect, from: NSRect?, to: NSRect, saved: NSRect?) -> NSRect {
    let base = saved ?? frame
    let size = NSSize(width: min(base.width, to.width), height: min(base.height, to.height))
    func ratio(_ offset: CGFloat, _ room: CGFloat) -> CGFloat { room > 0 ? min(max(offset / room, 0), 1) : 0.5 }
    var origin = NSPoint(x: to.minX + (to.width - size.width) / 2, y: to.minY + (to.height - size.height) / 2)
    if let saved {
        origin = NSPoint(x: min(max(saved.minX, to.minX), to.maxX - size.width), y: min(max(saved.minY, to.minY), to.maxY - size.height))
    } else if let from {
        origin = NSPoint(x: to.minX + ratio(frame.minX - from.minX, from.width - frame.width) * (to.width - size.width),
                         y: to.minY + ratio(frame.minY - from.minY, from.height - frame.height) * (to.height - size.height))
    }
    return NSRect(origin: origin, size: size)
}

func allowsGazeForTask(displayed: PetState, reported: PetState?) -> Bool { gazeStates.contains(displayed) }
