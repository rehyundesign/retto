import Foundation
// Orca 와 VS Code 에서 많이 쓰는 기능을 레토 대화 창에 붙인 화면 쪽.
// 바꾸기, 기호로 가기(⌘⇧O), 덩어리 담기, 파일 기록, 열린 포트, 예약 실행, 작업 메모, 문제 목록.
// AssistantPage.swift 의 화면 안에 끼워 넣음. 같은 함수와 변수를 함께 씀. 앱 쪽 처리는 AssistantWindow.receiveExtra.
let assistantExtrasCSS = #"""
/* 바꾸기 */
.frep{display:flex;gap:6px;margin:0 14px 8px}.frep input{flex:1;min-width:0;height:32px;padding:0 11px;border:1.5px solid #E3D8BC;border-radius:10px;background:#fff;font:inherit;font-size:14.5px;color:#4A3827}.frep input:focus{outline:2px solid #8FB573;outline-offset:0;border-color:transparent}
.frep button,.hk header button,.schi button,.hist .tbar button{flex:none;min-height:30px;padding:0 12px;border-radius:10px;background:#F3E4BF;font-size:14px;font-weight:600}.frep button:hover,.hk header button:hover,.schi button:hover{background:#EBD8A8}
.fnote{margin:0 14px 8px}
/* 덩어리 담기 */
.hkw{padding:6px 0 18px}.hkw>h4{margin:12px 16px 6px;font:600 14px ui-rounded,sans-serif;color:#75604B}
.hk{margin:0 12px 10px;border:1.5px solid #E9DFC5;border-radius:12px;overflow:hidden;background:#fff}.hk header{display:flex;align-items:center;gap:8px;padding:5px 8px 5px 12px;background:#F5EEDC}.hk header code{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:13px;color:#75604B}
.hk .pcode{padding:4px 0;overflow-x:auto}.hk .pcode i{width:22px;padding-right:8px}
/* 파일 기록 */
.hist{padding-bottom:18px}.hrow{display:flex;align-items:baseline;gap:9px;width:100%;padding:7px 16px;text-align:left;font-size:14.5px}.hrow:hover{background:#F0E8D3}.hrow.on{background:#E5EFD6}
.hrow code{flex:none;color:#2A807A;font-size:13px}.hrow span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.hrow small{flex:none;color:#8B7760;font-size:12.5px}
.hdiff{margin:2px 12px 10px;padding:6px 0;border:1.5px solid #E9DFC5;border-radius:12px;background:#fff;overflow-x:auto}.hdiff i{width:10px;padding-right:6px}
/* 열린 포트, 문제 목록 */
.tports,.tprobh{display:flex;flex-wrap:wrap;align-items:center;gap:6px;padding:0 12px 6px}.tports b,.tprobh b{font-size:13px;font-weight:600;color:#75604B}
.tports button{padding:2px 10px;border-radius:9px;background:#DDF1EE;color:#1F5A55;font-size:13.5px;font-weight:600}.tports button:hover{background:#C6E3DE}
.tprobh button{padding:2px 10px;border-radius:9px;background:#FBE6DC;color:#7A2E1D;font-size:13.5px;font-weight:600}.tprobh button.warn{background:#FBF0CF;color:#6B4C0B}.tprobh button:hover{filter:brightness(.96)}
.tprobs{max-height:150px;overflow:auto;margin:0 12px 6px;border:1.5px solid #E9DFC5;border-radius:10px;background:#fff}.tprobs button{display:flex;align-items:baseline;gap:8px;width:100%;padding:4px 10px;text-align:left;font-size:13.5px}.tprobs button:hover{background:#F0E8D3}
.tprobs em{flex:none;font-style:normal;font-weight:700;font-size:12px;color:#A5432F}.tprobs em.warning{color:#8A5F0C}.tprobs em.note{color:#75604B}.tprobs span{flex:none;color:#2A807A}.tprobs small{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:#4A3827;font-size:13.5px}
/* 작업 메모, 예약 실행 */
.memo,.sched{padding:14px 16px 20px}.memo .ntx{min-height:260px;max-height:none}.memo .gnone,.sched .gnone{margin:0 0 10px}
.sched h4{margin:0 0 4px;font:600 15px ui-rounded,sans-serif;color:#4A3827}
.schf{margin:0 0 16px;padding:12px;border-radius:13px;background:#FFFDF6;border:1.5px solid #E9DFC5}.schr{display:flex;flex-wrap:wrap;align-items:center;gap:8px;margin-top:8px}
.schr input[type=time]{height:30px;padding:0 8px;border:1.5px solid #E3D8BC;border-radius:9px;background:#fff;font:inherit;font-size:14px;color:#4A3827}
.schr span{display:flex;gap:3px}.schr label{display:grid;place-items:center;width:28px;height:28px;border-radius:8px;background:#F3EBD6;font-size:13px;cursor:pointer}.schr label:has(input:checked){background:#A5C77F;color:#263D15;font-weight:700}.schr label input{position:absolute;opacity:0;pointer-events:none}
.schr button{margin-left:auto;min-height:30px;padding:0 13px;border-radius:10px;background:#A5C77F;color:#263D15;font-size:14px;font-weight:600}.schr button:disabled{opacity:.45}
.schi{display:flex;align-items:flex-start;gap:6px;padding:10px 0;border-top:1.5px solid #EFE6CF}.schi>div{flex:1;min-width:0}.schi b{font-weight:600;font-size:14.5px}.schi small{display:block;color:#8B7760;font-size:12.5px}.schi p{margin:4px 0 0;font-size:14px;white-space:pre-wrap;overflow-wrap:anywhere;color:#5E4A32}.schi.off b,.schi.off p{opacity:.5}
"""#

let assistantExtrasJS = #"""
/* ===== 바꾸기: 찾기 탭에서 찾은 글을 이 대화 작업 폴더 안에서 모두 바꿈. 몇 곳인지는 앱이 묻고 바꿈 ===== */
function replRow(f){return f.items&&f.items.length&&!f.busy?`<form class="frep" id="frep"><input id="fri" autocomplete="off" spellcheck="false" aria-label="바꿀 글" placeholder="바꿀 글" value="${esc(f.w||'')}"><button type="submit">모두 바꾸기</button></form>`:''}
function replWire(f){const r=$('frep');if(!r)return;const i=$('fri');i.oninput=()=>{f.w=i.value};r.onsubmit=e=>{e.preventDefault();post('replace',{q:f.q,w:i.value})}}
function replaced(d){const f=findOf(d.k),here=pk()===d.k;f.note=d.n?`파일 ${d.n}개를 바꿨어요`:'바꾼 파일이 없어요';
 // 찾기는 지금 대화 것으로 돎. 그사이 대화를 옮겼으면 앞 결과만 지우고 다음에 다시 찾게 함.
 if(d.n&&f.q){if(here){f.busy=true;post('grep',{q:f.q})}else{f.items=null;f.busy=false}}if(pk()===d.k&&paneOf().side==='retto:find')drawFind(d.k);if(d.n)post('git')}

/* ===== 기호로 가기(⌘⇧O): 지금 연 파일의 함수, 클래스, 제목 목록 ===== */
const SYMR=[
 [/^\s*(?:export\s+)?(?:default\s+)?(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)/,'함수'],
 [/^\s*(?:export\s+)?(?:default\s+)?(?:abstract\s+)?class\s+([A-Za-z_$][\w$]*)/,'클래스'],
 [/^\s*(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>/,'함수'],
 [/^\s*(?:export\s+)?(?:declare\s+)?(?:interface|type|enum)\s+([A-Za-z_$][\w$]*)/,'타입'],
 [/^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|fileprivate|internal|open|static|final|override|class|mutating|nonisolated)\s+)*func\s+([A-Za-z_][\w]*)/,'함수'],
 [/^\s*(?:@\w+\s+)*(?:(?:public|private|fileprivate|internal|open|final|indirect)\s+)*(?:class|struct|enum|protocol|extension|actor)\s+([A-Za-z_][\w.]*)/,'타입'],
 [/^\s*(?:async\s+)?def\s+([A-Za-z_]\w*)/,'함수'],
 [/^\s*(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?(?:unsafe\s+)?fn\s+([A-Za-z_]\w*)/,'함수'],
 [/^\s*(?:pub(?:\([^)]*\))?\s+)?(?:struct|enum|trait|mod)\s+([A-Za-z_]\w*)/,'타입'],
 [/^\s*impl(?:<[^>]*>)?\s+([A-Za-z_][\w:<>, ]*?)\s*(?:\{|where|$)/,'구현'],
 [/^func\s+(?:\([^)]*\)\s*)?([A-Za-z_]\w*)/,'함수'],
 [/^\s+(?:static\s+)?(?:async\s+)?(?:get\s+|set\s+)?([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*\{\s*$/,'메서드']];
const SYMSKIP=/^(if|for|while|switch|catch|return|function|else|do|with|elif|match)$/;
function symbolsOf(k){const f=FILES[k];if(!f||f.text==null)return [];const t=(canEdit(k)&&BUF[k]!=null?BUF[k]:f.text)||'',md=/\.(md|markdown|mdx)$/i.test(k),out=[],L=t.split('\n');let fence=false;
 for(let i=0;i<L.length&&i<40000&&out.length<3000;i++){const s=L[i];if(s.length>400)continue;
  if(md){if(/^\s*(```|~~~)/.test(s))fence=!fence;const m=!fence&&s.match(/^(#{1,6})\s+(.+?)\s*#*\s*$/);if(m)out.push({t:m[2],w:'제목',n:i+1,d:m[1].length-1});continue}
  for(const [re,w] of SYMR){const m=s.match(re);if(m&&!SYMSKIP.test(m[1])){out.push({t:m[1].trim(),w,n:i+1,d:Math.min(4,Math.floor(s.match(/^\s*/)[0].replace(/\t/g,'    ').length/4))});break}}}
 return out}
function drawSymPal(){const k=paneOf().on,q=$('palq').value.trim().toLowerCase();
 if(!k||isWeb(k)||isTool(k)||!FILES[k]||FILES[k].text==null){palIt=[];$('pall').innerHTML='<p>옆 보기로 글 파일을 먼저 열어 주세요</p>';return}
 const all=symbolsOf(k),hits=(q?all.filter(s=>s.t.toLowerCase().includes(q)):all).slice(0,400);palIt=hits.map(s=>()=>openAt(k,s.n));palAt=Math.max(0,Math.min(palAt,palIt.length-1));
 $('pall').innerHTML=hits.length?hits.map((s,n)=>`<button data-p="${n}"${n===palAt?' class="on"':''}><span style="padding-left:${q?0:s.d*12}px">${esc(s.t)}<small>${esc(s.w)}</small></span><kbd>${s.n}줄</kbd></button>`).join(''):`<p>${all.length?'맞는 기호가 없어요':'이 파일에서 함수나 제목을 찾지 못했어요'}</p>`;
 const on=$('pall').querySelector('.on');if(on)on.scrollIntoView({block:'nearest'})}

/* ===== 덩어리 담기: 바뀐 파일을 덩어리(@@)마다 커밋에 담거나 뺌. 작업 폴더 안 파일만 ===== */
const HUNK={};
function hunkRows(x){return x.split('\n').slice(1).map(l=>{const c=l[0]==='+'?'new':l[0]==='-'?'gone':'';return `<div class="${c}"><i>${c?l[0]:''}</i><span>${esc(l.slice(1))||' '}</span></div>`}).join('')}
function drawStage(o,k){const h=HUNK[k];if(!h||Date.now()-(h.at||0)>1500){if(!h||!h.wait){HUNK[k]=Object.assign(h||{},{wait:true});post('hunks',{p:k})}}
 if(!h||!h.un){o.innerHTML='<div class="pempty"><b>불러오는 중</b></div>';return}
 const part=(list,st)=>list.map((x,i)=>`<section class="hk"><header><code title="${esc(x.split('\n')[0])}">${esc(x.split('\n')[0])}</code><button data-hk="${st?'u':'s'}:${i}">${st?'빼기':'담기'}</button></header><div class="pcode">${hunkRows(x)}</div></section>`).join('');
 o.innerHTML=`<div class="hkw">${h.err?`<div class="tnote bad">${esc(h.err)}</div>`:''}<h4>아직 안 담은 덩어리 ${h.un.length}개</h4>${part(h.un,false)||'<p class="gnone" style="margin:0 16px">없어요</p>'}<h4>커밋에 담은 덩어리 ${h.st.length}개</h4>${part(h.st,true)||'<p class="gnone" style="margin:0 16px">없어요</p>'}<p class="gnone" style="margin:12px 16px 0">담은 덩어리는 "변경" 도구의 "담은 것만 커밋"으로 커밋해요.</p></div>`}
function hunkInfo(d){HUNK[d.p]={un:d.un||[],st:d.st||[],err:d.err||'',at:Date.now()};const q=paneOf();if(q.on===d.p&&pview==='stage'&&!$('pane').hidden){const top=$('pbody').scrollTop;drawPane();$('pbody').scrollTop=top}if(d.moved)post('git')}
$('pane').addEventListener('click',e=>{const b=e.target.closest('[data-hk]');if(!b)return;const k=paneOf().on,h=HUNK[k];if(!h||!h.un)return;const [w,i]=b.dataset.hk.split(':'),list=w==='u'?h.st:h.un;if(list[+i]==null)return;b.disabled=true;post('stageHunk',{p:k,i:+i,x:list[+i],u:w==='u'})});

/* ===== 파일 기록: 이 파일의 지난 커밋과 커밋마다 바뀐 점 ===== */
const HIST={};
function diffHtml(t){return t.split('\n').map(l=>{const c=/^\+(?!\+\+ )/.test(l)?'new':/^-(?!-- )/.test(l)?'gone':/^@@/.test(l)?'hunk':'';return `<div class="${c}"><i></i><span>${esc(l)||' '}</span></div>`}).join('')}
function drawHist(k){const o=$('pbody'),p=k.slice(11);let h=HIST[p];if(!h){h=HIST[p]={};post('history',{p})}
 if(!h.items){o.innerHTML='<div class="pempty"><b>불러오는 중</b></div>';return}
 o.innerHTML=`<div class="hist"><div class="tbar"><span class="grow" title="${esc(p)}">${esc(shortPath(p))}의 지난 커밋</span><button data-hr>새로고침</button></div>${h.err?`<div class="tnote bad">${esc(h.err)}</div>`:''}`+
  (h.items.length?h.items.map(x=>`<button class="hrow${h.on===x.h?' on':''}" data-hh="${esc(x.h)}" aria-expanded="${h.on===x.h}"><code>${esc(x.h)}</code><span title="${esc(x.t)}">${esc(x.t)}</span><small>${esc(x.a)}, ${esc(x.w)}</small></button>${h.on===x.h?`<div class="pcode hdiff">${h.diff==null?'<h4>불러오는 중</h4>':h.diff?diffHtml(h.diff):'<h4>바뀐 점을 불러오지 못했어요</h4>'}</div>`:''}`).join(''):h.err?'':'<div class="pempty"><b>커밋 기록이 없어요</b>아직 커밋하지 않은 파일이에요.</div>')+'</div>'}
function histInfo(d){HIST[d.p]=Object.assign(HIST[d.p]||{},{items:d.items,err:d.err||''});redrawHist(d.p)}
function histDiff(d){const h=HIST[d.p];if(!h||h.on!==d.h)return;h.diff=d.t;redrawHist(d.p)}
function redrawHist(p){const q=paneOf();if(q.on==='retto:hist:'+p&&!$('pane').hidden){const top=$('pbody').scrollTop;drawTool(q.on);$('pbody').scrollTop=top}}
$('pane').addEventListener('click',e=>{const k=paneOf().on;if(!k||!k.startsWith('retto:hist:'))return;const p=k.slice(11),h=HIST[p];
 if(e.target.closest('[data-hr]')){delete HIST[p];drawTool(k);return}
 const r=e.target.closest('[data-hh]');if(!r||!h)return;const x=r.dataset.hh;if(h.on===x){h.on=null}else{h.on=x;h.diff=null;post('historyShow',{p,h:x})}redrawHist(p)});

/* ===== 열린 포트: 이 대화 폴더에서 돌린 서버가 듣는 포트. 누르면 웹 화면으로 엶 ===== */
function portsInfo(d){const t=termOf(d.k),m=JSON.stringify(d.items||[]);if(t.portSig===m)return;t.portSig=m;t.ports=d.items||[];termHead(d.k)}
function portRow(t){return t.ports&&t.ports.length?`<div class="tports" role="group" aria-label="열린 포트. 누르면 웹 화면으로 열어요"><b>열린 포트</b>${t.ports.map(x=>`<button type="button" data-port="${+x.port}" title="${esc(x.command)} 이 듣는 중. 누르면 웹 화면으로 열어요">localhost:${+x.port}</button>`).join('')}</div>`:''}
setInterval(()=>{if(paneOf().low&&!$('pane').hidden&&!document.hidden)post('ports')},10000);

/* ===== 문제 목록: 마지막 명령 뒤 터미널 출력에서 오류 줄(파일:줄)을 모음. 누르면 그 줄을 엶 ===== */
function probScan(s){const b=s.term.buffer.active,end=b.length,start=Math.max(0,Math.min(end,s.mark||0),end-3000),out=[];
 for(let i=start;i<end;i++){const l=b.getLine(i);if(!l)continue;const x=l.translateToString(true);if(l.isWrapped&&out.length)out[out.length-1]+=x;else out.push(x)}
 const t=out.join('\n');if(t===s.probSent)return;s.probSent=t;post('problems',{k:s.k,t:t.slice(-400000)})}
function probMark(s){const b=s.term.buffer.active;s.mark=b.baseY+b.cursorY}
function problemsInfo(d){const t=termOf(d.k),m=JSON.stringify(d.items||[]);if(t.probSig===m)return;t.probSig=m;t.probs=d.items||[];if(!t.probs.length)t.probOpen=false;termHead(d.k)}
function probRow(t){const l=t.probs||[];if(!l.length)return '';const er=l.filter(x=>x.s==='error').length,wa=l.length-er;
 return `<div class="tprobh"><b>문제</b><button type="button" data-tpo class="${er?'':'warn'}" aria-expanded="${!!t.probOpen}">${er?`오류 ${er}개`:''}${er&&wa?', ':''}${wa?`경고 ${wa}개`:''}</button></div>`+
  (t.probOpen?`<div class="tprobs" role="list">${l.map((x,i)=>`<button type="button" role="listitem" data-pq="${i}" title="${esc(x.p)}:${x.l}"><em class="${esc(x.s)}">${{error:'오류',warning:'경고'}[x.s]||'참고'}</em><span>${esc(x.p.split('/').pop())}:${x.l}</span><small>${esc(x.m)}</small></button>`).join('')}</div>`:'')}
$('pane').addEventListener('click',e=>{const t=e.target,c=pk();
 const pt=t.closest('[data-port]');if(pt){openSide('http://localhost:'+(+pt.dataset.port));return}
 if(t.closest('[data-tpo]')){const T=termOf(c);T.probOpen=!T.probOpen;termHead(c);return}
 const pq=t.closest('[data-pq]');if(pq){const x=(termOf(c).probs||[])[+pq.dataset.pq];if(x)openAt(x.p,x.l)}});

/* ===== 작업 메모: 같은 작업 폴더(브랜치)를 쓰는 대화끼리 같이 쓰는 메모. 레토에게는 보내지 않음 =====
   파일은 작업 폴더마다 하나라, 대화를 옮겨 오면 다시 읽음. 저장 대기는 대화마다 따로 둠 */
const MEMO={},MEMOT={};
function memoFlush(but){for(const c of Object.keys(MEMOT)){if(c===but)continue;const x=MEMOT[c];clearTimeout(x.t);delete MEMOT[c];post('memoSave',{id:x.id,t:x.v})}}
function drawMemo(c){const o=$('pbody');
 if(c==='new'){o.innerHTML='<div class="pempty"><b>대화를 시작하면 메모를 쓸 수 있어요</b>같은 작업 폴더를 쓰는 대화끼리 메모를 같이 봐요.</div>';return}
 let m=MEMO[c];
 // 다른 대화에서 쓰던 글을 먼저 저장한 뒤 읽음(앱은 받은 차례대로 처리함).
 if(!m||(!m.wait&&!MEMOT[c]&&Date.now()-(m.at||0)>2000)){memoFlush(c);m=MEMO[c]=Object.assign(m||{},{wait:true});post('memo')}
 if(m.t==null){o.innerHTML='<div class="pempty"><b>불러오는 중</b></div>';return}
 const old=$('memot');if(old&&o.dataset.memo===c){if(!MEMOT[c]&&old.value!==m.t)old.value=m.t;old.readOnly=!!m.wait;return}
 o.dataset.memo=c;
 o.innerHTML=`<div class="memo"><p class="gnone">${esc(m.where)}. 이 맥에만 저장하고 레토에게는 보내지 않아요.</p><textarea class="ntx" id="memot" aria-label="작업 메모" placeholder="할 일, 확인할 것, 링크를 적어 두세요">${esc(m.t)}</textarea><div class="nbt"><small id="memos" role="status"></small></div></div>`;
 const x=$('memot');x.readOnly=!!m.wait;x.oninput=()=>{m.t=x.value;const p=MEMOT[c];if(p)clearTimeout(p.t);$('memos').textContent='';
  MEMOT[c]={id:m.id,v:m.t,t:setTimeout(()=>{const q=MEMOT[c];if(!q)return;delete MEMOT[c];post('memoSave',{id:q.id,t:q.v});m.at=Date.now();const s=$('memos');if(s)s.textContent='저장했어요'},500)}}}
function memoInfo(d){const m=MEMO[d.k]||(MEMO[d.k]={});m.wait=false;m.at=Date.now();if(MEMOT[d.k]&&m.t!=null)return;Object.assign(m,{t:d.t,where:d.where,id:d.id});if(pk()===d.k&&paneOf().on==='retto:memo'&&!$('pane').hidden)drawTool('retto:memo')}

/* ===== 예약 실행: 정한 시각에 대화로 말을 보냄. 레토 앱이 켜져 있을 때만 ===== */
let SCHED=null;
function drawSched(){const o=$('pbody');if(!SCHED){SCHED={items:null};post('schedList')}const list=SCHED.items,days=['일','월','화','수','목','금','토'],can=C&&!C.home;
 o.innerHTML=`<div class="sched"><h4>정한 시각에 대화로 말 보내기</h4><p class="gnone">레토 앱이 켜져 있을 때 보내요. 그 시각에 맥이 잠자고 있었으면 깨어난 뒤 6시간 안에만 보내요.</p>
 <form id="schf" class="schf"><textarea class="ntx" id="scht" aria-label="보낼 말" placeholder="보낼 말. 예: 어제 커밋을 정리해 줘"></textarea><div class="schr"><input type="time" id="schc" value="09:00" aria-label="시각" required><span role="group" aria-label="요일. 아무것도 고르지 않으면 매일">${days.map((d,i)=>`<label title="${d}요일"><input type="checkbox" value="${i+1}">${d}</label>`).join('')}</span><button type="submit"${can?'':' disabled title="대화를 연 다음 예약할 수 있어요"'}>지금 대화에 예약</button></div></form>`+
 (list==null?'<p class="gnone">불러오는 중</p>':list.length?list.map(x=>`<div class="schi${x.on?'':' off'}"><div><b>${esc(x.label)}</b><small>${esc(x.conv)}${x.last?`, 마지막으로 보낸 때 ${esc(x.last)}`:''}</small><p>${esc(x.text)}</p></div><button data-sch="t:${esc(x.id)}">${x.on?'끄기':'켜기'}</button><button data-sch="d:${esc(x.id)}">지우기</button></div>`).join(''):'<div class="pempty"><b>예약한 말이 없어요</b></div>')+'</div>';
 $('schf').onsubmit=e=>{e.preventDefault();const t=$('scht').value.trim();if(!t){$('scht').focus();return}post('schedAdd',{t,c:$('schc').value,d:[...o.querySelectorAll('.schr input[type=checkbox]:checked')].map(x=>+x.value)})}}
function schedInfo(d){SCHED={items:d.items||[]};if(paneOf().on==='retto:sched'&&!$('pane').hidden)drawTool('retto:sched')}
$('pane').addEventListener('click',e=>{const b=e.target.closest('[data-sch]');if(!b)return;const [w,id]=[b.dataset.sch[0],b.dataset.sch.slice(2)];post(w==='t'?'schedToggle':'schedDel',{id})});
"""#
