import Foundation

// 옆 보기 작업대의 모양과 움직임. 가운데는 문서와 웹 화면 탭, 오른쪽은 파일, 찾기, 변경, 아래는 터미널.
// AssistantPage.swift 의 화면 안에 끼워 넣음. 같은 함수와 변수를 함께 씀.

let assistantWorkbenchCSS = #"""
.pgrid{flex:1;min-height:0;display:grid;grid-template-columns:minmax(0,1fr) auto;grid-template-rows:minmax(0,1fr) auto auto}
.pmain{grid-area:1/1;display:flex;flex-direction:column;min-width:0;min-height:0}
.pside{grid-area:1/2;position:relative;display:flex;flex-direction:column;min-height:0;min-width:0;width:var(--psw,250px);border-left:1.5px solid #E3D8BC;background:#FBF7EA}
.plow{grid-area:3/1/4/3;position:relative;display:flex;flex-direction:column;min-height:0;min-width:0;height:var(--plh,230px);border-top:1.5px solid #E3D8BC;background:#FBF6E9}
.pmain[hidden],.pside[hidden],.plow[hidden],.ntray[hidden]{display:none}
/* 오른쪽 끝 도구 막대. 늘 같은 자리 */
.win .main{margin-right:54px}.win.paned:not(.pover) .main{margin-right:calc(var(--pw) + 54px)}.win .pane{right:54px}
.rail{position:fixed;top:0;right:0;bottom:0;width:54px;z-index:24;display:flex;flex-direction:column;align-items:center;gap:7px;padding:40px 0 14px;background:#F1EBD9;border-left:1.5px solid #E3D8BC;color:#69543F}
/* 카톡은 작업 도구와 떨어뜨려 맨 아래 */
.rail [data-tool=kakao]{margin-top:auto}
.rail button{position:relative;display:grid;place-items:center;width:40px;height:40px;border-radius:13px}.rail button:hover{background:#E4DAC0}.rail button.on{background:#FFFDF6;box-shadow:0 2px 0 #DDCFAE;color:#2F4A1C}.rail svg{width:21px;height:21px;fill:none;stroke:currentColor;stroke-width:1.9;stroke-linecap:round;stroke-linejoin:round}
.rail u{position:absolute;top:-3px;right:-4px;min-width:18px;height:18px;padding:0 4px;border-radius:9px;background:#A5C77F;color:#263D15;font:700 11.5px/18px ui-rounded,sans-serif;text-align:center;text-decoration:none}.rail u[hidden]{display:none}
/* 좁은 창: 도구를 문서 위에 겹침 */
.pgrid.over{position:relative}.pgrid.over .pside{grid-area:1/1/2/3;position:absolute;z-index:6;top:0;right:0;bottom:0;width:min(290px,calc(100% - 44px));box-shadow:-10px 0 26px rgba(110,80,40,.2)}.pgrid.over .pgrip{display:none}
/* 왼쪽 위: 팻말, 여닫기, 새 대화와 찾기 */
.win #tog{position:absolute;right:12px;top:12px;width:34px;height:34px;z-index:6}.win #tog svg{width:15px;height:15px}.win:not(.shut) .sign{left:13px;transform:none}
.mrow{display:flex;align-items:center;gap:8px}.mrow #new{flex:1;min-width:0}.mfind{flex:none;display:grid;place-items:center;width:36px;height:36px;border-radius:50%;background:#D9CDEC;box-shadow:0 2px 0 #BCADD6}.mfind:hover{background:#CDBEE6}.mfind svg{width:17px;height:17px;fill:none;stroke:#55422F;stroke-width:2.6;stroke-linecap:round}
.shut .mfind{display:none}.win.shut .side{padding-top:84px}.win.shut #tog{right:27px;top:42px}
.bar #splitb svg{width:17px;height:17px;stroke-width:2}
.fquick{display:flex;align-items:center;gap:8px;margin:0 14px 8px;padding:5px 11px;border-radius:9px;font-size:14px;color:#75604B}.fquick:hover{background:#F0E8D3}.fquick kbd{margin-left:auto;font:inherit;font-size:12.5px;color:#8B7760}
.pgrid.nomain .pside{grid-column:1/3;width:auto;border-left:0}
.pgrid.lowonly{grid-template-rows:minmax(0,0) auto minmax(0,1fr)}.pgrid.lowonly .plow{height:auto;border-top:0}
.shead{display:flex;align-items:center;gap:4px;padding:40px 8px 8px 10px;background:#F1EBD9}.plow .shead{padding:5px 8px 5px 14px;font-weight:600;font-size:14.5px}.pgrid.lowonly .plow .shead{padding-top:40px}
.sname{flex:1;min-width:0;padding-left:5px;font-weight:600;font-size:15.5px;line-height:32px}
.pside .tbar .grow,.pside .gfile .gs{display:none}.pside .tbar{justify-content:flex-end}.pgrid.nomain .pside .tbar .grow,.pgrid.nomain .pside .gfile .gs{display:block}
.pside .gfile[data-st="s-new"] .gn{color:#4F7F2E}.pside .gfile[data-st="s-del"] .gn{color:#A5432F}
.pgrip{position:absolute;z-index:3;touch-action:none}.pside .pgrip{left:-5px;top:0;bottom:0;width:10px;cursor:col-resize}.plow .pgrip{left:0;right:0;top:-5px;height:10px;cursor:row-resize}.pgrip:hover:after,.pgrip:focus-visible:after{content:"";position:absolute;background:#A5C77F}.pside .pgrip:after{left:3px;top:0;bottom:0;width:4px}.plow .pgrip:after{top:3px;left:0;right:0;height:4px}
.pgrid.nomain .pside .pgrip,.pgrid.lowonly .plow .pgrip{display:none}
/* 웹 화면 */
.wbar{gap:2px;padding-left:8px}.wbar .pb:disabled{opacity:.35;cursor:default}.wbar .pb:disabled:hover{background:none}.wbar form{flex:1;min-width:0;margin:0 4px}.wbar input{width:100%;height:30px;padding:0 12px;border:1.5px solid #E3D8BC;border-radius:10px;background:#fff;font:inherit;font-size:14px;color:#4A3827}.wbar input:focus{outline:2px solid #8FB573;outline-offset:0;border-color:transparent}
.wpick{flex:none;display:flex;align-items:center;gap:5px;height:30px;padding:0 11px;border-radius:10px;background:#E5EFD6;color:#2F4A1C;font-size:14px;font-weight:600;white-space:nowrap}.wpick:hover{background:#D8E7C2}.wpick[aria-pressed=true]{background:#2A807A;color:#fff}.wpick svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}
.whint{padding:7px 16px;background:#DDF1EE;color:#1F5A55;font-size:14px;border-bottom:1.5px solid #C6E3DE}.whint.bad{background:#FBE6DC;color:#7A2E1D;border-color:#EBC9BB}.whint:empty{display:none}
.whole{position:absolute;inset:0;display:grid;place-items:center;color:#8B7760;font-size:14.5px;background:#fff}
/* 요소와 줄에 메모 쓰기 */
.npick[hidden]{display:none}.npick:not([hidden]){display:flex}.npick{gap:12px;padding:12px 14px;background:#FFF7E4;border-bottom:1.5px solid #EDDFBC}.npick img{flex:none;max-width:120px;max-height:96px;border-radius:8px;border:1.5px solid #E3D8BC;background:#fff;object-fit:contain}.npick>div{flex:1;min-width:0}.npick p{margin:0 0 6px;font-size:14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.npick code{font:600 13px ui-monospace,Menlo,monospace;color:#1F706B}
.ntx{display:block;width:100%;min-height:52px;max-height:160px;padding:8px 11px;border:1.5px solid #D9CBA6;border-radius:11px;background:#fff;color:#4A3827;font:15px/21px ui-rounded,-apple-system,sans-serif;resize:none;-webkit-user-select:text;user-select:text}.ntx:focus{outline:2px solid #8FB573;outline-offset:0;border-color:transparent}
.nbt{display:flex;align-items:center;gap:6px;margin-top:7px}.nbt small{flex:1;min-width:0;color:#75604B;font-size:13px}.nbt button,.ntray button.nb{flex:none;min-height:30px;padding:0 13px;border-radius:10px;background:#F3E4BF;font-size:14px;font-weight:600}.nbt button:hover,.ntray button.nb:hover{background:#EBD8A8}.nbt .on,.ntray button.nb.on{background:#A5C77F;color:#263D15}.nbt .on:hover,.ntray button.nb.on:hover{background:#97BB70}.nbt button:disabled{opacity:.5;cursor:default}
.pcode.dn>div{position:relative}.pcode.dn>div>i{width:58px;padding-right:12px}.pcode .nadd{position:absolute;left:3px;top:1px;width:20px;height:19px;border-radius:6px;background:#7FA35C;color:#fff;font:700 15px/19px ui-rounded,sans-serif;text-align:center;opacity:0}.pcode.dn>div:hover .nadd,.pcode .nadd:focus-visible{opacity:1}.pcode.dn>div.pickd{box-shadow:inset 4px 0 0 #7FA35C}
.pcode .ncard{display:block;position:sticky;left:12px;width:calc(var(--nw,420px) - 28px);max-width:560px;margin:5px 0 7px 12px;padding:10px 12px;border-radius:12px;background:#FFF7E4;border:1.5px solid #EDDFBC;font:15px/21px ui-rounded,-apple-system,sans-serif;color:#4A3827;white-space:normal}.pcode .ncard p{margin:0;white-space:pre-wrap;overflow-wrap:anywhere}.ncard .nx{display:flex;justify-content:flex-end;gap:4px;margin-top:4px}.ncard .nx button{padding:2px 9px;border-radius:8px;font-size:13px;color:#75604B}.ncard .nx button:hover{background:#F0E2C0}
.ntray{grid-area:2/1/3/3;border-top:1.5px solid #E3D8BC;background:#FFF3D6}.ntray header{display:flex;align-items:center;gap:7px;padding:7px 12px 7px 16px;font-size:14.5px}.ntray header b{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.ntray ol{list-style:none;margin:0;padding:0 10px 8px;max-height:220px;overflow:auto}.ntray li{display:flex;align-items:center;gap:8px;padding:5px 6px;border-radius:9px;font-size:14px}.ntray li:hover{background:#FBE8BD}.ntray li button.go{flex:1;min-width:0;text-align:left;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.ntray li small{color:#8B7760;margin-right:7px}
/* PR */
.prb{margin:14px 0 0;padding:11px 12px;border-radius:13px;background:#FFFDF6;border:1.5px solid #E9DFC5;font-size:14.5px}.prb:empty{display:none}.prb .pt{display:flex;align-items:center;gap:7px}.prb .pt a{flex:1;min-width:0;font-weight:600;color:inherit;text-decoration:none;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;cursor:pointer}.prb .pt a:hover{text-decoration:underline}
.prs{flex:none;padding:1px 9px;border-radius:8px;font-size:12.5px;font-weight:700;background:#DCEBC9;color:#2F4A1C}.prs.draft,.prs.closed{background:#EADFC6;color:#5E4A32}.prs.merged{background:#E6DDF0;color:#53356E}
.prb p{margin:6px 0 0;color:#75604B;font-size:13.5px}.prb p.bad{color:#A5432F}.prb ul{list-style:none;margin:7px 0 0;padding:0}.prb li{display:flex;align-items:center;gap:7px;min-height:26px;font-size:14px}.prb li>span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.prb li button{padding:1px 9px;border-radius:8px;font-size:13px;color:#75604B}.prb li button:hover{background:#F0E8D3}
.prd{flex:none;width:10px;height:10px;border-radius:50%;background:#7FA35C}.prd.fail{background:#C4523F}.prd.wait{background:#E0B84A}.prd.skip{background:#CFC4AC}
.prb .pa{display:flex;flex-wrap:wrap;gap:6px;margin-top:9px}.prb .pa button{min-height:30px;padding:0 12px;border-radius:10px;background:#F3E4BF;font-size:14px;font-weight:600}.prb .pa button:hover{background:#EBD8A8}.prb .pa .on{background:#A5C77F;color:#263D15}.prb blockquote{margin:3px 0 6px 17px;padding:0;color:#5E4A32;font-size:13.5px;line-height:19px;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden;white-space:pre-wrap}
/* 되감기, 계획 */
.cpf{display:flex;align-items:center;gap:7px;margin-top:8px;font-size:14px;cursor:pointer}.cpf input{width:16px;height:16px;margin:0;accent-color:#7FA35C}.cpl{margin:3px 0 0 23px;font-size:13px;color:#75604B;overflow-wrap:anywhere}
.line .lundo{margin-left:9px;padding:2px 11px;border-radius:9px;background:#F3E4BF;color:#4A3827;font-size:.93em}.line .lundo:hover{background:#EBD8A8}
.picks .plango:before{background:#A5C77F}
/* 탭 줄 단추: 새 대화와 나란히 보기를 같은 크기, 같은 굵기로 */
.win .bar .ctadd svg{width:17px;height:17px;stroke-width:2}
/* 왼쪽 목록 단추: 색 있는 단추는 "새 대화" 하나만. 나머지는 같은 크기의 투명한 아이콘 단추 */
#win :is(#tog,#set,#sk,.mfind,.lhd [data-l="opt"]){width:34px;height:34px;min-width:34px;border-radius:10px;background:none;box-shadow:none;color:#2C4C47;transform:none}
#win :is(#tog,#set,#sk,.lhd [data-l="opt"])::before{display:none}
#win :is(#tog,#set,#sk,.mfind,.lhd [data-l="opt"]):hover{background:rgba(255,253,246,.5)}
#win :is(#tog,#set,#sk) svg.i,#win .mfind svg{visibility:visible;width:19px;height:19px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}
#win .lhd [data-l="opt"] svg{width:19px;height:19px;stroke:currentColor}
#win #set circle{fill:none}
#win[data-t="밤"] :is(#tog,#set,#sk,.mfind,.lhd [data-l="opt"]){color:#FFF6E3}
#win[data-t="밤"] :is(#tog,#set,#sk,.mfind,.lhd [data-l="opt"]):hover{background:rgba(255,255,255,.14)}
/* 접은 목록: 대화 첫 글자 동그라미 대신 새 대화, 찾기, 설정만 */
#win.shut .lhd{display:none}#win.shut #list{visibility:hidden}#win.shut .mrow #new{flex:none}#win.shut .base{justify-content:center}
#win.shut .mrow{flex-direction:column;gap:8px}#win.shut .mfind{display:grid}
"""#

let assistantWorkbenchJS = #"""
/* ===== 작업대: 가운데 탭(문서, 웹, 옆 대화), 오른쪽 도구(파일, 찾기, 변경), 아래 터미널 ===== */
const areaOf=k=>k==='retto:term'?'low':k==='retto:files'||k==='retto:find'||k==='retto:git'?'side':'main';
const someOpen=q=>!!(q.tabs.length||q.side||q.low);
const NARROW=520,RAIL=54;// 이보다 좁으면 오른쪽 도구를 문서 위에 겹침(웹 px). RAIL 은 오른쪽 끝 막대 폭
/* 막대 단추의 켜짐 표시와 바뀐 파일 수 */
function railState(){const q=paneOf(),k=q.on,see=!$('pane').hidden;document.querySelectorAll('#rail [data-tool]').forEach(b=>{const on=b.dataset.tool==='term'?q.low:b.dataset.tool==='kakao'?q.on==='retto:kakao':q.side==='retto:'+b.dataset.tool&&!(ONE&&q.front!=='side');b.classList.toggle('on',see&&on);b.setAttribute('aria-pressed',see&&on)});$('splitb').classList.toggle('on',see&&(k==='retto:split'||!!chatOf(k)));
 const n=((GIT[pk()]||{}).repos||[]).reduce((a,r)=>a+(r.files||[]).length,0),u=$('gitn');u.hidden=!n;u.textContent=n>99?'99+':n}
let SPLIT0=true,LOW_H=0,SIDE_W=0,ONE=false;
$('pane').innerHTML='<div class="psplit" id="psplit" role="separator" aria-label="대화와 옆 보기 사이 폭" tabindex="0"></div><div class="pgrid" id="pgrid"><section class="pmain" id="pmain" aria-label="문서와 웹 화면" hidden></section><aside class="pside" id="pside" aria-label="작업 도구" hidden></aside><section class="ntray" id="ntray" aria-label="AI에게 보낼 메모" hidden></section><section class="plow" id="plow" aria-label="터미널" hidden></section></div>';
/* 카톡은 PC 카톡 창처럼 좁게 엶(pt). 끌어서 바꾼 폭은 문서와 웹의 폭과 따로 기억함 */
let KKW=380;const kakaoWidth=w=>{KKW=Math.round(Math.max(300,Math.min(560,w)))};
function saveLayout(){post('layout',{v:[SPLIT0?0:split,SIDE_W,LOW_H,KKW]})}
function useLayout(v){if(!v||v.length<3)return;if(v[3]>0)kakaoWidth(v[3]);if(v[0]>=.3&&v[0]<=.75){split=v[0];SPLIT0=false}SIDE_W=v[1]>0?Math.max(190,Math.min(480,v[1])):0;LOW_H=v[2]>0?Math.max(110,Math.min(700,v[2])):0;sizeAreas()}
function sizeAreas(){const s=$('pane').style;SIDE_W?s.setProperty('--psw',SIDE_W+'px'):s.removeProperty('--psw');LOW_H?s.setProperty('--plh',LOW_H+'px'):s.removeProperty('--plh')}
/* 넓이에 맞춰 보일 자리를 정함. w 는 옆 보기 폭(웹 px) */
function placeAreas(w){const q=paneOf(),main=!!q.on,both=main&&!!q.side;ONE=both&&w<NARROW;const side=!!q.side&&!(ONE&&q.front!=='side'),mid=main;
 $('pmain').hidden=!mid;$('pside').hidden=!side;$('plow').hidden=!q.low;const g=$('pgrid').classList;g.toggle('nomain',!mid);g.toggle('over',ONE&&side);g.toggle('lowonly',!mid&&!side)}
/* 끌어서 크기 바꾸기 */
function grip(el,get,set){el.tabIndex=0;el.onpointerdown=e=>{e.preventDefault();el.setPointerCapture(e.pointerId);el.onpointermove=v=>{set(get(v));sizeAreas();syncWeb()};el.onpointerup=()=>{el.onpointermove=null;saveLayout()}}}
function drawAside(force){const q=paneOf(),el=$('pside'),id=pk()+'|'+(q.side||'');if(!q.side){el.innerHTML='';el.dataset.k='';return}if(!force&&el.dataset.k===id)return;el.dataset.k=id;
 el.innerHTML='<div class="pgrip" role="separator" aria-label="작업 도구 폭"></div><div class="shead"><b class="sname">'+TOOLN[q.side]+`</b><button class="pb" data-aclose="side" aria-label="작업 도구 닫기" title="작업 도구 닫기">${PIC.x}</button></div><div class="pbody" id="sbody"></div>`;
 grip(el.firstChild,v=>innerWidth-RAIL-v.clientX,w=>{SIDE_W=Math.max(190,Math.min(480,w))});drawTool(q.side)}
function drawLow(){const q=paneOf(),el=$('plow'),id=q.low?pk():'';if(!id){el.innerHTML='';el.dataset.k='';return}if(el.dataset.k===id)return;el.dataset.k=id;
 el.innerHTML=`<div class="pgrip" role="separator" aria-label="터미널 높이"></div><div class="shead"><span style="flex:1">터미널</span><button class="pb" data-aclose="low" aria-label="터미널 접기" title="터미널 접기 (⌃\`)">${PIC.x}</button></div><div class="pbody" id="lbody"></div>`;
 grip(el.firstChild,v=>innerHeight-v.clientY,h=>{LOW_H=Math.max(110,Math.min(innerHeight*.75,h))});drawTool('retto:term')}
function closeArea(a){const q=paneOf(),c=pk(),k=a==='low'?(q.low?'retto:term':null):q.side;if(!k)return false;CLOSED.push({c,k});if(a==='low')q.low=false;else{q.side=null;q.front='main'}if(ZONE===a)ZONE=q.on?'pane':'chat';drawPane();return true}
$('pane').addEventListener('click',e=>{const t=e.target,a=t.closest('[data-aclose]');if(a){closeArea(a.dataset.aclose);if(!someOpen(paneOf()))post('focusInput');return} if(t.closest('[data-quick]'))tool('quick')});
/* 겹쳐 띄운 도구는 문서 쪽을 누르면 닫힘 */
$('pmain').addEventListener('mousedown',()=>{const q=paneOf();if(ONE&&q.front==='side'){q.front='main';layoutPane();railState()}});

/* ===== 웹 화면. 진짜 웹 화면은 앱이 #whole 자리에 겹쳐 띄움. 위에 뭔가 뜨면 잠깐 비킴 ===== */
const WEB={};let webTold='',webRaf=0,widN=0,PICK=null;
/* 탭마다 바뀌지 않는 이름. 새 대화가 id 를 받아도 화면을 다시 불러오지 않게 함 */
const wid=(q,k)=>{q.w=q.w||{};return q.w[k]||(q.w[k]='w'+(++widN))};
const isPage=k=>!isWeb(k)&&/\.html?$/i.test(k)&&FILES[k]&&FILES[k].text!=null&&!dirty(k);
function syncWeb(){if(webRaf)return;webRaf=requestAnimationFrame(()=>{webRaf=0;syncWebNow()});setTimeout(()=>{if(webRaf){cancelAnimationFrame(webRaf);webRaf=0;syncWebNow()}},60)}
function syncWebNow(){const h=$('whole'),q=paneOf(),k=q.on,cover=['dlg','pal','setp','hov'].some(i=>!$(i).hidden)||R.tasksOpen();
 if(!h||!k||$('pane').hidden||$('pmain').hidden||cover){if(webTold!=='-'){webTold='-';post('webHide')}return}
 const r=h.getBoundingClientRect().toJSON();if($('pgrid').classList.contains('over'))r.width=$('pside').getBoundingClientRect().left-r.left;const d={w:wid(q,k),r:[r.left,r.top,r.width,r.height]};if(isWeb(k))d.u=k;else d.f=k;const m=JSON.stringify(d);if(m===webTold)return;webTold=m;post('webRect',d)}
['dlg','pal','setp','hov'].forEach(i=>new MutationObserver(syncWeb).observe($(i),{attributes:true,attributeFilter:['hidden']}));
const holeSee=new ResizeObserver(syncWeb);
function webDrop(q,k){if(q.w&&q.w[k]){post('webClose',{w:q.w[k]});delete WEB[q.w[k]];delete q.w[k]}if(PICK&&PICK.k===k)PICK=null}
const WI={back:'<path d="M14 6l-6 6 6 6"/>',next:'<path d="M10 6l6 6-6 6"/>',reload:'<path d="M19 12a7 7 0 1 1-2.200-5.100M19 4v4.500h-4.500"/>',stop:'<path d="M7 7l10 10M17 7L7 17"/>',pick:'<path d="M4 9V5a1 1 0 0 1 1-1h4M15 4h4a1 1 0 0 1 1 1v4M4 15v4a1 1 0 0 0 1 1h4"/><path d="M12 11l8 3.200-3.500 1.300L15.200 19z"/>'};
/* 웹 탭과 html 미리보기의 막대 */
function webBar(k){return `<div class="pbar wbar"><button class="pb" data-wb="back" aria-label="뒤로" title="뒤로">${svgi(WI.back)}</button><button class="pb" data-wb="next" aria-label="앞으로" title="앞으로">${svgi(WI.next)}</button><button class="pb" data-wb="reload" aria-label="새로고침" title="새로고침">${svgi(WI.reload)}</button><form id="wform"><input id="waddr" aria-label="주소" autocomplete="off" spellcheck="false"></form>${pickBtn()}<button class="pb" data-wb="out" aria-label="시스템 브라우저에서 열기" title="시스템 브라우저에서 열기">${PIC.web}</button></div>`}
const pickBtn=()=>`<button class="wpick" data-wb="pick" aria-pressed="false" title="화면에서 고칠 곳을 눌러 AI에게 보내기">${svgi(WI.pick)}<span>찍기</span></button>`;
function webHole(o,k){o.innerHTML='<div class="whole" id="whole">여는 중</div>';holeSee.disconnect();holeSee.observe($('whole'));const f=$('wform');if(f)f.onsubmit=e=>{e.preventDefault();post('webGo',{w:wid(paneOf(),k),v:'address',t:$('waddr').value});$('waddr').blur()};drawPick();webPaint(k)}
function webPaint(k){const d=WEB[wid(paneOf(),k)]||{},a=$('waddr');if(a&&document.activeElement!==a)a.value=d.u||k;const b=n=>document.querySelector(`#pmain [data-wb="${n}"]`);
 if(b('back')){b('back').disabled=!d.b;b('next').disabled=!d.f;const r=b('reload');r.dataset.stop=d.l?'1':'';r.innerHTML=svgi(d.l?WI.stop:WI.reload)}
 const p=b('pick');if(p){p.setAttribute('aria-pressed',!!d.p);p.querySelector('span').textContent=d.p?'그만 찍기':'찍기'}
 const h=$('whint');if(h){h.className='whint'+(d.bad?' bad':'');h.textContent=d.bad||(d.p?'고칠 곳을 누르세요. ↑ 는 바깥 요소, Esc 는 그만두기':'')}
 const t=document.querySelector('#pmain .ptab.on [data-tab]');if(t&&isWeb(k)&&d.t)t.textContent=d.t}
function webInfo(d){const bad=d.bad,old=WEB[d.w]||{};WEB[d.w]=bad&&d.u===undefined?Object.assign(old,{bad}):Object.assign(d,{bad:bad||(d.l||d.u!==old.u?'':old.bad)});const q=paneOf();if(q.on&&q.w&&q.w[q.on]===d.w)webPaint(q.on)}
/* 찍은 요소: 막대 아래에 메모 칸을 띄움 */
function picked(d){const q=paneOf();if(!q.on||!q.w||q.w[q.on]!==d.w)return;PICK=Object.assign(d,{k:q.on,t:''});drawPick();const x=$('npt');if(x)x.focus()}
function drawPick(){const el=$('npick');if(!el)return;const d=PICK&&PICK.k===paneOf().on?PICK:null;el.hidden=!d;if(!d){el.innerHTML='';syncWeb();return}
 el.innerHTML=`${d.th?`<img src="${esc(d.th)}" alt="찍은 화면">`:''}<div><p><code>${esc(d.tag)}</code> ${esc(d.label||'')}</p><textarea class="ntx" id="npt" aria-label="이 요소를 어떻게 바꿀지" placeholder="어떻게 바꿀까요?">${esc(d.t)}</textarea><div class="nbt"><small>Enter 는 담기, ⌘Enter 는 바로 보내기</small><button data-np="no">취소</button><button data-np="add">메모에 담기</button><button class="on" data-np="send">바로 보내기</button></div></div>`;
 const x=$('npt');x.oninput=()=>{PICK.t=x.value};noteKeys(x,()=>pickDone('add'),()=>pickDone('send'),()=>pickDone('no'));syncWeb()}
function pickDone(w){const d=PICK;if(!d)return;if(w==='no'){PICK=null;drawPick();return}const t=d.t.trim();if(!t){$('npt').focus();return}const n={id:nid(),kind:'element',url:d.url,sel:d.sel,tag:d.tag,label:d.label||'',detail:d.detail,img:d.img||'',th:d.th||'',t};PICK=null;drawPick();if(w==='send')post('notesSend',{k:pk(),v:[n]});else addNote(n)}
function noteKeys(x,add,send,no){x.onkeydown=e=>{if(e.isComposing||e.keyCode===229)return;if(e.key==='Enter'&&e.metaKey){e.preventDefault();e.stopPropagation();send()}else if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();add()}else if(e.key==='Escape'){e.preventDefault();e.stopPropagation();no()}}}
$('pane').addEventListener('click',e=>{const t=e.target,k=paneOf().on;const np=t.closest('[data-np]');if(np){pickDone(np.dataset.np);return}
 const b=t.closest('[data-wb]');if(!b||!k)return;const w=wid(paneOf(),k),v=b.dataset.wb;if(v==='pick'){const on=!(WEB[w]||{}).p;if(on)PICK=null,drawPick();post('webPick',{on})}else if(v==='out'){(WEB[w]||{}).u?post('webGo',{w,v}):post('link',{url:k})}else post('webGo',{w,v:v==='reload'&&b.dataset.stop?'stop':v})});

/* ===== 메모: 대화마다 모아 두고 한 번에 보냄 ===== */
const NOTES={};let NEDIT=null,trayOpen=false,noteN=0;
const nid=()=>'n'+Date.now().toString(36)+(++noteN);
const notesOf=()=>NOTES[pk()]||(NOTES[pk()]=[]);
function loadNotes(d){if(!d.home&&!NOTES[d.id]&&d.notes)NOTES[d.id]=d.notes;drawTray()}
function keepNotes(){const k=pk();if(k!=='new')post('notes',{k,v:NOTES[k]||[]});drawTray()}
function addNote(n){notesOf().push(n);keepNotes()}
function dropNote(id){NOTES[pk()]=notesOf().filter(n=>n.id!==id);keepNotes();if(pview==='diff')redrawDiff()}
function sendAllNotes(){const v=notesOf();if(v.length)post('notesSend',{k:pk(),v})}
function notesSent(d){if(!NOTES[d.k])return;NOTES[d.k]=NOTES[d.k].filter(n=>!d.ids.includes(n.id));if(d.k==='new')NOTES.new=[];else post('notes',{k:d.k,v:NOTES[d.k]});trayOpen=false;drawTray();redrawDiff()}
function drawTray(){const el=$('ntray'),v=notesOf();el.hidden=!v.length||!someOpen(paneOf());if(!v.length){el.innerHTML='';return}
 el.innerHTML=(trayOpen?'<ol>'+v.map(n=>`<li><button class="go" data-ng="${n.id}" title="${esc(n.t)}"><small>${esc(n.kind==='line'?baseName(n.p)+' '+n.from+'줄':n.tag)}</small>${esc(n.t)}</button><button class="pb" data-nd="${n.id}" aria-label="메모 지우기" title="메모 지우기">${PIC.x}</button></li>`).join('')+'</ol>':'')+`<header><b>AI에게 보낼 메모 ${v.length}개</b><button class="nb" data-nt="list" aria-expanded="${trayOpen}">${trayOpen?'접기':'보기'}</button><button class="nb on" data-nt="send">모두 보내기</button></header>`;syncWeb()}
$('ntray').addEventListener('click',e=>{const t=e.target,a=t.closest('[data-nt]');if(a){if(a.dataset.nt==='send')sendAllNotes();else{trayOpen=!trayOpen;drawTray()}return}
 const d=t.closest('[data-nd]');if(d){dropNote(d.dataset.nd);return}const g=t.closest('[data-ng]');if(g){const n=notesOf().find(x=>x.id===g.dataset.ng);if(!n)return;if(n.kind==='line'){openSide(n.p);pview='diff';drawPane();setTimeout(()=>{const c=document.querySelector(`[data-nc="${n.id}"]`);if(c)c.scrollIntoView({block:'center'})},60)}else openSide(isPageUrl(n.url)||n.url)}});
/* 파일 미리보기에서 찍은 메모는 주소가 file:// 라 열린 탭으로 돌아감 */
const isPageUrl=u=>u.startsWith('file:')?paneOf().tabs.find(k=>u.endsWith(encodeURI(k)))||decodeURI(u.slice(7)):null;

/* 바뀐 점: 줄 번호와 메모 단추. 번호는 바뀐 뒤 기준이고 지운 줄만 고치기 전 번호 */
function diffLines(dif){const out=[];let o=0,n=0;for(const x of dif.split('\n')){if(/^(diff --git|index |--- |\+\+\+ |new file|deleted file|similarity|rename |old mode|new mode)/.test(x)&&!o&&!n)continue;const h=/^@@ -(\d+)(?:,\d+)? \+(\d+)/.exec(x);if(h){o=+h[1];n=+h[2];out.push({c:'hunk',x});continue}if(x[0]==='\\'||(!o&&!n))continue;if(x[0]==='+')out.push({c:'new',n:n++,x:x.slice(1)});else if(x[0]==='-')out.push({c:'gone',n:o++,x:x.slice(1)});else if(x!==''){out.push({c:'',n:n++,x:x.slice(1)});o++}}return out}
/* 파일이 바뀌어 줄이 밀렸으면 같은 글이 있는 가장 가까운 줄로 옮김. 못 찾으면 -1 */
function findLine(rows,n){const first=n.code.split('\n')[0],ok=r=>r.c!=='hunk'&&(r.c==='gone')===!!n.gone&&r.x===first;let at=rows.findIndex(r=>ok(r)&&r.n===n.from);if(at>=0)return at;let best=1e9;rows.forEach((r,i)=>{if(ok(r)&&Math.abs(r.n-n.from)<best){best=Math.abs(r.n-n.from);at=i}});return at}
function noteCard(n,lost){return `<div class="ncard" data-nc="${n.id}">${lost?'<small>이 메모를 단 줄이 없어졌어요</small>':n.to>n.from?`<small>${n.from}줄부터 ${n.to}줄</small>`:''}<p>${esc(n.t)}</p><div class="nx"><button data-ne="${n.id}">고치기</button><button data-nr="${n.id}">지우기</button></div></div>`}
function noteBox(){return `<div class="ncard"><textarea class="ntx" id="nlt" aria-label="${NEDIT.from}줄 메모" placeholder="이 줄을 어떻게 바꿀까요?">${esc(NEDIT.t)}</textarea><div class="nbt"><small>${NEDIT.to>NEDIT.from?`${NEDIT.from}줄부터 ${NEDIT.to}줄. `:''}⇧ 를 누른 채 다른 줄의 + 를 누르면 여러 줄</small><button data-nl="no">취소</button><button class="on" data-nl="add">담기</button></div></div>`}
let DROWS=[];
function drawDiff(o,k,dif){const rows=DROWS=diffLines(dif),mine=notesOf().filter(n=>n.kind==='line'&&n.p===k),at=new Map(),lost=[];
 mine.forEach(n=>{if(NEDIT&&NEDIT.id===n.id)return;const i=findLine(rows,n);if(i<0){lost.push(n);return}const d=rows[i].n-n.from;if(d){n.from+=d;n.to+=d}let e=i;while(e+1<rows.length&&rows[e+1].c!=='hunk'&&rows[e].n<n.to)e++;(at.get(e)||at.set(e,[]).get(e)).push(n)});
 const ed=NEDIT&&NEDIT.k===k?NEDIT:null;
 o.innerHTML='<div class="pcode dn">'+lost.map(n=>noteCard(n,true)).join('')+rows.map((r,i)=>`<div class="${r.c}${ed&&i>=ed.a&&i<=ed.b?' pickd':''}">${r.c==='hunk'?'<i></i>':`<button class="nadd" data-na="${i}" aria-label="${r.n}줄에 메모">+</button><i>${r.n}</i>`}<span>${esc(r.x)||' '}</span></div>`+(at.get(i)||[]).map(n=>noteCard(n)).join('')+(ed&&ed.b===i?noteBox():'')).join('')+(rows.length?'':'<h4>바뀐 줄이 없어요</h4>')+'</div>';
 o.style.setProperty('--nw',o.clientWidth+'px');const x=$('nlt');if(x){x.oninput=()=>{NEDIT.t=x.value};noteKeys(x,lineDone,()=>{if(lineDone())sendAllNotes()},()=>{NEDIT=null;redrawDiff()});x.focus();x.setSelectionRange(x.value.length,x.value.length)}}
function redrawDiff(){const k=paneOf().on,o=$('pbody');if(!k||!o||!o.querySelector('.pcode.dn')||!FILES[k]||!FILES[k].diff)return;const top=o.scrollTop,left=o.scrollLeft;drawDiff(o,k,FILES[k].diff);o.scrollTop=top;o.scrollLeft=left}
function lineDone(){const e=NEDIT;if(!e)return false;const t=e.t.trim();if(!t){const x=$('nlt');if(x)x.focus();return false}const code=DROWS.slice(e.a,e.b+1).filter(r=>r.c!=='hunk').map(r=>r.x).join('\n'),n={id:e.id||nid(),kind:'line',p:e.k,from:e.from,to:e.to,gone:e.gone,code,t};const l=notesOf(),i=l.findIndex(x=>x.id===n.id);i<0?l.push(n):l[i]=n;NEDIT=null;keepNotes();redrawDiff();return true}
$('pane').addEventListener('click',e=>{const t=e.target,k=paneOf().on;const a=t.closest('[data-na]');if(a){const i=+a.dataset.na,r=DROWS[i];
  // ⇧: 시작한 줄부터 이 줄까지. 같은 쪽(지운 줄끼리, 남은 줄끼리)이고 사이에 끊긴 곳이 없을 때만.
  if(e.shiftKey&&NEDIT&&NEDIT.k===k){const lo=Math.min(NEDIT.a,i),hi=Math.max(NEDIT.b,i),part=DROWS.slice(lo,hi+1);if(part.every(x=>x.c!=='hunk'&&(x.c==='gone')===NEDIT.gone)){NEDIT.a=lo;NEDIT.b=hi;NEDIT.from=DROWS[lo].n;NEDIT.to=DROWS[hi].n;redrawDiff();return}}
  NEDIT={k,a:i,b:i,from:r.n,to:r.n,gone:r.c==='gone',t:NEDIT&&NEDIT.k===k&&!NEDIT.id?NEDIT.t:''};redrawDiff();return}
 const l=t.closest('[data-nl]');if(l){if(l.dataset.nl==='add')lineDone();else{NEDIT=null;redrawDiff()}return}
 const d=t.closest('[data-nr]');if(d){dropNote(d.dataset.nr);return}
 const x=t.closest('[data-ne]');if(x){const n=notesOf().find(y=>y.id===x.dataset.ne);if(!n)return;const i=findLine(DROWS,n);if(i<0)return;let b=i;while(b+1<DROWS.length&&DROWS[b+1].c!=='hunk'&&DROWS[b].n<n.to)b++;NEDIT={id:n.id,k,a:i,b,from:n.from,to:n.to,gone:!!n.gone,t:n.t};redrawDiff()}});

/* ===== PR ===== */
const PRS={};let prT=0;
function prAsk(){clearTimeout(prT);const g=GIT[pk()];if(paneOf().side!=='retto:git'||!g||!g.repos)return;g.repos.forEach(r=>{if(!r.err)post('pr',{root:r.root})})}
function prInfo(d){PRS[d.root]=d;const el=[...document.querySelectorAll('.prb')].find(x=>x.dataset.root===d.root);if(el)el.innerHTML=prHtml(d);
 // 검사가 도는 동안에는 30초마다 다시 봄.
 if(el&&d.pr&&d.pr.checks.some(c=>c.s==='wait')){clearTimeout(prT);prT=setTimeout(()=>{if(document.contains(el)&&!$('pside').hidden)post('pr',{root:d.root,force:true})},30000)}}
const PRN={open:'열림',draft:'초안',merged:'합쳐짐',closed:'닫힘'};
function prHtml(d){if(!d)return '<p>PR 확인하는 중</p>';if(d.why)return `<p>${esc(d.why)}</p><div class="pa"><button data-pr="again">다시 확인</button></div>`;const p=d.pr;
 if(!p)return '<p>이 브랜치에는 아직 PR이 없어요</p><div class="pa"><button data-pr="make">PR 만들어 달라고 하기</button></div>';
 const live=p.s==='open'||p.s==='draft',by=s=>p.checks.filter(c=>c.s===s),fail=by('fail'),wait=by('wait'),ok=by('ok');
 return `<div class="pt"><span class="prs ${p.s}">${PRN[p.s]}</span><a data-href="${esc(p.u)}" title="${esc(p.t)}">#${p.n} ${esc(p.t)}</a><button class="pb" data-pr="again" aria-label="PR 다시 확인" title="PR 다시 확인">${svgi(WI.reload)}</button></div>`
 +(live&&d.behind?'<p>이 맥의 커밋과 PR이 달라요. push 나 pull 이 필요할 수 있어요</p>':'')+(live&&p.cf?'<p class="bad">기본 브랜치와 충돌이 있어요</p>':'')
 +(p.checks.length?`<p>검사 ${p.checks.length}개: ${[fail.length?`실패 ${fail.length}`:'',wait.length?`도는 중 ${wait.length}`:'',ok.length?`통과 ${ok.length}`:''].filter(Boolean).join(', ')||'건너뜀'}</p><ul>${[...fail,...wait].map(c=>`<li><i class="prd ${c.s}"></i><span title="${esc(c.n)}">${esc(c.n)}</span>${c.u?`<button data-href="${esc(c.u)}">보기</button>`:''}</li>`).join('')}</ul>`:live?'<p>도는 검사가 없어요</p>':'')
 +(live&&p.rv?`<p>${{approved:'리뷰에서 승인됐어요',changes:'리뷰에서 고쳐 달라고 했어요',waiting:'리뷰를 기다리는 중이에요'}[p.rv]}</p>`:'')
 +(p.comments.length?`<p>안 끝난 리뷰 ${p.comments.length}개</p><ul>${p.comments.slice(0,8).map(c=>`<li><i class="prd wait"></i><span>${esc(c.w)}${c.p?', '+esc(c.p):''}</span>${c.u?`<button data-href="${esc(c.u)}">보기</button>`:''}</li><blockquote>${esc(c.t)}</blockquote>`).join('')}</ul>${p.comments.length>8?`<p>나머지 ${p.comments.length-8}개는 GitHub에서 볼 수 있어요</p>`:''}`:'')
 +(live&&(fail.length||p.comments.length)?`<div class="pa">${fail.length?'<button class="on" data-pr="checks">실패한 검사 고쳐 달라고 하기</button>':''}${p.comments.length?`<button class="${fail.length?'':'on'}" data-pr="review">리뷰 반영해 달라고 하기</button>`:''}</div>`:'')}
$('pside').addEventListener('click',e=>{const h=e.target.closest('.prb [data-href]');if(h){e.preventDefault();post('link',{url:h.dataset.href});return}const b=e.target.closest('[data-pr]');if(!b)return;const root=b.closest('.prb').dataset.root,v=b.dataset.pr;
 if(v==='again'){b.closest('.prb').innerHTML=prHtml(null);post('pr',{root,force:true})}else{post('prSend',{root,v});b.disabled=true;setTimeout(()=>{b.disabled=false},1500)}});

/* ===== 되감을 때 파일도 ===== */
function cpInfo(d){if(d.k!==pk())return;const m=document.querySelector(`.msg.editing[data-n="${d.n}"]`),b=m&&m.querySelector('.bub');if(!b||b.querySelector('.cpf')||!d.ok||!d.files.length)return;const n=d.files.length;
 b.querySelector('.redob').insertAdjacentHTML('beforebegin',`<label class="cpf"><input type="checkbox" data-cpf checked>파일 ${n}개도 이 말을 보낼 때로 되돌리기</label><div class="cpl">${esc(d.files.slice(0,6).join(', '))}${n>6?` 외 ${n-6}개`:''}. 커밋은 지우지 않고, 다시 살릴 수 있어요.</div>`);
 const s=b.querySelector('.redon'),old=s.textContent,cut=old.replace(' 이미 고친 파일은 그대로 남아요.',''),x=b.querySelector('[data-cpf]');const say=()=>{s.textContent=x.checked?cut:old};x.onchange=say;say()}
function resend(m){const x=m&&m.querySelector('textarea.redo');if(!x||!x.value.trim())return;const c=m.querySelector('[data-cpf]');m.querySelectorAll('button').forEach(b=>{if(b.dataset.resend!==undefined)b.disabled=true});setTimeout(()=>m.querySelectorAll('[data-resend]').forEach(b=>{b.disabled=false}),1500);post('redo',{text:x.value,n:+m.dataset.n,files:!!(c&&c.checked)})}
function filesRestored(id){if(pk()!==id)return;staleFiles();drawPane();post('git')}
"""#
