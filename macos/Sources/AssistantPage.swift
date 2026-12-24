// 레토와 대화 창의 웹 화면("레토의 숲" 시안). 왼쪽 대화 목록과 오른쪽 대화 화면을 그린다.
//
// 색, 크기, 움직임 값은 시안 chat.html 의 CSS 에서 마지막에 덮어쓴 값을 옮겼다.
// 입력칸과 그 아래 줄은 AssistantWindow.swift 가 맥 부품으로 이 화면 위에 올려 그린다(한글 조합,
// 붙여넣기, 스킬 목록을 그대로 쓰려고). 화면과 앱은 webkit 메시지(window.R 함수, retto 메시지)로만 주고받는다.
// AI 가 쓴 글은 모두 글자로 바꿔 넣고(esc), 링크는 화면 이동 없이 앱에 넘겨 브라우저로 연다.

import Foundation

/// 번들의 주아체를 화면에 넣을 글꼴 선언. 파일이 없으면(개발 빌드) 둥근 시스템 글꼴로 대신한다.
private func assistantJuaFontFace() -> String {
    guard let url = Bundle.main.url(forResource: rettoJuaFontName, withExtension: "ttf"),
          let data = try? Data(contentsOf: url) else { return "" }
    return "@font-face{font-family:Jua;src:url(data:font/ttf;base64,\(data.base64EncodedString())) format('truetype');font-display:block}"
}

/// 첫 화면 추천 카드 아이콘(retto-icons). 키는 화면 스크립트의 ICON 이름.
private func assistantIconsJSON() -> String {
    var icons: [String: String] = [:]
    for (key, file) in [("pr", "pull-request"), ("list", "checklist"), ("find", "search")] {
        guard let url = Bundle.main.url(forResource: file, withExtension: "svg", subdirectory: "AssistantIcons"),
              let svg = try? String(contentsOf: url, encoding: .utf8), svg.hasPrefix("<svg") else { continue }
        icons[key] = svg.replacingOccurrences(of: "<svg ", with: "<svg aria-hidden=\"true\" ")
    }
    let data = (try? JSONSerialization.data(withJSONObject: icons)) ?? Data("{}".utf8)
    return String(data: data, encoding: .utf8) ?? "{}"
}

func assistantPageHTML() -> String {
    #"""
<!doctype html><html lang="ko"><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; font-src data:; img-src data:">
<title>레토와 대화</title>
<style>
\#(assistantJuaFontFace())
:root{--ink:#69543F;--ink2:#55422F;--spring:cubic-bezier(.34,1.56,.64,1);--dock:170px}
html,body{margin:0;height:100%;overflow:hidden;background:#F5F5E6}
body{color:var(--ink);font:17.3px/1.65 ui-rounded,"SF Pro Rounded",-apple-system,BlinkMacSystemFont,"Apple SD Gothic Neo",sans-serif;word-break:keep-all;overflow-wrap:anywhere;-webkit-user-select:none;user-select:none;cursor:default}
*{box-sizing:border-box}
button{border-radius:20px;font:inherit;color:inherit;border:0;background:none;cursor:pointer;padding:0}
:focus-visible{outline:3px solid #6F9150;outline-offset:3px}
.jua,.sign b,.who,.bar h1,.hi h2,.picks button,.let button{font-family:Jua,ui-rounded,-apple-system,sans-serif;font-weight:400}
.win{position:relative;display:flex;height:100vh;background:#F5F5E6;overflow:hidden}
/* 폭신한 면: 안쪽 색 판과 아래쪽 두께 */
.clay{position:relative;isolation:isolate;--rim:color-mix(in oklab,var(--c,#FFFBEC) 84%,#94703A)}
.clay:before{content:"";position:absolute;inset:0;z-index:-1;background:var(--c,#FFFBEC);border-radius:var(--r,28px);box-shadow:0 2px 0 rgba(170,120,80,.16),0 6px 12px rgba(150,100,60,.12)}
.toy{display:inline-flex;align-items:center;justify-content:center;gap:7px;transition:transform .38s var(--spring)}
.toy:before{box-shadow:inset 0 0 0 2px rgba(255,255,248,.45),0 3px 0 var(--rim)}
.toy:hover{transform:translateY(-2px)}.toy:active{transform:translateY(4px) scale(1.03,.94);transition-duration:.07s}.toy:active:before{box-shadow:inset 0 3px 0 rgba(255,255,250,.35),0 0 0 var(--rim)}
.ico{width:44px;height:44px;flex:none;--r:50%}.ico svg{width:19px;height:19px}
svg.i{fill:none;stroke:var(--ink2);stroke-width:2.6;stroke-linecap:round;stroke-linejoin:round}

/* 왼쪽 목록: 민트 천 위의 크림색 판, 팻말, 메모 카드 */
.side{position:relative;width:244px;flex:none;padding:60px 16px 16px;display:flex;flex-direction:column;z-index:2;transition:width .45s cubic-bezier(.3,1.35,.5,1),padding .45s;
 background:#A6D9D0 url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='120' height='120' fill='%2397CDC4'%3E%3Cg transform='translate(28 30) rotate(-14)'%3E%3Cellipse cx='0' cy='4' rx='7' ry='5.6'/%3E%3Ccircle cx='-8' cy='-3' r='2.7'/%3E%3Ccircle cx='-3' cy='-8' r='2.9'/%3E%3Ccircle cx='3.400' cy='-8' r='2.9'/%3E%3Ccircle cx='8.400' cy='-3' r='2.7'/%3E%3C/g%3E%3Cg transform='translate(88 28) rotate(12)'%3E%3Cellipse rx='10' ry='6.5'/%3E%3Cpath d='M8 0L17-6V6Z'/%3E%3C/g%3E%3Cg transform='translate(30 90) rotate(-16)'%3E%3Cellipse rx='10' ry='6.5'/%3E%3Cpath d='M8 0L17-6V6Z'/%3E%3C/g%3E%3Cg transform='translate(90 90) rotate(16)'%3E%3Cellipse cx='0' cy='4' rx='7' ry='5.6'/%3E%3Ccircle cx='-8' cy='-3' r='2.7'/%3E%3Ccircle cx='-3' cy='-8' r='2.9'/%3E%3Ccircle cx='3.400' cy='-8' r='2.9'/%3E%3Ccircle cx='8.400' cy='-3' r='2.7'/%3E%3C/g%3E%3C/svg%3E") 0 0/120px 120px}
.side:before{content:"";position:absolute;inset:0;pointer-events:none;transition:background-color 1.2s}
.win[data-t="노을"] .side:before{background:rgba(232,130,90,.2)}.win[data-t="밤"] .side:before{background:rgba(58,66,108,.74)}
.side>*{position:relative}
.pad{flex:1;min-height:0;display:flex;flex-direction:column;padding:34px 13px 13px;--c:#FFFBEC;--r:32px}
.sign{position:absolute;top:-19px;left:50%;transform:translateX(-50%);padding:0 18px;white-space:nowrap;height:34px;z-index:2;background:#2FB5AC;border-radius:17px;box-shadow:0 3px 0 #239A92}
.sign b{display:block;padding-top:7px;text-align:center;font-size:17.3px;line-height:20px;color:#FFFDF2}
.new{flex:none;height:44px;width:100%;--c:#CFE0B4;--r:24px;font-weight:650;color:var(--ink2)}.new svg{display:none;width:18px;height:18px}
.day{font-size:14.7px;font-weight:650;color:#6B5233;margin:15px 6px 7px}
#list{flex:1;overflow:hidden auto;padding:0 4px 8px;margin:0 -4px}#list::-webkit-scrollbar{display:none}
.rowb{position:relative;display:grid;grid-template-columns:1fr auto;gap:1px 8px;width:100%;padding:10px 13px 11px;margin:0 0 9px;border-radius:18px;text-align:left;color:#4E3524;background:#FFFEF7;box-shadow:0 2px 0 #E9DCC0,0 5px 9px rgba(150,100,60,.09);transition:transform .34s var(--spring)}
.rowb .nm{grid-column:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:17.3px;font-weight:600;line-height:1.45}
.rowb time{grid-column:1;grid-row:2;font-size:14.7px;color:#6B5233}.rowb .ini{display:none;font-weight:700}
.rowb .st{grid-column:2;grid-row:1/3;align-self:center;width:10px;height:10px;border-radius:50%}
.rowb.on{background:#F8E2A0;box-shadow:0 2px 0 #E3C778,0 5px 9px rgba(150,100,60,.12)}
.rowb:hover{transform:translateY(-3px) rotate(-.5deg)}.rowb:active{transform:translateY(2px) scale(1.03,.92);transition-duration:.06s}
.un .st{background:#E58668}.busy .st{background:#7FAE55;animation:blink 1.5s ease-in-out infinite}@keyframes blink{50%{transform:scale(.62);opacity:.55}}
.rowb.pop0{animation:pick .5s var(--spring)}@keyframes pick{0%{transform:scale(.9,.74)}55%{transform:scale(1.03,1.06)}}
.drop .rowb{animation:drop .42s var(--spring) both;animation-delay:calc(var(--i)*38ms)}@keyframes drop{from{opacity:0;transform:translateY(-14px) scale(.95,.8)}}
.none{font-size:16px;margin:8px 10px;color:#6B4433}
.find{padding:4px 0 6px;animation:in .34s var(--spring)}.find[hidden]{display:none}
.find input{width:100%;height:42px;border:0;outline:0;border-radius:21px;background:#F5E9CF;padding:0 17px;font:inherit;font-size:17.3px;color:#4E3524;box-shadow:inset 0 2px 3px rgba(140,100,60,.16)}.find input::placeholder{color:#80624D}
.base{display:flex;justify-content:space-between;padding:8px 0 0}
.shut .side{width:88px;padding:44px 10px 16px}.shut .pad{padding:12px 11px}
.shut .sign,.shut .new span,.shut .day,.shut .nm,.shut .rowb time,.shut .seek,.shut .find,.shut .none{display:none}
.shut .new{width:46px;height:46px}.shut .new svg{display:block}.shut #list{padding-top:10px}
.shut .rowb{display:flex;align-items:center;justify-content:center;width:46px;height:42px;padding:0;margin:0 0 8px;border-radius:16px}
.shut .rowb .ini{display:block}.shut .rowb .st{position:absolute;right:-2px;top:-2px}

/* 대화: 크림색 바탕, 아래쪽 물결, 시간대 빛 */
.main{flex:1;min-width:0;display:flex;flex-direction:column;position:relative;isolation:isolate;background:#F5F5E6}
.sea{position:absolute;left:0;right:0;bottom:0;height:calc(var(--dock) + 25px);z-index:-2;overflow:hidden;background:linear-gradient(#92D3D3,#92D3D3) 0 11px/100% 100% no-repeat}
.sea:before{content:"";position:absolute;left:-80px;right:0;top:0;height:12px;background:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='80' height='12'%3E%3Cpath d='M0 11C14 11 26 1 40 1S66 11 80 11V12H0Z' fill='%2392D3D3'/%3E%3C/svg%3E") 0 0/80px 12px repeat-x;animation:sea 9s linear infinite}@keyframes sea{to{transform:translateX(80px)}}
.sea i{position:absolute;left:0;right:0;bottom:0;height:76px;background:#B0EEED}
.light{position:absolute;inset:0;z-index:-1;pointer-events:none;transition:background-color 1.2s}
.win[data-t="아침"] .light{background:rgba(255,222,190,.32)}.win[data-t="노을"] .light{background:rgba(244,160,116,.36)}.win[data-t="밤"] .light{background:rgba(58,66,108,.66)}
.bar{display:flex;align-items:center;gap:12px;padding:30px 24px 6px}
.bar h1{font-size:18.7px;color:var(--ink2);margin:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}

.log{flex:1;overflow-y:auto;margin-bottom:var(--dock);padding:26px 24px 38px;-webkit-mask:linear-gradient(transparent,#000 18px)}
.col>*{zoom:var(--txt,1)}.col{max-width:var(--colw,700px);margin:auto;display:flex;flex-direction:column;min-height:100%;justify-content:flex-end}
.msg{max-width:86%;font-size:17.3px;animation:in .5s var(--spring) both}.old{animation:none!important}@keyframes in{from{transform:translateY(12px) scale(.96,.9);opacity:0}}
.msg.ai{align-self:flex-start;transform-origin:10% 100%}.msg.me{align-self:flex-end;margin-top:22px;max-width:78%;transform-origin:90% 100%}
.bub{-webkit-user-select:text;user-select:text;cursor:auto}
.ai .bub{--r:42px 46px 28px 26px/38px 42px 28px 26px;padding:19px 20px 14px;margin-top:15px;min-width:118px}
.me .bub{--c:#CFE3D2;--r:32px 30px 24px 26px/30px 28px 24px 26px;padding:12px 20px 13px;color:var(--ink2)}
.msg+.ai,.line+.ai{margin-top:12px}details+.ai{margin-top:10px}
.bub p{margin:0 0 9px}.bub>:last-child,.body>:last-child{margin-bottom:0}
.bub ul,.bub ol{margin:0 0 10px;padding-left:19px}.bub li{margin:3px 0}.bub li::marker{color:#93B56C}.bub strong{color:var(--ink2);font-weight:700}
.bub a{color:#2F7F86;text-decoration:underline;text-underline-offset:3px;cursor:pointer}
code{font:16px/1.55 ui-monospace,Menlo,monospace}.bub :not(pre)>code{background:#EFE2C2;border-radius:6px;padding:1px 6px}
.code{margin:11px 0;padding:11px 14px 13px;background:#F1E7CB;border-radius:18px;box-shadow:inset 0 0 0 2px #E2D4AC}
.code header{display:flex;justify-content:space-between;font-size:14.7px;margin-bottom:3px;-webkit-user-select:none;user-select:none}.code header{align-items:center}
.code pre{margin:0;overflow-x:auto;color:var(--ink2)}
.meta{font-size:14.7px;padding:6px 14px 0;display:flex;gap:10px}.me .meta{justify-content:flex-end}.ai .meta{opacity:0;transition:opacity .2s}.ai:hover .meta,.ai:focus-within .meta{opacity:1}.cpb{display:inline-flex;align-items:center;justify-content:center;width:26px;height:26px;padding:0;border-radius:8px;text-decoration:none}.cpb:hover{background:rgba(120,88,45,.1)}.cpb svg{width:17px;height:17px;stroke-width:2}.win[data-t="밤"] .meta .cpb svg{stroke:#FFF6E3}
/* 고양이 귀 이름표 */
.who{position:absolute;left:20px;top:-15px;height:27px;line-height:27px;padding:0 14px;border-radius:14px;background:#F3BFA6;color:#5A3E1B;font-size:14.7px;white-space:nowrap;transition:background-color .25s;-webkit-user-select:none;user-select:none}
.who svg{position:absolute;top:-6px;width:14px;height:14px;fill:#F3BFA6;transition:fill .25s}.who svg:first-child{left:5px}.who svg:nth-child(2){right:5px}
.who.go{background:#A9CF86;color:#2F4A1C}.who.go svg{fill:#A9CF86}.who.no{background:#D9705F;color:#FFF9EE}.who.no svg{fill:#D9705F}
.who.hop{animation:hopt .42s var(--spring)}@keyframes hopt{0%{transform:scale(.88,1.1)}45%{transform:scale(1.07,.92)}}
/* 가장 최근 답 하나만 큰 대화판 */
.now{width:100%;max-width:100%;margin-top:26px}
.now .bub{--c:#FFFAEA;--r:66px 66px 40px 40px/54px 54px 38px 38px;padding:38px 42px 32px;font-size:18.7px;line-height:1.75;min-height:138px;color:#5A4129}
.now .bub:before{box-shadow:0 5px 0 #E8D3AE,0 14px 24px rgba(150,100,60,.16)}
.now .who{left:42px;top:-20px;height:36px;line-height:36px;padding:0 21px;border-radius:18px;font-size:17.3px}.now .who svg{width:18px;height:18px;top:-8px}.now .who svg:first-child{left:7px}.now .who svg:nth-child(2){right:7px}
.now strong{color:#B3553A}.live .bub{cursor:pointer}
.done .bub:before{animation:jig .6s var(--spring)}@keyframes jig{30%{transform:scale(1.018,.965)}60%{transform:scale(.994,1.015)}}
/* 허락 카드 */
.rowb.wait .st{background:#E39C3B!important;animation:none}
.askc{align-self:stretch;margin-top:14px;padding:13px 16px 15px;background:#FFF4DC;border-radius:18px;box-shadow:0 0 0 2px #E9B96A;font-size:16px;line-height:1.45;color:#4A3827}
.askc h3{margin:0 0 7px;font-size:17.3px;font-weight:700}.askc p{margin:0 0 9px;font-size:15px;overflow-wrap:anywhere}
.askc pre{margin:0 0 8px;padding:7px 11px;background:#F1E7CB;border-radius:9px;white-space:pre-wrap;overflow-wrap:anywhere;max-height:190px;overflow-y:auto;font:14.7px/1.4 ui-monospace,Menlo,monospace;-webkit-user-select:text;user-select:text}
.askc div{display:flex;flex-wrap:wrap;gap:7px}.askc button{padding:5px 14px 6px;border-radius:11px;font-size:15.3px;font-weight:600;background:#F3E4BF;color:#4A3827;box-shadow:0 2px 0 #E0CB9B}.askc button:disabled{opacity:.55}.askc .yes{background:#A9CF86;color:#2F4A1C;box-shadow:0 2px 0 #8DB266}
/* 작업 줄 */
details{align-self:flex-start;margin:14px 0 2px 8px;font-size:16px;max-width:90%}
summary{cursor:pointer;list-style:none;display:flex;gap:9px;align-items:center}summary::-webkit-details-marker{display:none}
summary:before{content:"";width:9px;height:9px;flex:none;background:#93B56C;border-radius:50% 44% 54% 46%;transition:.35s var(--spring)}details[open] summary:before{transform:scale(1.35,.75)}
details ol{list-style:none;margin:7px 0 0 4px;padding:2px 0 2px 16px;border-left:2px dashed #C9AF80}details li{margin:4px 0}
.tl code{font-size:15.3px}.tl.can{cursor:pointer}.tl .car{font-size:12px;margin-left:7px;opacity:.6}
.tb{margin:6px 0 8px;padding:9px 12px 4px;background:#F1E7CB;border-radius:14px;box-shadow:inset 0 0 0 2px #E2D4AC;-webkit-user-select:text;user-select:text;cursor:auto}
.tb .tt{font-size:14px;font-weight:650;color:#80624D;margin:2px 0}
.tb pre{margin:0 0 6px;white-space:pre-wrap;word-break:break-all;font:14.7px/1.5 ui-monospace,Menlo,monospace;color:var(--ink2);max-height:320px;overflow:auto}
.tb .add{color:#4E7F2E}.tb .del{color:#B3553A}
.line{align-self:flex-start;margin:12px 0 2px 8px;font-size:16px;display:flex;gap:9px;align-items:baseline;-webkit-user-select:text;user-select:text;max-width:90%}
.line:before{content:"";width:9px;height:9px;flex:none;border-radius:50%;background:#C9B89A;position:relative;top:1px}.line.err:before{background:#D9705F}
.file{display:inline-flex;align-items:center;gap:10px;padding:8px 14px 9px 10px;--c:#FFF9E9;--r:16px;font-size:16px;line-height:1.35;max-width:230px;margin:9px 6px 0 0;vertical-align:top}
.file b{display:block;font-weight:600;color:var(--ink2);overflow:hidden;text-overflow:ellipsis;white-space:nowrap;max-width:140px}
.file i{width:28px;height:34px;flex:none;background:#F2B8B5;border-radius:5px 10px 6px 7px;box-shadow:inset 0 -3px 4px rgba(130,80,60,.15)}
.thumb{display:block;max-width:220px;max-height:160px;border-radius:12px;margin-top:9px}
.dots{display:flex;gap:7px;padding:5px 2px;height:26px;align-items:flex-end}.dots i{width:14px;height:14px;border-radius:50%;background:#93B56C;transform-origin:50% 100%;animation:hop 1s infinite}.dots i:nth-child(2){background:#E9C35B;animation-delay:.14s}.dots i:nth-child(3){background:#E39C97;animation-delay:.28s}
@keyframes hop{0%,60%,100%{transform:none}10%{transform:scale(1.2,.75)}32%{transform:translateY(-10px) scale(.93,1.08)}52%{transform:scale(1.15,.82)}}
.picks{align-self:flex-end;display:flex;flex-wrap:wrap;justify-content:flex-end;gap:10px;margin-top:24px}
.picks button{padding:9px 19px 11px;font-size:17.3px;color:var(--ink2);--c:#F9E4AC;--r:22px;animation:drop .42s var(--spring) both}.picks button:nth-child(2){animation-delay:70ms}.picks button:nth-child(3){animation-delay:140ms}
#latest{position:absolute;left:50%;bottom:calc(var(--dock) + 16px);transform:translateX(-50%);height:34px;padding:0 16px;font-size:16px;font-weight:600;color:var(--ink2);--c:#FBE9C4;--r:17px;z-index:3}#latest[hidden]{display:none}
/* 첫 화면: 추천 질문과 고양이 섬 */
.hi{padding:0 0 150px;text-align:center}.hi h2{font-size:29.3px;margin:0 0 6px;color:var(--ink2);letter-spacing:-.4px}.hi p{margin:0 0 28px}
.let{display:grid;grid-template-columns:repeat(3,1fr);gap:16px}
.let button{display:flex;align-items:center;gap:12px;text-align:left;padding:14px 15px 16px;font-size:17.3px;line-height:1.35;color:var(--ink2);--c:#FFFAEC;--r:22px;transition:transform .42s var(--spring)}
.let button:hover{transform:translateY(-6px) rotate(-1deg)}.let button:active{transform:scale(1.04,.92)}
.t{width:46px;height:46px;flex:none;border-radius:14px;display:block;overflow:hidden}.t svg{width:100%;height:100%;display:block}
.isle{position:absolute;right:7%;bottom:calc(var(--dock) + 13px);width:250px;height:125px;z-index:-1;opacity:0;transform:translateY(24px);transition:.5s var(--spring);pointer-events:none}.home .isle{opacity:1;transform:none}
.boat{animation:bo 4.5s ease-in-out infinite;transform-origin:210px 118px}@keyframes bo{50%{transform:translateY(3px) rotate(4deg)}}
.win[data-t="밤"] .bar h1,.win[data-t="밤"] .meta,.win[data-t="밤"] summary,.win[data-t="밤"] details,.win[data-t="밤"] .line,.win[data-t="밤"] .hi h2,.win[data-t="밤"] .hi p{color:#FFF6E3}
@media (max-width:820px){.let{grid-template-columns:1fr}}
@media (prefers-reduced-motion:reduce){*,*:before{animation-duration:.01ms!important;animation-iteration-count:1!important;animation-delay:0s!important;transition-duration:.01ms!important}}
/* 설정 페이지: 톱니바퀴를 누르면 대화 화면 자리를 덮음. 왼쪽 목차, 오른쪽 "이름, 설명, 조작" 줄 */
.setp{position:fixed;inset:0;z-index:30;background:#F5F5E6;display:grid;grid-template-columns:210px 1fr;grid-template-rows:auto 1fr}.setp[hidden]{display:none}
.sethd{grid-column:1/3;display:flex;align-items:center;gap:14px;padding:44px 28px 14px 24px;border-bottom:1.5px solid #E9DFC7}
.sethd h2{font-family:Jua,ui-rounded,-apple-system,sans-serif;font-weight:400;font-size:24px;color:var(--ink2);margin:0;flex:none}
.setq{flex:1;max-width:420px;height:36px;border:1.5px solid #E3D3B2;outline:0;border-radius:10px;background:#FFFDF6;padding:0 13px;font:inherit;font-size:16px;color:#4E3524}.setq:focus{border-color:#B9A27C}
.setx{margin-left:auto}
.setn{overflow-y:auto;padding:16px 12px;border-right:1.5px solid #E9DFC7}
.setn button{display:block;width:100%;text-align:left;font-family:inherit;font-size:16.5px;font-weight:550;color:#5A4129;padding:8px 12px;border-radius:9px;margin-bottom:2px}
.setn button:hover{background:#EFE6D0}.setn button.on{background:#E5EFD6;color:#2F4A1C;font-weight:700}
.setc{overflow-y:auto;padding:8px 32px 60px}
.sets{max-width:760px;margin:18px auto 0}.sets[hidden]{display:none}
.sets h3{font-family:Jua,ui-rounded,-apple-system,sans-serif;font-weight:400;font-size:20px;color:var(--ink2);margin:0 0 8px 2px}
.setl0{background:#FFFDF6;border:1.5px solid #EADFC6;border-radius:14px;overflow:hidden}
.setr{display:flex;align-items:center;gap:20px;padding:14px 18px;border-top:1.5px solid #F0E7D3}.setr:first-child{border-top:0}.setr[hidden]{display:none}
.setr.col{flex-direction:column;align-items:stretch;gap:10px}
.setl{flex:1;min-width:0}.setl b{display:block;font-size:17.3px;font-weight:650;color:#3F2E1F;line-height:1.4}.setl small{display:block;font-size:15.3px;color:#8A715A;margin-top:3px;line-height:1.45}
.setv{flex:none;display:flex;gap:8px;align-items:center;flex-wrap:wrap;justify-content:flex-end;max-width:60%}
.sett{font-size:15.5px;color:#5A4129;overflow-wrap:anywhere;text-align:right;font-family:ui-monospace,SFMono-Regular,Menlo,monospace}
.sw{position:relative;width:46px;height:27px;border-radius:14px;background:#DCCFB4;transition:background .2s;flex:none}
.sw:after{content:"";position:absolute;top:3px;left:3px;width:21px;height:21px;border-radius:50%;background:#fff;box-shadow:0 1px 3px rgba(80,50,20,.3);transition:transform .2s var(--spring)}
.sw.on{background:#8DB266}.sw.on:after{transform:translateX(19px)}
.sel{-webkit-appearance:none;appearance:none;font:inherit;font-size:16px;color:#3F2E1F;background:#FBF4E4 url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 12 8'%3E%3Cpath d='M1 1.5l5 5 5-5' fill='none' stroke='%237A6046' stroke-width='1.8'/%3E%3C/svg%3E") no-repeat right 11px center/11px;border:1.5px solid #E3D3B2;border-radius:9px;padding:6px 32px 6px 12px;min-width:150px;cursor:pointer}
.sel:focus{outline:0;border-color:#B9A27C}
.sbtn{font-family:inherit;font-size:15.5px;font-weight:600;color:#4E3524;background:#F3E8D0;border:1.5px solid #E3D3B2;border-radius:9px;padding:5px 13px}.sbtn:hover{background:#EDDFC0}
.sarea{width:100%;min-height:110px;resize:vertical;box-sizing:border-box;font:inherit;font-size:16px;line-height:1.55;color:#3F2E1F;background:#FBF4E4;border:1.5px solid #E3D3B2;border-radius:10px;padding:10px 12px;outline:0}.sarea:focus{border-color:#B9A27C}
.slist{list-style:none;margin:0;padding:0;border:1.5px solid #F0E7D3;border-radius:10px;max-height:260px;overflow-y:auto}
.slist li{display:flex;align-items:baseline;gap:10px;padding:7px 12px;border-top:1px solid #F3ECDD;font-size:15.5px}.slist li:first-child{border-top:0}
.slist b{font-weight:600;color:#3F2E1F;font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:15px}.slist span{color:#8A715A;flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.slist .sx{margin-left:auto;font-size:14.5px;color:#A0523F;text-decoration:underline;text-underline-offset:3px}
.slist .none{color:#8A715A}
.sbr{display:flex;gap:8px;justify-content:flex-end}
.skeys{display:grid;grid-template-columns:1fr auto;gap:8px 20px;font-size:16px}.skeys kbd{font:inherit;font-weight:600;color:#3F2E1F;background:#F3E8D0;border:1.5px solid #E3D3B2;border-radius:7px;padding:1px 9px;justify-self:end}
.snone{padding:40px 0;text-align:center;color:#8A715A;font-size:16px}
.notime .meta span{display:none}
</style>
<div class="win" id="win" data-t="낮">
 <aside class="side"><div class="pad clay"><div class="sign"><b>Retto-Terminal</b></div>
  <button class="new toy clay" id="new" title="새 대화 (⌘N)" aria-label="새 대화"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg><span>새 대화</span></button>
  <nav id="list" aria-label="대화 목록"></nav><p class="none" id="none" hidden>찾는 대화가 없어요</p>
  <div class="find" id="fd" hidden><input id="q" type="search" placeholder="대화 제목으로 찾기" aria-label="대화 찾기"></div>
  <div class="base"><button class="ico toy clay" style="--c:#FBE9C4" id="set" aria-label="설정" title="설정"><svg class="i" viewBox="0 0 24 24"><path d="M4 7h9M19 7h1M4 17h1M11 17h9"/><circle cx="16" cy="7" r="2.6"/><circle cx="8" cy="17" r="2.6"/></svg></button><button class="ico toy clay seek" style="--c:#FBE9C4" id="sk" aria-label="대화 찾기" title="대화 찾기" aria-expanded="false"><svg class="i" viewBox="0 0 24 24"><circle cx="11" cy="11" r="6"/><path d="M15.700 15.700L20 20"/></svg></button></div>
 </div></aside>
 <section class="main">
  <svg class="isle" viewBox="0 0 250 125" aria-hidden="true"><path d="M8 125C12 82 34 62 60 60L66 36Q69 30 74 35L88 52H112L126 35Q131 30 134 36L140 60C164 66 176 92 180 125Z" fill="#8FCB9B"/><path d="M8 125C10 108 16 96 24 90C60 104 130 104 166 92C174 100 178 112 180 125Z" fill="#E9B08A"/><path d="M71 47L75 56L84 57ZM129 47L125 56L116 57Z" fill="#F6B9B4"/><path d="M82 74Q88 80 94 74M106 74Q112 80 118 74M97 82Q100 85 103 82" fill="none" stroke="#5B8E69" stroke-width="3" stroke-linecap="round"/><g class="boat"><path d="M190 108H240Q236 122 226 122H204Q194 122 190 108Z" fill="#F08A7A"/><path d="M212 104V70L190 100Q189 104 193 104Z" fill="#FFFDF5"/><path d="M217 104V78L236 100Q238 104 234 104Z" fill="#FFD978"/></g></svg>
  <div class="sea" aria-hidden="true"><i></i></div><div class="light"></div>
  <div class="bar"><button class="ico toy clay" style="--c:#F3E4BF" id="tog" aria-label="대화 목록 여닫기" title="대화 목록 여닫기"><svg class="i" viewBox="0 0 24 24"><path d="M5 6h14M5 12h9M5 18h12"/></svg></button><h1 id="ttl">새 대화</h1></div>
  <div class="log" id="log"><div class="col" id="col" aria-live="polite"></div></div>
  <button class="toy clay" id="latest" hidden>최신 메시지로</button>
 </section>
 <div class="setp" id="setp" hidden></div>
</div>
<script>
(()=>{
const $=i=>document.getElementById(i),win=$('win'),log=$('log'),col=$('col');
const post=(a,o)=>{try{webkit.messageHandlers.retto.postMessage(Object.assign({a},o||{}))}catch(e){}};
const esc=s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const ICON=\#(assistantIconsJSON());
const EAR='<svg viewBox="0 0 14 14" aria-hidden="true"><path d="M0 14C1 6 4 0 7 0C10 0 13 6 14 14Z"/></svg>';
const COPY='<svg class="i cp" viewBox="0 0 24 24"><rect x="8.5" y="8.5" width="11" height="11" rx="2.5"/><path d="M15.5 8.5V6.5a2 2 0 0 0-2-2h-7a2 2 0 0 0-2 2v7a2 2 0 0 0 2 2h2"/></svg>',DONE='<svg class="i cp" viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';
const tag=(t,k)=>`<span class="who ${k||''}">${EAR}${EAR}<span class="wt">${esc(t)}</span></span>`;
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
let P={tasks:false,typing:true},shutG=new Set(),S={items:[],cur:null},C=null,L={text:'',state:'생각 중'},shown=0,timer=null,follow=true,openG=new Set(),openT=new Set(),RAW={},count=0,hadLive=false;

// 마크다운은 코드 블록, 목록, 굵게, 기울임, 인라인 코드, 링크만. 글은 전부 esc 를 거친다.
function inl(s){return s.split(/(`[^`\n]+`)/).map(p=>{
 if(p.length>2&&p[0]==='`'&&p[p.length-1]==='`')return '<code>'+esc(p.slice(1,-1))+'</code>';
 const links=[],emph=x=>x.replace(/\*\*([^*\n]+?)\*\*/g,'<strong>$1</strong>').replace(/(^|[^*\w])\*([^*\n]+)\*(?![\w*])/g,'$1<em>$2</em>');
 const s=esc(p.replace(/\uE000/g,'')).replace(/\[([^\]\n]+)\]\((https?:\/\/[^)\s]+)\)/g,(m,t,u)=>{links.push(`<a href="#" data-href="${u}">${emph(t)}</a>`);return '\uE000'+(links.length-1)+'\uE000'});
 return emph(s).replace(/\uE000(\d+)\uE000/g,(m,i)=>links[+i])}).join('')}
function block(b){let out='',run=[],kind=null;
 const flush=()=>{if(!run.length)return;
  if(kind==='ul'||kind==='ol')out+=`<${kind}>`+run.map(x=>`<li>${inl(x)}</li>`).join('')+`</${kind}>`;
  else out+='<p>'+run.map(x=>{const h=x.match(/^#{1,4}\s+(.*)/);return h?`<strong>${inl(h[1])}</strong>`:inl(x)}).join('<br>')+'</p>';run=[]};
 for(const x of b.split('\n')){let k='p',v=x,m;
  if(m=x.match(/^\s*[-*]\s+(.*)/)){k='ul';v=m[1]}else if(m=x.match(/^\s*\d+[.)]\s+(.*)/)){k='ol';v=m[1]}
  if(k!==kind){flush();kind=k}run.push(v)}
 flush();return out}
function md(t){return String(t||'').split('```').map((p,i)=>{
 if(i%2){const n=p.indexOf('\n'),lang=n<0?'':p.slice(0,n).trim(),code=n<0?'':p.slice(n+1);
  return `<div class="code"><header><span>${esc(lang)||'code'}</span><button class="cpb" data-copy aria-label="코드 복사" title="복사">${COPY}</button></header><pre><code>${esc(code.replace(/\s+$/,''))}</code></pre></div>`}
 return p.split(/\n[ \t]*\n/).map(b=>b.replace(/^\n+|\n+$/g,'')).filter(b=>b.trim()).map(block).join('')}).join('')}
function diff(t){return String(t).split('\n').map(l=>l.startsWith('+ ')?`<span class="add">${esc(l)}</span>`:l.startsWith('- ')?`<span class="del">${esc(l)}</span>`:esc(l)).join('\n')}

// 왼쪽 목록
function drawList(fx){const box=$('list'),w=$('q').value.trim().toLowerCase();box.innerHTML='';box.classList.toggle('drop',fx==='drop');let last,n=0;
 S.items.forEach(c=>{if(w&&!c.t.toLowerCase().includes(w))return;
  if(last!==c.day){const h=document.createElement('div');h.className='day';h.textContent=last=c.day;box.append(h)}
  const b=document.createElement('button');const on=c.id===S.cur;
  b.className='rowb'+(on?' on':'')+(on&&fx==='pick'?' pop0':'')+(c.busy?' busy':'')+(c.ask?' wait':'')+(c.un&&!c.busy?' un':'');
  b.style.setProperty('--i',n++);b.title=c.t;if(on)b.setAttribute('aria-current','true');
  b.setAttribute('aria-label',c.t+', '+c.tm+(c.ask?', 허락 기다리는 중':c.busy?', 답하는 중':c.un?', 안 읽은 답 있음':''));
  b.innerHTML=`<i class="st"></i><span class="ini">${esc(c.ini)}</span><span class="nm">${esc(c.t)}</span><time>${esc(c.tm)}</time>`;
  b.onclick=()=>post('select',{id:c.id});b.oncontextmenu=e=>{e.preventDefault();post('context',{id:c.id})};box.append(b)});
 $('none').hidden=n>0||!w}
function list(d){const moved=S.cur!==d.cur;S=d;drawList(d.fx||(moved?'pick':''))}

// 대화
const nearBottom=()=>log.scrollHeight-log.scrollTop-log.clientHeight<60;
const end=()=>{log.scrollTop=log.scrollHeight;$('latest').hidden=true};
log.addEventListener('scroll',()=>{follow=nearBottom();if(follow)$('latest').hidden=true});
$('latest').onclick=()=>{follow=true;end()};
function home(){return `<div class="hi"><h2>오늘은 뭐부터 해 볼까요?</h2><p>개인 레포는 바로 고치고, 다른 폴더나 GitHub에 올리는 일은 물어보고 해요.</p><div class="let">${[['pr','내 레포에 열린 PR 있어?'],['list','어제 한 일을 커밋으로 정리해 줘'],['find','최근에 고친 레포 알려 줘']].map(([k,q])=>`<button class="clay" data-q="${esc(q)}"><span class="t">${ICON[k]||''}</span><span>${esc(q)}</span></button>`).join('')}</div></div>`}
function bubble(e,i,o){const d=document.createElement('div');d.className='msg '+(e.r==='me'?'me':'ai')+(o.now?' now':'')+(o.old?' old':'')+(o.done?' done':'');
 let h='<div class="bub clay">';
 if(e.r==='me'){h+=esc(e.x).replace(/\n/g,'<br>');(e.files||[]).forEach(f=>{h+=f.thumb?`<img class="thumb" src="${esc(f.thumb)}" alt="${esc(f.name)}">`:`<span class="file clay"><i></i><span><b>${esc(f.name)}</b>${esc(f.kind)}</span></span>`})}
 else{h+=(o.tag?tag(o.tag,o.cls):'')+md(e.x);RAW[i]=e.x}
 h+='</div><div class="meta">'+(e.r==='me'?'':`<button class="cpb" data-all="${i}" aria-label="답 복사" title="복사">${COPY}</button>`)+`<span>${esc(e.at||'')}</span></div>`;d.innerHTML=h;return d}
function work(items,g,old){const d=document.createElement('details');d.dataset.g=g;if(openG.has(g)||(P.tasks&&!shutG.has(g)))d.open=true;if(old)d.classList.add('old');
 const name=x=>x.split(':')[0].trim();
 let h=`<summary>작업 ${items.length}개, 마지막은 ${esc(name(items[items.length-1].e.x))}</summary><ol>`;
 items.forEach(({e,i,outs})=>{const k=e.x.indexOf(':'),label=k<0?e.x:e.x.slice(0,k).trim(),target=k<0?'':e.x.slice(k+1).trim();const can=!!(e.d||outs.length),open=can&&openT.has(i);
  h+=`<li class="tl${can?' can':''}" data-tool="${i}">${esc(label)}${target?` <code>${esc(target)}</code>`:''}${can?`<span class="car">${open?'접기':'보기'}</span>`:''}`;
  if(open){h+='<div class="tb">';if(e.d)h+='<div class="tt">입력</div><pre>'+diff(e.d)+'</pre>';if(outs.length)h+='<div class="tt">결과</div><pre>'+esc(outs.join('\n'))+'</pre>';h+='</div>'}
  h+='</li>'});
 d.innerHTML=h+'</ol>';d.addEventListener('toggle',()=>{if(d.open){openG.add(g);shutG.delete(g)}else{openG.delete(g);shutG.add(g)}});return d}
function line(text,k,old){const d=document.createElement('div');d.className='line '+k+(old?' old':'');d.textContent=text;return d}
function chat(d){
 const same=C&&C.id===d.id;
 if(!same){openG=new Set();shutG=new Set();openT=new Set();follow=true;shown=0;hadLive=false}
 C=d;$('ttl').textContent=d.title;
 win.classList.toggle('home',!!d.home);
 const keep=log.scrollTop,prev=same?count:Infinity;count=d.entries.length;col.innerHTML='';RAW={};
 if(d.home){col.innerHTML=home();hadLive=false;return end()}
 const E=d.entries,outs={},byId={};let lastTool=null,U=-1;
 E.forEach((e,i)=>{if(e.r==='tool'){lastTool=i;if(e.tid)byId[e.tid]=i}else if(e.r==='out'){const t=e.tid&&byId[e.tid]!=null?byId[e.tid]:lastTool;if(t!=null)(outs[t]=outs[t]||[]).push(e.x)}if(e.r==='me')U=i});
 const stopped=!d.running&&E.slice(U+1).some(e=>e.r==='err');
 let nowIdx=-1;for(let i=E.length-1;i>U;i--){if(E[i].r==='out')continue;if(E[i].r==='ai')nowIdx=i;break}
 // 이름표는 마지막 답판에만. 하는 중이면 진행 상태, 끝났으면 "완료", 멈췄으면 "멈췄어요".
 const liveOnEntry=d.running&&nowIdx>=0;
 const stopErrors=[];let group=[];
 const flushGroup=()=>{if(!group.length)return;col.append(work(group,group[0].i,group[0].i<prev));group=[]};
 E.forEach((e,i)=>{if(e.r==='out')return;if(e.r!=='tool')flushGroup();const old=i<prev;
  if(e.r==='tool')group.push({e,i,outs:outs[i]||[]});
  else if(e.r==='me')col.append(bubble(e,i,{old}));
  else if(e.r==='ai'){const isNow=i===nowIdx;const b=bubble(e,i,{now:isNow,old:old||(isNow&&hadLive),done:isNow&&!d.running&&hadLive,
    tag:!isNow?'':liveOnEntry?L.state:stopped?'멈췄어요':'완료',cls:isNow&&liveOnEntry?'go':isNow&&stopped?'no':''});if(isNow&&liveOnEntry)b.id='live';col.append(b)}
  else if(e.r==='err'&&stopped&&i>U&&nowIdx<0)stopErrors.push(e.x);
  else col.append(line(e.x,e.r==='err'?'err':'note',old))});
 flushGroup();
 if(stopErrors.length)col.append(bubble({r:'ai',x:stopErrors.join('\n\n'),at:''},'stop',{now:true,old:hadLive,tag:'멈췄어요',cls:'no'}));
 if(d.running&&!liveOnEntry){const b=document.createElement('div');b.className='msg ai now live'+(hadLive?' old':'');b.id='live';b.innerHTML='<div class="bub clay">'+tag(L.state,'go')+'<div class="body"></div></div>';col.append(b);paintLive()}
 hadLive=!!d.running;
 if(!d.running&&!stopped&&nowIdx>=0&&d.picks&&d.picks.length){const p=document.createElement('div');p.className='picks';d.picks.forEach(t=>{const b=document.createElement('button');b.className='toy clay';b.dataset.q=t;b.textContent=t;p.append(b)});col.append(p)}
 // 허락 카드. 새 카드는 놓치지 않게 맨 아래로 내린다.
 if(d.running&&d.ask){const a=d.ask,b=document.createElement('div');b.className='askc';b.setAttribute('role','group');b.setAttribute('aria-label','허락 필요');
  b.innerHTML=`<h3>${esc(a.title)}</h3>${a.details.length?`<pre>${esc(a.details.join('\n'))}</pre>`:''}<p>실행할 명령</p><pre>${esc(a.cmd)}</pre>${a.why?`<p>레토가 적은 까닭: ${esc(a.why)}</p>`:''}${a.always?`<p>"계속 허용"은 이 대화에서 ${esc(a.always)}에만 적용돼요.</p>`:''}<div><button class="yes" data-ask="yes">허용</button>${a.always?'<button data-ask="always">이 대화에서 계속 허용</button>':''}<button data-ask="no">거절</button></div>`;
  col.append(b);if(askId!==a.id){askId=a.id;askAt=Date.now();follow=true}
  // 앞 카드를 두 번 눌러 새 카드까지 누르는 일이 없게 잠깐 꺼 둔다.
  const bs=b.querySelectorAll('button'),left=600-(Date.now()-askAt);if(left>0){bs.forEach(x=>x.disabled=true);setTimeout(()=>bs.forEach(x=>x.disabled=false),left)}}
 if(follow)end();else{log.scrollTop=keep;if(log.scrollHeight-log.clientHeight-keep>60)$('latest').hidden=false}}

// 써지는 중인 답: 한 글자씩, 문장 끝에서 쉬고, 눌렀거나 "동작 줄이기"면 바로 다 보인다.
function paintLive(){const el=$('live');if(!el)return;const w=el.querySelector('.wt');
 if(w&&w.textContent!==L.state){w.textContent=L.state;const t=w.parentNode;t.classList.remove('hop');void t.offsetWidth;t.classList.add('hop')}
 const body=el.querySelector('.body');if(!body)return;
 if(!L.text||!shown){body.innerHTML='<div class="dots" role="status" aria-label="답하는 중"><i></i><i></i><i></i></div>';return}
 body.innerHTML=md(L.text.slice(0,shown))}
function tick(){timer=null;const t=L.text;if(!$('live')||shown>=t.length)return;
 if(reduce.matches){shown=t.length;paintLive();if(follow)end();return}
 const behind=t.length-shown;shown=Math.min(t.length,shown+(behind>160?Math.ceil(behind/40):1));paintLive();if(follow)end();
 const c=t[shown-1],next=t[shown]||' ';
 const delay=behind>60?12:/[.!?。]/.test(c)&&/\s/.test(next)?320:c===','?150:26;
 if(shown<t.length)timer=setTimeout(tick,delay)}
function live(d){if(L.text.startsWith(d.text))shown=Math.min(shown,d.text.length);else if(!d.text.startsWith(L.text.slice(0,shown)))shown=0;L=d;if(reduce.matches||!P.typing)shown=L.text.length;paintLive();if(!timer)timer=setTimeout(tick,26)}

let askId=null,askAt=0;
col.addEventListener('click',e=>{const t=e.target,lv=$('live');
 const ak=t.closest('[data-ask]');if(ak){ak.closest('.askc').querySelectorAll('button').forEach(b=>b.disabled=true);post('ask',{id:askId,v:ak.dataset.ask});return}
 if(lv&&lv.contains(t)&&L.text&&shown<L.text.length){shown=L.text.length;paintLive()}
 const a=t.closest('a[data-href]');if(a){e.preventDefault();post('link',{url:a.dataset.href});return}
 const q=t.closest('[data-q]');if(q){post('send',{text:q.dataset.q});return}
 const cp=t.closest('[data-copy]');if(cp){post('copy',{text:cp.closest('.code').querySelector('code').textContent});flash(cp);return}
 const ca=t.closest('[data-all]');if(ca){post('copy',{text:RAW[ca.dataset.all]||''});flash(ca);return}
 if(t.closest('.tb'))return;
 const tl=t.closest('.tl.can');if(tl){const i=+tl.dataset.tool;openT.has(i)?openT.delete(i):openT.add(i);const f=follow;follow=false;chat(C);follow=f}});
function flash(b){b.innerHTML=DONE;b.title='복사했어요';setTimeout(()=>{b.innerHTML=COPY;b.title='복사'},1300)}
document.addEventListener('contextmenu',e=>{if(!String(getSelection()))e.preventDefault()});
$('new').onclick=()=>post('new');$('tog').onclick=()=>post('toggle');$('set').onclick=()=>post('gear');
$('sk').onclick=()=>{const f=$('fd');f.hidden=!f.hidden;$('sk').setAttribute('aria-expanded',!f.hidden);if(f.hidden){$('q').value='';drawList()}else $('q').focus()};
$('q').oninput=()=>drawList();$('q').onkeydown=e=>{if(e.key==='Escape'){$('sk').click();$('sk').focus()}};
$('list').onkeydown=e=>{const d={ArrowDown:1,ArrowUp:-1}[e.key];if(!d)return;e.preventDefault();const b=[...document.querySelectorAll('.rowb')],n=b[b.indexOf(document.activeElement)+d];if(n)n.focus()};
// 설정 페이지. 항목과 값은 앱이 보내고, 바꾸면 id 와 값만 돌려보냄.
const XICON='<svg class="i" viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18"/></svg>';
let SETQ='',SETNAV='';
function setRow(r){const sub=r.sub?`<small>${esc(r.sub)}</small>`:'';const lab=`<div class="setl"><b>${esc(r.label)}</b>${sub}</div>`;
 const key=esc((r.label+' '+(r.sub||'')+' '+(r.text||'')+' '+((r.opts||[]).map(o=>o.t).join(' '))+' '+((r.items||[]).map(o=>o.t).join(' '))).toLowerCase());
 const btns=(r.btns||[]).map(b=>`<button class="sbtn" data-act="${esc(b.id)}">${esc(b.t)}</button>`).join('');
 if(r.k==='switch')return `<div class="setr" data-key="${key}">${lab}<div class="setv"><button class="sw${r.on?' on':''}" role="switch" aria-checked="${r.on?'true':'false'}" aria-label="${esc(r.label)}" data-sw="${esc(r.id)}"></button></div></div>`;
 if(r.k==='select')return `<div class="setr" data-key="${key}">${lab}<div class="setv"><select class="sel" aria-label="${esc(r.label)}" data-sel="${esc(r.id)}">${(r.opts||[]).map(o=>`<option value="${esc(o.v)}"${o.v===r.value?' selected':''}${o.off?' disabled':''}>${esc(o.t)}</option>`).join('')}${(r.opts||[]).some(o=>o.v===r.value)?'':'<option value="" selected disabled>고르기</option>'}</select></div></div>`;
 if(r.k==='area')return `<div class="setr col" data-key="${key}">${lab}<textarea class="sarea" data-area="${esc(r.id)}" placeholder="${esc(r.ph||'')}" aria-label="${esc(r.label)}">${esc(r.value||'')}</textarea></div>`;
 if(r.k==='list'){const li=(r.items||[]).map(o=>`<li><b>${esc(o.t)}</b>${o.s?`<span>${esc(o.s)}</span>`:'<span></span>'}${o.x?`<button class="sx" data-act="${esc(o.x)}">빼기</button>`:''}</li>`).join('')||(r.empty?`<li class="none">${esc(r.empty)}</li>`:'');
  return `<div class="setr col" data-key="${key}">${lab}${li?`<ul class="slist">${li}</ul>`:''}${btns?`<div class="sbr">${btns}</div>`:''}</div>`}
 if(r.k==='keys')return `<div class="setr col" data-key="${key}"><div class="skeys">${(r.items||[]).map(o=>`<span>${esc(o.t)}</span><kbd>${esc(o.key)}</kbd>`).join('')}</div></div>`;
 return `<div class="setr" data-key="${key}">${lab}<div class="setv">${r.text?`<span class="sett">${esc(r.text)}</span>`:''}${btns}</div></div>`}
function settings(d){const p=$('setp');if(!d){p.hidden=true;p.innerHTML='';SETQ='';return}
 const first=p.hidden,c0=p.querySelector('.setc'),keep=c0?c0.scrollTop:0,area=document.activeElement&&document.activeElement.dataset?document.activeElement.dataset.area:null;
 if(area)return;
 const secs=d.sections||[];
 let h=`<div class="sethd"><h2>설정</h2><input class="setq" id="setq" type="search" placeholder="설정 찾기" aria-label="설정 찾기" value="${esc(SETQ)}"><button class="ico toy clay setx" style="--c:#F3E4BF" id="setx" aria-label="설정 닫기" title="닫기 (esc)">${XICON}</button></div>`;
 h+=`<nav class="setn" aria-label="설정 목차">${secs.map(s=>`<button data-nav="${esc(s.id)}"${s.id===SETNAV?' class="on"':''}>${esc(s.title)}</button>`).join('')}</nav><div class="setc" id="setc">`;
 secs.forEach(s=>{h+=`<section class="sets" id="set-${esc(s.id)}"><h3>${esc(s.title)}</h3><div class="setl0">${(s.rows||[]).map(setRow).join('')}</div></section>`});
 p.innerHTML=h+'<div class="snone" id="snone" hidden>맞는 설정이 없어요</div></div>';p.hidden=false;
 filterSettings();$('setc').scrollTop=first?0:keep;if(first)setTimeout(()=>$('setq').focus(),30)}
function filterSettings(){const q=SETQ.trim().toLowerCase();let any=false;
 document.querySelectorAll('#setp .sets').forEach(sec=>{let n=0;const titleHit=q&&sec.querySelector('h3').textContent.toLowerCase().includes(q);
  sec.querySelectorAll('.setr').forEach(r=>{const hit=!q||titleHit||r.dataset.key.includes(q);r.hidden=!hit;if(hit)n++});
  sec.hidden=n===0;if(n)any=true});
 const none=$('snone');if(none)none.hidden=any}
let areaTimer=null;
$('setp').addEventListener('input',e=>{const t=e.target;if(t.id==='setq'){SETQ=t.value;filterSettings();return}
 if(t.dataset.area){clearTimeout(areaTimer);const v=t.value,id=t.dataset.area;areaTimer=setTimeout(()=>post('set',{id,v}),500)}});
$('setp').addEventListener('change',e=>{const t=e.target;if(t.dataset.sel)post('set',{id:t.dataset.sel,v:t.value})});
$('setp').addEventListener('focusout',e=>{const t=e.target;if(t.dataset&&t.dataset.area){clearTimeout(areaTimer);post('set',{id:t.dataset.area,v:t.value})}});
$('setp').addEventListener('click',e=>{const t=e.target;if(t.closest('#setx')){post('setclose');return}
 const nv=t.closest('[data-nav]');if(nv){SETNAV=nv.dataset.nav;document.querySelectorAll('.setn button').forEach(b=>b.classList.toggle('on',b===nv));const sec=$('set-'+SETNAV);if(sec)$('setc').scrollTo({top:sec.offsetTop-12,behavior:reduce.matches?'auto':'smooth'});return}
 const sw=t.closest('[data-sw]');if(sw){const on=!sw.classList.contains('on');sw.classList.toggle('on',on);sw.setAttribute('aria-checked',on);post('set',{id:sw.dataset.sw,v:on?'on':'off'});return}
 const a=t.closest('[data-act]');if(a)post('set',{id:a.dataset.act})});
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!$('setp').hidden){if(e.target.id==='setq'&&SETQ){SETQ='';e.target.value='';filterSettings();return}e.preventDefault();post('setclose')}});
function prefs(p){P=p;win.classList.toggle('notime',!p.timestamps);const r=document.documentElement.style;r.setProperty('--colw',(p.width||700)+'px');r.setProperty('--txt',p.size||1)}
window.R={list,chat,settings,prefs,bottom:()=>{follow=true;end()},live,time:t=>{win.dataset.t=t},shut:b=>{win.classList.toggle('shut',!!b);if(b&&!$('fd').hidden)$('sk').click();drawList('drop')},dock:h=>document.documentElement.style.setProperty('--dock',h+'px')};
post('ready');
})();
</script></html>
"""#
}
