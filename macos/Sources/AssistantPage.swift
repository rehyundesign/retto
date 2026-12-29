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
.bar .tools{margin-left:auto;display:flex;gap:2px;flex:none}.bar .tools button{display:grid;place-items:center;width:34px;height:34px;border-radius:11px;color:var(--ink2)}.bar .tools button:hover,.bar .tools button:focus-visible,.bar .tools button.on{background:rgba(255,248,230,.75)}.bar .tools svg{width:19px;height:19px;fill:none;stroke:currentColor;stroke-width:1.9;stroke-linecap:round;stroke-linejoin:round}
.tool{display:flex;flex-direction:column;height:100%;font-size:15px;color:#4A3827}.ftree .ft{display:block;width:100%;min-height:27px;padding:2px 12px;border:0;background:none;text-align:left;font:inherit;font-size:14px;line-height:23px;color:#4A3827;cursor:pointer;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.ftree .ft:hover{background:#F5E9CF}.ftree .ft:focus-visible{outline:2px solid #8FB573;outline-offset:-2px}.ftree .ft.dir{font-weight:600;color:#5A4532}.ftree .ft i{display:inline-block;width:14px;font-style:normal;color:#9A8468}.ftree .ft.s-new{color:#3F6B22}.ftree .ft.s-mod{color:#9A6A12}.ftree .ft.s-del{color:#A5432F;text-decoration:line-through}.tchips{display:flex;flex-wrap:wrap;gap:5px;padding:7px 12px;border-bottom:1.5px solid #EDE4CE;max-height:76px;overflow:auto}.tchips button{height:26px;padding:0 10px;border:1.5px solid #E2D4AC;border-radius:13px;background:#FFF8E6;color:#5A4532;font:inherit;font-size:13px;font-family:ui-monospace,Menlo,monospace;cursor:pointer;white-space:nowrap}.tchips button:hover{background:#F5E9CF}.tchips button:focus-visible{outline:2px solid #8FB573;outline-offset:1px}.tbar{display:flex;align-items:center;gap:6px;padding:8px 12px 8px 16px;border-bottom:1.5px solid #EDE4CE;font-size:14px;color:#75604B}.tbar .grow{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.tbar button{padding:3px 10px;border-radius:9px;font-weight:600;color:#4A3827}.tbar button:hover{background:#E4DAC0}
.sidec{height:100%;display:flex;flex-direction:column;background:#E7F3F9}.slog{flex:1;min-height:0;overflow:auto;padding:6px 18px 16px}.scol{display:flex;flex-direction:column;min-height:100%;justify-content:flex-end}.scol>*{zoom:var(--txt,1)}.scol .msg{animation:none}.scol .pempty{margin:auto}
.sbox{padding:10px 14px 12px;background:#FFFDF6;border-top:1.5px solid #E3D8BC}.sbox textarea{display:block;width:100%;box-sizing:border-box;min-height:44px;max-height:170px;resize:none;padding:10px 13px;border:1.5px solid #E3D8BC;border-radius:13px;background:#fff;color:#4A3827;font:inherit;font-size:16px;line-height:22px}.sbox textarea:focus{outline:2px solid #7FB3A6;outline-offset:1px}.sboxb{display:flex;gap:8px;align-items:center;margin-top:8px}.sboxb span{flex:1;font-size:14px;color:#75604B}
.splitl{padding:14px 16px 20px}.splitl h3{margin:4px 0 10px;font-size:16px}.splitl button{display:block;width:100%;text-align:left;padding:10px 13px;margin:0 0 7px;border-radius:12px;background:#fff;box-shadow:0 0 0 1.5px #EADFC4;font-size:16px;color:#4A3827;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.splitl button:hover,.splitl button:focus-visible{background:#FFF6DC}.splitl .newc{background:#DCE9C3;font-weight:700}
.tterm{flex:1;min-height:0;overflow:hidden;padding:8px 4px 6px 12px;background:#FBF6E9}.tterm .xterm{height:100%}.tterm .xterm .xterm-viewport{background:transparent}.tnote{padding:7px 16px;border-bottom:1.5px solid #EDE4CE;background:#FFF3D6;font-size:14px;color:#6A4A17}
.tscroll{flex:1;min-height:0;overflow:auto;padding:6px 0 24px}.grepo{padding:8px 14px 14px;border-bottom:1.5px solid #EDE4CE}.grepo header{display:flex;align-items:baseline;gap:8px;margin:2px 2px 8px}.grepo header b{font-size:16px}.grepo header small{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:#75604B;font-size:13.5px}
.gk{flex:none;width:15px;height:15px;margin:0;accent-color:#7FA35C;cursor:pointer}.gfile{display:flex;align-items:center;gap:8px;min-height:32px;padding:0 4px 0 6px;border-radius:9px}.gfile:hover{background:#F5EEDC}.gfile .gs{flex:none;min-width:34px;padding:1px 6px;border-radius:7px;font-size:12.5px;font-weight:700;text-align:center;background:#EADFC6;color:#5E4A32}.gs.s-new{background:#DCEBC9;color:#2F4A1C}.gs.s-del{background:#F7DED8;color:#A5432F}
.gfile .gn{flex:1;min-width:0;text-align:left;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font:14px ui-monospace,Menlo,monospace}.gfile .gn:disabled{color:#8B7760;cursor:default}.gfile em{font-style:normal;color:#5F8A3A;font-size:13px}.gfile i{font-style:normal;color:#A5432F;font-size:13px}.gfile .gu{visibility:hidden;padding:2px 8px;border-radius:8px;font-size:13px;color:#A5432F}.gfile:hover .gu,.gfile .gu:focus-visible{visibility:visible}.gfile .gu:hover{background:#FBE6DE}
.gnone{margin:4px 6px 10px;color:#75604B}.gcm{display:flex;gap:8px;align-items:flex-end;margin:10px 2px 4px}.gcm textarea{flex:1;min-width:0;height:62px;resize:vertical;padding:8px 11px;border:2px solid #E3D3B2;border-radius:11px;background:#FFFDF6;font:inherit;font-size:14.5px;color:#3F2E1F;outline:0}.gcm textarea:focus{border-color:#A9CF86}.gcm button{height:36px;padding:0 14px;border-radius:11px;background:#A9CF86;box-shadow:0 2px 0 #8DB266;color:#2F4A1C;font-weight:650}.gcm button:disabled{opacity:.45}
.grepo h4{margin:14px 4px 4px;font-size:13.5px;color:#75604B;font-weight:600}.gci{display:flex;gap:8px;padding:2px 6px;font-size:14px}.gci code{flex:none;color:#8B7760;font:13px ui-monospace,Menlo,monospace}.gci span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.gci small{flex:none;color:#8B7760}.gpush{margin:8px 2px 0;padding:4px 12px;border-radius:9px;background:#F3E4BF;font-weight:600;font-size:14px}
.tnote{margin:8px 14px 0;padding:8px 12px;border-radius:11px;background:#E8F1D9;color:#2F4A1C;font-size:14px;white-space:pre-wrap}.tnote.bad{background:#F7DED8;color:#A5432F}
.fq{display:flex;gap:8px;padding:10px 12px;border-bottom:1.5px solid #EDE4CE}.fq input{flex:1;min-width:0;height:36px;padding:0 12px;border:2px solid #E3D3B2;border-radius:11px;background:#FFFDF6;font:inherit;font-size:15px;color:#3F2E1F;outline:0}.fq input:focus{border-color:#A9CF86}
.fgrp{padding:6px 10px 4px}.fgrp h5{margin:6px 6px 2px;font:600 14px ui-monospace,Menlo,monospace;color:#4A3827;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.fhit{display:flex;gap:10px;width:100%;padding:3px 6px;border-radius:8px;text-align:left;font:13.5px/19px ui-monospace,Menlo,monospace;color:#5E4A32}.fhit:hover,.fhit:focus-visible{background:#F5EEDC}.fhit i{flex:none;width:38px;text-align:right;font-style:normal;color:#8B7760}.fhit span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.fhit mark{background:#F8E2A0;color:inherit;border-radius:3px}
.pcode div.hit{background:#F8E2A0}
.fbar.inpane{position:static;margin:6px 10px;box-shadow:none;flex:none}.fbar.inpane input{flex:1;width:auto;min-width:0}.fbar{position:absolute;z-index:30;top:62px;right:22px;display:flex;align-items:center;gap:4px;padding:6px;border-radius:15px;background:#FFFDF6;border:1.5px solid #E2D4AC;box-shadow:0 8px 22px rgba(80,55,30,.2);font-size:14px}.fbar input{width:210px;height:32px;padding:0 10px;border:0;border-radius:10px;background:#F5E9CF;font:inherit;font-size:15px;color:#3F2E1F;outline:0}.fbar span{min-width:0;color:#75604B;padding:0 4px;font-variant-numeric:tabular-nums}mark.fhl{background:#F8E2A0;color:inherit;border-radius:3px}mark.fhl.cur{background:#F0B65A}.fbar button{padding:4px 9px;border-radius:9px;font-weight:600;color:#4A3827}.fbar button:hover{background:#F3E4BF}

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
.who{position:absolute;left:20px;top:-15px;height:27px;line-height:27px;padding:0 14px;border-radius:14px;background:#F3BFA6;color:#5A3E1B;font-size:13px;white-space:nowrap;transition:background-color .25s;-webkit-user-select:none;user-select:none}
.who svg{position:absolute;top:-6px;width:14px;height:14px;fill:#F3BFA6;transition:fill .25s}.who svg:first-child{left:5px}.who svg:nth-child(2){right:5px}
.who.go{background:#A9CF86;color:#2F4A1C}.who.go svg{fill:#A9CF86}.who.no{background:#D9705F;color:#FFF9EE}.who.no svg{fill:#D9705F}
.who.hop{animation:hopt .42s var(--spring)}@keyframes hopt{0%{transform:scale(.88,1.1)}45%{transform:scale(1.07,.92)}}
/* 가장 최근 답 하나만 큰 대화판 */
.now{width:100%;max-width:100%;margin-top:26px}
.now .bub{--c:#FFFAEA;--r:66px 66px 40px 40px/54px 54px 38px 38px;padding:38px 42px 32px;font-size:18.7px;line-height:1.75;min-height:138px;color:#5A4129}
.now .bub:before{box-shadow:0 5px 0 #E8D3AE,0 14px 24px rgba(150,100,60,.16)}
.now .who{left:42px;top:-20px;height:36px;line-height:36px;padding:0 21px;border-radius:18px;font-size:15.3px}.now .who svg{width:18px;height:18px;top:-8px}.now .who svg:first-child{left:7px}.now .who svg:nth-child(2){right:7px}
.now strong{color:#B3553A}.live .bub{cursor:pointer}
.done .bub:before{animation:jig .6s var(--spring)}@keyframes jig{30%{transform:scale(1.018,.965)}60%{transform:scale(.994,1.015)}}
/* 허락 카드 */
.rowb.wait .st{background:#E39C3B!important;animation:none}
.askc{align-self:stretch;margin-top:14px;padding:13px 16px 15px;background:#FFF4DC;border-radius:18px;box-shadow:0 0 0 2px #E9B96A;font-size:16px;line-height:1.45;color:#4A3827}
.askc h3{margin:0 0 7px;font-size:17.3px;font-weight:700}.askc p{margin:0 0 9px;font-size:15px;overflow-wrap:anywhere}
.askc pre{margin:0 0 8px;padding:7px 11px;background:#F1E7CB;border-radius:9px;white-space:pre-wrap;overflow-wrap:anywhere;max-height:190px;overflow-y:auto;font:14.7px/1.4 ui-monospace,Menlo,monospace;-webkit-user-select:text;user-select:text}
.askc div{display:flex;flex-wrap:wrap;gap:7px}
.qst section{margin-bottom:14px}.qst .qo{flex-direction:column;flex-wrap:nowrap;gap:8px}.askc .qo button{display:block;width:100%;text-align:left;padding:9px 14px 10px;border-radius:14px;background:#FFFEF7;box-shadow:0 0 0 1.5px #E6D3A5}.askc .qo button:hover:not(:disabled){background:#FBF3DF}.askc .qo button[aria-pressed=true]{background:#E1EFD0;box-shadow:0 0 0 2px #7FA65A}.qo b,.qo small{display:block}.qo small{margin-top:2px;font-size:14.4px;line-height:1.4;font-weight:400;color:#665039}.qo pre{margin:7px 0 0}.qst .qt{box-sizing:border-box;width:100%;margin-top:8px;padding:9px 14px;border:0;border-radius:14px;background:#FFFEF7;box-shadow:0 0 0 1.5px #E6D3A5;font:inherit;font-size:15.3px;color:inherit}.qst .qt:focus{outline:0;box-shadow:0 0 0 2px #7FA65A}
.askc button{padding:5px 14px 6px;border-radius:11px;font-size:15.3px;font-weight:600;background:#F3E4BF;color:#4A3827;box-shadow:0 2px 0 #E0CB9B}.askc button:disabled{opacity:.55}.askc .yes{background:#A9CF86;color:#2F4A1C;box-shadow:0 2px 0 #8DB266}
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
.setc{position:relative;overflow-y:auto;padding:8px 32px 60px}
.sets{max-width:760px;margin:18px auto 0}.sets[hidden]{display:none}
.sets h3{font-family:Jua,ui-rounded,-apple-system,sans-serif;font-weight:400;font-size:20px;color:var(--ink2);margin:0 0 8px 2px}
.setl0{background:#FFFDF6;border:1.5px solid #EADFC6;border-radius:14px;overflow:hidden}
.setr{display:flex;align-items:center;gap:20px;padding:14px 18px;border-top:1.5px solid #F0E7D3}.setr:first-child{border-top:0}.setr[hidden]{display:none}
.setr.scol{flex-direction:column;align-items:stretch;gap:10px}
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
.msg.queued .bub{opacity:.55}.msg.queued .meta{opacity:1}.qx{font-size:14px;color:#A0523F;text-decoration:underline;text-underline-offset:3px}
.chgold{margin:4px 0 14px 6px;padding:10px 14px;border-radius:14px;background:#FFFDF6;border:1.5px solid #EADFC6;font-size:15px;color:#5A4129}
.chg b{display:block;font-weight:650;margin-bottom:4px}.chg ul{margin:0;padding:0 0 0 18px}.chg code{font-size:14px;overflow-wrap:break-word}
.win[data-t="밤"] .chg{background:#FFFDF6}
.msg.editing{max-width:100%;width:100%}.msg.editing .bub{width:100%;box-sizing:border-box}
.redo{width:100%;box-sizing:border-box;min-height:60px;resize:none;font:inherit;color:inherit;background:#FFFDF6;border:1.5px solid #B9C9A6;border-radius:12px;padding:8px 10px;outline:0}
.redob{display:flex;gap:8px;justify-content:flex-end;margin-top:8px}.sbtn.on{background:#A9CF86;border-color:#8DB266;color:#2F4A1C}.redon{display:block;margin-top:6px;font-size:13.5px;color:#6E7F5E}

/* 빽빽한 크기와 왼쪽 목록. 목업 board.html 의 DENSE 그대로 */
body{font-size:16px;line-height:1.42}
 .side{width:var(--sw,245px);padding:50px 8px 8px}.pad{padding:22px 8px 8px;--r:20px}
 .sign{top:-15px;height:28px;padding:0 14px;border-radius:14px}.sign b{padding-top:4px;font-size:15px;overflow:hidden;text-overflow:ellipsis}.pickr{display:flex;align-items:center;gap:6px;max-width:calc(100% - 18px);cursor:pointer;transition:transform .15s}.pickr:hover{background:#28A39B}.pickr:active{transform:translateX(-50%) translateY(1px)}.pickr b{padding-top:0}.pickr:after{content:"";flex:none;width:6px;height:6px;margin:-4px 0 0 1px;border:solid #FFFDF2;border-width:0 2px 2px 0;transform:rotate(45deg)}.other:before{content:"";position:absolute;right:-3px;top:-4px;width:12px;height:12px;border-radius:50%;background:#F09A2A;box-shadow:0 0 0 2.5px #FFFBEC}
 .new{height:32px;--r:16px;font-size:15px}.day{font-size:13.4px;margin:9px 6px 4px}
 .rowb{display:flex;align-items:center;gap:6px;padding:5px 8px 6px 6px;margin-bottom:3px;border-radius:10px;min-height:32px}.rowb .nm{display:block;font-size:15px;line-height:21px}.rowb .tx{flex:1;min-width:0}.rowb .tx small{display:block;font-size:13.6px;line-height:18px;color:#6B5233;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
 .rowb time{flex:none;font-size:13.6px;line-height:18px;color:#6B5233}.rowb .stx{flex:none;display:grid;place-items:center;width:16px;height:16px}.stx svg{width:16px;height:16px;display:block}.rowb.un .nm{font-weight:750}.rowb .qn{flex:none;min-width:18px;padding:0 5px;border-radius:9px;background:#CFE0B4;color:#2F4A1C;font:600 13.4px/18px ui-rounded,sans-serif;text-align:center}
 /* 고리의 일부가 아니라 그림째 돌림(바탕 원은 대칭이라 똑같아 보임). SVG 안쪽 움직임은 화면을 초당 60~120번 새로 그리게 해서, 이것 하나로 CPU 10% 안팎을 썼음(2026-12-28) */
 .stx svg:has(.spin){animation:lspin 1.1s linear infinite}
 .new{margin-bottom:0}.lhd{display:flex;align-items:center;gap:2px;height:30px;margin:5px 0 0;padding-left:6px;font-size:13.6px;color:#6B5233}.lhd>span{flex:1}.lhd button,.lft button{display:grid;place-items:center;height:26px;min-width:26px;border-radius:8px;color:#5A4129}.lhd button:hover,.lft button:hover{background:#F0E5CA}.lhd svg,.lft svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:2.1;stroke-linecap:round;stroke-linejoin:round}
 .lhd .need{margin-right:auto;margin-left:-5px;padding:0 9px;background:#FBE3B8;color:#7A4708;font-weight:650;border-radius:13px}.lhd .need[aria-pressed=true]{background:#E39C3B;color:#2E1B02}
 .gh{display:flex;align-items:center;gap:4px;width:calc(100% - 12px);text-align:left}.gh svg{width:12px;height:12px;fill:none;stroke:currentColor;stroke-width:3;transition:transform .15s}.gh[aria-expanded=false] svg{transform:rotate(-90deg)}.gh em{margin-left:auto;font-style:normal;font-weight:400}
 .arch{display:flex;width:100%;align-items:center;gap:7px;margin:9px 0 5px;padding:4px 9px 5px;border-radius:10px;border:1.5px solid #E9DCC0;font-size:13.6px;color:#6B5233}.arch:hover{background:#F8F0DC}.arch b{margin-left:auto;font-weight:600}.lnone{margin:14px 8px;font-size:14px;line-height:20px;color:#6B5233}
 .rowb.dragto{box-shadow:0 -3px 0 #7FA35A}.base{align-items:center;padding-top:6px}.base .seek{display:none}.lft{display:flex;gap:2px;margin-left:auto}.find{display:none}
 .shut .gh,.shut .lhd,.shut .arch,.shut .lft,.shut .tx,.shut .rowb .qn,.shut .lnone{display:none}.shut .rowb .stx{position:absolute;right:-4px;top:-5px;width:16px;height:16px;background:#FFFEF7;border-radius:50%}.shut .rowb .stx:empty{display:none}
 .ico{width:34px;height:34px}.ico svg{width:16px;height:16px}.find input{height:32px;font-size:15px;padding:0 13px}.none{font-size:14px}
 .shut .side{width:88px;padding:40px 10px 10px}.shut .pad{padding:10px 11px}.shut .new{width:46px;height:34px}.shut .rowb{width:46px;height:32px;min-height:0;padding:0;margin-bottom:6px;justify-content:center}
 .bar{padding:16px 20px 3px;gap:9px}.bar h1{font-size:16px}
 .log{padding:16px 20px 26px;-webkit-mask:linear-gradient(transparent,#000 12px)}
 .msg{font-size:16px}.msg.me{margin-top:12px}.msg+.ai,.line+.ai{margin-top:6px}details+.ai{margin-top:6px}
 .ai .bub{--r:20px 22px 16px 14px;padding:9px 13px 9px;margin-top:6px;min-width:0}
 .me .bub{--r:17px 16px 13px 14px;padding:6px 13px 7px}
 .now{margin-top:18px!important}.now .bub{--r:28px 28px 20px 20px;padding:17px 18px 13px;font-size:16px;line-height:1.42;min-height:0}
 .now .bub:before{box-shadow:0 3px 0 #E8D3AE,0 8px 14px rgba(150,100,60,.13)}
 .now .who{left:18px;top:-15px;height:26px;line-height:26px;padding:0 15px;font-size:12.5px}.now .who svg{width:14px;height:14px;top:-6px}
 .bub p{margin-bottom:6px}.bub ul,.bub ol{margin-bottom:6px}.bub li{margin:1px 0}
 code{font-size:14.7px;line-height:1.45}.code{margin:6px 0;padding:6px 11px 8px;border-radius:12px}.code header{font-size:14px;margin:0}.cpb{width:22px;height:22px}
 .meta{font-size:14px;padding:3px 10px 0}.tl .car{font-size:14px}
 details,.line{font-size:14.7px;margin:7px 0 0 6px}details ol{margin-top:4px}details li{margin:1px 0}.tl code,.tb pre{font-size:14px}.tb{padding:6px 10px 2px;border-radius:10px}.tb .tt{font-size:14px}
 .dots{height:18px;padding:2px;gap:5px}.dots i{width:10px;height:10px}
 .picks{margin-top:12px;gap:7px}.picks button{padding:4px 13px 6px;font-size:15px;--r:15px}
 .file{font-size:14px;padding:5px 10px 6px 7px;gap:7px;margin-top:6px}.file i{width:20px;height:25px}.thumb{max-width:180px;max-height:120px;margin-top:6px}
 #latest{height:28px;font-size:14px;padding:0 12px}
 .hi{padding-bottom:110px}.hi h2{font-size:23px;margin-bottom:3px}.hi p{margin-bottom:16px}.let{gap:9px}.let button{font-size:15px;padding:8px 10px 10px;gap:9px;--r:15px}.t{width:32px;height:32px;border-radius:10px}
 .isle{width:190px;height:95px}
 .setp{grid-template-columns:160px 1fr}.sethd{padding:38px 20px 9px;gap:11px}.sethd h2{font-size:20px}.setq{height:30px;font-size:15px}.setn{padding:9px 8px}.setn button{font-size:15px;padding:4px 9px;margin:0}
 .setc{position:relative;padding:0 20px 36px}.setr.scol{max-width:none;min-height:0;margin:0;justify-content:flex-start;gap:6px}.sets{margin-top:12px}.sets h3{font-size:17px;margin-bottom:5px}.setr{padding:7px 13px;gap:14px}.setl b{font-size:15.3px}.setl small{font-size:13.8px;margin-top:0;line-height:1.35}
 .sett{font-size:13.8px}.sel{font-size:14.7px;padding:3px 28px 3px 10px;min-width:120px}.sbtn{font-size:14.7px;padding:3px 10px}.sw{width:38px;height:22px}.sw:after{width:16px;height:16px}.sw.on:after{transform:translateX(16px)}
 .sarea{font-size:15px;min-height:76px;padding:7px 10px}.slist{max-height:200px}.slist li{font-size:14px;padding:3px 10px}.slist b{font-size:14px}.skeys{font-size:15px;gap:4px 16px}
.num .rowb:not([hidden]):after{content:attr(data-n);position:absolute;right:5px;top:50%;transform:translateY(-50%);min-width:20px;padding:0 5px;border-radius:6px;background:#69543F;color:#FFFDF2;font-size:13.4px;line-height:19px;text-align:center}.num .rowb:not([data-n]):after{display:none}#list{position:relative}
@keyframes lspin{to{transform:rotate(360deg)}}
.pickr{display:flex;align-items:center;gap:6px;max-width:calc(100% - 18px);cursor:pointer;transition:transform .15s}.pickr:hover{background:#28A39B}.pickr:active{transform:translateX(-50%) translateY(1px)}.pickr b{padding-top:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.pickr:after{content:"";flex:none;width:6px;height:6px;margin:-4px 0 0 1px;border:solid #FFFDF2;border-width:0 2px 2px 0;transform:rotate(45deg)}.pickr:focus-visible{outline:2px solid #2F4A1C;outline-offset:2px}
.other:before{content:"";position:absolute;right:-3px;top:-4px;width:12px;height:12px;border-radius:50%;background:#F09A2A;box-shadow:0 0 0 2.5px #FFFBEC}
.sgrip{position:absolute;top:0;bottom:0;right:-4px;width:8px;cursor:col-resize;z-index:5}.shut .sgrip{display:none}
.rowb .nmin{width:100%;font:inherit;font-size:15px;border:1.5px solid #B9C9A6;border-radius:6px;padding:0 4px;background:#FFFDF6;color:inherit;outline:0}
.pal{position:fixed;z-index:40;top:70px;left:50%;transform:translateX(-50%);width:min(533px,calc(100% - 40px));padding:9px;border-radius:20px;background:#FFFDF6;border:1.5px solid #E2D4AC;box-shadow:0 12px 34px rgba(80,55,30,.3);font-size:16px;line-height:22px}.pal[hidden]{display:none}
.pal input{width:100%;box-sizing:border-box;height:40px;padding:0 13px;border:0;border-radius:12px;outline:0;background:#F5E9CF;font:inherit;font-size:17px;color:#4E3524}
.pal>div{max-height:352px;overflow-y:auto;margin-top:7px}.pal p{margin:7px 12px 3px;font-size:14px;color:#75604B}
.pal button{display:flex;align-items:center;gap:10px;width:100%;min-height:35px;padding:4px 12px;border-radius:10px;text-align:left;font:inherit;font-size:16px;color:#3F2E1F}.pal button.on{background:#F8E2A0}
.pal button span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.pal small{display:block;font-size:13.5px;color:#80624D;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.pal kbd{font:inherit;font-size:13.5px;color:#80624D}
/* 옆 보기와 여는 방법 메뉴. 목업 board.html 의 .pane, .hov 를 웹 px(배율 0.75 로 나눔)로 */
.win.paned:not(.pover) .main{margin-right:var(--pw)}.win.pover .pane{left:var(--pl);width:auto}
.pane{position:fixed;top:0;right:0;bottom:0;width:var(--pw);z-index:25;display:flex;flex-direction:column;background:#FFFDF6;border-left:1.5px solid #E3D8BC;color:#4A3827;font-size:16px;line-height:23px}.pane[hidden]{display:none}
.ptabs{display:flex;gap:4px;align-items:center;padding:40px 10px 8px;background:#F1EBD9}.ptl{display:flex;gap:4px;flex:1;min-width:0;overflow-x:auto;scrollbar-width:none}
.ptab{display:flex;align-items:center;flex:none;max-width:200px;height:32px;border-radius:10px;font-size:15.3px}.ptab.on{background:#FFFDF6;font-weight:600;box-shadow:0 1.5px 0 #DDCFAE}.ptab [data-tab]{padding:0 4px 0 12px;height:32px;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.ptab [data-tab]:last-child{padding-right:12px}
.pb{flex:none;display:grid;place-items:center;width:32px;height:32px;border-radius:9px}.pb:hover,.ptab:not(.on):hover{background:#E4DAC0}.pb svg{width:17px;height:17px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}.ptab .pb{width:26px;height:26px;margin-right:3px}.ptab .pb svg{width:12px;height:12px}
.pbar{display:flex;align-items:center;gap:3px;padding:5px 10px 5px 16px;border-bottom:1.5px solid #EDE4CE;font-size:14px;color:#75604B}.ppath{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.pview{display:flex;gap:3px;margin-right:5px}.pview button{padding:3px 9px;border-radius:8px}.pview [aria-pressed=true]{background:#E5EFD6;color:#2F4A1C;font-weight:600}
.pbody{flex:1;min-height:0;overflow:auto;-webkit-user-select:text;user-select:text;position:relative}.pbody iframe{display:block;width:100%;height:calc(100% - 4px);border:0;background:#fff}.pbody>img{display:block;max-width:calc(100% - 36px);margin:18px auto;border-radius:10px}
.pmd{padding:16px 21px 32px;overflow-wrap:anywhere;font-size:16px}.pnote{position:absolute;left:0;right:0;bottom:0;margin:0;padding:6px 14px;font-size:13px;color:#75604B;background:#FFFDF6E6}
.pcode{margin:0;padding:10px 0 26px;min-width:max-content;font:14.7px/21px ui-monospace,SFMono-Regular,Menlo,monospace}.pcode div{display:flex;padding-right:18px}.pcode i{flex:none;width:48px;padding-right:13px;text-align:right;color:#8B7760;font-style:normal;-webkit-user-select:none;user-select:none}.pcode span{white-space:pre}
.pempty{padding:80px 32px;text-align:center;color:#75604B}.pempty b{display:block;color:#4A3827;font-size:17px;margin-bottom:5px}.pempty button{margin-top:16px;padding:6px 16px;border-radius:12px;background:#F3E8D0;border:1.5px solid #E3D3B2;font-weight:600;color:#4A3827}
.psplit{position:absolute;top:0;bottom:0;left:-6px;width:12px;z-index:3;cursor:col-resize;touch-action:none}.psplit:hover:after,.psplit:active:after,.psplit:focus-visible:after{content:"";position:absolute;left:4px;top:0;bottom:0;width:4px;background:#A5C77F}
.hov{position:fixed;z-index:45;width:315px;padding:8px;border-radius:17px;background:#FFFDF6;border:2px solid #E2D4AC;box-shadow:0 8px 26px rgba(110,75,40,.22);color:#4A3827;font-size:16px;line-height:23px}.hov[hidden]{display:none}
.hov p{margin:3px 10px 7px;font-size:14px;color:#75604B;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.hov p b{display:block;font-size:16px;color:#4A3827;overflow:hidden;text-overflow:ellipsis}
.hov button{display:flex;align-items:center;gap:10px;width:100%;height:35px;padding:0 10px;border-radius:10px;text-align:left;font-family:inherit}.hov button:hover,.hov button:focus-visible{background:#F8E2A0}.hov svg{width:17px;height:17px;flex:none;fill:none;stroke:currentColor;stroke-width:1.9;stroke-linecap:round;stroke-linejoin:round}.hov kbd{margin-left:auto;font:inherit;font-size:14px;color:#75604B}
a.flink{color:inherit;text-decoration:underline;text-decoration-color:#B9A27C;text-underline-offset:3px;cursor:pointer}a.flink:hover{text-decoration-color:#5F8A3A}a.flink code{text-decoration:inherit}
/* 고치기, 저장, 알림 줄, 확인 창(목업 board.html "옆에서 바로 고치기") */
.pstat{display:flex;align-items:center;gap:6px;margin-right:6px}.pstat em{font-style:normal;color:#A0523F;font-weight:600}.pstat button{padding:2px 10px;border-radius:8px;background:#A9CF86;color:#2F4A1C;font-weight:600}.pstat .und{background:#F3E8D0;color:#4E3524}.pstat .ro{padding:1px 8px;border-radius:7px;background:#F1EBD9}
.ptab .dirt{flex:none;width:8px;height:8px;border-radius:50%;background:#D9774F;margin-left:9px}
.pban{padding:10px 16px;background:#FFF1D6;border-bottom:1.5px solid #F0D7A6;font-size:15px}.pban[hidden]{display:none}.pban div{display:flex;gap:8px;margin-top:6px}.pban button{padding:3px 11px;border-radius:9px;background:#FFFDF6;border:1.5px solid #E3D3B2;font-weight:600}
.ped{position:relative;display:flex;min-width:max-content;font:14.7px/21px ui-monospace,SFMono-Regular,Menlo,monospace}.ped i{flex:none;width:48px;padding:10px 13px 0 0;text-align:right;color:#8B7760;font-style:normal;white-space:pre;-webkit-user-select:none;user-select:none}
.ped textarea{flex:1;min-width:500px;border:0;outline:0;resize:none;background:transparent;font:inherit;color:#3F2E1F;padding:10px 18px 30px 0;white-space:pre;overflow:hidden}
.pcode h4{margin:6px 16px 8px;font:600 14px ui-rounded,sans-serif;color:#75604B}.pcode .new{background:#E8F1D9}.pcode .gone{background:#F7DED8}.pcode .hunk{color:#8B7760;background:#F5EEDC}
.dlg{position:fixed;inset:0;z-index:60;display:grid;place-items:center;background:rgba(92,68,42,.34)}.dlg.holed{background:none}.dlg .shd{position:fixed;background:rgba(92,68,42,.34)}.dlg .dlgb{position:relative}.dlg[hidden]{display:none}
.dlgb{width:min(400px,calc(100% - 40px));padding:24px 27px 21px;border-radius:29px;background:#FFFBEC;box-shadow:0 4px 0 #E8D3AE,0 24px 59px rgba(80,55,30,.34)}.dlgb h2{margin:0 0 7px;font:400 22px/29px Jua,ui-rounded,sans-serif;color:#4A3827}.dlgb p{margin:0 0 20px;font-size:16px;color:#5E4A32;line-height:1.5;white-space:pre-line;overflow-wrap:anywhere}
.dlgb .bt{display:flex;flex-direction:row-reverse;align-items:center;gap:11px}.dlgb button{padding:7px 20px 8px;border-radius:19px;background:#F3E4BF;box-shadow:0 3px 0 #E0CB9B;font-weight:650;color:#4A3827}.dlgb button:active{transform:translateY(2px);box-shadow:0 1px 0 #E0CB9B}.dlgb button.go{background:#A9CF86;color:#2F4A1C;box-shadow:0 3px 0 #8DB266}.dlgb button.lose{margin-right:auto;margin-left:-11px;padding-left:11px;padding-right:11px;background:none;box-shadow:none;color:#A5432F}.dlgb button.lose:hover{background:#FBE6DE}.dlgb.wide{width:min(573px,calc(100% - 40px))}.dlgb .kf{margin:-4px 0 4px}.dlgb .k{display:flex;gap:11px;align-items:center;margin-bottom:12px}.dlgb .k b{width:69px;flex:none}.dlgb .k input,.dlgb .k select{height:37px;padding:0 12px;border:2px solid #E3D3B2;border-radius:12px;background:#FFFDF6;color:inherit;font:inherit;font-size:16px}.dlgb .k input{flex:1;min-width:0}.dlgb .k :focus-visible{outline:3px solid #7FA35A;outline-offset:1px}.dlgb button.kre{padding:2px 4px;background:none;box-shadow:none;color:#75604B;font-weight:600;font-size:15px;text-decoration:underline;text-underline-offset:3px}.dlgb button.stopgo{background:#C4523F;color:#fff;box-shadow:0 3px 0 #9C3D2D}.dlgb button:focus-visible{outline:3px solid #8DB266;outline-offset:2px}
.chg{align-self:flex-start;width:min(100%,420px);margin:8px 0 0;padding:7px 8px 8px;background:#FFFDF6;border-radius:14px;box-shadow:0 0 0 1.5px #E9DCC0;font-size:14.7px;line-height:20px;box-sizing:border-box}
.chg p{margin:0 6px 3px;font-size:14px;color:#75604B}.chg button{display:flex;align-items:center;gap:8px;width:100%;height:27px;padding:0 6px;border-radius:8px;color:#4A3827;font-family:inherit}.chg button:hover{background:#F8E2A0}
.chg b{font-weight:600}.chg span{flex:1;min-width:0;text-align:left;font-size:14px;color:#75604B;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.chg em,.chg i{font:normal 14px ui-monospace,Menlo,monospace;color:#44731F}.chg i{color:#A5432F}
.me .meta{opacity:0;transition:opacity .2s}.me:hover .meta,.me:focus-within .meta{opacity:1}

/* 새 대화 화면: 최근 작업과 고양이 섬(목업 레토-대화-창-목업.html 과 같은 규칙) */
#win.home .col{justify-content:center}
#win .home-content{width:100%;margin-block:auto;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:18px}
#win .home-content .isle{position:relative;inset:auto;z-index:auto;width:clamp(120px,29vh,180px);height:auto;opacity:1;transform:none}
#win .recap{width:min(100%,400px);color:var(--ink2)}
#win .recap h2{margin:0 0 6px;font-family:Jua,ui-rounded,sans-serif;font-size:18px;font-weight:400}
#win .recap ul{list-style:none;margin:0;padding:0}
#win .recap li{display:flex;align-items:baseline;gap:10px;padding:5px 0;font-size:15px;line-height:1.3}
#win .recap li button{display:flex;align-items:baseline;gap:10px;width:100%;padding:0;border:0;background:none;font:inherit;color:inherit;text-align:left;cursor:pointer}
#win .recap li button:hover b,#win .recap li button:focus-visible b{text-decoration:underline}
#win .recap li b{font-weight:400;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#win .recap li span{flex:none;width:min(32%,130px);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:#6B5233}
#win[data-t="밤"] .recap,#win[data-t="밤"] .recap li span{color:#FFF6E3}
@media (max-height:650px){#win.home .log{padding-block:12px}#win .home-content{gap:8px}#win .home-content .isle{width:110px}#win .recap li{padding-block:4px;font-size:14px}}
:root{--search-art:url("data:image/svg+xml,%3Csvg%20xmlns%3D%22http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%22%20viewBox%3D%220%200%2040%2040%22%20width%3D%22512%22%20height%3D%22512%22%3E%3Crect%20width%3D%2240%22%20height%3D%2240%22%20rx%3D%2211.5%22%20fill%3D%22%23BDAEE2%22%2F%3E%3Cpath%20d%3D%22M25%2025L32%2032%22%20stroke%3D%22%235A483C%22%20stroke-width%3D%226%22%20stroke-linecap%3D%22round%22%2F%3E%3Ccircle%20cx%3D%2218%22%20cy%3D%2218%22%20r%3D%2210%22%20fill%3D%22%235A483C%22%2F%3E%3Ccircle%20cx%3D%2218%22%20cy%3D%2218%22%20r%3D%226.500%22%20fill%3D%22%23BDEBF4%22%2F%3E%3Cpath%20d%3D%22M14%2017Q15%2013.500%2018%2013.500%22%20fill%3D%22none%22%20stroke%3D%22%23FFFBEA%22%20stroke-width%3D%222.200%22%20stroke-linecap%3D%22round%22%2F%3E%3C%2Fsvg%3E");--permission-bubble:url("data:image/svg+xml,%3Csvg%20xmlns%3D%22http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%22%20viewBox%3D%220%200%201000%20360%22%20preserveAspectRatio%3D%22none%22%3E%0A%20%20%3C%21--%20Exported%20from%20bubblePath%28in%3A%29%20in%20macos%2FSources%2FBubble.swift.%20--%3E%0A%20%20%3Cpath%20fill%3D%22%23FFFAEF%22%20d%3D%22%0A%20%20%20%20M%20152.98%2033.02%0A%20%20%20%20C%20157.89%2032.47%20162.80%2031.93%20167.71%2031.34%0A%20%20%20%20C%20172.62%2030.75%20177.52%2030.12%20182.43%2029.47%0A%20%20%20%20C%20187.33%2028.83%20192.23%2028.15%20197.14%2027.48%0A%20%20%20%20C%20202.04%2026.81%20206.95%2026.13%20211.85%2025.46%0A%20%20%20%20C%20216.76%2024.80%20221.67%2024.13%20226.57%2023.49%0A%20%20%20%20C%20231.48%2022.84%20236.39%2022.21%20241.30%2021.58%0A%20%20%20%20C%20246.21%2020.96%20251.13%2020.35%20256.04%2019.75%0A%20%20%20%20C%20260.95%2019.15%20265.87%2018.57%20270.78%2017.99%0A%20%20%20%20C%20275.70%2017.42%20280.61%2016.86%20285.53%2016.31%0A%20%20%20%20C%20290.45%2015.76%20295.37%2015.23%20300.29%2014.71%0A%20%20%20%20C%20305.21%2014.18%20310.13%2013.67%20315.05%2013.17%0A%20%20%20%20C%20319.98%2012.68%20324.90%2012.19%20329.82%2011.72%0A%20%20%20%20C%20334.75%2011.25%20339.67%2010.79%20344.60%2010.34%0A%20%20%20%20C%20349.52%209.89%20354.45%209.46%20359.38%209.04%0A%20%20%20%20C%20364.31%208.62%20369.24%208.21%20374.17%207.82%0A%20%20%20%20C%20379.10%207.43%20384.03%207.04%20388.96%206.68%0A%20%20%20%20C%20393.89%206.31%20398.82%205.96%20403.76%205.62%0A%20%20%20%20C%20408.69%205.28%20413.62%204.95%20418.56%204.64%0A%20%20%20%20C%20423.49%204.33%20428.43%204.04%20433.36%203.75%0A%20%20%20%20C%20438.30%203.47%20443.24%203.20%20448.17%202.95%0A%20%20%20%20C%20453.11%202.70%20458.05%202.46%20462.99%202.24%0A%20%20%20%20C%20467.93%202.02%20472.87%201.81%20477.80%201.62%0A%20%20%20%20C%20482.74%201.43%20487.68%201.25%20492.62%201.09%0A%20%20%20%20C%20497.57%200.93%20502.51%200.79%20507.45%200.67%0A%20%20%20%20C%20512.39%200.54%20517.33%200.43%20522.27%200.34%0A%20%20%20%20C%20527.21%200.25%20532.16%200.18%20537.10%200.12%0A%20%20%20%20C%20542.04%200.07%20546.98%200.03%20551.92%200.01%0A%20%20%20%20C%20556.87%20-0.01%20561.81%20-0.00%20566.75%200.02%0A%20%20%20%20C%20571.69%200.04%20576.64%200.08%20581.58%200.14%0A%20%20%20%20C%20586.52%200.21%20591.46%200.29%20596.40%200.40%0A%20%20%20%20C%20601.34%200.50%20606.29%200.63%20611.23%200.78%0A%20%20%20%20C%20616.17%200.93%20621.11%201.10%20626.05%201.29%0A%20%20%20%20C%20630.98%201.49%20635.92%201.71%20640.86%201.95%0A%20%20%20%20C%20645.80%202.20%20650.73%202.46%20655.67%202.76%0A%20%20%20%20C%20660.60%203.05%20665.54%203.37%20670.47%203.72%0A%20%20%20%20C%20675.40%204.07%20680.33%204.45%20685.26%204.85%0A%20%20%20%20C%20690.19%205.26%20695.11%205.69%20700.04%206.16%0A%20%20%20%20C%20704.96%206.63%20709.88%207.12%20714.80%207.65%0A%20%20%20%20C%20719.72%208.18%20724.63%208.74%20729.55%209.34%0A%20%20%20%20C%20734.46%209.94%20739.37%2010.57%20744.27%2011.24%0A%20%20%20%20C%20749.17%2011.92%20754.07%2012.62%20758.97%2013.37%0A%20%20%20%20C%20763.86%2014.12%20768.75%2014.91%20773.64%2015.74%0A%20%20%20%20C%20778.52%2016.57%20783.40%2017.45%20788.27%2018.36%0A%20%20%20%20C%20793.14%2019.28%20798.00%2020.25%20802.86%2021.24%0A%20%20%20%20C%20807.72%2022.23%20812.56%2023.28%20817.41%2024.31%0A%20%20%20%20C%20822.26%2025.35%20827.10%2026.42%20831.95%2027.44%0A%20%20%20%20C%20836.80%2028.46%20841.64%2029.47%20846.50%2030.41%0A%20%20%20%20C%20851.36%2031.36%20856.22%2032.24%20861.08%2033.11%0A%20%20%20%20C%20865.95%2033.98%20870.82%2034.76%20875.68%2035.64%0A%20%20%20%20C%20880.54%2036.51%20885.41%2037.35%20890.24%2038.35%0A%20%20%20%20C%20895.07%2039.36%20899.89%2040.41%20904.66%2041.68%0A%20%20%20%20C%20909.43%2042.95%20914.18%2044.34%20918.85%2045.95%0A%20%20%20%20C%20923.51%2047.57%20928.15%2049.35%20932.67%2051.37%0A%20%20%20%20C%20937.20%2053.39%20941.67%2055.60%20945.99%2058.06%0A%20%20%20%20C%20950.31%2060.52%20954.56%2063.19%20958.61%2066.12%0A%20%20%20%20C%20962.65%2069.05%20966.59%2072.22%20970.25%2075.64%0A%20%20%20%20C%20973.91%2079.07%20977.42%2082.75%20980.57%2086.67%0A%20%20%20%20C%20983.72%2090.59%20986.65%2094.78%20989.13%2099.17%0A%20%20%20%20C%20991.61%20103.55%20993.79%20108.21%20995.46%20112.98%0A%20%20%20%20C%20997.13%20117.74%20998.41%20122.75%20999.15%20127.74%0A%20%20%20%20C%20999.89%20132.74%201000.15%20137.91%20999.92%20142.96%0A%20%20%20%20C%20999.68%20148.01%20998.89%20153.11%20997.73%20158.05%0A%20%20%20%20C%20996.57%20163.00%20994.83%20167.86%20992.96%20172.61%0A%20%20%20%20C%20991.08%20177.36%20988.70%20181.96%20986.50%20186.57%0A%20%20%20%20C%20984.30%20191.17%20981.81%20195.65%20979.76%20200.24%0A%20%20%20%20C%20977.71%20204.83%20975.72%20209.41%20974.21%20214.11%0A%20%20%20%20C%20972.70%20218.81%20971.58%20223.60%20970.70%20228.44%0A%20%20%20%20C%20969.81%20233.28%20969.45%20238.24%20968.91%20243.13%0A%20%20%20%20C%20968.37%20248.02%20968.18%20252.99%20967.46%20257.78%0A%20%20%20%20C%20966.75%20262.58%20966.00%20267.37%20964.61%20271.89%0A%20%20%20%20C%20963.21%20276.40%20961.42%20280.81%20959.11%20284.87%0A%20%20%20%20C%20956.79%20288.93%20953.89%20292.76%20950.70%20296.24%0A%20%20%20%20C%20947.52%20299.72%20943.78%20302.88%20939.99%20305.76%0A%20%20%20%20C%20936.19%20308.64%20932.02%20311.18%20927.95%20313.53%0A%20%20%20%20C%20923.89%20315.87%20919.67%20317.91%20915.60%20319.82%0A%20%20%20%20C%20911.54%20321.73%20907.53%20323.41%20903.57%20324.99%0A%20%20%20%20C%20899.61%20326.56%20895.79%20327.96%20891.85%20329.27%0A%20%20%20%20C%20887.91%20330.59%20884.03%20331.77%20879.93%20332.88%0A%20%20%20%20C%20875.83%20334.00%20871.63%20335.00%20867.25%20335.96%0A%20%20%20%20C%20862.87%20336.92%20858.30%20337.79%20853.66%20338.64%0A%20%20%20%20C%20849.01%20339.48%20844.21%20340.27%20839.40%20341.03%0A%20%20%20%20C%20834.59%20341.79%20829.69%20342.50%20824.81%20343.20%0A%20%20%20%20C%20819.93%20343.89%20815.02%20344.56%20810.12%20345.19%0A%20%20%20%20C%20805.21%20345.83%20800.30%20346.44%20795.38%20347.03%0A%20%20%20%20C%20790.47%20347.62%20785.55%20348.18%20780.64%20348.72%0A%20%20%20%20C%20775.72%20349.26%20770.80%20349.77%20765.87%20350.27%0A%20%20%20%20C%20760.95%20350.76%20756.03%20351.23%20751.10%20351.67%0A%20%20%20%20C%20746.18%20352.12%20741.25%20352.55%20736.32%20352.95%0A%20%20%20%20C%20731.39%20353.35%20726.46%20353.74%20721.53%20354.10%0A%20%20%20%20C%20716.60%20354.47%20711.67%20354.81%20706.73%20355.14%0A%20%20%20%20C%20701.80%20355.46%20696.86%20355.77%20691.93%20356.06%0A%20%20%20%20C%20686.99%20356.35%20682.06%20356.62%20677.12%20356.88%0A%20%20%20%20C%20672.18%20357.14%20667.24%20357.37%20662.31%20357.60%0A%20%20%20%20C%20657.37%20357.82%20652.43%20358.02%20647.49%20358.21%0A%20%20%20%20C%20642.55%20358.40%20637.61%20358.57%20632.67%20358.73%0A%20%20%20%20C%20627.73%20358.89%20622.79%20359.03%20617.85%20359.15%0A%20%20%20%20C%20612.90%20359.28%20607.96%20359.39%20603.02%20359.49%0A%20%20%20%20C%20598.08%20359.58%20593.14%20359.66%20588.20%20359.73%0A%20%20%20%20C%20583.25%20359.80%20578.31%20359.86%20573.37%20359.90%0A%20%20%20%20C%20568.43%20359.94%20563.48%20359.97%20558.54%20359.99%0A%20%20%20%20C%20553.60%20360.00%20548.66%20360.00%20543.71%20359.99%0A%20%20%20%20C%20538.77%20359.98%20533.83%20359.96%20528.88%20359.92%0A%20%20%20%20C%20523.94%20359.88%20519.00%20359.83%20514.06%20359.77%0A%20%20%20%20C%20509.12%20359.71%20504.17%20359.63%20499.23%20359.55%0A%20%20%20%20C%20494.29%20359.46%20489.35%20359.36%20484.41%20359.25%0A%20%20%20%20C%20479.46%20359.14%20474.52%20359.02%20469.58%20358.89%0A%20%20%20%20C%20464.64%20358.76%20459.70%20358.62%20454.76%20358.46%0A%20%20%20%20C%20449.82%20358.31%20444.88%20358.14%20439.94%20357.96%0A%20%20%20%20C%20435.00%20357.79%20430.06%20357.60%20425.12%20357.40%0A%20%20%20%20C%20420.18%20357.20%20415.24%20356.99%20410.30%20356.77%0A%20%20%20%20C%20405.36%20356.54%20400.42%20356.31%20395.49%20356.07%0A%20%20%20%20C%20390.55%20355.83%20385.61%20355.57%20380.67%20355.31%0A%20%20%20%20C%20375.74%20355.05%20370.80%20354.77%20365.86%20354.49%0A%20%20%20%20C%20360.93%20354.20%20355.99%20353.91%20351.06%20353.60%0A%20%20%20%20C%20346.12%20353.29%20341.19%20352.98%20336.25%20352.65%0A%20%20%20%20C%20331.32%20352.33%20326.39%20351.99%20321.45%20351.64%0A%20%20%20%20C%20316.52%20351.29%20311.59%20350.94%20306.66%20350.57%0A%20%20%20%20C%20301.73%20350.20%20296.79%20349.82%20291.86%20349.43%0A%20%20%20%20C%20286.93%20349.04%20282.00%20348.64%20277.08%20348.23%0A%20%20%20%20C%20272.15%20347.82%20267.22%20347.40%20262.29%20346.97%0A%20%20%20%20C%20257.36%20346.54%20252.44%20346.10%20247.51%20345.64%0A%20%20%20%20C%20242.59%20345.19%20237.66%20344.72%20232.74%20344.24%0A%20%20%20%20C%20227.81%20343.77%20222.89%20343.28%20217.97%20342.78%0A%20%20%20%20C%20213.05%20342.28%20208.12%20341.76%20203.20%20341.24%0A%20%20%20%20C%20198.29%20340.71%20193.37%20340.17%20188.45%20339.62%0A%20%20%20%20C%20183.53%20339.06%20178.62%20338.50%20173.70%20337.91%0A%20%20%20%20C%20168.79%20337.31%20163.88%20336.71%20158.98%20336.06%0A%20%20%20%20C%20154.08%20335.41%20149.18%20334.75%20144.29%20334.00%0A%20%20%20%20C%20139.41%20333.25%20134.53%20332.47%20129.68%20331.56%0A%20%20%20%20C%20124.83%20330.65%20119.98%20329.69%20115.18%20328.56%0A%20%20%20%20C%20110.37%20327.42%20105.58%20326.20%20100.86%20324.77%0A%20%20%20%20C%2096.14%20323.33%2091.43%20321.77%2086.84%20319.96%0A%20%20%20%20C%2082.26%20318.15%2077.70%20316.17%2073.36%20313.88%0A%20%20%20%20C%2069.02%20311.60%2064.72%20309.10%2060.81%20306.26%0A%20%20%20%20C%2056.89%20303.42%2053.10%20300.30%2049.85%20296.85%0A%20%20%20%20C%2046.59%20293.40%2043.64%20289.61%2041.26%20285.58%0A%20%20%20%20C%2038.88%20281.55%2037.03%20277.17%2035.58%20272.68%0A%20%20%20%20C%2034.14%20268.19%2033.34%20263.41%2032.59%20258.62%0A%20%20%20%20C%2031.84%20253.84%2031.64%20248.87%2031.11%20243.98%0A%20%20%20%20C%2030.57%20239.09%2030.24%20234.13%2029.39%20229.28%0A%20%20%20%20C%2028.54%20224.44%2027.47%20219.63%2026.00%20214.92%0A%20%20%20%20C%2024.53%20210.21%2022.58%20205.62%2020.55%20201.03%0A%20%20%20%20C%2018.53%20196.43%2016.05%20191.95%2013.85%20187.35%0A%20%20%20%20C%2011.65%20182.75%209.25%20178.16%207.35%20173.42%0A%20%20%20%20C%205.46%20168.67%203.67%20163.82%202.47%20158.89%0A%20%20%20%20C%201.27%20153.95%200.42%20148.86%200.13%20143.81%0A%20%20%20%20C%20-0.16%20138.75%200.04%20133.58%200.72%20128.58%0A%20%20%20%20C%201.41%20123.57%202.62%20118.55%204.24%20113.77%0A%20%20%20%20C%205.86%20108.99%207.99%20104.30%2010.43%2099.89%0A%20%20%20%20C%2012.86%2095.48%2015.76%2091.26%2018.87%2087.31%0A%20%20%20%20C%2021.99%2083.36%2025.47%2079.66%2029.11%2076.20%0A%20%20%20%20C%2032.75%2072.75%2036.67%2069.56%2040.69%2066.60%0A%20%20%20%20C%2044.72%2063.65%2048.96%2060.95%2053.26%2058.47%0A%20%20%20%20C%2057.57%2055.98%2062.04%2053.75%2066.55%2051.71%0A%20%20%20%20C%2071.07%2049.67%2075.69%2047.86%2080.36%2046.23%0A%20%20%20%20C%2085.02%2044.60%2089.76%2043.19%2094.53%2041.94%0A%20%20%20%20C%2099.30%2040.70%20104.12%2039.66%20108.96%2038.73%0A%20%20%20%20C%20113.80%2037.81%20118.68%2037.08%20123.56%2036.39%0A%20%20%20%20C%20128.44%2035.70%20133.35%2035.17%20138.25%2034.61%0A%20%20%20%20C%20143.15%2034.05%20148.07%2033.56%20152.98%2033.02%0A%20%20%20%20Z%0A%20%20%20%20M%20152.98%2033.02%0A%20%20%22%2F%3E%0A%3C%2Fsvg%3E")}
/* 목업 icon-preview.css 그대로(2026-12-24 목업 기준) */
#win {
  --icon-ink: #5A483C;
  --icon-paper: #FFFBEA;
  --icon-edge: inset 0 0 0 2px rgba(255, 255, 248, .45);
  --icon-rim: rgba(112, 83, 48, .24);
  --icon-lilac: #BDAEE2;
}

#win :is(#set, #sk, #tog):not(:active)::before {
  box-shadow: var(--icon-edge), 0 2px 0 var(--rim);
}

#win #set::before { background: #F7CE85; }
#win #tog::before { background: #97CEC2; }

#win #set circle {
  fill: var(--icon-paper);
}

#win :is(#set, #tog) svg.i,
#win.shut #new svg.i {
  stroke: var(--icon-ink);
  stroke-width: 3;
}

#win.shut #new::before {
  inset: 0 auto auto 50%;
  height: 100%;
  aspect-ratio: 1;
  border-radius: 50%;
  transform: translateX(-50%);
}

#win #sk svg,
#win .lhd [data-l="find"] svg {
  visibility: hidden;
}

#win .lhd :is([data-l="find"], [data-l="opt"]),
#win .lft button {
  position: relative;
  isolation: isolate;
  color: var(--icon-ink);
  background: none;
}

#win .lhd :is([data-l="find"], [data-l="opt"])::before,
#win .lft button::before {
  content: "";
  position: absolute;
  inset: 0;
  z-index: -1;
  border-radius: 50%;
  background-color: #F3E4BF;
  box-shadow: var(--icon-edge), 0 2px 0 var(--icon-rim);
  pointer-events: none;
}

#win #sk::before,
#win .lhd [data-l="find"]::before {
  background: var(--search-art) center / 76% no-repeat var(--icon-lilac);
}

#win .lhd :is([data-l="find"], [data-l="opt"]):hover::before,
#win .lft button:hover::before {
  filter: brightness(1.04);
}

#win .let .t {
  position: relative;
  border-radius: 50%;
  box-shadow: 0 2px 0 var(--icon-rim);
}

#win .let .t::after {
  content: "";
  position: absolute;
  inset: 0;
  border-radius: inherit;
  box-shadow: var(--icon-edge);
  pointer-events: none;
}

#win .let .t svg > :not(:first-child) {
  transform-box: view-box;
  transform-origin: center;
  transform: scale(.88);
}

#win .askc:has(:is([data-ask="yes"], [data-do="yes"])) {
  position: relative;
  isolation: isolate;
  padding: 32px max(26px, 7%) 31px;
  background: transparent;
  box-shadow: none;
}

#win .askc:has(:is([data-ask="yes"], [data-do="yes"]))::before {
  content: "";
  position: absolute;
  inset: 0;
  z-index: -1;
  background: var(--permission-bubble) center / 100% 100% no-repeat;
  filter: drop-shadow(0 4px 7px rgba(86, 65, 43, .13));
  pointer-events: none;
}

#win .askc :is([data-ask="yes"], [data-do="yes"]) {
  color: #FFFBEA;
  background-color: #315C43;
  box-shadow: none;
}

#win .askc :is([data-ask="always"], [data-do="always"]) {
  color: #514739;
  background-color: #EFE9DA;
  box-shadow: none;
}

#win .askc:has(:is([data-ask="yes"], [data-do="yes"])) :is([data-ask="no"], [data-do="no"]) {
  color: #853F37;
  background: transparent;
  box-shadow: none;
}

#win .askc :is([data-ask="yes"], [data-do="yes"]):hover:not(:disabled) {
  background-color: #264A35;
}

#win .askc :is([data-ask="always"], [data-do="always"]):hover:not(:disabled) {
  background-color: #E7DDC9;
}

#win .askc:has(:is([data-ask="yes"], [data-do="yes"])) :is([data-ask="no"], [data-do="no"]):hover:not(:disabled) {
  background-color: #F5E4DE;
}

.win .pad::before {
  box-shadow: inset 0 0 0 1px #E9DEC1;
}

.win #list .rowb {
  border: 1px solid #EDE3CB;
  box-shadow: none;
  transition: background-color 120ms ease;
}

.win #list .rowb.on {
  border-color: #E2CC91;
}

.win #list .rowb.dragto {
  border-top-color: #7FA35A;
}

.win #list .rowb:hover,
.win #list .rowb:active {
  transform: none;
}

.win #list .rowb:hover { background: #F6F0DD; }
.win #list .rowb.on:hover,
.win #list .rowb:active { background: #F4E5B6; }

.win #set::before,
.win #sk::before,
.win #tog::before {
  box-shadow: inset 0 0 0 1px var(--rim);
}

.win:not(.shut) #new:hover,
.win:not(.shut) #new:active,
.win .picks button:hover,
.win .picks button:active {
  transform: none;
}

.win:not(.shut) #new::before,
.win .picks button::before {
  box-shadow: inset 0 0 0 1px var(--rim);
  transition: background-color 120ms ease;
}

.win:not(.shut) #new:hover::before,
.win .picks button:hover::before {
  background-color: color-mix(in oklab, var(--c) 78%, var(--rim));
}

.win:not(.shut) #new:active::before,
.win .picks button:active::before {
  background-color: var(--rim);
}

.win[data-t="낮"] .main {
  background-color: #E4F4FB;
}

#win.home .log:has(.home-content) {
  padding-bottom: 0;
}

#win.home .home-content {
  flex: 1;
  margin-block: 0;
  justify-content: flex-start;
  gap: clamp(10px, 2.5vh, 24px);
}

#win.home .home-content .cat-island {
  order: 1;
  flex: none;
  margin-top: auto;
}

#win .cat-island,
#win.home .home-content .cat-island {
  width: clamp(106px, 25vh, 174px);
  height: auto;
}

#win .cat-island {
  right: 7%;
  bottom: calc(var(--dock) + 3px);
}

#win .cat-island-palm {
  transform-box: view-box;
  transform-origin: 111px 142px;
}

#win .cat-island-fronds {
  transform-box: view-box;
  transform-origin: 112px 98px;
}

#win .cat-island-wake {
  transform: translateX(180px);
}

#win .cat-island-wake-far {
  transform: translateX(14px);
  opacity: .75;
}

@media (max-height: 610px) {
  #win.home .home-content .cat-island {
    width: clamp(90px, 18vh, 118px);
  }
}

@media (prefers-reduced-motion: no-preference) {
  #win.home .cat-island-land {
    animation: cat-island-bob 3.84s ease-in-out infinite;
  }

  #win.home .cat-island-palm {
    animation: cat-island-sway 3.84s ease-in-out infinite;
  }

  #win.home .cat-island-fronds {
    animation: cat-island-leaves 1.92s ease-in-out infinite;
  }

  #win.home .cat-island-fronds-right {
    animation-delay: -.52s;
    animation-direction: reverse;
  }

  #win.home .cat-island-crest {
    animation: cat-island-crest 1.92s linear infinite;
  }

  #win.home .cat-island-wake {
    animation: cat-island-wake 3.84s linear infinite;
  }

  #win.home .cat-island-wake-far {
    animation-delay: -1.92s;
  }
}

@keyframes cat-island-bob {
  0%, 100% { transform: translateY(2px); }
  50% { transform: translateY(-7px); }
}

@keyframes cat-island-sway {
  0%, 100% { transform: rotate(-4deg); }
  50% { transform: rotate(4deg); }
}

@keyframes cat-island-leaves {
  0%, 100% { transform: rotate(-3deg); }
  50% { transform: rotate(4deg); }
}

@keyframes cat-island-crest {
  from { transform: translateX(-16.5px); }
  to { transform: translateX(16.5px); }
}

@keyframes cat-island-wake {
  from { transform: translateX(224px); }
  to { transform: translateX(-52px); }
}

.win .msg.ai > .bub {
  --r: 28px 32px 28px 25px / 26px 29px 25px 25px;
}

.win .msg.ai > .bub::before {
  background: linear-gradient(165deg, #FFFCF2 15%, #FFF4DD 100%);
  box-shadow: 0 5px 14px rgb(68 71 63 / 12%);
}

.dense .win .msg.ai > .bub { padding: 12px 16px; }
.dense .win .msg.ai.now > .bub { padding: 18px 20px 16px; }

.win .now .bub > .who {
  top: auto;
  bottom: calc(100% - 10px);
  display: inline-flex;
  align-items: center;
  min-height: 28px;
  height: auto;
  padding: 3px 14px;
  /* 목업은 16px 이었지만 이름표가 살짝 잘려 줄임(2026-12-24 luxia) */
  font: 600 13px/18px -apple-system, "Apple SD Gothic Neo", sans-serif;
}

.win .now .who.hop { animation: none; }

.tip{position:fixed;z-index:60;max-width:280px;padding:5px 10px 6px;border-radius:10px;background:#4A3827;color:#FFF8E6;font:600 13px/18px ui-rounded,"SF Pro Rounded",-apple-system,"Apple SD Gothic Neo",sans-serif;box-shadow:0 4px 12px rgba(60,40,20,.25);pointer-events:none;white-space:normal}

/* 고양이 섬: 새 대화 화면에서 오른쪽 아래 물결 위에 작게 떠 있음 */
.isle-spot{position:absolute;right:7%;bottom:calc(var(--dock) - 4px);width:clamp(84px,17vh,128px);z-index:-1;pointer-events:none;opacity:0;transform:translateY(18px);transition:.5s var(--spring)}
.home .isle-spot{opacity:1;transform:none}
#win .isle-spot .cat-island{position:static;display:block;width:100%;height:auto}
#win.home .col{justify-content:flex-start}
#win.home .home-content{margin-block:0;justify-content:flex-start;padding-top:8px}
.vh{position:absolute!important;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
.ctabs{flex:0 1 auto;min-width:0;display:flex;align-items:center;gap:4px;overflow-x:auto;scrollbar-width:none}.ctabs::-webkit-scrollbar{display:none}
.ctab{flex:0 1 auto;min-width:72px;max-width:230px;display:flex;align-items:center;height:34px;border-radius:12px;color:var(--ink2);transition:background-color .12s}
.ctab:hover{background:rgba(255,250,236,.55)}
.ctab.on{background:#FFFDF6;box-shadow:0 1px 0 #DDCFAE,0 2px 6px rgba(110,80,40,.08)}
.ctab .ctl{flex:1;min-width:0;display:flex;align-items:center;gap:6px;height:100%;padding:0 6px 0 11px;font-size:15px;font-weight:500;color:inherit;text-align:left}
.ctab.on .ctl{font-weight:650}
.ctab .ctn{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.ctab .cts{flex:none;display:grid;place-items:center;width:15px;height:15px}.ctab .cts svg{width:15px;height:15px}
.ctab .ctx{flex:none;display:grid;place-items:center;width:24px;height:24px;margin-right:4px;border-radius:8px;color:#8A7259;opacity:0}
.ctab:hover .ctx,.ctab.on .ctx,.ctab .ctx:focus-visible{opacity:1}.ctab .ctx:hover{background:#EFE3C6}
.ctab .ctx svg,.ctadd svg{width:13px;height:13px;fill:none;stroke:currentColor;stroke-width:2.2;stroke-linecap:round}
.ctadd{flex:none;display:grid;place-items:center;width:30px;height:30px;border-radius:10px;color:var(--ink2)}.ctadd:hover{background:rgba(255,250,236,.7)}
.win[data-t="밤"] .ctab:not(.on),.win[data-t="밤"] .ctadd{color:#FFF6E3}
.ctab .nmin{flex:1;min-width:0;height:28px;margin:0 6px;padding:0 9px;border:1.5px solid #D9C79E;border-radius:9px;background:#FFFDF6;font:inherit;font-size:15px;color:var(--ink2);outline:0}
.wsh{display:flex;align-items:center;gap:2px;margin:4px 0 2px}
.wsb{flex:1;min-width:0;display:flex;align-items:center;gap:5px;height:28px;padding:0 6px;border-radius:9px;font-size:13.5px;font-weight:600;color:var(--ink2);text-align:left}
.wsb:hover,.wsadd:hover{background:rgba(237,226,200,.6)}
.wsb svg{flex:none;width:14px;height:14px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round;color:#8A7259}
.wsb svg:first-child{width:11px;height:11px;transition:transform .15s}.wsb[aria-expanded="true"] svg:first-child{transform:rotate(90deg)}
.wsb .wsn{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.wsb em{flex:none;margin-left:auto;font-style:normal;font-weight:500;font-size:12px;color:#8A7259}
.wsadd{flex:none;display:grid;place-items:center;width:26px;height:26px;border-radius:8px;color:#8A7259;opacity:0}.wsh:hover .wsadd,.wsadd:focus-visible{opacity:1}
.wsadd svg{width:13px;height:13px;fill:none;stroke:currentColor;stroke-width:2.2;stroke-linecap:round}
.wsl{margin-left:12px;padding-left:6px;border-left:1.5px solid #E5D8B8}

/* 목록 제목은 보통 굵기. 왼쪽 아래는 설정 단추 하나(누르면 설정, 단축키와 도움말, 사용량) */
.win #list .rowb .nm{font-weight:400}
.win .base .lft{display:none}
/* 밤에는 청록 위 묶음 이름을 밝게 */
.win[data-t="밤"] .lhd>span,.win[data-t="밤"] #list .day,.win[data-t="밤"] .wsb,.win[data-t="밤"] .wsb svg,.win[data-t="밤"] .wsb em{color:#FFF6E3}
/* 왼쪽 판: 청록 바탕과 발바닥 무늬 위에 크림색 판 없이 목록 줄을 바로 둠. 테두리 없이 색 대비로만 구분(2026-12-24 luxia) */
.win .pad::before{box-shadow:none;background:transparent}
.win #list .rowb{border:0;box-shadow:none;background:#FFFEFA}
.win #list .rowb:hover{background:#FFFFFF}
.win #list .rowb.on,.win #list .rowb.on:hover,.win #list .rowb:active{background:#F6DD9A;border:0}
.win:not(.shut) #new::before{box-shadow:none}
.win .lhd :is([data-l="find"],[data-l="opt"])::before,.win .lft button::before,.win #set::before,.win #sk::before,.win #tog::before{box-shadow:none}
\#(assistantMarkdownCSS)
\#(assistantWorkbenchCSS)
\#(assistantExtrasCSS)
\#(kakaoCSS)
\#(kakaoLookCSS)
\#(assistantRepoRailCSS)
</style>
<style>
\#(assistantTasksStyle())
</style>
<div class="win" id="win" data-t="낮">
 <aside class="side"><nav class="rrail" id="rrail" aria-label="레포"><div class="rrl" id="rrl"></div></nav><button class="ico toy clay" style="--c:#F3E4BF" id="tog" aria-label="대화 목록 여닫기" title="대화 목록 여닫기"><svg class="i" viewBox="0 0 24 24"><path d="M5 6h14M5 12h9M5 18h12"/></svg></button><div class="pad clay"><div class="sign pickr" role="button" tabindex="0" aria-haspopup="menu" aria-label="레포 고르기, 지금 전체"><b>Retto-Terminal</b></div>
  <div class="mrow"><button class="new toy clay" id="new" title="새 대화 (⌘N)" aria-label="새 대화"><svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg><span>새 대화</span></button><button class="mfind" id="mfind" aria-label="대화 찾기" title="대화 찾기 (⌘K)"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="6"/><path d="M15.700 15.700L20 20"/></svg></button></div>
  <div class="lhd" id="lhd"></div>
  <nav id="list" aria-label="대화 목록"></nav><p class="none" id="none" hidden>찾는 대화가 없어요</p>
  <div class="find" id="fd" hidden><input id="q" type="search" placeholder="대화 제목으로 찾기" aria-label="대화 찾기"></div>
  <div class="base"><button class="ico toy clay" style="--c:#FBE9C4" id="set" aria-label="설정" title="설정"><svg class="i" viewBox="0 0 24 24"><path d="M4 7h9M19 7h1M4 17h1M11 17h9"/><circle cx="16" cy="7" r="2.6"/><circle cx="8" cy="17" r="2.6"/></svg></button><button class="ico toy clay seek" style="--c:#FBE9C4" id="sk" aria-label="대화 찾기" title="대화 찾기" aria-expanded="false"><svg class="i" viewBox="0 0 24 24"><circle cx="11" cy="11" r="6"/><path d="M15.700 15.700L20 20"/></svg></button><div class="lft"><button id="help" aria-label="단축키와 도움말" title="단축키와 도움말"><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9"/><path d="M9.500 9.300a2.600 2.600 0 1 1 3.600 2.500c-.7.300-1.100.8-1.100 1.600M12 16.700v.1"/></svg></button><button id="use" aria-label="사용량" title="사용량"><svg viewBox="0 0 24 24"><path d="M4 17a9 9 0 1 1 16 0M12 14l4-5"/></svg></button></div></div>
 </div><div class="sgrip" id="sgrip" role="separator" aria-label="목록 폭" aria-orientation="vertical" tabindex="0"></div></aside>
 <div class="rpick" id="rpick" role="dialog" aria-label="레포 동물 고르기" hidden></div>
 <div class="rhov" id="rhov" role="group" aria-label="레포의 브랜치와 대화" hidden></div>
 <div class="pal" id="pal" role="dialog" aria-label="대화와 명령 찾기" hidden><input id="palq" placeholder="대화 제목, 대화 글, 명령 찾기" aria-label="찾기"><div id="pall"></div></div>
 <section class="main">
  
  <div class="isle-spot" aria-hidden="true"></div>
  <div class="sea" aria-hidden="true"><i></i></div><div class="light"></div>
  <div class="bar"><h1 id="ttl" class="vh">새 대화</h1><nav class="ctabs" id="ctabs" aria-label="열린 대화"></nav><button class="ctadd" id="ctadd" aria-label="새 대화" title="새 대화 (⌘N)"><svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg></button><button class="ctadd" id="splitb" data-tool="split" aria-label="다른 대화 나란히 보기" title="다른 대화 나란히 보기 (⌘D)"><svg viewBox="0 0 24 24"><rect x="3.500" y="5" width="17" height="14" rx="2.500"/><path d="M12 5v14"/></svg></button></div>
  <div class="log" id="log"><div class="col" id="col" aria-live="polite"></div></div>
  <button class="toy clay" id="latest" hidden>최신 메시지로</button>
 </section>
 <div class="setp" id="setp" hidden></div>
 <nav class="rail" id="rail" aria-label="작업 도구"><button data-tool="files" aria-label="파일 목록" title="파일 목록 (⌘⇧E)"><svg viewBox="0 0 24 24"><path d="M3.500 6.500a2 2 0 0 1 2-2h3.500l2 2h7.500a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"/><path d="M8 11h8M8 14.500h5"/></svg></button><button data-tool="find" aria-label="찾기" title="찾기 (⌘⇧F)"><svg viewBox="0 0 24 24"><circle cx="10.500" cy="10.500" r="6"/><path d="M15 15l5 5M8 9h5M8 12h3"/></svg></button><button data-tool="git" aria-label="바뀐 파일과 커밋" title="바뀐 파일과 커밋 (⌘⇧G)"><svg viewBox="0 0 24 24"><circle cx="7" cy="6" r="2.300"/><circle cx="7" cy="18" r="2.300"/><circle cx="17" cy="9" r="2.300"/><path d="M7 8.300v7.400M17 11.300c0 3-4 3.200-8.300 5.400"/></svg><u id="gitn" hidden></u></button><button data-tool="term" aria-label="터미널" title="터미널 (⌃`)"><svg viewBox="0 0 24 24"><rect x="3" y="4.500" width="18" height="15" rx="3"/><path d="M7.500 10l3 2.500-3 2.500M13 15.500h4"/></svg></button><button data-tool="kakao" aria-label="카톡" title="카톡"><svg viewBox="0 0 24 24"><path d="M12 4c5 0 9 3.100 9 7s-4 7-9 7c-.700 0-1.400-.100-2-.200L6 20.500l.700-3.800C4.500 15.500 3 13.400 3 11c0-3.900 4-7 9-7z"/><path d="M8 11h.010M12 11h.010M16 11h.010"/></svg><u id="kknew" hidden></u></button></nav>
 <section class="pane" id="pane" aria-label="옆 보기" hidden></section>
 <div class="hov" id="hov" role="menu" hidden></div>
 <div class="dlg" id="dlg" hidden></div>
</div>
<script>
(()=>{
const $=i=>document.getElementById(i),win=$('win'),log=$('log'),col=$('col');
const post=(a,o)=>{try{webkit.messageHandlers.retto.postMessage(Object.assign({a},o||{}))}catch(e){}};
const esc=s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const ICON=\#(assistantIconsJSON());
const EAR='<svg viewBox="0 0 14 14" aria-hidden="true"><path d="M0 14C1 6 4 0 7 0C10 0 13 6 14 14Z"/></svg>';
const COPY='<svg class="i cp" viewBox="0 0 24 24"><rect x="8.5" y="8.5" width="11" height="11" rx="2.5"/><path d="M15.5 8.5V6.5a2 2 0 0 0-2-2h-7a2 2 0 0 0-2 2v7a2 2 0 0 0 2 2h2"/></svg>',DONE='<svg class="i cp" viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';
const REDO='<svg class="i cp" viewBox="0 0 24 24"><path d="M19 12a7 7 0 1 1-2.1-5"/><path d="M19 4.5V9h-4.5"/></svg>',PEN='<svg class="i cp" viewBox="0 0 24 24"><path d="M5 19l1-4L16 5l3 3L9 18z"/><path d="M14 7l3 3"/></svg>',FORK='<svg class="i cp" viewBox="0 0 24 24"><circle cx="7" cy="5.5" r="2"/><circle cx="17" cy="5.5" r="2"/><circle cx="7" cy="18.5" r="2"/><path d="M7 7.5v9M17 7.5v1.5a4 4 0 0 1-4 4H7"/></svg>';
const tag=(t,k)=>`<span class="who ${k||''}">${EAR}${EAR}<span class="wt">${esc(t)}</span></span>`;
const ISLE="<svg class=\"isle cat-island\" xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 -66 222 352\" aria-hidden=\"true\"><defs><clipPath id=\"cat-island-water-edge\"><path d=\"M39 217H178Q187 220 188 231Q190 243 177 247Q112 259 44 248Q30 245 30 235Q30 225 39 217Z\"/></clipPath></defs><g class=\"cat-island-wake\" fill=\"#1AA9B9\"><path d=\"M0 241l7-9 7 9zm15 0 8-12 9 12zm18 0 6-8 7 8z\"/></g><g class=\"cat-island-wake cat-island-wake-far\" fill=\"#168FAD\"><path d=\"M0 263l9-12 9 12zm19 0 8-17 9 17zm18 0 6-10 7 10z\"/></g><g class=\"cat-island-land\"><g class=\"cat-island-palm\"><path d=\"M104 145Q108 124 102 97Q98 76 94 48L110 43Q122 77 127 103Q132 127 122 145Z\" fill=\"#E3A120\"/><path d=\"M98 59q8 1 15-3M101 84q9 1 16-3M104 99q9 1 18-3M107 114q8 1 17-3M107 129q8 1 17-3\" fill=\"none\" stroke=\"#F7BE3B\" stroke-width=\"4\"/><g transform=\"translate(0 -50)\"><path d=\"M101 93q11-7 24 0 4 8-4 11-1 6-8 4-5 5-10-1-10 0-9-6 0-5 7-8z\" fill=\"#F0AF2E\"/><g class=\"cat-island-fronds cat-island-fronds-left\" fill=\"#08A34B\"><path d=\"M108 97C95 64 62 45 37 55 28 58 21 65 16 72q23-4 41 3-12 3-19 13 20-5 35 0-12 2-19 10 25-6 54 3z\"/><path d=\"M110 96C84 87 57 97 47 115q-7 14-2 34l11-17 1 8 11-15 2 8 9-15 3 6q8-13 28-24z\"/></g><g class=\"cat-island-fronds cat-island-fronds-right\" fill=\"#009A46\"><path d=\"M107 97C94 64 94 29 114 16q9-7 22-9-4 18-14 30l11-4-16 25-2 20q18-28 48-27 26 1 41 20-20-4-36 3 10 4 17 13-12-4-28-2 8 4 10 9-16-3-28 3z\"/><path d=\"M111 98C137 77 178 89 195 119q3 6 5 14l-18-9 3 9-18-12 2 9-16-10 1 9q-14-15-40-25z\"/></g></g></g><path d=\"M44 196Q45 163 69 148Q109 120 150 150Q173 166 174 196L171 220Q163 242 109 244Q54 243 47 222Z\" fill=\"#D98E51\"/><path d=\"M51 207l9 5 2 21-6-4zm17-1 9 7 1 25-8-3zm20 2 9 3 1 30-8-1zm19 1 11 1-1 31-9 1zm22-1 10 2-3 29-8 1zm20-3 9 1-5 27-8 3zm16-4 6-3-3 21-7 10z\" fill=\"#E9A75D\"/><path d=\"M44 196C44 173 51 158 65 147C62 139 61 129 62 122Q62 116 68 116C78 117 93 124 103 134Q109 131 115 134C125 124 140 117 150 116Q156 116 156 122C157 129 156 139 153 147C167 158 174 173 174 196q-5-2-10 4-5 5-12 0-6-6-12 0-6 7-12 2-6-6-12 0-6 5-12 0-6-5-12 0-6 5-12 0-6-6-12 0-6 6-12 0-6-5-12-6Z\" fill=\"#5BA426\"/><path d=\"M55 184l12-9 2 14zm19-23 8-9 4 12zm17-4 10-12 6 14zm24-6 9-8 6 10zm27 30 3-15 13 8zm-5 11 10-5 3 8z\" fill=\"#93C953\"/><path d=\"M70 124Q72 121 76 124C82 125 90 131 96 137Q85 138 75 142C72 138 70 130 70 124ZM148 124Q146 121 142 124C136 125 128 131 122 137Q133 138 143 142C146 138 148 130 148 124Z\" fill=\"#E9A795\"/><path d=\"M80 176q5 7 12 0m31 0q7 7 12 0m-30 10q3 4 7 0\" fill=\"none\" stroke=\"#385F35\" stroke-width=\"2.8\" stroke-linecap=\"round\"/></g><path class=\"cat-island-undertow\"d=\"M47 235Q75 230 105 233Q139 231 171 237Q177 245 167 253Q162 258 149 260Q174 261 171 269Q169 279 126 278Q85 278 89 268Q60 265 50 256Q42 248 47 235Z\"fill=\"#078AA3\"/><g clip-path=\"url(#cat-island-water-edge)\"><path d=\"M33 239Q32 232 47 229L170 229Q184 229 187 237Q190 248 120 249Q36 250 33 242Z\" fill=\"#9ADDFA\"/><path class=\"cat-island-crest\"d=\"M5 236q6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7 6-8 11 0 5 7 11 7 6 0 11-7v18H5Z\"fill=\"#9ADDFA\"/></g></svg>";
document.querySelector('.isle-spot').innerHTML=ISLE;
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
let P={tasks:false,typing:true},shutG=new Set(),S={items:[],cur:null},C=null,L={text:'',state:'생각 중'},shown=0,timer=null,follow=true,openG=new Set(),openT=new Set(),RAW={},count=0,hadLive=false;

\#(assistantMarkdownJS)
function diff(t){return String(t).split('\n').map(l=>l.startsWith('+ ')?`<span class="add">${esc(l)}</span>`:l.startsWith('- ')?`<span class="del">${esc(l)}</span>`:esc(l)).join('\n')}

// 왼쪽 목록
// 왼쪽 목록. 묶기, 정렬, 줄 모양은 목록 머리 옵션(…)에서 고름. 목업 board.html 의 왼쪽 목록과 같은 규칙.
const LN={only:false,fold:new Set()};let renaming=null,renameTitle=false,listLater=false;
const lsv=p=>`<svg viewBox="0 0 16 16" aria-hidden="true">${p}</svg>`;
const ST={ask:['허락 기다리는 중',lsv('<circle cx="8" cy="8" r="7" fill="#E59A3A"/><path d="M8 4.300v4.600" stroke="#fff" stroke-width="1.900" stroke-linecap="round"/><circle cx="8" cy="11.500" r="1.100" fill="#fff"/>')],fail:['오류로 멈춤',lsv('<circle cx="8" cy="8" r="7" fill="#C4523F"/><path d="M5.600 5.600l4.800 4.800M10.400 5.600l-4.800 4.800" stroke="#fff" stroke-width="1.800" stroke-linecap="round"/>')],run:['답하는 중',lsv('<circle cx="8" cy="8" r="5.500" fill="none" stroke="#D7E3C3" stroke-width="2.400"/><path class="spin" d="M8 2.500a5.500 5.500 0 0 1 5.500 5.500" fill="none" stroke="#5F8A3A" stroke-width="2.400" stroke-linecap="round"/>')],new:['안 읽은 답',lsv('<circle cx="8" cy="8" r="4" fill="#D9774F"/>')],'':['끝남','']};
const stat=c=>c.ask?'ask':c.busy?'run':c.fail?'fail':c.un?'new':'';
const needs=c=>{const x=stat(c);return x==='ask'||x==='new'||(x==='fail'&&!c.seen)};
const ago=t=>{const m=Math.floor((Date.now()-t)/60000);return m<1?'방금':m<60?m+'분':m<1440?Math.floor(m/60)+'시간':Math.floor(m/1440)+'일'};
const RANK={ask:0,fail:1,new:2,run:3,'':4};
const repos=c=>c.repo?c.repo.split(', '):[];
const inScope=c=>S.scope==null?true:S.scope===''?!c.repo:repos(c).includes(S.scope);
function groups(){const ln=S.ln||{};let v=S.items.filter(inScope);if(LN.only)v=v.filter(needs);
 const quiet=c=>ln.hide&&!LN.only&&!stat(c)&&!c.pin&&c.id!==S.cur&&!c.q,hid=v.filter(quiet).length;v=v.filter(c=>!quiet(c));
 const order=(a,b)=>(ln.sort==='need'?RANK[stat(a)]-RANK[stat(b)]:0)||b.up-a.up,pins=v.filter(c=>c.pin).sort((a,b)=>a.pinAt-b.pinAt),rest=v.filter(c=>!c.pin).sort(order),out=new Map(),d0=new Date().setHours(0,0,0,0);
 if(pins.length)out.set('고정',pins);
  if(!LN.only&&ln.group==='repo'){const by=new Map();rest.forEach(c=>{const k=repos(c)[0]||'레포 없음';if(!by.has(k))by.set(k,[]);by.get(k).push(c)});[...by.keys()].sort((a,b)=>(a==='레포 없음')-(b==='레포 없음')||Math.max(...by.get(b).map(c=>c.up))-Math.max(...by.get(a).map(c=>c.up))).forEach(k=>out.set(k,by.get(k)));return{out,hid}}
  const keys=LN.only?['확인 필요']:ln.group==='status'?['확인 필요','답하는 중','끝남']:['오늘','어제','이전'];const m=new Map(keys.map(k=>[k,[]]));
 rest.forEach(c=>{const x=stat(c),k=LN.only?'확인 필요':ln.group==='status'?(x==='run'?'답하는 중':x==='ask'?'확인 필요':needs(c)||x==='fail'?'확인 필요':'끝남'):(c.up>=d0?'오늘':c.up>=d0-864e5?'어제':'이전');m.get(k).push(c)});
 m.forEach((cs,k)=>{if(cs.length)out.set(k,cs)});return{out,hid}}
/* 둘째 줄: 상태나 지난 시간, 그리고 묶음 이름에 없는 레포와 브랜치. under 는 브랜치 묶음 안의 줄 */
function row(c,under){const ln=S.ln||{},x=stat(c),on=c.id===S.cur,t=ago(c.up),sub=[x?ST[x][0]:t==='방금'?t:t+' 전',S.scope!=null||ln.group==='repo'&&!c.pin&&!LN.only?'':c.repo||'레포 없음',!under&&c.br?c.br.replace(/^retto\//,''):''].filter(Boolean).join(', ');
 return `<button class="rowb${on?' on':''}${x==='new'?' un':''}${x==='run'?' busy':''}" data-id="${esc(c.id)}" title="${esc(c.t)}"${c.pin?' draggable="true"':''}${on?' aria-current="true"':''} aria-label="${esc(c.t)}, ${ST[x][0]}, ${ago(c.up)}${c.q?`, 이어서 보낼 말 ${c.q}개`:''}"><span class="ini">${esc([...c.t][0]||'?')}</span><span class="tx"><span class="nm">${esc(c.t)}</span>${ln.two?`<small>${esc(sub)}</small>`:''}</span>${c.q?`<em class="qn">+${c.q}</em>`:''}<span class="stx">${ST[x][1]}</span></button>`}
const svgi=p=>`<svg viewBox="0 0 24 24" aria-hidden="true">${p}</svg>`;
/* 레포 아래 작업 폴더(브랜치) 묶음. Orca 처럼 레포, 작업 폴더, 대화 순서. 작업 폴더가 아직 없는 대화는 레포 바로 아래 */
const BRI='<path d="M7 5v14M7 15a4 4 0 0 0 4-4h2a4 4 0 0 0 4-4M17 5v2"/><circle cx="7" cy="5" r="1.600"/><circle cx="7" cy="19" r="1.600"/><circle cx="17" cy="5" r="1.600"/>';
function wsRows(cs){const m=new Map(),loose=[];cs.forEach(c=>{if(c.ws&&c.br){if(!m.has(c.ws))m.set(c.ws,[]);m.get(c.ws).push(c)}else loose.push(c)});
 let h='';m.forEach((list,ws)=>{const head=list.find(c=>c.id===ws)||list[0],br=head.br.replace(/^retto\//,''),f=LN.fold.has('ws:'+ws),run=list.filter(c=>stat(c)==='run').length;
  h+=`<div class="wsh"><button class="wsb" data-ws="${esc(ws)}" aria-expanded="${!f}" title="작업 폴더(브랜치) ${esc(head.br)}">${svgi('<path d="M9 6l6 6-6 6"/>')}${svgi(BRI)}<span class="wsn">${esc(br)}</span>${list.length>1?`<em>대화 ${list.length}개</em>`:''}</button><button class="wsadd" data-wsnew="${esc(ws)}" aria-label="${esc(br)} 작업 폴더에서 새 대화" title="이 작업 폴더에서 새 대화">${svgi('<path d="M12 5v14M5 12h14"/>')}</button></div>`+(f?'':`<div class="wsl">${list.map(c=>row(c,true)).join('')}</div>`)});
 return h+loose.map(c=>row(c)).join('')}
function drawList(fx){if(renaming){listLater=true;return}const box=$('list');box.classList.toggle('drop',fx==='drop');
 if(LN.only&&!S.items.some(c=>inScope(c)&&needs(c)))LN.only=false;
 const {out,hid}=groups(),n=S.items.filter(c=>inScope(c)&&needs(c)).length;
 $('lhd').innerHTML=(n?`<button class="need" data-l="need" aria-pressed="${LN.only}" title="오류, 안 읽은 답만 보기">확인 필요 ${n}</button>`:'<span>대화</span>')+`<button data-l="opt" aria-label="목록 옵션" title="묶기, 정렬, 줄 모양">${svgi('<path d="M5 12h.01M12 12h.01M19 12h.01" stroke-width="3.500"/>')}</button>`;
 // 팻말: 고른 레포 이름. 다른 레포에 확인할 대화가 있으면 주황 점.
 const sign=document.querySelector('.sign');sign.querySelector('b').textContent=S.scope==null?'전체 레포':S.scope===''?'레포 없음':S.scope;
 const other=S.scope!=null&&S.items.some(c=>!inScope(c)&&needs(c));sign.classList.toggle('other',other);sign.title=S.scope?'이 레포의 동물 바꾸기':'레포 고르기';sign.setAttribute('aria-label',(S.scope?'동물 바꾸기, 지금 ':'레포 고르기, 지금 ')+(S.scope==null?'전체':S.scope===''?'레포 없음':S.scope)+(other?', 다른 레포에 확인할 대화 있음':''));
 let html='';out.forEach((cs,k)=>{/* 레포를 골랐으면 같은 이름의 묶음 머리는 뺌 */const same=!LN.only&&(S.ln||{}).group==='repo'&&S.scope!=null&&k===(S.scope||'레포 없음'),f=!same&&LN.fold.has(k);html+=(same?'':`<button class="day gh" data-g="${esc(k)}" aria-expanded="${!f}">${svgi('<path d="M5 9l7 7 7-7"/>')}${esc(k)}${f?`<em>${cs.length}</em>`:''}</button>`)+(f&&!win.classList.contains('shut')?'':((S.ln||{}).group==='repo'&&k!=='고정'&&!LN.only&&!win.classList.contains('shut')?wsRows(cs):cs.map(c=>row(c)).join('')))});
 if(!out.size)html+=`<p class="lnone">${S.scope!=null?'이 레포에는 대화가 없어요.':'대화가 없어요. "새 대화"를 눌러 시작해 보세요.'}</p>`;if(hid)html+=`<button class="arch" data-l="show">끝난 대화 숨김<b>${hid}</b></button>`;
 box.innerHTML=html;let k=1;box.querySelectorAll('.rowb').forEach(b=>{if(k<10)b.dataset.n=k++});$('none').hidden=true;drawRail()}
function list(d){const moved=S.cur!==d.cur;S=d;/* 그림은 한 번만 오므로 목록을 못 그리는 때(이름 바꾸는 중)에도 받아 둠 */if(d.rail)Object.assign(RART,d.rail.art);drawList(d.fx||(moved?'pick':''));drawTabs()}
$('lhd').addEventListener('click',e=>{const b=e.target.closest('button');if(!b)return;const l=b.dataset.l;if(l==='need'){LN.only=!LN.only;drawList()}else if(l==='find')pal(true);else if(l==='opt')post('opt')});
$('list').addEventListener('click',e=>{const t=e.target;if(t.closest('.nmin'))return;const wn=t.closest('[data-wsnew]');if(wn){post('cmd',{c:'newIn',ws:wn.dataset.wsnew});return}const wb=t.closest('[data-ws]');if(wb){const k='ws:'+wb.dataset.ws;LN.fold.has(k)?LN.fold.delete(k):LN.fold.add(k);drawList();return}const g=t.closest('[data-g]');if(g){const k=g.dataset.g;LN.fold.has(k)?LN.fold.delete(k):LN.fold.add(k);drawList();return}
 if(t.closest('[data-l="show"]')){post('cmd',{c:'showquiet'});return}const b=t.closest('.rowb');if(b)post('select',{id:b.dataset.id})});
$('list').addEventListener('dblclick',e=>{const b=e.target.closest('.rowb');if(b&&!win.classList.contains('shut'))rename(b.dataset.id)});
$('list').addEventListener('contextmenu',e=>{const b=e.target.closest('.rowb');if(b){e.preventDefault();post('context',{id:b.dataset.id})}});
// 고정 묶음 안에서 끌어 순서 바꾸기
let dragId=null;
$('list').addEventListener('dragstart',e=>{const b=e.target.closest('.rowb[draggable]');if(!b)return;dragId=b.dataset.id;e.dataTransfer.effectAllowed='move'});
$('list').addEventListener('dragover',e=>{const b=e.target.closest('.rowb[draggable]');if(!dragId||!b)return;e.preventDefault();document.querySelectorAll('.dragto').forEach(x=>x.classList.remove('dragto'));b.classList.add('dragto')});
$('list').addEventListener('drop',e=>{const b=e.target.closest('.rowb[draggable]');document.querySelectorAll('.dragto').forEach(x=>x.classList.remove('dragto'));if(dragId&&b&&b.dataset.id!==dragId){e.preventDefault();post('pinmove',{id:dragId,before:b.dataset.id})}dragId=null});
$('list').addEventListener('dragend',()=>{dragId=null;document.querySelectorAll('.dragto').forEach(x=>x.classList.remove('dragto'))});
const signHit=()=>S.scope?rpick(RPICK===S.scope?null:S.scope):post('scope');document.querySelector('.sign').onclick=signHit;document.querySelector('.sign').onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();signHit()}};
$('help').onclick=()=>post('cmd',{c:'keys'});$('use').onclick=()=>{const r=$('use').getBoundingClientRect();post('cmd',{c:'usage',r:[r.left,r.top]})};
// 목록 자리에서 이름 바꾸기. 바꾸는 중에는 목록을 다시 그리지 않음.
function rename(id,tab){const b=document.querySelector(`.rowb[data-id="${CSS.escape(id)}"]`);const shut=win.classList.contains('shut');
 const host=tab||(!shut&&b)?tab||b.querySelector('.nm'):id===(C&&C.id)?document.querySelector('.ctab.on'):null;if(!host){post('select',{id});return}
 const old=(S.items.find(c=>c.id===id)||{}).t||host.textContent;renaming=id;renameTitle=host.classList.contains('ctab');const x=document.createElement('input');x.className='nmin';x.value=old;x.setAttribute('aria-label','새 이름');host.textContent='';host.append(x);x.focus();x.select();
 const done=save=>{if(renaming!==id)return;renaming=null;renameTitle=false;const v=x.value.trim();if(save&&v&&v!==old)post('rename',{id,t:v});else{host.textContent=old}if(listLater){listLater=false;drawList()}if(host.classList.contains('ctab')){$('ctabs').innerHTML='';drawTabs()}};
 x.onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='Enter'){e.preventDefault();done(true)}else if(e.key==='Escape'){e.preventDefault();e.stopPropagation();done(false)}};
 // 탭에서 막 연 이름 칸은, 늦게 열린 대화가 커서를 글칸으로 가져가도 닫지 않고 되찾음.
 const born=performance.now();x.onblur=e=>{if(tab&&e.isTrusted&&performance.now()-born<700&&x.isConnected){setTimeout(()=>{if(renaming===id){post('focusPage');x.focus()}});return}done(true)}}
// 목록 폭 끌어서 조절
$('sgrip').onpointerdown=e=>{e.preventDefault();const g=$('sgrip');g.setPointerCapture(e.pointerId);const side=document.querySelector('.side');side.style.transition='none';
 g.onpointermove=v=>{const w=Math.max(240,Math.min(400,v.clientX));win.style.setProperty('--sw',w+'px');post('side',{w})};
 g.onpointerup=()=>{g.onpointermove=null;side.style.transition=''}};
$('sgrip').onkeydown=e=>{const d={ArrowLeft:-13,ArrowRight:13}[e.key];if(!d)return;e.preventDefault();const cur=parseFloat(getComputedStyle(win).getPropertyValue('--sw'))||245,w=Math.max(240,Math.min(400,cur+d));win.style.setProperty('--sw',w+'px');post('side',{w})};
// 보이는 목록 순서로 옮기기
const visible=()=>[...document.querySelectorAll('#list .rowb')].map(b=>b.dataset.id);
function nth(n){const id=visible()[n-1];if(id)post('select',{id})}
function step(d){const v=visible(),i=v.indexOf(S.cur),id=v[i<0?(d>0?0:v.length-1):i+d];if(id)post('select',{id})}
function need(){const v=S.items.filter(needs).map(c=>c.id);if(!v.length)return;const i=v.indexOf(S.cur);post('select',{id:v[(i+1)%v.length],all:true})}
// ⌘K 대화와 명령 찾기
let palAt=0,palIt=[],palRes={q:'',items:[]},palT=0,PM='';
/* mode 'file': 파일 빨리 열기. 목록은 앱이 보낸 작업 폴더(없으면 내 레포) 파일 */
function pal(open,mode){if(open)rhov(null);$('pal').hidden=!open;if(open){PM=mode||'';$('palq').value='';$('palq').placeholder=PM==='file'?'파일 이름으로 찾기':PM==='sym'?'이 파일의 함수, 클래스, 제목 찾기':'대화 제목, 대화 글, 명령 찾기';$('pal').setAttribute('aria-label',PM==='file'?'파일 빨리 열기':PM==='sym'?'기호로 가기':'대화와 명령 찾기');palAt=0;if(PM==='file'){if(FILEL.k!==pk()||Date.now()-FILEL.at>20000){FILEL={k:pk(),items:null,at:Date.now()};post('files')}}else palRes={q:'',items:S.items.map(c=>({id:c.id,t:c.t}))};drawPal();$('palq').focus()}}
/* 주소처럼 쓴 글이면 완전한 주소로 */
function webAddr(t){t=t.trim();if(!t||/\s/.test(t))return '';if(/^https?:\/\/[^/]+/i.test(t))return t;if(/^(localhost|\d+\.\d+\.\d+\.\d+)(:\d+)?(\/|$)/i.test(t))return 'http://'+t;return /^[a-z0-9-]+(\.[a-z0-9-]+)*\.(com|net|org|io|dev|app|kr|co|ai|me|page|site)(:\d+)?(\/|$)/i.test(t)?'https://'+t:''}
function fuzzy(items,q){q=q.toLowerCase();const out=[];for(const it of items){const r=it[1].toLowerCase(),b=r.slice(r.lastIndexOf('/')+1);let s;if(!q)s=3;else if(b.startsWith(q))s=0;else if(b.includes(q))s=1;else if(r.includes(q))s=2;else{let j=0;for(const ch of r){if(ch===q[j])j++;if(j===q.length)break}if(j<q.length)continue;s=3}out.push([s,r.length,it]);if(!q&&out.length>=60)break}return out.sort((a,b)=>a[0]-b[0]||a[1]-b[1]).slice(0,60).map(x=>x[2])}
function drawFilePal(){const q=$('palq').value.trim();if(!FILEL.items){palIt=[];$('pall').innerHTML='<p>파일 목록을 불러오는 중이에요</p>';return}
 const hits=fuzzy(FILEL.items,q);palIt=hits.map(h=>()=>openSide(h[0]));palAt=Math.max(0,Math.min(palAt,palIt.length-1));
 $('pall').innerHTML=hits.length?hits.map((h,n)=>{const i=h[1].lastIndexOf('/');return `<button data-p="${n}"${n===palAt?' class="on"':''}><span>${esc(h[1].slice(i+1))}<small>${esc(h[1].slice(0,i))}</small></span></button>`}).join(''):'<p>맞는 파일이 없어요</p>';
 const on=$('pall').querySelector('.on');if(on)on.scrollIntoView({block:'nearest'})}
function drawPal(){if(PM==='file')return drawFilePal();if(PM==='sym')return drawSymPal();const q=$('palq').value.trim().toLowerCase(),cmd=[['새 대화','⌘ N','new'],['파일 빨리 열기','⌘ P','tool:quick'],['파일 안 글 찾기','⌘ ⇧ F','tool:find'],['바뀐 파일과 커밋','⌘ ⇧ G','tool:git'],['터미널','⌃ `','tool:term'],['다른 대화 나란히 보기','⌘ D','tool:split'],['웹 화면에서 고칠 곳 찍기','','tool:pick'],['이 파일의 기호로 가기','⌘ ⇧ O','sym'],['카톡','','tool:kakao'],['예약 실행','','tool:sched'],['대화 안에서 찾기','⌘ F','find:chat'],['이 대화를 마크다운으로 복사','','copyMarkdown'],['설정 열기','⌘ ,','settings'],['대화 목록 접기, 펴기','⌘ B','fold'],...(C&&!C.home?[['이 대화 이름 바꾸기','','rename'],['이 대화 고정, 고정 풀기','','pin']]:[])].filter(x=>!q||x[0].includes(q));
 const at=webAddr($('palq').value);if(at)cmd.unshift(['웹 화면 열기: '+at,'','url:'+at]);if(notesOf().length&&(!q||'메모 모두 보내기'.includes(q)))cmd.push(['메모 모두 보내기','','notes']);
 const cs=palRes.items;palIt=[...cs.map(c=>()=>post('select',{id:c.id,all:true})),...cmd.map(x=>()=>x[2].startsWith('tool:')?setTimeout(()=>tool(x[2].slice(5)),0):x[2].startsWith('url:')?setTimeout(()=>openSide(x[2].slice(4)),0):x[2]==='notes'?sendAllNotes():x[2]==='sym'?setTimeout(()=>pal(true,'sym'),0):x[2]==='find:chat'?setTimeout(()=>findBar(true),0):post('cmd',{c:x[2]}))];palAt=Math.max(0,Math.min(palAt,palIt.length-1));let n=0;
 const rowp=(t,sub,key)=>`<button data-p="${n}"${n++===palAt?' class="on"':''}><span>${esc(t)}${sub?`<small>${esc(sub)}</small>`:''}</span>${key?`<kbd>${esc(key)}</kbd>`:''}</button>`;
 $('pall').innerHTML=(cs.length?'<p>대화</p>'+cs.map(c=>rowp(c.t,c.sub||'')).join(''):'')+(cmd.length?'<p>명령</p>'+cmd.map(x=>rowp(x[0],'',x[1])).join(''):'')+(!cs.length&&!cmd.length?'<p>맞는 게 없어요</p>':'');
 const on=$('pall').querySelector('.on');if(on)on.scrollIntoView({block:'nearest'})}
$('palq').oninput=()=>{if(PM==='file'||PM==='sym'){palAt=0;drawPal();return}clearTimeout(palT);palT=setTimeout(()=>post('palq',{q:$('palq').value}),120)};
$('palq').onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();palAt+=e.key==='ArrowDown'?1:-1;drawPal()}else if(e.key==='Enter'){e.preventDefault();const f=palIt[palAt];pal(false);if(f)f()}else if(e.key==='Escape'){e.preventDefault();e.stopPropagation();pal(false)}};
$('pall').onclick=e=>{const b=e.target.closest('[data-p]');if(!b)return;const f=palIt[+b.dataset.p];pal(false);if(f)f()};
document.addEventListener('mousedown',e=>{if(!$('pal').hidden&&!e.target.closest('#pal'))pal(false)});

// 대화
const nearBottom=()=>log.scrollHeight-log.scrollTop-log.clientHeight<60;
const end=()=>{log.scrollTop=log.scrollHeight;$('latest').hidden=true};
log.addEventListener('scroll',()=>{follow=nearBottom();if(follow)$('latest').hidden=true});
$('latest').onclick=()=>{follow=true;end()};
function home(d){const r=(d&&d.recent)||[];return `<div class="home-content">${r.length?`<section class="recap"><h2>최근 작업</h2><ul>${r.map(x=>`<li><button type="button" data-open-chat="${esc(x.id)}"><span>${esc(x.r||'대화')}</span><b>${esc(x.t)}</b></button></li>`).join('')}</ul></section>`:''}</div>`}
function bubble(e,i,o){const d=document.createElement('div');d.className='msg '+(e.r==='me'?'me':'ai')+(o.now?' now':'')+(o.old?' old':'')+(o.done?' done':'');
 let h='<div class="bub clay">';
 if(e.r==='me'){h=`<div class="bub clay" data-raw="${esc(e.x)}">`+esc(e.x).replace(/\n/g,'<br>');(e.files||[]).forEach(f=>{h+=f.thumb?`<img class="thumb" src="${esc(f.thumb)}" alt="${esc(f.name)}">`:(f.p?`<a href="#" class="file clay flink" data-fl="${esc(f.p)}">`:'<span class="file clay">')+`<i></i><span><b>${esc(f.name)}</b>${esc(f.kind)}</span>`+(f.p?'</a>':'</span>')})}
 else{h+=(o.tag?tag(o.tag,o.cls):'')+md(e.x);RAW[i]=e.x}
 const extra=o.edit?`<button class="cpb" data-edit${o.lastMe?'':' data-back'} aria-label="${o.lastMe?'고쳐서 다시 보내기':'여기로 되감아 다시 보내기'}" title="${o.lastMe?'고쳐서 다시 보내기':'여기로 되감아 다시 보내기'}">${PEN}</button>`:o.retry?`<button class="cpb" data-retry aria-label="다시 받기" title="같은 말로 다시 받기">${REDO}</button>`:'';
 const forkb=e.n==null||e.r==='me'?'':`<button class="cpb" data-fork="${e.n}" aria-label="여기서 새 대화로 갈라 나가기" title="여기서 새 대화로 갈라 나가기">${FORK}</button>`;if(e.n!=null)d.dataset.n=e.n;
 h+='</div><div class="meta">'+(e.r==='me'?extra:`<button class="cpb" data-all="${i}" aria-label="답 복사" title="복사">${COPY}</button>${extra}${forkb}`)+`<span>${esc(e.at||'')}</span></div>`;d.innerHTML=h;return d}
// 마지막 내 말을 그 자리에서 고쳐 다시 보내기. 엔터로 보내고 Esc 로 그만둠.
function editLast(m){if(!m)return;const b=m.querySelector('.bub');const back=!!m.querySelector('[data-back]');const raw=b.dataset.raw||b.innerText;b.dataset.raw=raw;m.classList.add('editing');
 b.innerHTML=`<textarea class="redo" aria-label="고쳐서 다시 보낼 말">${esc(raw)}</textarea><div class="redob"><button class="sbtn" data-cancel>그만두기</button><button class="sbtn on" data-resend>다시 보내기</button></div><small class="redon">${back?'여기로 되감아요. 뒤 대화는 감춰지고 새로 이어 가요.':'뒤의 답은 새 답으로 바뀌어요.'} 이미 고친 파일은 그대로 남아요.</small>`;
 const x=b.querySelector('textarea'),fit=()=>{x.style.height='auto';x.style.height=x.scrollHeight+'px'};x.oninput=fit;fit();x.focus();x.setSelectionRange(x.value.length,x.value.length);
 x.onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='Escape'){e.preventDefault();e.stopPropagation();chat(C)}else if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();resend(m)}};post('cpInfo',{n:+m.dataset.n})}
// 한 턴에서 바뀐 파일. 작업 줄 "파일 고치기: a, b", "파일 쓰기: a" 에서 경로를 모음.
function changed(files){if(!files.size)return null;const d=document.createElement('div');d.className='chg';
 d.innerHTML=`<p>바뀐 파일 ${files.size}개</p>`+[...files].map(([f,c])=>{const name=f.split('/').pop(),dir=f.includes('/')?f.slice(0,f.lastIndexOf('/')):'',x=LINKS[f];
  return `<button class="chgr${x?' flink':''}"${x?` data-fl="${esc(x.p)}"`:''} title="${esc(f)}"><b>${esc(name)}</b><span>${esc(dir)}</span>${c.a?`<em>+${c.a}</em>`:''}${c.d?`<i>-${c.d}</i>`:''}</button>`}).join('');return d}
// 경로를 앱이 확인한 실제 파일이면 링크로. 표(LINKS)에 없는 경로는 글 그대로.
let LINKS={};
const fl=(t,h)=>{const own=k=>Object.prototype.hasOwnProperty.call(LINKS,k)?LINKS[k]:null,x=own(t)||own(String(t).trim());if(!x)return h;const ln=(String(t).match(/:(\d+)(?::\d+)?$/)||[])[1];return `<a href="#" class="flink" data-fl="${esc(x.p)}"${ln?` data-ln="${ln}"`:''}>${h}</a>`};
function work(items,g,old){const d=document.createElement('details');d.dataset.g=g;if(openG.has(g)||(P.tasks&&!shutG.has(g)))d.open=true;if(old)d.classList.add('old');
 const name=x=>x.split(':')[0].trim();
 let h=`<summary>작업 ${items.length}개, 마지막은 ${esc(name(items[items.length-1].e.x))}</summary><ol>`;
 items.forEach(({e,i,outs})=>{const k=e.x.indexOf(':'),label=k<0?e.x:e.x.slice(0,k).trim(),target=k<0?'':e.x.slice(k+1).trim();const can=!!(e.d||outs.length),open=can&&openT.has(i);
  h+=`<li class="tl${can?' can':''}" data-tool="${i}">${esc(label)}${target?' '+target.split(', ').map(x=>fl(x,`<code>${esc(x)}</code>`)).join(', '):''}${can?`<span class="car">${open?'접기':'보기'}</span>`:''}`;
  if(open){h+='<div class="tb">';if(e.d)h+='<div class="tt">입력</div><pre>'+diff(e.d)+'</pre>';if(outs.length)h+='<div class="tt">결과</div><pre>'+esc(outs.join('\n'))+'</pre>';h+='</div>'}
  h+='</li>'});
 d.innerHTML=h+'</ol>';d.addEventListener('toggle',()=>{if(d.open){openG.add(g);shutG.delete(g)}else{openG.delete(g);shutG.add(g)}});return d}
function line(text,k,old){const d=document.createElement('div');d.className='line '+k+(old?' old':'');d.textContent=text;return d}
/* 다시 받기와 되감기로 감춘 줄을 뺀 기록(앱의 assistantVisible 과 같은 규칙) */
function seenRows(rows){const E=[];rows.forEach((e,n)=>{e.n=n;if(e.rw&&e.to!=null){while(E.length&&E[E.length-1].n>=e.to)E.pop();while(E.length&&E[E.length-1].rw)E.pop()}else if(e.rw){const k=E.map(x=>x.r).lastIndexOf('me');if(k>=0)E.length=k;while(E.length&&E[E.length-1].rw)E.pop()}E.push(e)});return E}
function chat(d){
 LINKS=d.links||{};
 if(renaming&&renameTitle&&d.id!==renaming&&(!C||C.id!==d.id)){renaming=null;renameTitle=false;if(listLater){listLater=false;setTimeout(drawList)}}
 const same=C&&C.id===d.id;
 if(!same){openG=new Set();shutG=new Set();openT=new Set();follow=true;shown=0;hadLive=false}
 const switched=!C||C.id!==d.id||C.wk!==d.wk;C=d;loadNotes(d);if(switched&&!d.home)sideSwap(d.id);$('ttl').textContent=d.title;if(!d.home&&!TABS.includes(d.id))TABS.push(d.id);drawTabs();if(switched){SIDE={};sideTold='';NEDIT=null;staleFiles();setTimeout(()=>{drawPane();if(!GIT[pk()]||!GIT[pk()].repos)post('git')})}
 win.classList.toggle('home',!!d.home);
 const keep=log.scrollTop,prev=same?count:Infinity;count=d.entries.length;col.innerHTML='';RAW={};
 if(d.home){col.innerHTML=home(d);hadLive=false;return end()}
 const E=seenRows(d.entries);
 const outs={},byId={};let lastTool=null,U=-1;
 E.forEach((e,i)=>{if(e.r==='tool'){lastTool=i;if(e.tid)byId[e.tid]=i}else if(e.r==='out'){const t=e.tid&&byId[e.tid]!=null?byId[e.tid]:lastTool;if(t!=null)(outs[t]=outs[t]||[]).push(e.x)}if(e.r==='me')U=i});
 const stopped=!d.running&&E.slice(U+1).some(e=>e.r==='err');
 let nowIdx=-1;for(let i=E.length-1;i>U;i--){if(E[i].r==='out')continue;if(E[i].r==='ai')nowIdx=i;break}
 // 이름표는 마지막 답판에만. 하는 중이면 진행 상태, 끝났으면 "완료", 멈췄으면 "멈췄어요".
 const liveOnEntry=d.running&&nowIdx>=0;
 const stopErrors=[];let group=[];
 const flushGroup=()=>{if(!group.length)return;col.append(work(group,group[0].i,group[0].i<prev));group=[]};
 let files=new Map();
 const flushFiles=()=>{const c=changed(files);if(c)col.append(c);files=new Map()};
 E.forEach((e,i)=>{if(e.r==='out')return;if(e.r!=='tool')flushGroup();const old=i<prev;
  if(e.r==='tool'){group.push({e,i,outs:outs[i]||[]});const m=/^파일 (고치기|쓰기)\s*:\s*(.+)$/.exec(e.x||'');if(m){const ls=String(e.d||'').split('\n'),a=ls.filter(x=>x.startsWith('+ ')).length,dl=ls.filter(x=>x.startsWith('- ')).length,fs=m[2].split(', ').map(f=>f.trim()).filter(Boolean);fs.forEach(f=>{const o=files.get(f)||{a:0,d:0};if(fs.length===1){o.a+=a;o.d+=dl}files.set(f,o)})}}
  else if(e.r==='me'){flushGroup();flushFiles();col.append(bubble(e,i,{old,edit:!d.running,lastMe:i===U}))}
  else if(e.r==='ai'){const isNow=i===nowIdx;const b=bubble(e,i,{now:isNow,old:old||(isNow&&hadLive),done:isNow&&!d.running&&hadLive,
    retry:isNow&&!d.running,tag:!isNow?'':liveOnEntry?L.state:stopped?'멈췄어요':'완료',cls:isNow&&liveOnEntry?'go':isNow&&stopped?'no':''});if(isNow&&liveOnEntry)b.id='live';col.append(b)}
  else if(e.r==='err'&&stopped&&i>U&&nowIdx<0)stopErrors.push(e.x);
  else{const l=line(e.x,e.r==='err'?'err':'note',old);if(e.undo&&!d.running&&!E.slice(i+1).some(x=>x.undo))l.insertAdjacentHTML('beforeend',`<button class="lundo" data-undo-files="${e.n}">파일 되돌리기 취소</button>`);col.append(l)}});
 flushGroup();if(!d.running)flushFiles();
 if(stopErrors.length)col.append(bubble({r:'ai',x:stopErrors.join('\n\n'),at:''},'stop',{now:true,old:hadLive,tag:'멈췄어요',cls:'no'}));
 if(d.running&&!liveOnEntry){const b=document.createElement('div');b.className='msg ai now live'+(hadLive?' old':'');b.id='live';b.innerHTML='<div class="bub clay">'+tag(L.state,'go')+'<div class="body"></div></div>';col.append(b);paintLive()}
 // "지금 보내기"로 앞 답을 멈추는 동안 보낼 말: 진행 판 아래에 미리 보임.
 (d.nowMe||[]).forEach(e=>col.append(bubble(e,'nm',{edit:false})));
 hadLive=!!d.running;
 if(!d.running&&!stopped&&nowIdx>=0&&(d.plan||(d.picks&&d.picks.length))){const p=document.createElement('div');p.className='picks';if(d.plan)p.innerHTML='<button class="toy clay plango" data-plan>이 계획대로 하기</button>';(d.picks||[]).forEach(t=>{const b=document.createElement('button');b.className='toy clay';b.dataset.q=t;b.textContent=t;p.append(b)});col.append(p)}
 // 허락 카드. 새 카드는 놓치지 않게 맨 아래로 내린다.
 if(d.running&&d.ask&&d.ask.qs){const a=d.ask;col.append(qcard(a,''));if(askId!==a.id){askId=a.id;askAt=Date.now();follow=true}}
 else if(d.running&&d.ask){const a=d.ask,b=document.createElement('div');b.className='askc';b.setAttribute('role','group');b.setAttribute('aria-label','허락 필요');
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
 putMd(body,L.text.slice(0,shown))}
function tick(){timer=null;const t=L.text;if(!$('live')||shown>=t.length)return;
 if(reduce.matches){shown=t.length;paintLive();if(follow)end();return}
 const behind=t.length-shown;shown=Math.min(t.length,shown+(behind>160?Math.ceil(behind/40):1));paintLive();if(follow)end();
 const c=t[shown-1],next=t[shown]||' ';
 const delay=behind>60?12:/[.!?。]/.test(c)&&/\s/.test(next)?320:c===','?150:26;
 if(shown<t.length)timer=setTimeout(tick,delay)}
function live(d){if(L.text.startsWith(d.text))shown=Math.min(shown,d.text.length);else if(!d.text.startsWith(L.text.slice(0,shown)))shown=0;L=d;if(reduce.matches||!P.typing)shown=L.text.length;paintLive();if(!timer)timer=setTimeout(tick,26)}

let askId=null,askAt=0;
// 스킬이 물은 선택지 카드. 대화를 다시 그려도 고른 것과 쓰던 글이 남게 같은 카드를 다시 붙임.
const QC={};
function qcard(a,place){const key=place+'|'+a.id,had=QC[key];if(had){if(had.typing)setTimeout(()=>{if(had.typing&&had.typing.isConnected)had.typing.focus()},0);return had}
 Object.keys(QC).forEach(k=>{if(k.startsWith(place+'|'))delete QC[k]});
 const b=document.createElement('div'),born=Date.now(),one=a.qs.length===1&&!a.qs[0].m;QC[key]=b;b.className='askc qst';b.setAttribute('role','group');b.setAttribute('aria-label','레토가 물어봐요');
 b.innerHTML=a.qs.map((q,i)=>`<section data-qi="${i}"><h3>${esc(q.q)}</h3>${q.m?'<p>여러 개 골라도 돼요</p>':''}<div class="qo">${q.o.map((o,n)=>`<button data-qo="${n}" aria-pressed="false"><b>${esc(o[0])}</b>${o[1]?`<small>${esc(o[1])}</small>`:''}${o[2]?`<pre>${esc(o[2])}</pre>`:''}</button>`).join('')}</div><input class="qt" placeholder="다른 답 직접 쓰기" aria-label="${esc(q.q)} 직접 쓰기"></section>`).join('')+'<div class="qf"><button class="yes" data-qsend disabled>답 보내기</button><button data-qskip>건너뛰기</button></div>';
 const S=[...b.querySelectorAll('section')],go=b.querySelector('[data-qsend]');
 const value=(s,i)=>{const t=s.querySelector('.qt').value.trim(),on=[...s.querySelectorAll('[aria-pressed=true]')].map(x=>a.qs[i].o[+x.dataset.qo][0]);return (a.qs[i].m?[...on,...(t?[t]:[])]:t?[t]:on).join(', ')};
 const ready=()=>{const ok=S.every((s,i)=>value(s,i));go.disabled=!ok;return ok};
 const close=()=>b.querySelectorAll('button,input').forEach(x=>x.disabled=true);
 const send=()=>{if(!ready())return;const ans={};S.forEach((s,i)=>ans[a.qs[i].q]=value(s,i));b.typing=null;close();post('ask',{id:a.id,v:'yes',ans})};
 b.addEventListener('click',e=>{e.stopPropagation();const t=e.target;if(Date.now()-born<600)return;
  if(t.closest('[data-qskip]')){b.typing=null;close();post('ask',{id:a.id,v:'no'});return}
  if(t.closest('[data-qsend]'))return send();
  const o=t.closest('[data-qo]');if(!o)return;const s=o.closest('section'),q=a.qs[+s.dataset.qi],on=o.getAttribute('aria-pressed')!=='true';
  if(!q.m){s.querySelectorAll('[data-qo]').forEach(x=>x.setAttribute('aria-pressed','false'));s.querySelector('.qt').value=''}
  o.setAttribute('aria-pressed',on);ready();if(one&&on)send()});
 b.addEventListener('input',e=>{const s=e.target.closest('section');if(!a.qs[+s.dataset.qi].m&&e.target.value.trim())s.querySelectorAll('[data-qo]').forEach(x=>x.setAttribute('aria-pressed','false'));ready()});
 b.addEventListener('focusin',e=>{b.typing=e.target.matches('.qt')?e.target:null});b.addEventListener('focusout',()=>{if(b.isConnected)b.typing=null});
 b.addEventListener('keydown',e=>{if(!e.target.matches('.qt')||e.metaKey||e.ctrlKey)return;e.stopPropagation();if(e.key==='Enter'&&!e.isComposing&&e.keyCode!==229){e.preventDefault();send()}});
 return b}
col.addEventListener('click',e=>{const t=e.target,lv=$('live');
 const ak=t.closest('[data-ask]');if(ak){ak.closest('.askc').querySelectorAll('button').forEach(b=>b.disabled=true);post('ask',{id:askId,v:ak.dataset.ask});return}
 if(lv&&lv.contains(t)&&L.text&&shown<L.text.length){shown=L.text.length;paintLive()}
 const cr=t.closest('button.chgr.flink');if(cr){e.preventDefault();hideHov();if(e.metaKey)post('way',{p:cr.dataset.fl,w:'web'});else{openSide(cr.dataset.fl);pview='diff';drawPane()}return}
 const fa=t.closest('a.flink');if(fa){e.preventDefault();hideHov();if(e.metaKey)post('way',{p:fa.dataset.fl,w:'web'});else if(fa.dataset.ln)openAt(fa.dataset.fl,+fa.dataset.ln);else openSide(fa.dataset.fl);return}
 const a=t.closest('a[data-href]');if(a){e.preventDefault();hideHov();if(e.metaKey)post('link',{url:a.dataset.href});else openSide(a.dataset.href);return}
 const oc=t.closest('[data-open-chat]');if(oc){post('select',{id:oc.dataset.openChat,all:true});return}
 const q=t.closest('[data-q]');if(q){post('send',{text:q.dataset.q});return}
 if(t.closest('[data-retry]')){post('redo');return}
 if(t.closest('[data-edit]')){editLast(t.closest('.msg'));return}
 if(t.closest('[data-cancel]')){chat(C);return}
 if(t.closest('[data-resend]')){resend(t.closest('.msg'));return}
 if(t.closest('.cpf'))return;
 if(t.closest('[data-plan]')){post('planGo');return}
 const uf=t.closest('[data-undo-files]');if(uf){uf.disabled=true;setTimeout(()=>{uf.disabled=false},2000);post('undoFiles',{n:+uf.dataset.undoFiles});return}
 const fk=t.closest('[data-fork]');if(fk){post('fork',{n:+fk.dataset.fork});return}
 const cp=t.closest('[data-copy]');if(cp){post('copy',{text:cp.closest('.code').querySelector('code').textContent});flash(cp);return}
 const ca=t.closest('[data-all]');if(ca){post('copy',{text:RAW[ca.dataset.all]||''});flash(ca);return}
 if(t.closest('.tb'))return;
 const tl=t.closest('.tl.can');if(tl){const i=+tl.dataset.tool;openT.has(i)?openT.delete(i):openT.add(i);const f=follow;follow=false;chat(C);follow=f}});
function flash(b){b.innerHTML=DONE;b.title='복사했어요';setTimeout(()=>{b.innerHTML=COPY;b.title='복사'},1300)}
document.addEventListener('contextmenu',e=>{if(!String(getSelection()))e.preventDefault()});
$('new').onclick=()=>post('new');$('tog').onclick=()=>post('toggle');$('set').onclick=()=>{const r=$('set').getBoundingClientRect();post('cmd',{c:'setmenu',r:[r.left,r.bottom]})};
$('sk').onclick=()=>pal(true);$('mfind').onclick=()=>pal(true);$('splitb').onclick=()=>tool('split',true);
$('list').onkeydown=e=>{const d={ArrowDown:1,ArrowUp:-1}[e.key];if(!d)return;e.preventDefault();const b=[...document.querySelectorAll('.rowb')],n=b[b.indexOf(document.activeElement)+d];if(n)n.focus()};
// 설정 페이지. 항목과 값은 앱이 보내고, 바꾸면 id 와 값만 돌려보냄.
const XICON='<svg class="i" viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18"/></svg>';
let SETQ='',SETNAV='';
function setRow(r){const sub=r.sub?`<small>${esc(r.sub)}</small>`:'';const lab=`<div class="setl"><b>${esc(r.label)}</b>${sub}</div>`;
 const key=esc((r.label+' '+(r.sub||'')+' '+(r.text||'')+' '+((r.opts||[]).map(o=>o.t).join(' '))+' '+((r.items||[]).map(o=>o.t).join(' '))).toLowerCase());
 const btns=(r.btns||[]).map(b=>`<button class="sbtn" data-act="${esc(b.id)}">${esc(b.t)}</button>`).join('');
 if(r.k==='switch')return `<div class="setr" data-key="${key}">${lab}<div class="setv"><button class="sw${r.on?' on':''}" role="switch" aria-checked="${r.on?'true':'false'}" aria-label="${esc(r.label)}" data-sw="${esc(r.id)}"></button></div></div>`;
 if(r.k==='select')return `<div class="setr" data-key="${key}">${lab}<div class="setv"><select class="sel" aria-label="${esc(r.label)}" data-sel="${esc(r.id)}">${(r.opts||[]).map(o=>`<option value="${esc(o.v)}"${o.v===r.value?' selected':''}${o.off?' disabled':''}>${esc(o.t)}</option>`).join('')}${(r.opts||[]).some(o=>o.v===r.value)?'':'<option value="" selected disabled>고르기</option>'}</select></div></div>`;
 if(r.k==='area')return `<div class="setr scol" data-key="${key}">${lab}<textarea class="sarea" data-area="${esc(r.id)}" placeholder="${esc(r.ph||'')}" aria-label="${esc(r.label)}">${esc(r.value||'')}</textarea></div>`;
 if(r.k==='list'){const li=(r.items||[]).map(o=>`<li><b>${esc(o.t)}</b>${o.s?`<span>${esc(o.s)}</span>`:'<span></span>'}${o.x?`<button class="sx" data-act="${esc(o.x)}">빼기</button>`:''}</li>`).join('')||(r.empty?`<li class="none">${esc(r.empty)}</li>`:'');
  return `<div class="setr scol" data-key="${key}">${lab}${li?`<ul class="slist">${li}</ul>`:''}${btns?`<div class="sbr">${btns}</div>`:''}</div>`}
 if(r.k==='keys')return `<div class="setr scol" data-key="${key}"><div class="skeys">${(r.items||[]).map(o=>`<span>${esc(o.t)}</span><kbd>${esc(o.key)}</kbd>`).join('')}</div></div>`;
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
function prefs(p){P=p;useLayout(p.layout);win.classList.toggle('notime',!p.timestamps);const r=document.documentElement.style;r.setProperty('--colw',(p.width||700)+'px');r.setProperty('--txt',p.size||1)}
$('ttl').ondblclick=()=>{if(C&&!C.home)post('rename')};$('ttl').title='두 번 누르면 이름 바꾸기';
// 파일과 링크. 클릭은 옆 보기, ⌘클릭은 시스템 브라우저, 올리면 여는 방법. 목업 board.html "파일과 링크"와 같은 규칙.
const TOOLN={'retto:files':'파일','retto:term':'터미널','retto:git':'변경','retto:find':'찾기','retto:split':'나란히','retto:sched':'예약 실행','retto:kakao':'카톡'},isTool=k=>/^retto:/.test(k);
const isWeb=k=>/^https?:/.test(k),chatOf=k=>k&&k.startsWith('retto:chat:')?k.slice(11):'',baseName=k=>{if(TOOLN[k])return TOOLN[k];if(k.startsWith('retto:hist:'))return '기록: '+k.split('/').pop();const ch=chatOf(k);if(ch)return (SIDE[ch]&&SIDE[ch].title)||(S.items.find(x=>x.id===ch)||{}).t||'대화';try{return isWeb(k)?new URL(k).host:k.split('/').pop()}catch(e){return k}};
const PIC={side:svgi('<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M13 4v16"/>'),web:svgi('<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c5 5 5 13 0 18M12 3c-5 5-5 13 0 18"/>'),dir:svgi('<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'),app:svgi('<path d="M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>'),copy:svgi('<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h8"/>'),x:svgi('<path d="M6 6l12 12M18 6L6 18"/>')};
const ways=k=>[['side','레토에서 열기',PIC.side,'클릭'],['web','시스템 브라우저에서 열기',PIC.web,'⌘클릭'],...(isWeb(k)?[]:[['dir','Finder에서 열기',PIC.dir,''],['app','기본 앱으로 열기',PIC.app,'']]),['copy',isWeb(k)?'링크 복사':'경로 복사',PIC.copy,'']];
let hovT,hovEl,hovOut;
function hideHov(){clearTimeout(hovT);clearTimeout(hovOut);$('hov').hidden=true;hovEl=null}
function showHov(el,x,y){const k=el.dataset.fl||el.dataset.href,h=$('hov');hovEl=el;h.dataset.k=k;
 h.innerHTML=`<p><b>${esc(baseName(k))}</b>${esc(k)}</p>`+ways(k).map(([id,t,i,key])=>`<button role="menuitem" data-way="${id}">${i}${esc(t)}${key?`<kbd>${key}</kbd>`:''}</button>`).join('');h.hidden=false;
 const r=el.getBoundingClientRect(),W=innerWidth,H=innerHeight,px=x!=null?x:r.left,py=y!=null?y:r.bottom+4;h.style.left=Math.max(6,Math.min(px,W-h.offsetWidth-6))+'px';h.style.top=(py+h.offsetHeight>H-6?Math.max(6,(y!=null?y:r.top-4)-h.offsetHeight):py)+'px'}
document.addEventListener('mouseover',e=>{const el=e.target.closest&&e.target.closest('a.flink,a[data-href]');if(el&&el!==hovEl){clearTimeout(hovT);clearTimeout(hovOut);hovT=setTimeout(()=>showHov(el),450)}else if(!el&&!(e.target.closest&&e.target.closest('#hov'))){clearTimeout(hovT);if(!$('hov').hidden){clearTimeout(hovOut);hovOut=setTimeout(hideHov,280)}}});
document.addEventListener('contextmenu',e=>{const el=e.target.closest&&e.target.closest('a.flink,a[data-href]');if(el){e.preventDefault();showHov(el,e.clientX,e.clientY)}});
$('hov').addEventListener('click',e=>{const b=e.target.closest('[data-way]');if(!b)return;const k=$('hov').dataset.k,w=b.dataset.way;hideHov();if(w==='side')openSide(k);else if(isWeb(k)&&w==='web')post('link',{url:k});else post('way',{p:k,w})});
// 옆 보기. 탭은 작업 폴더(브랜치)마다 따로. 파일 글은 앱에서 받아 둠(FILES).
const PANES={},FILES={};
/* 고쳐도 되는지는 왼쪽 대화마다 다름. 대화를 옮기면 읽기만으로 두고 앱에 다시 물음. 고치던 글이 있는 파일은 그대로 */
const OLD=new Set();
function staleFiles(){for(const k in FILES)if(!dirty(k)&&!SAVING.has(k)){if(BUF[k]===FILES[k].text)delete BUF[k];FILES[k].edit=false;OLD.add(k)}}
/* 나란히 보는 대화의 글(대화 id 마다) */
let SIDE={};
let split=.54,pview='view';// split: 목록 뒤 남는 폭에서 옆 보기가 차지하는 몫
/* 옆 보기, 도구, 터미널은 작업 폴더(브랜치)마다 하나(pk). 메모처럼 대화마다 따로인 것은 ck */
const ck=()=>C&&!C.home?C.id:'new',pk=()=>C&&C.wk||ck(),paneOf=()=>PANES[pk()]||(PANES[pk()]={tabs:[],on:null,side:null,low:false,front:'main'});
function openSide(k){if(chatOf(k)&&chatOf(k)===ck()){post('focusInput');return}const q=paneOf(),ar=areaOf(k);if(ar==='low')q.low=true;else if(ar==='side'){q.side=k;q.front='side'}else{if(!q.tabs.includes(k))q.tabs.push(k);q.on=k;q.front='main';pview='view'}if(isTool(k))toolOpened(k);else if(!isWeb(k)&&!FILES[k])post('open',{p:k});drawPane()}
/* 줄로 바로 가기: 원본(고치기) 보기로 열고 그 줄을 가운데로 */
const GOTO={};
/* 닫은 탭. ⌘⇧T 로 다시 엶. k 가 있으면 대화 c 의 옆 보기 탭, 없으면 대화 탭 */
const CLOSED=[];
/* ⌘L 로 접어 둔 옆 보기 탭(작업 폴더마다) */
const FOLDED={};
function openAt(k,n){GOTO[k]=n;openSide(k);pview='edit';drawPane()}
function gotoLine(k,n){const o=$('pbody');if(!o)return;const x=o.querySelector('.ped textarea');if(x){const L=x.value.split('\n');let off=0;for(let i=0;i<Math.min(n-1,L.length);i++)off+=L[i].length+1;x.focus();x.setSelectionRange(off,off+(L[n-1]||'').length);o.scrollTop=Math.max(0,(n-1)*21-o.clientHeight/3);return}
 const row=o.querySelectorAll('.pcode>div')[n-1];if(row){row.classList.add('hit');row.scrollIntoView({block:'center'})}}
function closeTab(k,q=paneOf(),c=pk()){delete BUF[k];CLASH.delete(k);delete BACKUP[k];tellDirty();const i=q.tabs.indexOf(k);if(i<0)return;CLOSED.push({c,k});sideDrop(k);webDrop(q,k);q.tabs.splice(i,1);if(q.on===k)q.on=q.tabs[Math.min(i,q.tabs.length-1)]||null;drawPane()}
function normText(d){if(d&&d.text!=null){const crlf=(d.text.match(/\r\n/g)||[]).length,lf=(d.text.match(/\n/g)||[]).length;d.crlf=crlf>0&&crlf===lf;if(crlf&&!d.crlf)d.edit=false;if(d.crlf)d.text=d.text.replace(/\r\n/g,'\n')}return d}
function paneFile(d){FILES[d.p]=normText(d);if(paneOf().on===d.p)drawPane()}
// 문서 미리보기: 문단 안에서 줄만 바꾼 곳은 이어 붙임(목록, 제목, 인용, 표, 코드 블록은 그대로).
function softWrap(t){const out=[];let fence=null;const plain=x=>x.trim()&&!x.includes('|')&&!/^\s*(#|[-*+] |\d+[.)] |>|```|~~~|    )/.test(x)&&!RULE.test(x);
 String(t).split('\n').forEach(x=>{const m=x.match(FENCE)||x.match(OPEN),was=fence;if(fence){if(closes(x,fence))fence=null}else if(m)fence=m[2];const last=out[out.length-1];if(!was&&!fence&&plain(x)&&last!=null&&plain(last))out[out.length-1]=last+' '+x.trim();else out.push(x)});return out.join('\n')}
function codeLines(t){return '<div class="pcode">'+String(t).split('\n').map((x,i)=>`<div><i>${i+1}</i><span>${esc(x)||' '}</span></div>`).join('')+'</div>'}
function layoutPane(){const p=$('pane'),q=paneOf();if(!q.tabs.includes('retto:kakao'))kkShut();drawTray();if(!someOpen(q)){PMAX=false;p.hidden=true;syncWeb();win.classList.remove('paned','pover');win.style.removeProperty('--pw');railState();post('pane',{w:0,r:RAIL});return}
 // 목업과 같은 식(pt): 목록 뒤 남는 폭이 540 보다 좁으면 대화를 덮고, 아니면 옆 보기는 남는 폭의 split(기본 54%), 대화는 260 이상.
 const side=document.querySelector('.side').getBoundingClientRect().width,room=(innerWidth-side-RAIL)*.75,over=room<570||PMAX,pw=over?room:Math.max(240,Math.min(room-330,q.on==='retto:kakao'?KKW+(q.side?(SIDE_W||250)*.75:0):room*(SPLIT0&&q.on&&q.side?.66:split))),w=Math.round(pw/.75);
 p.hidden=false;win.classList.add('paned');win.classList.toggle('pover',over);win.style.setProperty('--pw',w+'px');win.style.setProperty('--pl',side+'px');placeAreas(w);syncWeb();post('pane',{w:over?-1:w,r:RAIL})}
/* 옆 보기 전체 보기: 대화 자리를 다 덮음(터미널을 크게 쓸 때). 다시 누르면 나란히 */
let PMAX=false;
// 옆에서 바로 고치기. BUF 는 저장 안 한 글, CLASH 는 고치는 사이 레토가 바꾼 파일, BACKUP 은 "레토 것으로 바꾸기" 전 내 글.
const BUF={},CLASH=new Set(),BACKUP={},SAVING=new Set(),SENT={},AGAIN=new Set();let savedAt=null,savedT;
const canEdit=k=>!isWeb(k)&&FILES[k]&&FILES[k].edit&&FILES[k].text!=null;
const dirty=k=>k in BUF&&canEdit(k)&&BUF[k]!==FILES[k].text;
function tellDirty(){post('dirty',{paths:Object.keys(BUF).filter(dirty)})}
// 레토 모양 확인 창. 하려던 일은 초록, 글이 사라지는 일은 붉은색(처음 초점은 취소).
let askQ=Promise.resolve();
/* 앱 입력칸 묶음 자리(hole: 왼쪽, 폭, 높이)는 앱이 덮으므로 웹은 그 둘레만 덮음 */
/* hole: 왼쪽 거리, 오른쪽 거리, 높이. 창 크기가 바뀌어도 맞게 가장자리 기준으로 둠 */
const shades=([x,r,h])=>[`left:0;right:0;top:0;bottom:${h}px`,x>0?`left:0;bottom:0;width:${x}px;height:${h}px`:'',r>0?`right:0;bottom:0;width:${r}px;height:${h}px`:''].filter(Boolean).map(c=>`<i class="shd" style="${c}"></i>`).join('');
function askDlg(...a){const p=askQ.then(()=>drawDlg(...a));askQ=p.catch(()=>{});return p}
/* form: 연결 설정처럼 칸이 있는 창. [{e:엔진 id, n:이름, auth, ph}]. 답은 {n, v:{auth:{}, keys:{}}} */
function drawDlg(title,text,btns,danger,from,form){post('dialog',{on:true});if(from)post('asking');const hole=from&&from.length===3?from:null;btns=btns.map((b,i)=>{const k=b[1]==='no'?'lose':b[1];return[b[0],k==='lose'&&i===0?'stopgo':k]});danger=danger||btns.some(b=>b[1]==='lose'||b[1]==='stopgo');return new Promise(ok=>{const d=$('dlg');d.classList.toggle('holed',!!hole);const rows=form?`<div class="kf">${form.map(f=>`<div class="k"><b>${esc(f.n)}</b><select data-a="${esc(f.e)}" aria-label="${esc(f.n)} 로그인 방식"><option value="subscription">구독 로그인</option><option value="apiKey"${f.auth==='apiKey'?' selected':''}>API 키</option></select><input type="password" autocomplete="off" spellcheck="false" data-k="${esc(f.e)}" aria-label="${esc(f.n)} API 키" placeholder="${esc(f.ph)}"></div>`).join('')}<button class="kre" data-re>개인 레포 다시 찾기</button></div>`:'';
 d.innerHTML=(hole?shades(hole):'')+`<div class="dlgb${form?' wide':''}" role="alertdialog" aria-modal="true" aria-label="${esc(title)}"><h2>${esc(title)}</h2><p>${esc(text)}</p>${rows}<div class="bt">${btns.map((b,i)=>`<button data-b="${i}" class="${b[1]||''}">${esc(b[0])}</button>`).join('')}</div></div>`;d.hidden=false;
 const bs=[...d.querySelectorAll('.bt button')],first=danger?bs.find(b=>b.textContent==='취소'):bs[0];(first||bs[0]).focus();
 const done=n=>{let v=null;if(form){v={auth:{},keys:{}};if(n===0)d.querySelectorAll('[data-a]').forEach(x=>{v.auth[x.dataset.a]=x.value});if(n===0)d.querySelectorAll('[data-k]').forEach(x=>{const t=x.value.trim();if(t)v.keys[x.dataset.k]=t;x.value=''})}d.hidden=true;d.innerHTML='';post('dialog',{on:false});document.removeEventListener('keydown',key,true);ok(form?{n,v}:n)};const key=e=>{if(e.key==='Escape'){e.preventDefault();e.stopPropagation();done(btns.findIndex(b=>b[0]==='취소'))}};document.addEventListener('keydown',key,true);
 d.onclick=e=>{if(e.target.closest('[data-re]')){post('cmd',{c:'refresh'});e.target.closest('[data-re]').textContent='다시 찾는 중이에요';return}const b=e.target.closest('[data-b]');if(b)done(+b.dataset.b)};
 if(form)d.querySelectorAll('[data-k]').forEach(x=>x.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();done(0)}})})}
/* 닫기 확인은 하나씩. 앞 확인에서 이미 저장했거나 닫은 파일은 다시 묻지 않음 */
let closeQ=Promise.resolve();
function askClose(k){const p=closeQ.then(()=>askCloseOne(k));closeQ=p.catch(()=>{});return p}
async function askCloseOne(k){if(!dirty(k)){delete BUF[k];delete BACKUP[k];return true}
 const n=await askDlg(`${baseName(k)}에 저장 안 한 글이 있어요`,'저장하지 않고 닫으면 고친 글이 사라져요.',[['저장','go'],['취소',''],['저장 안 함','lose']]);
 if(n===1||n<0)return false;if(n===2){delete BUF[k];CLASH.delete(k);delete BACKUP[k];tellDirty();return true}
 if(!dirty(k))return true;if(!save(k,false))return false;return new Promise(ok=>{(WAIT[k]=WAIT[k]||[]).push(ok)})}
/* 닫기 전에 저장을 고른 파일. 다 저장된 것을 확인한 뒤에만 닫음 */
const WAIT={};
function saveSettled(k,ok){if(!WAIT[k])return;if(ok&&dirty(k)&&save(k,false))return;const l=WAIT[k];delete WAIT[k];const done=ok&&!dirty(k);l.forEach(f=>f(done))}
function save(k,force){if(!dirty(k)){CLASH.delete(k);return true}if(CLASH.has(k)&&!force){paneState();const b=$('pban')&&$('pban').querySelector('button');if(b)b.focus();return false}
 if(SAVING.has(k)){AGAIN.add(k);return true}SAVING.add(k);SENT[k]=BUF[k];const out=FILES[k].crlf?BUF[k].replace(/\n/g,'\r\n'):BUF[k];post('save',{p:k,text:out,sig:FILES[k].sig,force:!!force});return true}
function saveResult(d){const k=d.p,sent=SENT[k];SAVING.delete(k);delete SENT[k];if(AGAIN.has(k)){AGAIN.delete(k);if(d.ok)setTimeout(()=>{if(dirty(k))save(k,false)})}if(d.ok){FILES[k].text=sent??FILES[k].text;FILES[k].sig=d.sig;if(d.diff!=null)FILES[k].diff=d.diff;else delete FILES[k].diff;if(BUF[k]===sent)delete BUF[k];delete BACKUP[k];CLASH.delete(k);savedAt=k;clearTimeout(savedT);savedT=setTimeout(()=>{savedAt=null;paneState()},1600);tellDirty();paneState();saveSettled(k,true);return}
 if(d.changed){const mine=BUF[k],was=dirty(k);FILES[k]=Object.assign(FILES[k]||{},normText(d));if(was)FILES[k].edit=true;FILES[k].more=CLASH.has(k);CLASH.add(k);if(mine!=null)BUF[k]=mine;paneState();saveSettled(k,false);return}
 saveSettled(k,false);askDlg('저장하지 못했어요',d.why||'다시 해 주세요.',[['확인','go']])}
// 쓰던 글이 있으면 "읽기만" 대화를 보는 중에도 고치던 상태를 지킴(edit). 끄면 저장 안 한 글로 안 보여 묻지 않고 사라짐. 저장해도 되는지는 앱이 다시 봄.
// 레토가 파일을 바꿈: 안 고치고 있었으면 바로 새 글, 고치고 있었으면 알림 줄(⌘S 로도 덮지 않음).
function fileChanged(d){const k=d.p,f=FILES[k];if(!f)return;const mine=dirty(k);if(BACKUP[k])BACKUP[k].c=true;
 FILES[k]=normText(Object.assign({},d));if(mine){FILES[k].edit=true;FILES[k].more=CLASH.has(k);CLASH.add(k)}else delete BUF[k];if(paneOf().on===k){if(mine&&pview!=='cmp')paneState();else drawPane()}}
function undoMine(k){const b=BACKUP[k];if(!b)return;const t=BUF[k];BUF[k]=b.t;CLASH[b.c?'add':'delete'](k);if(t!==undefined&&t!==FILES[k].text)BACKUP[k]={t,c:CLASH.has(k)};else delete BACKUP[k];pview='edit';tellDirty();drawPane()}
// 고치는 중에는 글칸을 다시 그리지 않고 표시만 바꿈.
function paneState(){const q=paneOf(),k=q.on;if(!k||isWeb(k)||!$('pstat'))return;const d=dirty(k),e=canEdit(k),f=FILES[k]||{};
 $('pstat').innerHTML=(k in BACKUP&&e?'<button class="und" data-undo title="레토 것으로 바꾸기 전에 내가 쓴 글">내 글 되돌리기</button>':'')+(SAVING.has(k)?'<span role="status">저장하는 중</span>':d?'<em>저장 안 됨</em><button data-save title="저장 (⌘S)">저장</button>':savedAt===k?'<span role="status">저장했어요</span>':!e&&f.text!=null&&!isWeb(k)?'<span class="ro" title="이 대화의 작업 폴더 밖 파일이거나 첨부한 사본이라 읽기만 할 수 있어요">읽기만</span>':'');
 document.querySelectorAll('.ptab').forEach((t,i)=>{const on=dirty(q.tabs[i]),x=t.querySelector('.dirt');if(on&&!x)t.insertAdjacentHTML('afterbegin','<i class="dirt" title="저장 안 됨"></i>');else if(!on&&x)x.remove()});
 const b=$('pban'),c=CLASH.has(k)&&d;b.hidden=!c;b.innerHTML=c?`<b>${f.more?'레토가 이 파일을 한 번 더 바꿨어요.':'고치는 사이에 레토가 이 파일을 바꿨어요.'}</b> 내가 쓴 글은 아직 저장하지 않았고 그대로 있어요.<div><button data-cl="see">비교해 보기</button><button data-cl="mine">내 것으로 덮어쓰기</button><button data-cl="ai">레토 것으로 바꾸기</button></div>`:''}
// 두 글의 다른 줄(짧은 글용, 2000줄까지)
function compare(a,b){const A=a.split('\n'),B=b.split('\n');if(A.length*B.length>4e6)return B.map(x=>['new',x]);const n=A.length,m=B.length,L=Array.from({length:n+1},()=>new Uint16Array(m+1));for(let i=n-1;i>=0;i--)for(let j=m-1;j>=0;j--)L[i][j]=A[i]===B[j]?L[i+1][j+1]+1:Math.max(L[i+1][j],L[i][j+1]);const o=[];let i=0,j=0;while(i<n||j<m)if(i<n&&j<m&&A[i]===B[j]){o.push(['',A[i]]);i++;j++}else if(j<m&&(i>=n||L[i][j+1]>=L[i+1][j]))o.push(['new',B[j++]]);else o.push(['gone',A[i++]]);return o}
function editor(o,k){const w=document.createElement('div');w.className='ped';w.innerHTML='<i aria-hidden="true"></i><textarea spellcheck="false" wrap="off"></textarea>';const g=w.firstChild,x=w.lastChild;
 const fit=()=>{const n=x.value.split('\n').length;g.textContent=Array.from({length:n},(_,i)=>i+1).join('\n');x.style.height=n*21+40+'px'};x.setAttribute('aria-label',baseName(k)+' 고치기');x.value=BUF[k]??FILES[k].text;fit();o.append(w);
 x.oninput=()=>{BUF[k]=x.value;if(!dirty(k)){delete BUF[k];CLASH.delete(k)}savedAt=null;fit();paneState();tellDirty();if(FB.ta===x)fbKeep()};
 x.onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='Tab'&&!e.shiftKey&&!e.ctrlKey){e.preventDefault();x.setRangeText('  ',x.selectionStart,x.selectionEnd,'end');x.oninput()}else if(e.key==='Escape'){e.stopPropagation();$('pbody').focus()}};return x}
const tabsHtml=(q,k)=>`<div class="ptabs"><div class="ptl" role="tablist">${q.tabs.map((t,i)=>t==='retto:kakao'&&t===k?kkTab(i):`<div class="ptab${t===k?' on':''}"><button role="tab" aria-selected="${t===k}" data-tab="${i}" title="${esc(t)}">${esc(baseName(t))}</button>${t==='retto:kakao'?'':`<button class="pb" data-tx="${i}" aria-label="${esc(baseName(t))} 닫기">${PIC.x}</button>`}</div>`).join('')}</div>${k==='retto:kakao'?kkOut():''}<button class="pb" data-pmax aria-pressed="${PMAX}" aria-label="${PMAX?'나란히 보기로':'전체 보기'}" title="${PMAX?'나란히 보기로':'전체 보기'}"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${PMAX?'<path d="M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5"/>':'<path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/>'}</svg></button><button class="pb" data-pclose aria-label="문서와 웹 탭 모두 닫기" title="문서와 웹 탭 모두 닫기">${PIC.side}</button></div>`;
function bindSplit(){const g=$('psplit');g.onpointerdown=e=>{e.preventDefault();g.setPointerCapture(e.pointerId);g.onpointermove=v=>{if(paneOf().on==='retto:kakao'){kakaoWidth((innerWidth-RAIL-v.clientX)*.75-(paneOf().side?(SIDE_W||250)*.75:0));layoutPane();return}const side=document.querySelector('.side').getBoundingClientRect().width,avail=innerWidth-side-RAIL;split=Math.max(.3,Math.min(.75,(innerWidth-RAIL-v.clientX)/avail));SPLIT0=false;layoutPane()};g.onpointerup=()=>{g.onpointermove=null;saveLayout()}};
 g.onkeydown=e=>{const d={ArrowLeft:.03,ArrowRight:-.03}[e.key];if(d&&paneOf().on==='retto:kakao'){e.preventDefault();kakaoWidth(KKW+d*600);layoutPane();saveLayout();return}if(d){e.preventDefault();split=Math.max(.3,Math.min(.75,split+d));SPLIT0=false;layoutPane();saveLayout()}}}
function drawPane(){const q=paneOf(),k=q.on,p=$('pmain');if(FB.scope==='pane'){FB.hits=[];FB.at=-1;FB.ta=null}layoutPane();railState();tellSide(q);drawAside();drawLow();if(!k){p.innerHTML='';syncWeb();return}
 if(isTool(k)){p.innerHTML=tabsHtml(q,k)+'<div class="pbody" id="pbody"></div>';drawTool(k);syncWeb();return}
 if(OLD.delete(k))post('open',{p:k,q:true});
 const f=FILES[k]||{},ext=isWeb(k)?'':(f.ext||k.split('.').pop().toLowerCase()),ed=canEdit(k),two=(ext==='md'||ext==='html'||ext==='htm')&&f.text!=null,dif=f.diff;
 const vs=[...(two?[['view','미리보기'],['edit',ed?'고치기':'원본']]:f.text!=null&&dif?[['edit',ed?'고치기':'파일']]:[]),...(dif?[['diff','바뀐 점'],['stage','덩어리']]:[])];
 const mode=pview==='cmp'&&dirty(k)?'cmp':vs.some(x=>x[0]===pview)?pview:two?'view':'edit',txt=ed?BUF[k]??f.text:f.text,path=isWeb(k)?k:f.dir?f.dir+'/'+f.n:k;
 p.innerHTML=tabsHtml(q,k)+(isWeb(k)?webBar(k):`
 <div class="pbar"><span class="ppath" title="${esc(path)}">${esc(path)}</span><span class="pstat" id="pstat"></span>${vs.length?`<span class="pview" role="group" aria-label="보는 방법">${vs.map(([v,t])=>`<button data-pv="${v}" aria-pressed="${v===mode}">${t}</button>`).join('')}</span>`:''}${mode==='view'&&isPage(k)?pickBtn():''}<button class="pb" data-pway="web" aria-label="시스템 브라우저에서 열기" title="시스템 브라우저에서 열기">${PIC.web}</button>${isWeb(k)?'':`<button class="pb" data-hist aria-label="이 파일의 지난 커밋" title="이 파일의 지난 커밋"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3.500 12a8.500 8.500 0 1 0 2.500-6"/><path d="M3 4v4.500h4.500M12 7.500V12l3 2"/></svg></button><button class="pb" data-pway="dir" aria-label="Finder에서 열기" title="Finder에서 열기">${PIC.dir}</button>`}</div>`)+`<div class="whint" id="whint" role="status"></div><div class="npick" id="npick" hidden></div><div class="pban" id="pban" role="alert" hidden></div><div class="pbody" id="pbody" tabindex="0"></div>`;
 const o=$('pbody');
 if(isWeb(k)||(mode==='view'&&isPage(k)))webHole(o,k);
 else if(!FILES[k])o.innerHTML='<div class="pempty"><b>여는 중</b></div>';
 else if(mode==='cmp')o.innerHTML='<div class="pcode"><h4>빨간 줄은 내 글에만, 초록 줄은 레토 글에만 있어요</h4>'+compare(BUF[k]||'',f.text).map(([c,x])=>`<div class="${c}"><i>${c==='new'?'+':c?'-':''}</i><span>${esc(x)||' '}</span></div>`).join('')+'</div>';
 else if(mode==='diff')drawDiff(o,k,dif);
 else if(mode==='stage')drawStage(o,k);
 else if(f.img){const i=new Image();i.src=f.img;i.alt=f.n;o.append(i)}
 else if(f.big||f.bin)o.innerHTML=`<div class="pempty"><b>${f.big?'커서 여기서는 볼 수 없는 파일이에요':'여기서는 볼 수 없는 파일이에요'}</b>이 파일을 다루는 앱에서 열어 주세요.<br><button data-pway="app">기본 앱으로 열기</button></div>`;
 else if((ext==='html'||ext==='htm')&&mode==='view'){const i=document.createElement('iframe');i.setAttribute('sandbox','');i.title=f.n+' 미리보기';i.srcdoc=txt;o.append(i)}
 else if(ext==='md'&&mode==='view'){o.innerHTML='<div class="pmd bub">'+md(softWrap(txt))+'</div>';if(ed)o.firstChild.ondblclick=()=>{pview='edit';drawPane()}}
 else if(ed)editor(o,k);
 else o.innerHTML=codeLines(f.text);
 paneState();syncWeb();
 if(GOTO[k]&&f.text!=null){const n=GOTO[k];delete GOTO[k];requestAnimationFrame(()=>gotoLine(k,n))}}
\#(assistantWorkbenchJS)
\#(assistantExtrasJS)
\#(kakaoJS)
\#(kakaoLookJS)
\#(assistantRepoRailJS)
bindSplit();
/* 도구 탭. 상태는 작업 폴더마다(pk) 따로. 앱은 같은 열쇠(k)로 답함 */
const TERM={},GIT={},FIND={};let FILEL={k:null,items:[],at:0};
const termOf=k=>TERM[k]||(TERM[k]={cwd:'',tasks:[],draft:'',note:''});
const gitOf=k=>GIT[k]||(GIT[k]={repos:null,msg:{},note:null,skip:{}});
/* 변경 탭에서 커밋에서 뺀 파일(레포 root 마다 상대 경로). 기본은 모두 담음 */
const gSkip=(g,root)=>g.skip[root]||(g.skip[root]=new Set()),gPick=(g,r)=>r.files.filter(f=>!gSkip(g,r.root).has(f.r));
const findOf=k=>FIND[k]||(FIND[k]={q:'',items:null,more:false,busy:false});
/* ⌘F 찾기. 마지막으로 누른 곳이 옆 보기면 옆 보기(열린 파일, 터미널 출력)에서, 아니면 대화 글에서 찾음(대소문자 무시).
   고치는 중인 파일은 글 상자 안 위치를 골라 두고, 닫으면 그 자리로 커서를 옮김 */
let FB={hits:[],at:-1,scope:'chat',ta:null},ZONE='chat';
const zoneOf=t=>t&&t.closest?(t.closest('#plow')?'low':t.closest('#pside')?'side':t.closest('#pane')?'pane':t.closest('.main')?'chat':ZONE):ZONE;
document.addEventListener('focusin',e=>{ZONE=zoneOf(e.target)},true);
document.addEventListener('mousedown',e=>{ZONE=zoneOf(e.target)},true);
function fbRoot(){return FB.scope==='pane'?$('pbody'):FB.scope==='side'?$('sbody'):FB.scope==='low'?$('lbody'):log}
function fbClear(){if(FB.term){FB.term.search.clearDecorations();FB.term=null}document.querySelectorAll('mark.fhl').forEach(m=>{const p=m.parentNode;m.replaceWith(document.createTextNode(m.textContent));if(p)p.normalize()});FB.hits=[];FB.at=-1;FB.ta=null}
function fbMark(q){fbClear();const root=fbRoot();if(!q||!root)return;if(FB.scope==='low'){FB.term=SH[pk()]||null;return}const lq=q.toLowerCase(),ta=FB.scope==='pane'&&root.querySelector('.ped textarea');
 if(ta){FB.ta=ta;const v=ta.value.toLowerCase();let i=v.indexOf(lq);while(i>=0&&FB.hits.length<2000){FB.hits.push(i);i=v.indexOf(lq,i+lq.length)}return}
 const w=document.createTreeWalker(root,NodeFilter.SHOW_TEXT,{acceptNode:n=>n.parentElement.closest('script,style,.fbar,svg,.pcode i')?NodeFilter.FILTER_REJECT:NodeFilter.FILTER_ACCEPT}),nodes=[];while(w.nextNode())nodes.push(w.currentNode);
 for(const n of nodes){if(FB.hits.length>=500)break;let t=n.nodeValue,i=t.toLowerCase().indexOf(lq);if(i<0)continue;const frag=document.createDocumentFragment();let last=0;while(i>=0&&FB.hits.length<500){frag.append(t.slice(last,i));const m=document.createElement('mark');m.className='fhl';m.textContent=t.slice(i,i+q.length);frag.append(m);FB.hits.push(m);last=i+q.length;i=t.toLowerCase().indexOf(lq,last)}frag.append(t.slice(last));n.replaceWith(frag)}}
function fbGo(d){if(FB.term){const q=$('fbq').value,o={decorations:{matchBackground:'#F6E3A1',matchOverviewRuler:'#E0B84A',activeMatchBackground:'#F0B95A',activeMatchColorOverviewRuler:'#C4523F'}};d<0?FB.term.search.findPrevious(q,o):FB.term.search.findNext(q,o);return}
 const n=FB.hits.length;$('fbn').textContent=n?'':'없어요';if(!n)return;
 if(FB.ta){FB.at=(FB.at+d+n)%n;const x=FB.ta,off=FB.hits[FB.at],len=$('fbq').value.length,line=x.value.slice(0,off).split('\n').length,o=$('pbody');x.setSelectionRange(off,off+len);if(o)o.scrollTop=Math.max(0,(line-1)*21-o.clientHeight/3);$('fbn').textContent=`${FB.at+1}/${n}, ${line}줄`;return}
 if(FB.at>=0)FB.hits[FB.at].classList.remove('cur');FB.at=(FB.at+d+n)%n;const m=FB.hits[FB.at];m.classList.add('cur');const det=m.closest('details');if(det&&!det.open)det.open=true;m.scrollIntoView({block:'center'});$('fbn').textContent=`${FB.at+1}/${n}`}
/* 옆 보기가 다시 그려진 뒤(터미널 출력 등) 같은 말로 다시 표시. 자리는 옮기지 않음 */
function fbKeep(){if(FB.scope==='chat'||!$('fbq')||FB.term)return;const at=FB.at;fbMark($('fbq').value);const n=FB.hits.length;if(!n){$('fbn').textContent='없어요';return}FB.at=Math.min(Math.max(at,0),n-1);if(FB.ta){$('fbn').textContent=`${FB.at+1}/${n}`;return}FB.hits[FB.at].classList.add('cur');$('fbn').textContent=`${FB.at+1}/${n}`}
function findBar(open,scope){let b=$('fbar');if(!open){const ta=FB.ta,at=FB.at;if(b)b.remove();fbClear();if(ta&&at>=0&&document.contains(ta))ta.focus();return}
 const sc=scope||($('pane').hidden?'chat':ZONE==='low'&&$('lbody')?'low':ZONE==='side'&&$('sbody')?'side':ZONE==='pane'&&paneOf().on&&$('pbody')?'pane':'chat');if(b&&FB.scope!==sc){b.remove();fbClear();b=null}FB.scope=sc;
 if(!b){const word=sc==='low'?'터미널 출력에서 찾기':sc==='side'?'이 목록에서 찾기':sc==='pane'?(chatOf(paneOf().on)?'옆 대화에서 찾기':'이 파일 안에서 찾기'):'대화 안에서 찾기';b=document.createElement('form');b.id='fbar';b.className='fbar';b.innerHTML=`<input id="fbq" autocomplete="off" spellcheck="false" aria-label="${word}" placeholder="${word}"><span id="fbn" aria-live="polite"></span><button type="button" data-fb="-1" aria-label="이전 찾은 곳">위</button><button type="button" data-fb="1" aria-label="다음 찾은 곳">아래</button><button type="button" data-fb="x" aria-label="찾기 닫기">닫기</button>`;if(sc!=='chat'){b.classList.add('inpane');fbRoot().before(b)}else document.querySelector('.main').append(b);
 b.onsubmit=e=>{e.preventDefault();fbGo(1)};$('fbq').onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='Enter'&&e.shiftKey){e.preventDefault();fbGo(-1)}else if(e.key==='Escape'){e.preventDefault();e.stopPropagation();findBar(false)}};$('fbq').oninput=()=>{fbMark($('fbq').value);fbGo(1)};
 b.onclick=e=>{const x=e.target.closest('[data-fb]');if(!x)return;if(x.dataset.fb==='x')findBar(false);else fbGo(+x.dataset.fb)}}
 $('fbq').focus();$('fbq').select()}
function tool(name,click){if(name==='quick'){pal(true,'file');return}if(name==='pick'){const k=paneOf().on;if(k&&$('whole'))post('webPick',{on:true});else askDlg('찍을 웹 화면이 없어요','웹 주소나 html 파일을 옆 보기로 연 다음 다시 눌러 주세요. ⌘K 에 localhost:3000 같은 주소를 쓰면 열려요.',[['확인','go']]);return}
 const k='retto:'+name,q=paneOf(),ar=areaOf(k),open=ar==='low'?q.low:ar==='side'?q.side===k:q.on===k;
 if(open&&!$('pane').hidden){if(ar==='side'&&$('pside').hidden){q.front='side';drawPane();return}
  // 카톡처럼 가운데에 뜨는 것도 단추를 다시 누르면 닫음.
  if(ar==='main'&&click){closeTab(k);if(!someOpen(q))post('focusInput');return}
  // 단추를 다시 누르거나, 거기 있을 때 같은 단축키를 누르면 접음.
  if(ar!=='main'&&(click||ZONE===ar)){closeArea(ar);if(!someOpen(q)||!click)post('focusInput');return}
  const i=name==='find'?$('fqi'):name==='term'?(SH[pk()]||{}).term:ar==='side'?$('sbody').querySelector('button,input,textarea'):null;if(i)i.focus();ZONE=ar==='main'?'pane':ar;return}openSide(k);if(ar!=='main')ZONE=ar}
function toolOpened(k){if(k==='retto:term')post('termInfo');else if(k==='retto:git'){post('git');prAsk()}else if(k==='retto:files'){needFiles(pk(),true);if(!gitOf(pk()).repos)post('git')}else if(k==='retto:kakao')kkOpened();else if(k==='retto:sched')SCHED=null;else if(k.startsWith('retto:hist:'))delete HIST[k.slice(11)]}
const shortPath=p=>{const s=String(p||'').split('/').filter(Boolean);return s.length>2?s.slice(-2).join('/'):p};
function drawTool(k){const o=areaOf(k)==='low'?$('lbody'):areaOf(k)==='side'?$('sbody'):$('pbody'),c=pk();o.className='pbody tool';
 if(k==='retto:term'){o.innerHTML='<div id="thead"></div><div class="tterm" id="tterm"></div>';termHead(c);showShell(c)}
 else if(k==='retto:git')drawGit(c);else if(k==='retto:files')drawFiles(c);
 else if(k==='retto:split')drawSplit(c);else if(chatOf(k))drawSide(chatOf(k))
 else if(k==='retto:find')drawFind(c);else if(k==='retto:sched')drawSched();else if(k==='retto:kakao')drawKakao();else if(k.startsWith('retto:hist:'))drawHist(k)}
/* 터미널: 작업 폴더마다 xterm 하나(SH). 탭을 옮겨도 화면 글이 남게 요소를 떼었다 다시 붙임. 셸은 앱이 돌림 */
const SH={};let termLib=0;
const TCOL={background:'#FBF6E9',foreground:'#3F2E1F',cursor:'#5F8A3A',cursorAccent:'#FBF6E9',selectionBackground:'#CFE3B8',black:'#3F2E1F',red:'#B23A2A',green:'#3F6B22',yellow:'#8A5F0C',blue:'#2F5F94',magenta:'#8A4684',cyan:'#1F706B',white:'#8A7A66',brightBlack:'#75604B',brightRed:'#C4523F',brightGreen:'#4F7F2E',brightYellow:'#9A6A12',brightBlue:'#3B72AD',brightMagenta:'#9C5695',brightCyan:'#2A807A',brightWhite:'#5A4532'};
function termHead(c){const h=$('thead');if(!h||pk()!==c)return;const t=termOf(c);if(!t.asked){t.asked=true;post('termInfo')}
 h.innerHTML=`<div class="tbar"><span class="grow" title="${esc(t.cwd)}">${esc(shortPath(t.cwd)||'터미널')}</span><button data-tt="clear">지우기</button><button data-tt="app">터미널 앱</button></div>${t.tasks&&t.tasks.length?`<div class="tchips" role="group" aria-label="자주 쓰는 명령. 누르면 터미널에 넣어요">${t.tasks.map((x,i)=>`<button type="button" data-tk="${i}" title="${esc(x.c)}">${esc(x.l)}</button>`).join('')}</div>`:''}${portRow(t)}${probRow(t)}${t.note?`<div class="tnote" role="status">${esc(t.note)}</div>`:''}`}
function termNote(c,text){const t=termOf(c);t.note=text;termHead(c);clearTimeout(t.noteT);t.noteT=setTimeout(()=>{t.note='';termHead(c)},4000)}
function newShell(c){const s={k:c,live:false,el:document.createElement('div')};s.el.style.height='100%';
 s.term=new Terminal({allowProposedApi:true,fontFamily:'ui-monospace,SFMono-Regular,Menlo,"Apple SD Gothic Neo",monospace',fontSize:16,lineHeight:1.2,cursorBlink:true,scrollback:10000,minimumContrastRatio:4.5,macOptionClickForcesSelection:true,theme:TCOL,linkHandler:{activate:(e,u)=>openTermLink(u,e)}});
 s.fit=new FitAddon.FitAddon();s.search=new SearchAddon.SearchAddon();s.term.loadAddon(s.fit);s.term.loadAddon(s.search);s.term.loadAddon(new WebLinksAddon.WebLinksAddon((e,u)=>openTermLink(u,e)));
 s.search.onDidChangeResults(d=>{if(FB.term===s&&$('fbn'))$('fbn').textContent=d.resultCount?(d.resultIndex<0?'':(d.resultIndex+1)+'/')+d.resultCount:'없어요'});
 // ⌘ 가 붙은 키는 앱 메뉴 단축키라 셸로 보내지 않음.
 s.term.attachCustomKeyEventHandler(e=>!e.metaKey);
 s.term.onData(d=>{if(s.live){post('termIn',{k:s.k,d});if(d.includes('\r')){probMark(s);askInfo(s)}}else if(d==='\r'){s.term.reset();startShell(s)}});
 s.term.onResize(z=>{if(s.live)post('termSize',{k:s.k,c:z.cols,r:z.rows})});
 return s}
/* cd 한 뒤 위 폴더 이름과 명령 단추를 맞춤 */
function askInfo(s){clearTimeout(s.infoT);s.infoT=setTimeout(()=>{if(pk()===s.k)post('termInfo')},500);clearTimeout(s.portT);s.portT=setTimeout(()=>{if(pk()===s.k)post('ports')},3000)}
function openTermLink(u,e){if(!/^https?:\/\//i.test(u))return;/^https?:\/\/(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\])/i.test(u)&&!(e&&e.metaKey)?openSide(u.replace('0.0.0.0','localhost')):post('link',{url:u})}
function startShell(s){s.live=true;s.asked=s.k;s.ended=false;s.told=false;post('termOpen',{k:s.k,c:s.term.cols,r:s.term.rows})}
let termSee=null;
function showShell(c){const box=$('tterm');if(!box)return;
 if(!window.Terminal){if(termLib!==1){termLib=1;post('termLib')}return}
 const s=SH[c]||(SH[c]=newShell(c));box.append(s.el);if(!s.open){s.open=true;s.term.open(s.el)}
 const fit=()=>{if(document.contains(s.el)&&s.el.clientWidth>40&&s.el.clientHeight>20)s.fit.fit()};fit();
 if(termSee)termSee.disconnect();termSee=new ResizeObserver(()=>requestAnimationFrame(fit));termSee.observe(box);
 if(!s.live&&!s.ended)startShell(s);typeDraft(s);setTimeout(()=>{if(document.contains(s.el))s.term.focus()},0)}
function termReady(ok){termLib=ok===false?2:3;if(ok===false){termNote(pk(),'터미널 화면을 불러오지 못했어요. "터미널 앱"으로 열어 주세요.');return}if(paneOf().low&&!$('pane').hidden)showShell(pk())}
/* 명령 단추와 "push 명령 넣기": 셸이 첫 글(프롬프트)을 낸 뒤에 넣음. 실행은 직접 Enter */
function typeDraft(s){const t=termOf(s.k);if(!t.draft||!s.live||!s.told)return;const d=t.draft;t.draft='';post('termType',{k:s.k,d})}
/* 여는 사이 대화가 바뀌어 앱이 버린 요청. 그 대화가 보이면 곧 다시 열고, 아니면 다음에 볼 때 엶 */
function termRefused(d){Object.values(SH).forEach(s=>{if(s.asked!==d.k||!s.live)return;s.live=false;s.asked='';setTimeout(()=>{if(!s.live&&pk()===s.k&&paneOf().low&&!$('pane').hidden)showShell(s.k)},150)})}
function termBusy(d){termNote(d.k,'지금 도는 명령이 끝난 다음에 넣을 수 있어요.')}
function termOut(d){const s=SH[d.k],n=Math.floor(d.b.length*3/4);if(!s){post('termDrew',{k:d.k,n});return}
 s.asked=''; const b=Uint8Array.from(atob(d.b),x=>x.charCodeAt(0));s.term.write(b,()=>post('termDrew',{k:s.k,n:b.length}));clearTimeout(s.probT);s.probT=setTimeout(()=>probScan(s),1200);
 if(!s.told){clearTimeout(s.tellT);s.tellT=setTimeout(()=>{s.told=true;typeDraft(s)},300)}}
function termEnd(d){const s=SH[d.k];if(!s)return;s.live=false;s.ended=true;s.term.write(d.code<0?'\r\n터미널을 열지 못했어요. Enter 를 누르면 다시 해요.\r\n':`\r\n(끝났어요${d.code?', 코드 '+d.code:''}. Enter 를 누르면 새로 열어요)\r\n`)}
function termGone(d){const s=SH[d.k];if(s){s.term.dispose();s.el.remove();delete SH[d.k]}delete TERM[d.k];if(pk()===d.k&&paneOf().low&&!$('pane').hidden)drawTool('retto:term')}
function toolRekey(d){if(d.from!==d.to)[TERM,SH,GIT,FIND,PANES,FOLDED].forEach(m=>{if(m[d.from]&&!m[d.to]){m[d.to]=m[d.from];delete m[d.from]}});if(NOTES.new&&!NOTES[d.id]){NOTES[d.id]=NOTES.new;delete NOTES.new}['pside','plow'].forEach(i=>{const x=$(i).dataset;if(x.k)x.k=x.k.replace(d.from,d.to)});if((NOTES[d.id]||[]).length)post('notes',{k:d.id,v:NOTES[d.id]});CLOSED.forEach(x=>{if(x.c===d.from)x.c=d.to});if(SH[d.to])SH[d.to].k=d.to}
function termInfo(d){const t=termOf(d.k);t.cwd=d.cwd;t.tasks=d.tasks||[];termHead(d.k)}
const GS=s=>s==='??'?['새','s-new']:/D/.test(s)?['지움','s-del']:/R/.test(s)?['이름','']:/A/.test(s)?['추가','s-new']:['고침',''];
function drawGit(c){const o=$('sbody'),g=gitOf(c);if(!g.repos&&!g.asked){g.asked=true;post('git')}
 const head=`<div class="tbar"><span class="grow">이 대화 작업 폴더의 바뀐 파일과 커밋</span><button data-gt="refresh">새로고침</button></div>`+(g.note?`<div class="tnote${g.note.ok?'':' bad'}">${esc(g.note.t)}</div>`:'');
 if(!g.repos){o.innerHTML=head+'<div class="pempty"><b>불러오는 중</b></div>';return}
 if(!g.repos.length){o.innerHTML=head+'<div class="pempty"><b>이 대화에는 작업 폴더가 없어요</b>레토가 레포를 고치기 시작하면 바뀐 파일이 여기에 보여요. 터미널 탭에서 직접 명령을 실행할 수도 있어요.</div>';return}
 o.innerHTML=head+'<div class="tscroll">'+g.repos.map((r,ri)=>r.err?`<section class="grepo"><header><b>${esc(r.name)}</b></header><div class="tnote bad">${esc(r.err)}</div></section>`:`<section class="grepo"><header><b>${esc(r.name)}</b><small title="${esc(r.root)}">${esc(r.br)}${r.base?` (기본 ${esc(r.base)})`:''}</small></header>`+
  (r.files.length?r.files.map((f,fi)=>{const [lab,cls]=GS(f.s),gone=/D/.test(f.s);return `<div class="gfile" data-st="${cls}"><input type="checkbox" class="gk" data-gk="${ri}:${fi}" aria-label="${esc(f.r)} 커밋에 담기"${gSkip(g,r.root).has(f.r)?'':' checked'}><span class="gs ${cls}">${lab}</span><button class="gn" data-gf="${ri}:${fi}"${gone?' disabled':''} title="${esc(f.r)}">${esc(f.r)}</button>${f.a?`<em>+${f.a}</em>`:''}${f.d?`<i>-${f.d}</i>`:''}<button class="gu" data-gu="${ri}:${fi}">되돌리기</button></div>`}).join(''):'<p class="gnone">커밋 안 된 변경이 없어요</p>')+
  `<div class="gcm"><textarea data-gm="${ri}" aria-label="${esc(r.name)} 커밋 메시지" placeholder="커밋 메시지">${esc(g.msg[r.root]||'')}</textarea>${(()=>{const n=gPick(g,r).length;return `<button data-gc="${ri}"${n?'':' disabled'}>${n===r.files.length?'모두 커밋':`고른 ${n}개 커밋`}</button>`+(r.files.some(f=>f.s[0]!==' '&&f.s[0]!=='?')?`<button data-gcs="${ri}" title="덩어리 단위로 담은 것만 커밋">담은 것만 커밋</button>`:'')})()}</div>`+
  (r.commits.length?`<h4>기본 브랜치보다 앞선 커밋 ${r.commits.length}개</h4>`+r.commits.map(x=>`<div class="gci"><code>${esc(x.h)}</code><span title="${esc(x.t)}">${esc(x.t)}</span><small>${esc(x.w)}</small></div>`).join('')+`<button class="gpush" data-gp="${ri}">push 명령을 터미널에 넣기</button>`:'')+`<div class="prb" data-root="${esc(r.root)}">${prHtml(PRS[r.root])}</div>`+'</section>').join('')+'</div>';
 o.querySelectorAll('[data-gm]').forEach(x=>{x.oninput=()=>{g.msg[g.repos[+x.dataset.gm].root]=x.value};x.onkeydown=e=>{if(e.metaKey&&e.key==='Enter'){e.preventDefault();o.querySelector(`[data-gc="${x.dataset.gm}"]`).click()}}})}
function gitInfo(d){setTimeout(railState);const g=gitOf(d.k),first=!g.repos;g.repos=d.repos;g.asked=false;if(first||g.pr){g.pr=false;setTimeout(prAsk)}if(pk()===d.k&&paneOf().side==='retto:git'){drawGit(d.k);fbKeep()}if(pk()===d.k&&paneOf().side==='retto:files'&&!$('pane').hidden){const sc=$('sbody').querySelector('.ftree'),top=sc?sc.scrollTop:0;drawFiles(d.k);const s2=$('sbody').querySelector('.ftree');if(s2)s2.scrollTop=top;fbKeep()}}
function gitDone(d){const g=gitOf(d.k);g.note={ok:d.ok,t:(d.ok?'커밋했어요\n':'커밋하지 못했어요\n')+d.t};if(d.ok)g.repos&&g.repos.forEach(r=>{delete g.msg[r.root]});if(pk()===d.k&&paneOf().side==='retto:git'){drawGit(d.k);fbKeep()}}
function hl(t,q){if(!q)return esc(t);const i=t.toLowerCase().indexOf(q.toLowerCase());return i<0?esc(t):esc(t.slice(0,i))+'<mark>'+esc(t.slice(i,i+q.length))+'</mark>'+esc(t.slice(i+q.length))}
function drawFind(c){const o=$('sbody'),f=findOf(c);
 let body;if(f.busy)body='<div class="pempty"><b>찾는 중</b></div>';else if(!f.items)body='<div class="pempty"><b>파일 안 글 찾기</b>이 대화 작업 폴더에서 찾아요. 작업 폴더가 없으면 내 레포 전체에서 찾아요.</div>';else if(!f.items.length)body='<div class="pempty"><b>맞는 곳이 없어요</b></div>';
 else{const by={};f.items.forEach((x,i)=>{(by[x.r]=by[x.r]||[]).push(i)});body='<div class="tscroll">'+(f.more?'<p class="gnone" style="margin:8px 16px">결과가 많아 앞 300개만 보여요</p>':'')+Object.keys(by).map(r=>`<div class="fgrp"><h5 title="${esc(r)}">${esc(r)}</h5>${by[r].map(i=>{const x=f.items[i];return `<button class="fhit" data-fi="${i}"><i>${x.n}</i><span>${hl(x.t,f.q)}</span></button>`}).join('')}</div>`).join('')+'</div>'}
 o.innerHTML=`<form class="fq" id="fq"><input id="fqi" autocomplete="off" spellcheck="false" aria-label="찾을 글" placeholder="찾을 글을 쓰고 Enter" value="${esc(f.q)}"></form>${replRow(f)}${f.note?`<div class="tnote fnote" role="status">${esc(f.note)}</div>`:''}<button class="fquick" data-quick>파일 이름으로 찾기<kbd>⌘P</kbd></button>`+body;replWire(f);
 $('fq').onsubmit=e=>{e.preventDefault();const q=$('fqi').value;if(!q.trim())return;f.q=q;f.busy=true;f.note='';post('grep',{q});drawFind(c);setTimeout(()=>{const i=$('fqi');if(i){i.focus();i.setSelectionRange(i.value.length,i.value.length)}},0)};
 setTimeout(()=>{const i=$('fqi');if(i&&!f.items)i.focus()},0)}
function found(d){const f=findOf(d.k);if(d.q!==f.q)return;f.busy=false;f.items=d.items;f.more=d.more;if(pk()===d.k&&paneOf().side==='retto:find')drawFind(d.k)}
function fileList(d){FILEL={k:d.k,items:d.items,at:Date.now()};if(!$('pal').hidden&&PM==='file')drawPal();if(pk()===d.k&&paneOf().side==='retto:files'&&!$('pane').hidden){drawFiles(d.k);fbKeep()}}
/* 파일 탭: 이 대화 작업 폴더(없으면 내 레포)의 파일을 폴더째 접고 펴서 봄. 바뀐 파일은 색으로 표시 */
const FTREE={};
function filesOf(c){return FTREE[c]||(FTREE[c]={open:new Set()})}
function needFiles(c,force){if(force||FILEL.k!==c||(FILEL.items&&Date.now()-FILEL.at>30000)){FILEL={k:c,items:null,at:Date.now()};post('files')}}
function fileTree(){if(FILEL.tree)return FILEL.tree;const T=new Map(),dir=p=>T.get(p)||(T.set(p,{d:new Set(),f:[]}),T.get(p));dir('');
 for(const [abs,label] of FILEL.items||[]){const parts=label.split('/');let at='';for(let i=0;i<parts.length-1;i++){const next=at?at+'/'+parts[i]:parts[i];dir(at).d.add(next);dir(next);at=next}dir(at).f.push([parts[parts.length-1],abs])}
 FILEL.tree=T;return T}
function drawFiles(c){const o=$('sbody'),F=filesOf(c);if(!FILEL.items||FILEL.k!==c)needFiles(c);
 const head=`<div class="tbar"><span class="grow">이 대화 작업 폴더의 파일. 없으면 내 레포</span><button data-fx="fold">모두 접기</button><button data-fx="refresh">새로고침</button></div>`;
 if(FILEL.k!==c||!FILEL.items){o.innerHTML=head+'<div class="pempty"><b>불러오는 중</b></div>';return}
 if(!FILEL.items.length){o.innerHTML=head+'<div class="pempty"><b>보여 줄 파일이 없어요</b>설정에서 개인 레포를 찾거나 대화에서 레포를 정해 주세요.</div>';return}
 const T=fileTree(),chg=new Map();(gitOf(c).repos||[]).forEach(r=>r.files.forEach(f=>chg.set(f.p,GS(f.s)[1]||'s-mod')));
 if(!F.seeded){F.seeded=true;const top=[...T.get('').d];if(top.length===1)F.open.add(top[0])}
 const rows=[];let n=0;const sortN=(a,b)=>a.localeCompare(b,'ko',{numeric:true});
 (function walk(p,depth){const node=T.get(p);if(!node)return;
  for(const d of [...node.d].sort(sortN)){if(n++>4000)return;const on=F.open.has(d),name=d.split('/').pop();rows.push(`<button class="ft dir${on?' on':''}" data-fd="${esc(d)}" style="padding-left:${10+depth*14}px" aria-expanded="${on}"><i>${on?'▾':'▸'}</i>${esc(name)}</button>`);if(on)walk(d,depth+1)}
  for(const [name,abs] of node.f.slice().sort((a,b)=>sortN(a[0],b[0]))){if(n++>4000)return;const k=chg.get(abs);rows.push(`<button class="ft${k?' '+k:''}" data-fo="${esc(abs)}" style="padding-left:${24+depth*14}px" title="${esc(abs)}">${esc(name)}</button>`)}})('',0);
 o.innerHTML=head+`<div class="tscroll ftree" role="tree" aria-label="파일">${rows.join('')}${n>4000?'<p class="gnone">너무 많아 일부만 보여요. 폴더를 접거나 ⌘P 로 찾아 주세요</p>':''}</div>`}
$('pane').addEventListener('click',e=>{const t=e.target,c=pk();
 const tk=t.closest('[data-tk]');if(tk){const T=termOf(c),x=(T.tasks||[])[+tk.dataset.tk],s=SH[c];if(x&&s){T.draft=x.c;typeDraft(s);s.term.focus()}return}
 const tt=t.closest('[data-tt]');if(tt){const w=tt.dataset.tt;if(w==='clear'){if(SH[c]){SH[c].term.clear();probMark(SH[c]);SH[c].term.focus()}const T=termOf(c);T.probs=[];T.probSig='';termHead(c)}else if(w==='app')post('cmd',{c:'openTerminalApp'});return}
 const fd=t.closest('[data-fd]');if(fd){const F=filesOf(c),d=fd.dataset.fd,sc=$('sbody').querySelector('.ftree'),top=sc?sc.scrollTop:0;F.open.has(d)?F.open.delete(d):F.open.add(d);drawFiles(c);const s2=$('sbody').querySelector('.ftree');if(s2)s2.scrollTop=top;const b=[...$('sbody').querySelectorAll('[data-fd]')].find(x=>x.dataset.fd===d);if(b)b.focus();return}
 const fo=t.closest('[data-fo]');if(fo){openSide(fo.dataset.fo);return}
 const fx=t.closest('[data-fx]');if(fx){if(fx.dataset.fx==='fold')filesOf(c).open.clear();else{needFiles(c,true);post('git')}drawFiles(c);return}
 const gt=t.closest('[data-gt]');if(gt){gitOf(c).note=null;post('git');(gitOf(c).repos||[]).forEach(r=>{if(!r.err)post('pr',{root:r.root,force:true})});return}
 const gf=t.closest('[data-gf]');if(gf){const [ri,fi]=gf.dataset.gf.split(':').map(Number),f=gitOf(c).repos[ri].files[fi];openSide(f.p);pview='diff';drawPane();return}
 const gu=t.closest('[data-gu]');if(gu){const [ri,fi]=gu.dataset.gu.split(':').map(Number),r=gitOf(c).repos[ri],f=r.files[fi];post('gitDiscard',{root:r.root,r:f.r,o:f.o||''});return}
 const gk=t.closest('[data-gk]');if(gk){const [ri,fi]=gk.dataset.gk.split(':').map(Number),g=gitOf(c),r=g.repos[ri],set=gSkip(g,r.root);gk.checked?set.delete(r.files[fi].r):set.add(r.files[fi].r);drawGit(c);const b=$('sbody').querySelector(`[data-gk="${gk.dataset.gk}"]`);if(b)b.focus();return}
 const gc=t.closest('[data-gc]');if(gc){const g=gitOf(c),r=g.repos[+gc.dataset.gc],m=(g.msg[r.root]||'').trim();if(!m){const x=$('sbody').querySelector(`[data-gm="${gc.dataset.gc}"]`);if(x){x.focus();x.placeholder='커밋 메시지를 먼저 써 주세요'}return}const pick=gPick(g,r);if(!pick.length)return;g.note={ok:true,t:'커밋하는 중이에요'};post('gitCommit',pick.length===r.files.length?{root:r.root,msg:m}:{root:r.root,msg:m,paths:pick.flatMap(f=>f.o?[f.r,f.o]:[f.r])});drawGit(c);return}
 const gcs=t.closest('[data-gcs]');if(gcs){const g=gitOf(c),r=g.repos[+gcs.dataset.gcs],m=(g.msg[r.root]||'').trim();if(!m){const x=$('sbody').querySelector(`[data-gm="${gcs.dataset.gcs}"]`);if(x){x.focus();x.placeholder='커밋 메시지를 먼저 써 주세요'}return}g.note={ok:true,t:'커밋하는 중이에요'};post('gitCommitStaged',{root:r.root,msg:m});drawGit(c);return}
 const gp=t.closest('[data-gp]');if(gp){const r=gitOf(c).repos[+gp.dataset.gp],T=termOf(c);T.draft=`git -C '${r.root.replace(/'/g,"'\\''")}' push -u origin '${r.br.replace(/'/g,"'\\''")}'`;openSide('retto:term');return}
 const fh=t.closest('[data-fi]');if(fh){const x=findOf(c).items[+fh.dataset.fi];if(x)openAt(x.p,x.n)}});
$('rail').addEventListener('click',e=>{const b=e.target.closest('[data-tool]');if(b)tool(b.dataset.tool,true)});
document.addEventListener('keydown',e=>{if(!e.metaKey||e.altKey||e.ctrlKey||!$('dlg').hidden)return;const k=e.key.toLowerCase();if(!e.shiftKey&&k==='p'){e.preventDefault();tool('quick')}else if(e.shiftKey&&k==='f'){e.preventDefault();tool('find')}else if(e.shiftKey&&k==='g'){e.preventDefault();tool('git')}else if(e.shiftKey&&k==='o'){e.preventDefault();pal(true,'sym')}});
// ⌘S 저장
document.addEventListener('keydown',e=>{if(e.metaKey&&!e.shiftKey&&e.key.toLowerCase()==='s'&&!$('pane').hidden&&$('dlg').hidden){const k=paneOf().on;if(k&&canEdit(k)){e.preventDefault();save(k,false)}}});
$('pane').addEventListener('click',async e=>{const t=e.target,q=paneOf();const tab=t.closest('[data-tab]');if(tab){q.front='main';q.on=q.tabs[+tab.dataset.tab];pview='view';if(isTool(q.on))toolOpened(q.on);drawPane();return}
 const x=t.closest('[data-tx]');if(x){const k=q.tabs[+x.dataset.tx],c=pk();if(await askClose(k))closeTab(k,q,c);return}
 if(t.closest('[data-pmax]')){PMAX=!PMAX;drawPane();return}
 if(t.closest('[data-pclose]')){const c=pk();for(const k of [...q.tabs]){if(!await askClose(k))return}shutTabs(q,c);drawPane();return}
 if(t.closest('[data-save]')){save(q.on,false);return}if(t.closest('[data-undo]')){undoMine(q.on);return}
 const cl=t.closest('[data-cl]');if(cl){const k=q.on,w=cl.dataset.cl;if(w==='see'){pview='cmp';drawPane()}else if(w==='mine'){const ok=await askDlg('레토가 바꾼 내용을 덮어쓸까요?','고치는 사이에 레토가 이 파일을 바꿨어요. 저장하면 레토가 바꾼 내용은 사라져요.',[['내 것으로 덮어쓰기','lose'],['취소','']],true);if(ok===0)save(k,true)}else if(w==='ai'){BACKUP[k]={t:BUF[k],c:true};delete BUF[k];CLASH.delete(k);pview='edit';tellDirty();drawPane()}return}
 if(t.closest('[data-hist]')&&q.on&&!isWeb(q.on)&&!isTool(q.on)){openSide('retto:hist:'+q.on);return}
 const v=t.closest('[data-pv]');if(v){pview=v.dataset.pv;drawPane();return}const w=t.closest('[data-pway]');if(w&&q.on){if(isWeb(q.on))post('link',{url:q.on});else post('way',{p:q.on,w:w.dataset.pway})}});
window.addEventListener('resize',()=>{if(someOpen(paneOf())){const was=ONE;layoutPane();if(was!==ONE)drawPane();else{const o=$('pbody');if(o)o.style.setProperty('--nw',o.clientWidth+'px')}}});
/* 아이콘 단추 이름표. 웹 화면에서는 title 말풍선이 잘 안 떠서, 올려 두면 레토 모양 이름표를 띄움.
   글자가 보이는 단추는 건너뜀. title 은 떠 있는 동안 data-tip 으로 옮겨 기본 말풍선과 겹치지 않게 함 */
const tipEl=document.createElement('div');tipEl.className='tip';tipEl.setAttribute('role','tooltip');tipEl.hidden=true;document.body.append(tipEl);
let tipFor=null,tipTimer=0;
function tipText(b){return b.title||b.dataset.tip||b.getAttribute('aria-label')||''}
function tipHide(){clearTimeout(tipTimer);tipTimer=0;tipEl.hidden=true;if(tipFor&&tipFor.dataset.tip&&!tipFor.title)tipFor.title=tipFor.dataset.tip;tipFor=null}
document.addEventListener('mouseover',e=>{const b=e.target.closest&&e.target.closest('button,[role=button],a.ico,[data-tip],[title]');if(b===tipFor)return;tipHide();if(!b||b.closest('.tip')||b.matches('#rrl [data-r]'))return;
 const shown=[...b.childNodes].some(n=>n.nodeType===3&&n.textContent.trim())||[...b.children].some(c=>c.tagName!=='svg'&&c.tagName!=='I'&&!c.classList.contains('stx')&&c.textContent.trim()&&getComputedStyle(c).visibility!=='hidden'&&getComputedStyle(c).display!=='none');
 const t=tipText(b);if(!t||(shown&&!b.matches('[data-tip],[title]')))return;if(shown&&t===b.textContent.trim())return;
 if(b.title){b.dataset.tip=b.title;b.removeAttribute('title')}tipFor=b;tipTimer=setTimeout(()=>{if(tipFor!==b||!document.contains(b))return;tipEl.textContent=t;tipEl.hidden=false;const r=b.getBoundingClientRect(),w=tipEl.offsetWidth,h=tipEl.offsetHeight;let x=Math.max(6,Math.min(innerWidth-w-6,r.left+r.width/2-w/2)),y=r.bottom+8,wh=$('whole')?$('whole').getBoundingClientRect():null;if(y+h>innerHeight-6||(wh&&webTold!=='-'&&y+h>wh.top&&y<wh.bottom&&x+w>wh.left&&x<wh.right))y=r.top-h-8;tipEl.style.left=x+'px';tipEl.style.top=y+'px'},450)},true);
document.addEventListener('mouseout',e=>{if(tipFor&&(!e.relatedTarget||!tipFor.contains(e.relatedTarget)))tipHide()},true);
['mousedown','keydown','scroll','blur'].forEach(k=>window.addEventListener(k,tipHide,true));
/* 위 탭 줄: Orca 처럼 지금 보는 작업 폴더(브랜치)에서 연 대화만 탭으로 보임. 작업 폴더가 없는 대화는 모두 한 묶음.
   다른 브랜치의 대화를 고르면 그 브랜치에서 연 탭으로 바뀜. 새 대화 화면이면 "새 대화" 탭이 잠깐 생김 */
const TABS=[];let TABG='';
const tabGroup=c=>!c?'':c.ws?'w:'+c.ws:'none';
const curItem=()=>C&&!C.home?S.items.find(c=>c.id===C.id):null;
/* 지금 탭 줄에 보이는 대화(새 대화 탭 빼고) */
function tabIds(){const byId=new Map(S.items.map(c=>[c.id,c])),cur=curItem();if(cur)TABG=tabGroup(cur);return TABS.filter(id=>byId.has(id)&&tabGroup(byId.get(id))===TABG)}
function drawTabs(){const box=$('ctabs');if(!box||(renaming&&box.querySelector('input')))return;const byId=new Map(S.items.map(c=>[c.id,c]));
 for(let i=TABS.length-1;i>=0;i--)if(!byId.has(TABS[i]))TABS.splice(i,1);
 const ids=[...tabIds(),...(C&&C.home?[null]:[])];
 const html=ids.map(id=>{const c=id&&byId.get(id),on=id?C&&!C.home&&C.id===id:true,t=c?c.t:'새 대화',x=c?stat(c):'';
  return `<div class="ctab${on?' on':''}"><button class="ctl" data-ctab="${esc(id||'')}" title="${esc(t)}"${on?' aria-current="page"':''}>${x?`<span class="cts">${ST[x][1]}</span>`:''}<span class="ctn">${esc(t)}</span></button>${id?`<button class="ctx" data-ctx="${esc(id)}" aria-label="${esc(t)} 탭 닫기" title="탭 닫기"><svg viewBox="0 0 24 24"><path d="M7 7l10 10M17 7L7 17"/></svg></button>`:''}</div>`}).join('');
 if(box.innerHTML!==html){box.innerHTML=html;const a=box.querySelector('.ctab.on');if(a)a.scrollIntoView({block:'nearest',inline:'nearest'});requestAnimationFrame(()=>tellHoles())}}
function closeChat(id){const vis=tabIds(),i=vis.indexOf(id);if(TABS.indexOf(id)<0)return;TABS.splice(TABS.indexOf(id),1);CLOSED.push({c:id});
  if(C&&C.id===id){const next=vis[i+1]||vis[i-1];next?post('select',{id:next,all:true}):newHere()}else drawTabs()}
/* 탭 줄 +: 지금 작업 폴더(브랜치)에서 새 대화. 작업 폴더가 없으면 그냥 새 대화 */
function newHere(){const ws=TABG.startsWith('w:')?TABG.slice(2):'';ws?post('cmd',{c:'newIn',ws}):post('cmd',{c:'new'})}
/* 탭을 두 번 누르면 그 탭 자리에서 이름을 고침. 첫 번째 누름에 탭이 다시 그려질 수 있어 dblclick 대신 같은 탭을 연달아 눌렀는지 봄 */
let TABHIT={id:'',at:0};
// 이름을 고치다 다른 탭이나 닫기를 누르면, 이름을 저장한 뒤 누른 일을 함. 누르는 순간 탭 줄이 다시 그려져 클릭이 사라지지 않게 커서를 붙잡아 둠.
$('ctabs').addEventListener('mousedown',e=>{if(renaming&&!e.target.closest('.nmin'))e.preventDefault()});
$('ctabs').addEventListener('click',e=>{if(e.target.closest('.nmin'))return;const nm=renaming&&document.querySelector('.nmin');if(nm)nm.dispatchEvent(new Event('blur'));
 const x=e.target.closest('[data-ctx]');if(x){closeChat(x.dataset.ctx);return}
 const t=e.target.closest('[data-ctab]'),id=t?t.dataset.ctab:'',twice=id&&TABHIT.id===id&&e.timeStamp-TABHIT.at<500;TABHIT=twice?{id:'',at:0}:{id,at:e.timeStamp};
 if(twice)rename(id,t.closest('.ctab'));else if(id)post('select',{id,all:true})});
$('ctabs').addEventListener('auxclick',e=>{if(e.button!==1)return;const t=e.target.closest('[data-ctab]');if(t&&t.dataset.ctab){const x=t.parentElement.querySelector('[data-ctx]');if(x)x.click()}});
$('ctadd').onclick=newHere;
// 창 맨 위 끌기 띠(28pt) 아래에 깔린 단추와 탭 자리를 앱에 알림. 그 자리는 띠가 클릭을 넘김.
let HOLES='';function tellHoles(){const lim=40;
 const r=[...document.querySelectorAll('button,a[href],input,select,textarea,[data-ctab],.ctab,[role="tab"]')].map(x=>x.getBoundingClientRect()).filter(b=>b.width>0&&b.height>0&&b.bottom>0&&b.top<lim).map(b=>[b.left,b.top,b.width,b.height].map(Math.round)),s=JSON.stringify(r);
 if(s!==HOLES){HOLES=s;post('cmd',{c:'holes',r})}}
setInterval(tellHoles,700);window.addEventListener('resize',tellHoles);document.addEventListener('transitionend',tellHoles);
// 위 막대의 빈 곳을 두 번 누르면 창 숨기기.
// 위 막대와 대화 화면의 빈 곳을 두 번 누르면 창 숨기기. 말풍선, 단추, 글 칸, 코드, 카드 위는 빼서 글 고르기와 이름 바꾸기는 그대로.
const EMPTY_SKIP='button,a,input,textarea,select,[contenteditable],.ctab,[data-ctab],.msg,.bub,.askc,.picks,pre,code,.lproom,.player,.kk,.pane,#pane,.rail,.dock,.side,.sbox,.sidec,.dlg,#dlg';
document.addEventListener('dblclick',e=>{const t=e.target;if(!(t instanceof Element)||t.closest(EMPTY_SKIP))return;if(!t.closest('.bar,#log,.main,.chat,.home'))return;const sel=getSelection&&getSelection();if(sel&&String(sel).trim())return;e.preventDefault();post('cmd',{c:'hideWin'})});
// ⌃Tab 은 글칸이 먼저 받아 메뉴까지 안 갈 수 있어 여기서도 처리함.
document.addEventListener('keydown',e=>{if(e.key==='Tab'&&e.ctrlKey&&!e.metaKey&&!e.altKey){e.preventDefault();e.stopPropagation();key({n:e.shiftKey?'prev':'next',typing:false})}},true);
/* 단축키(메뉴에서 옴). 옆 보기를 만지는 중이면 옆 보기 탭, 입력칸이나 대화면 위 대화 탭에 적용 */
function shutTabs(q,c){q.tabs.forEach(k=>{CLOSED.push({c,k});sideDrop(k);webDrop(q,k)});q.tabs=[];q.on=null}
function shutPane(q,c){if(q.side)CLOSED.push({c,k:q.side});if(q.low)CLOSED.push({c,k:'retto:term'});q.side=null;q.low=false;shutTabs(q,c);drawPane()}
function showTab(q,k){q.on=k;q.front='main';pview='view';if(isTool(k))toolOpened(k);drawPane()}
async function key({n,typing,web}){if(!$('dlg').hidden)return;
 // 작업 모아보기가 덮고 있으면 그 밑의 탭을 건드리지 않음. ⌘W 는 목록부터 닫음.
 if(R.tasksOpen()&&$('pal').hidden){if(n==='close')R.closeTasks();return}if(web)ZONE='pane';const q=paneOf(),c=pk(),inPane=!typing&&ZONE==='pane'&&!!q.on,ct=tabIds();
 // 이름을 쓰는 중이면 쓴 이름을 저장하고 나서 처리함.
 const nm=renaming&&document.querySelector('.nmin');if(nm)nm.dispatchEvent(new Event('blur'));
 if(n==='close'){if(!$('pal').hidden){pal(false);post('focusInput');return}if(!$('setp').hidden){post('setclose');return}
  // 터미널이나 작업 도구를 만지는 중이면 그것부터 닫음.
  if(!typing&&(ZONE==='low'||ZONE==='side')&&closeArea(ZONE)){if(!someOpen(q))post('focusInput');return}
  if(q.on){const k=q.on;if(dirty(k))post('focusPage');if(!await askClose(k))return;closeTab(k,q,c);if(!q.on)post('focusInput');return}
  if(closeArea('side')||closeArea('low')){post('focusInput');return}
  if(C&&C.home&&ct.length){post('select',{id:ct[ct.length-1],all:true});return}
  // 막 닫은 탭에서 옆 탭으로 넘어가는 중이면 창까지 닫지 않음.
  if(C&&!C.home&&ct.length&&!ct.includes(C.id))return;
  if(C&&!C.home&&ct.length>1){closeChat(C.id);return}
  post('closeWindow');return}
 if(!$('setp').hidden)return;
 if(n==='closeAll'){for(const k of [...q.tabs]){if(dirty(k))post('focusPage');if(!await askClose(k))return}shutPane(q,c);post('focusInput');return}
 if(n==='reopen'){for(let i=CLOSED.length-1;i>=0;i--){const x=CLOSED[i];if(x.k&&x.c!==c)continue;CLOSED.splice(i,1);if(x.k){openSide(x.k);return}if(S.items.some(y=>y.id===x.c)){post('select',{id:x.c,all:true});return}}return}
 if(n==='side'){if(someOpen(q)){const f=FOLDED[c]||{tabs:[]},old=f.tabs.filter(k=>!q.tabs.includes(k));FOLDED[c]={tabs:[...old,...q.tabs],on:q.on||f.on||null,side:q.side,low:q.low,front:q.front,w:Object.assign({},f.w,q.w)};q.tabs=[];q.on=null;q.side=null;q.low=false;drawPane();post('focusInput')}else if(FOLDED[c]){const f=FOLDED[c];delete FOLDED[c];Object.assign(q,f);if(q.side)toolOpened(q.side);drawPane()}else tool('files');return}
 if(n==='next'||n==='prev'){const d=n==='next'?1:-1,l=inPane?q.tabs:ct,i=l.indexOf(inPane?q.on:ck());if(l.length>1||(l.length&&i<0)){const k=l[i<0?(d>0?0:l.length-1):(i+d+l.length)%l.length];inPane?showTab(q,k):post('select',{id:k,all:true})}else if(!l.length)step(d);return}
 if(n.startsWith('tab')){const k=(inPane?q.tabs:ct)[+n.slice(3)-1];if(k)inPane?showTab(q,k):post('select',{id:k,all:true});return}
 if(n==='term'){post('focusPage');tool('term');return}
 if(n==='symbols'){post('focusPage');pal(true,'sym');return}
 if(n==='split'){post('focusPage');openSide('retto:split');return}
 if(n==='focusSide'){const k=$('pmain').hidden?q.side||(q.low?'retto:term':null):q.on;if(k){post('focusPage');focusSide(k)}return}
 if(n==='focusMain'){ZONE='chat';post('focusInput');return}
 if(n==='rename'){if(web&&q.on&&isWeb(q.on)){post('webGo',{w:wid(q,q.on),v:'reload'});return}if(C&&!C.home)post('cmd',{c:'rename'});return}
 if(n==='save'){if(q.on&&canEdit(q.on))save(q.on,false);return}
 if(n==='findNext'){if($('fbar'))fbGo(1);else{post('focusPage');findBar(true)}}}
// ⌘Enter: 대화 화면을 누른 뒤에도 입력칸 글을 바로 보냄(답하는 중이면 멈추고 바로). 옆 보기 편집기와 확인 창은 뺌.
document.addEventListener('keydown',e=>{if(e.key!=='Enter'||!e.metaKey||e.altKey||e.ctrlKey||e.defaultPrevented||e.isComposing)return;if(!$('dlg').hidden||!$('setp').hidden||R.tasksOpen())return;const a=document.activeElement;if(a&&a.closest&&a.closest('#pane,.nmin,textarea,input'))return;e.preventDefault();if(!e.repeat)post('cmd',{c:'sendNow',shift:e.shiftKey})});
// Esc: 다른 곳(창, 막대, 입력칸 목록, 이름 바꾸기, 설정)에서 쓰지 않았으면 대화 창을 닫음.
document.addEventListener('keydown',e=>{if(e.key!=='Escape'||e.defaultPrevented||e.isComposing||e.keyCode===229)return;
 if(!$('dlg').hidden||!$('setp').hidden||!$('pal').hidden||$('fbar')||renaming||R.tasksOpen())return;
 // 옆 보기(편집기, 터미널, 커밋 메시지 칸 등) 안에서 누른 Esc 는 창을 닫지 않음.
 const a=document.activeElement;if(a&&a.closest&&a.closest('#pane'))return;
 e.preventDefault();post('cmd',{c:'closeWin'})});
/* 나란히 보기: 옆 보기 탭 하나가 다른 대화 하나. 글은 앱이 보내 주고(sideChat, sideLive), 쓰던 글은 그 대화의 초안으로 저장됨 */
function sideDrop(k){const id=chatOf(k);if(id){delete SIDE[id];post('sideDrop',{id})}}
let sideTold='';
/* 옆에 나란히 보던 대화를 왼쪽에서 열면 자리를 맞바꿈: 그 탭에는 방금까지 왼쪽에 있던 대화가 들어감. 같은 대화가 양쪽에 뜨지 않게 */
function sideSwap(id){const q=paneOf(),me='retto:chat:'+id,was=q.main,other='retto:chat:'+was;q.main=id;
 for(const p of [q,FOLDED[pk()]]){const i=p?p.tabs.indexOf(me):-1;if(i<0)continue;const ok=was&&was!==id&&!p.tabs.includes(other)&&S.items.some(x=>x.id===was);
  p.tabs.splice(i,1,...(ok?[other]:[]));if(p.on===me)p.on=ok?other:p.tabs[Math.min(i,p.tabs.length-1)]||null}}
function tellSide(q){const on=q.on&&!$('pane').hidden?chatOf(q.on):'',all=q.tabs.map(chatOf).filter(Boolean),m=ck()+'|'+on+'|'+all.join();if(m===sideTold)return;sideTold=m;post('sideChat',{on,all})}
function focusSide(k){const ar=areaOf(k),o=ar==='side'?$('sbody'):$('pbody'),s=SH[pk()];if(ar==='low'){if(s)s.term.focus();ZONE='low';return}const x=o&&o.querySelector('textarea,input,button');if(x)x.focus();else if(o){o.tabIndex=-1;o.focus()}ZONE=ar==='side'?'side':'pane'}
function drawSplit(c){const o=$('pbody'),me=ck(),open=paneOf().tabs.map(chatOf);o.innerHTML=`<div class="splitl"><h3>나란히 볼 대화</h3><button class="newc" data-sn>새 대화</button>${S.items.filter(x=>x.id!==me&&!open.includes(x.id)).map(x=>`<button data-so="${esc(x.id)}" title="${esc(x.t)}">${esc(x.t)}</button>`).join('')}</div>`;setTimeout(()=>{const b=o.querySelector('.newc');if(b&&paneOf().on==='retto:split'&&$('pal').hidden)b.focus()},0)}
function openChatSide(id){const q=paneOf(),k='retto:chat:'+id,i=q.tabs.indexOf('retto:split');if(i>=0)q.tabs.splice(i,1);openSide(k);setTimeout(()=>{if(paneOf().on===k){post('focusPage');focusSide(k)}},0)}
// 쓰던 글은 화면이 가장 새것. 앱이 보낸 초안은 처음 열 때만 씀.
function sideChat(d){const k='retto:chat:'+d.id,q=paneOf();if(SIDE[d.id])d.draft=SIDE[d.id].draft;if(d.open){openChatSide(d.id)}SIDE[d.id]=d;if(q.on===k&&!$('pane').hidden){document.querySelectorAll('#pane .ptab.on [data-tab]').forEach(b=>b.textContent=d.title);drawSide(d.id)}}
function sideGone(d){const k='retto:chat:'+d.id;delete SIDE[d.id];[PANES,FOLDED].forEach(m=>Object.values(m).forEach(q=>{const i=q.tabs.indexOf(k);if(i<0)return;q.tabs.splice(i,1);if(q.on===k)q.on=q.tabs[Math.min(i,q.tabs.length-1)]||null}));drawPane()}
function drawSide(id){const o=$('pbody'),d=SIDE[id];if(!o)return;if(!d){o.innerHTML='<div class="pempty"><b>불러오는 중</b></div>';return}
 let x=o.querySelector('.sbox textarea');
 if(!x||o.dataset.side!==id){o.dataset.side=id;o.innerHTML='<div class="sidec"><div class="slog" tabindex="-1"><div class="scol"></div></div><div class="sbox"><textarea rows="1" aria-label="옆 대화에 보낼 말" placeholder="이 대화에 보낼 말"></textarea><div class="sboxb"><span role="status"></span><button class="sbtn" data-sbig>큰 화면으로</button><button class="sbtn" data-sstop hidden>멈춤</button><button class="sbtn on" data-ssend>보내기</button></div></div></div>';
  x=o.querySelector('textarea');x.value=d.draft||'';const fit=()=>{x.style.height='auto';x.style.height=x.scrollHeight+3+'px'};
  x.oninput=()=>{fit();if(SIDE[id])SIDE[id].draft=x.value;post('sideDraft',{id,t:x.value})};setTimeout(fit,0);
  x.onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='Enter'&&!e.shiftKey&&(e.metaKey||!P.cmdSend)){e.preventDefault();e.stopPropagation();sideSend(id)}else if(e.key==='Escape'){e.preventDefault();e.stopPropagation();post('sideStop',{id,esc:true})}}}
 const log=o.querySelector('.slog'),box=o.querySelector('.scol'),low=!box.childNodes.length||log.scrollHeight-log.scrollTop-log.clientHeight<60,keep=log.scrollTop,links=LINKS,raw=RAW;
 // 말풍선 함수가 쓰는 표를 잠깐 이 대화 것으로 바꿈.
 LINKS=d.links||{};RAW={};box.innerHTML='';
 try{const E=seenRows(d.entries),outs={},byId={};let last=null,U=-1,group=[];
  E.forEach((e,i)=>{if(e.r==='tool'){last=i;if(e.tid)byId[e.tid]=i}else if(e.r==='out'){const t=e.tid&&byId[e.tid]!=null?byId[e.tid]:last;if(t!=null)(outs[t]=outs[t]||[]).push(e.x)}if(e.r==='me')U=i});
  const key=i=>'s:'+id+':'+i,flush=()=>{if(group.length)box.append(work(group,group[0].i,true));group=[]};
  E.forEach((e,i)=>{if(e.r==='out')return;if(e.r==='tool'){group.push({e,i:key(i),outs:outs[i]||[]});return}flush();if(e.r==='me'||e.r==='ai')box.append(bubble(e,e.n,{old:true}));else box.append(line(e.x,e.r==='err'?'err':'note',true))});flush();
  if(!E.length&&!d.running)box.innerHTML='<div class="pempty"><b>새 대화</b>아래에 말을 쓰고 Enter 로 보내세요.</div>';
  if(d.running){const b=document.createElement('div');b.className='msg ai old slive';b.innerHTML='<div class="bub clay">'+tag(d.state||'생각 중','go')+'<div class="body"></div></div>';box.append(b);sidePaint(b,d)}
  else if(d.picks&&d.picks.length){const p=document.createElement('div');p.className='picks';d.picks.forEach(t=>{const b=document.createElement('button');b.className='toy clay';b.dataset.sq=t;b.textContent=t;p.append(b)});box.append(p)}
  if(d.running&&d.ask&&d.ask.qs)box.append(qcard(d.ask,id));
  else if(d.running&&d.ask){const a=d.ask,b=document.createElement('div');b.className='askc';b.setAttribute('role','group');b.setAttribute('aria-label','허락 필요');
   b.innerHTML=`<h3>${esc(a.title)}</h3>${a.details.length?`<pre>${esc(a.details.join('\n'))}</pre>`:''}<p>실행할 명령</p><pre>${esc(a.cmd)}</pre>${a.why?`<p>레토가 적은 까닭: ${esc(a.why)}</p>`:''}${a.always?`<p>"계속 허용"은 이 대화에서 ${esc(a.always)}에만 적용돼요.</p>`:''}<div><button class="yes" data-ask="yes" data-aid="${esc(a.id)}">허용</button>${a.always?`<button data-ask="always" data-aid="${esc(a.id)}">이 대화에서 계속 허용</button>`:''}<button data-ask="no" data-aid="${esc(a.id)}">거절</button></div>`;box.append(b);
   if(sideAsk.id!==a.id)sideAsk={id:a.id,at:Date.now()};const bs=b.querySelectorAll('button'),left=600-(Date.now()-sideAsk.at);if(left>0){bs.forEach(x=>x.disabled=true);setTimeout(()=>bs.forEach(x=>x.disabled=false),left)}}
 }finally{LINKS=links;RAW=raw}
 o.querySelector('[data-sstop]').hidden=!d.running;o.querySelector('.sboxb span').textContent=d.wait?`이어서 보낼 말 ${d.wait}개`:d.model||'';
 log.scrollTop=low?log.scrollHeight:keep}
let sideAsk={id:null,at:0};
function sidePaint(b,d){const l=LINKS;LINKS=d.links||{};try{sidePaintIn(b,d)}finally{LINKS=l}}
function sidePaintIn(b,d){const w=b.querySelector('.wt');if(w)w.textContent=d.state||'생각 중';const o=b.querySelector('.body');if(d.text)putMd(o,d.text);else o.innerHTML='<div class="dots" role="status" aria-label="답하는 중"><i></i><i></i><i></i></div>'}
function sideLive(d){const x=SIDE[d.id];if(!x)return;x.text=d.text;x.state=d.state;if(chatOf(paneOf().on)!==d.id)return;const o=$('pbody'),b=o&&o.querySelector('.slive');if(!b)return;const log=o.querySelector('.slog'),low=log.scrollHeight-log.scrollTop-log.clientHeight<60;sidePaint(b,x);if(low)log.scrollTop=log.scrollHeight}
function sideSend(id,text){const x=$('pbody').querySelector('.sbox textarea'),t=(text||x.value).trim();if(!t)return;if(!text){x.value='';x.oninput()}$('pbody').querySelector('.slog').scrollTop=1e9;post('sideSend',{id,t})}
$('pane').addEventListener('click',e=>{const t=e.target,so=t.closest('[data-so]');if(so){openChatSide(so.dataset.so);return}if(t.closest('[data-sn]')){post('sideNew');return}
 const id=chatOf(paneOf().on);if(!id||!t.closest('.sidec'))return;const d=SIDE[id];
 if(t.closest('[data-ssend]')){sideSend(id);const x=$('pbody').querySelector('textarea');if(x)x.focus();return}if(t.closest('[data-sstop]')){post('sideStop',{id});return}
 if(t.closest('[data-sbig]')){post('select',{id,all:true});return}
 const sq=t.closest('[data-sq]');if(sq){sideSend(id,sq.dataset.sq);return}
 const ak=t.closest('[data-ask]');if(ak){ak.closest('.askc').querySelectorAll('button').forEach(b=>b.disabled=true);post('ask',{id:ak.dataset.aid,v:ak.dataset.ask,c:id});return}
 const fa=t.closest('.flink');if(fa){e.preventDefault();hideHov();if(e.metaKey)post('way',{p:fa.dataset.fl,w:'web'});else if(fa.dataset.ln)openAt(fa.dataset.fl,+fa.dataset.ln);else openSide(fa.dataset.fl);return}
 const a=t.closest('a[data-href]');if(a){e.preventDefault();hideHov();if(e.metaKey)post('link',{url:a.dataset.href});else openSide(a.dataset.href);return}
 const fk=t.closest('[data-fork]');if(fk){post('fork',{n:+fk.dataset.fork,c:id});return}
 const cp=t.closest('[data-copy]');if(cp){post('copy',{text:cp.closest('.code').querySelector('code').textContent});flash(cp);return}
 const ca=t.closest('[data-all]');if(ca&&d){post('copy',{text:(d.entries[+ca.dataset.all]||{}).x||''});flash(ca);return}
 if(t.closest('.tb'))return;const tl=t.closest('.tl.can');if(tl){const i=tl.dataset.tool;openT.has(i)?openT.delete(i):openT.add(i);drawSide(id)}});
/* 자체 검사용: 지금 대화의 터미널 */
const term=()=>(SH[pk()]||{}).term;
/* 고양이 섬: SVG 안쪽 움직임이라 매번 화면을 새로 그림. 느린 흔들림이라 초당 15번만 그림. 첫 화면이 아니면 1초에 한 번 확인만 함 */
let isleKey='',isleMoves=[],isleAt=0,isleN=0;
function isleTick(){const els=win.classList.contains('home')&&!document.hidden?[...win.querySelectorAll('.cat-island')]:[],now=performance.now();
 if(!els.length){isleMoves=[];setTimeout(isleTick,1000);return}
 // 섬이 새로 그려지거나 다시 움직이기 시작하면 그 자리에서 이어받음.
 const key=els.map(e=>e.dataset.isle||(e.dataset.isle=++isleN)).join();
 if(key!==isleKey||!isleMoves.length||isleMoves.some(a=>a.playState!=='paused')){isleKey=key;isleMoves=els.flatMap(e=>e.getAnimations({subtree:true})).filter(a=>a.animationName&&a.effect.getTiming().iterations===Infinity);isleMoves.forEach(a=>{const t=a.currentTime;a.pause();a.currentTime=t})}
 else{const d=now-isleAt;isleMoves.forEach(a=>{a.currentTime=(a.currentTime||0)+d})}
 isleAt=now;setTimeout(isleTick,isleMoves.length?66:1000)}
isleTick();
window.R={railFaces,md,softWrap,kakaoInfo,kkTick,kkLook:()=>({KK,kkAsk,kkRows}),replaced,hunkInfo,histInfo,histDiff,portsInfo,problemsInfo,schedInfo,webInfo,picked,notesSent,prInfo,cpInfo,filesRestored,where:()=>{const q=paneOf();return{tabs:q.tabs,on:q.on,side:q.side,low:q.low,notes:notesOf().length,shown:['pmain','pside','plow'].filter(i=>!$(i).hidden)}},key,term,sideChat,sideLive,sideGone,list,chat,settings,prefs,findBar,toolRekey,toolStale:id=>{if(pk()!==id)return;const q=paneOf();gitOf(id).pr=true;if(q.side==='retto:git'&&!$('pane').hidden)post('git');else{const g=GIT[id];if(g)g.repos=null;post('git')}},tool,termReady,termRefused,termOut,termEnd,termGone,termBusy,termInfo,gitInfo,gitDone,found,fileList,openAt,ask:d=>{askDlg(d.title,d.text,d.btns,false,d.hole||[],d.form).then(r=>post('answer',d.form?{id:d.id,n:r.n,v:r.v}:{id:d.id,n:r}))},paneFile,openSide,editPane:extra=>{const k=paneOf().on;if(!k||!canEdit(k))return 'no';pview='edit';if(extra)BUF[k]=(FILES[k].text||'')+extra;tellDirty();drawPane();return 'ok'},saveResult,fileChanged,saveAll:()=>{let blocked=false;Object.keys(BUF).filter(dirty).forEach(k=>{if(!save(k,false))blocked=true});if(blocked)post('saveBlocked')},dropUnsaved:()=>{Object.keys(BUF).forEach(k=>delete BUF[k]);CLASH.clear()},find:()=>pal(true),pal,palres:d=>{if($('pal').hidden||d.q!==$('palq').value)return;palRes=d;palAt=0;drawPal()},rename,nth,step,need,nums:b=>win.classList.toggle('num',!!b),side:w=>win.style.setProperty('--sw',w+'px'),bottom:()=>{follow=true;end()},live,time:t=>{win.dataset.t=t},shut:b=>{win.classList.toggle('shut',!!b);if(someOpen(paneOf()))setTimeout(layoutPane,480);drawList('drop')},dock:h=>document.documentElement.style.setProperty('--dock',h+'px')};
\#(assistantTasksScript())
post('ready');
})();
</script></html>
"""#
}
