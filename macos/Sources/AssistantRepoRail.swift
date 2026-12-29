import Foundation

// 왼쪽 레포 막대. 레포마다 동그란 동물 얼굴 하나. 누르면 그 레포 대화만 보고, 한 번 더 누르거나 우클릭하면 동물을 바꿈.
// 답하는 중인 대화가 있는 레포는 테두리 고리가 돎. 얼굴 그림은 작업 모아보기와 같은 폴더의 SVG 를 쓰고, 앱과 레포에는 넣지 않음.

/// 레포마다 정한 동물. 고르지 않은 레포는 이름으로 하나를 정해 저장하고, 대화가 없어져도 지우지 않음.
final class AssistantRepoFaces {
    static let key = "RettoRepoFaces"
    private let folder: URL
    private let defaults: UserDefaults?
    private let names: [String]
    private var saved: [String: String]
    private var sent: Set<String> = []

    /// defaults 가 nil 이면 저장하지 않음(미리보기, 검사).
    init(folder: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Retto/task-faces"),
         defaults: UserDefaults? = assistantDefaults) {
        self.folder = folder
        self.defaults = defaults
        names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".svg") }.map { String($0.dropLast(4)) }.sorted()
        saved = defaults?.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    /// 웹 화면을 다시 불러오면 그림도 처음부터 보냄.
    func reset() { sent = [] }

    func faces(for repos: [String]) -> [String: String] {
        guard !names.isEmpty else { return [:] }
        // 지금 목록에 없는 레포의 동물도 피해서, 그 레포가 돌아와도 겹치지 않게 함.
        let next = assistantAssignFaces(saved.keys.sorted() + repos.filter { saved[$0] == nil }, names: names, previous: saved)
        if next != saved { saved = next; defaults?.set(saved, forKey: Self.key) }
        return next.filter { repos.contains($0.key) }
    }

    func choose(_ face: String, for repo: String) {
        guard !repo.isEmpty, names.contains(face) else { return }
        saved[repo] = face
        defaults?.set(saved, forKey: Self.key)
    }

    /// 아직 보내지 않은 그림만.
    func art(_ wanted: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for name in Set(wanted) where names.contains(name) && !sent.contains(name) {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".svg")) else { continue }
            out[name] = "data:image/svg+xml;base64," + data.base64EncodedString()
            sent.insert(name)
        }
        return out
    }

    /// 고르는 창에 보일 모든 동물.
    func all() -> [String: Any] { ["names": names, "art": art(names)] }
}

func assistantRepoFacesSelfTest() -> Bool {
    let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent("retto-repo-faces-\(UUID().uuidString)")
    let suite = "retto-repo-faces-\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { return false }
    defer { try? fm.removeItem(at: folder); defaults.removePersistentDomain(forName: suite) }
    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in ["bear", "cat", "dog"] { try? "<svg/>".write(to: folder.appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8) }
    let faces = AssistantRepoFaces(folder: folder, defaults: defaults)
    let first = faces.faces(for: ["a", "b"])
    let own = Set(first.values).count == 2
    let other = ["bear", "cat", "dog"].first { !first.values.contains($0) } ?? ""
    faces.choose(other, for: "a"); faces.choose("없는 동물", for: "b")
    let picked = faces.faces(for: ["a", "b"]) == ["a": other, "b": first["b"] ?? ""]
    // 목록에서 잠깐 빠졌다 돌아와도, 다시 켜도 고른 동물이 남음.
    _ = faces.faces(for: ["b"])
    let kept = AssistantRepoFaces(folder: folder, defaults: defaults).faces(for: ["a"])["a"] == other
    let apart = faces.faces(for: ["c"])["c"].map { $0 != other && $0 != first["b"] } == true
    let once = faces.art(["bear"]).count == 1 && faces.art(["bear"]).isEmpty && (faces.all()["art"] as? [String: String])?.count == 2
    let none = AssistantRepoFaces(folder: folder.appendingPathComponent("none"), defaults: nil).faces(for: ["a"]).isEmpty
    print("assistant repo faces: own \(own), picked \(picked), kept \(kept), apart \(apart), once \(once), none \(none)")
    return own && picked && kept && apart && once && none
}

let assistantRepoRailCSS = #"""
/* 왼쪽 레포 막대와 카드 없는 대화 목록(2026-12-29 luxia, 시안 4번) */
#win{--lbg:#F7FBFC;--link:#263F48;--lsub:#567480;--lon:#D3ECEE;--lhov:#E8F3F5;--lrail:#1C7F88}
#win[data-t="노을"]{--lbg:#FFFAF4;--lon:#FBE3CC;--lhov:#FBF0E4;--lsub:#76655A;--link:#3F342E}
#win[data-t="밤"]{--lbg:#19343D;--link:#E9F5F4;--lsub:#A3C6CB;--lon:#2D5863;--lhov:#234650;--lrail:#0F2A33}
#win .side{padding:50px 8px 10px 66px;background:var(--lbg);color:var(--link)}
#win .side:before{display:none}
#win .pad{padding:0}
#win .side .sign{position:static;transform:none;display:flex;align-self:flex-start;max-width:calc(100% - 76px);height:34px;padding:0 4px 0 8px;background:none;box-shadow:none;border-radius:10px;cursor:pointer}
#win .sign b{padding:0;font-size:20px;line-height:34px;color:var(--link)}
#win .sign:hover{background:var(--lhov)}#win .sign:after{border-color:var(--lsub)}#win .sign.other:before{display:none}
#win .mrow{position:absolute;right:0;top:0;flex-direction:row-reverse;gap:4px}
#win .mrow #new{flex:none;width:34px;height:34px;min-width:34px;display:grid;place-items:center;border-radius:11px;background:#1C7F88}
#win .mrow #new:hover{background:#176C74}#win .mrow #new::before{display:none}#win .mrow #new span{display:none}
#win .mrow #new svg.i{display:block;width:17px;height:17px;stroke:#fff;stroke-width:2.8}
#win :is(#tog,.mfind,.lhd [data-l="opt"]){color:var(--lsub)}#win :is(#tog,.mfind,.lhd [data-l="opt"]):hover{background:var(--lhov)}
#win .lhd{margin:6px 0 4px;color:var(--lsub)}#win .lhd>span{padding-left:2px}
#win .base{display:none}
#win #list{margin:0;padding:0 0 8px}
#win #list .day{color:var(--lsub)}#win .wsb,#win .wsb :is(svg,em),#win .wsadd,#win .arch,#win .lnone{color:var(--lsub)}
#win .wsb:hover,#win .wsadd:hover,#win .arch:hover{background:var(--lhov)}#win .arch{border-color:var(--lon)}#win .wsl{border-left-color:var(--lon)}
#win #list .rowb{background:none;color:var(--link);padding:6px 8px 7px;margin-bottom:2px;border-radius:11px}
#win #list .rowb .tx small{font-size:13.4px;line-height:17px;color:var(--lsub)}
#win #list .rowb:hover{background:var(--lhov)}
#win #list .rowb.on,#win #list .rowb.on:hover,#win #list .rowb:active{background:var(--lon)}
#win #list .rowb:is(.on,.un) .nm{font-weight:700}
/* 막대 */
.rrail{position:absolute!important;left:0;top:46px;bottom:0;width:58px;display:flex;flex-direction:column;align-items:center;padding:0 0 10px;border-radius:0 18px 0 0;background:var(--lrail)}
.rrl{flex:0 1 auto;min-height:0;width:100%;display:flex;flex-direction:column;align-items:center;gap:13px;padding:13px 0 9px;overflow:hidden auto;scrollbar-width:none}.rrl::-webkit-scrollbar{display:none}
.rk{position:relative;flex:none;display:grid;place-items:center;width:38px;height:38px;border-radius:50%;background:var(--c,#fff);color:#3D3426;font:400 18px/1 Jua,ui-rounded,sans-serif}
.rk.all{--c:#14646C;color:#fff;font-size:15px}.rk.none{--c:#D5E4E6;color:#2F4F58;font-size:13px}#win[data-t="밤"] .rk.all{--c:#2D5863}
.rk img{width:30px;height:30px;object-fit:contain;pointer-events:none}
.rk:hover img{transform:scale(1.08)}
/* 고리: 고른 레포는 흰 고리, 답하는 중이면 노란 조각이 돎 */
.rk:before{content:"";position:absolute;inset:-5px;border-radius:50%;border:3px solid transparent}
.rk.on:before{border-color:#fff}
.rk.run:before{border-color:rgba(255,255,255,.3);border-top-color:#FFD75E;border-right-color:#FFD75E;animation:rkspin 1.1s linear infinite}
.rk.run.on:before{border-color:#fff;border-top-color:#F0962E;border-right-color:#F0962E}
@keyframes rkspin{to{transform:rotate(360deg)}}
.rk u{position:absolute;right:-7px;top:-7px;min-width:18px;height:18px;padding:0 4px;border-radius:9px;background:#C6452B;color:#fff;font:700 12px/18px ui-rounded,sans-serif;text-align:center;text-decoration:none}
.rk:focus-visible,.rface:focus-visible{outline:3px solid #FFD75E;outline-offset:6px}
.radd{flex:none;display:grid;place-items:center;width:38px;height:38px;margin-top:4px;border-radius:50%;border:2px dashed #7DBCC1;color:#E3F6F5}.radd:hover{background:rgba(255,255,255,.14)}
.radd svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:2.6;stroke-linecap:round}
#win .rrail #set{margin-top:auto;color:#E3F6F5}#win .rrail #set:hover{background:rgba(255,255,255,.14)}
/* 접은 목록: 막대만 남김 */
#win.shut .side{padding:84px 10px 10px;background:var(--lrail)}#win.shut .rrail{top:166px;width:88px;border-radius:0}
#win.shut .mrow{position:static;flex-direction:column}#win.shut .sign{display:none}#win.shut :is(#tog,.mfind){color:#E3F6F5}#win.shut :is(#tog,.mfind):hover{background:rgba(255,255,255,.14)}
#win.shut .mrow #new{background:#F7FBFC}#win.shut .mrow #new svg.i{stroke:#1C6B73}
/* 동물 고르기 */
.rpick{position:fixed;z-index:41;left:66px;top:50px;width:350px;max-height:min(460px,calc(100vh - var(--dock) - 66px));min-height:180px;display:flex;flex-direction:column;border-radius:20px;background:#FFFDF6;box-shadow:0 12px 34px rgba(20,60,70,.32);color:#3F342A}.rpick[hidden]{display:none}
.rpick h2{flex:none;margin:0;padding:13px 17px 9px;font:400 18px/24px Jua,ui-rounded,sans-serif;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.rpick p{margin:0;padding:0 17px 17px;font-size:14.5px;line-height:21px}
.rgrid{min-height:0;overflow-y:auto;display:grid;grid-template-columns:repeat(6,1fr);gap:7px 0;justify-items:center;padding:5px 12px 15px}
.rface{display:grid;place-items:center;width:46px;height:46px;border-radius:50%;background:#EAF3F1}.rface:hover{background:#D3ECEE}.rface.on{background:#F7D778;box-shadow:0 0 0 3px #1C7F88}.rface img{width:36px;height:36px;object-fit:contain}
@media (prefers-reduced-motion:reduce){.rk.run:before{animation:none}}
"""#

let assistantRepoRailJS = #"""
/* ===== 왼쪽 레포 막대 ===== */
const RART={};let RNAMES=null,RPICK=null;
const RTINT=['#F8E2A0','#CFE0B4','#BFE3DC','#F6CDBF','#D9CDEB','#F3D6E2'],rtint=n=>RTINT[[...n].reduce((a,c)=>(a*31+c.charCodeAt(0))>>>0,7)%RTINT.length];
$('rrail').append($('set'));
function drawRail(){const r=S.rail||{map:{},names:[]};
 const tile=(v,label,cls,inner,style)=>{const cs=S.items.filter(c=>v===null||(v===''?!c.repo:repos(c).includes(v))),run=cs.some(c=>c.busy&&!c.ask),n=v===null?0:cs.filter(needs).length,on=S.scope==null?v===null:S.scope===v;
  const say=label+(run?', 답하는 중':'')+(n?`, 확인 필요 ${n}개`:'');
  return `<button class="rk ${cls}${on?' on':''}${run&&v!==null?' run':''}" ${v===null?'data-rall':`data-r="${esc(v)}"`} aria-pressed="${on}" aria-label="${esc(say)}" title="${esc(say)}${v?(on?'. 누르면 동물 바꾸기':'. 우클릭하면 동물 바꾸기'):''}"${style?` style="--c:${style}"`:''}>${inner}${n?`<u>${n>99?'99+':n}</u>`:''}</button>`};
 const box=$('rrl'),top=box.scrollTop,at=document.activeElement&&box.contains(document.activeElement)?document.activeElement.dataset.r:null;
 const html=tile(null,'전체 레포','all','전체')
  +r.names.map(n=>{const a=RART[r.map[n]];return tile(n,n,'',a?`<img src="${a}" alt="">`:esc([...n][0]||'?'),rtint(n))}).join('')
  +(S.items.some(c=>!c.repo)?tile('','레포 없음','none','없음'):'')+`<button class="radd" data-radd aria-label="레포 추가" title="레포 추가">${svgi('<path d="M12 5v14M5 12h14"/>')}</button>`;
 // 바뀐 것이 있을 때만 다시 그림. 매번 그리면 도는 고리가 처음부터 다시 돎.
 if(box.dataset.h!==html){box.innerHTML=html;box.dataset.h=html;box.scrollTop=top;if(at!=null){const b=[...box.querySelectorAll('[data-r]')].find(x=>x.dataset.r===at);if(b)b.focus()}}
 if(RPICK!==null)drawRpick()}
function rpick(repo){RPICK=repo;$('rpick').hidden=repo===null;if(repo===null)return;post('focusPage');drawRpick();if(!RNAMES)post('repoFaces');else rpickFocus()}
function rpickFocus(){const b=$('rpick').querySelector('.rface.on')||$('rpick').querySelector('.rface');if(b){b.focus();b.scrollIntoView({block:'center'})}}
function drawRpick(){const now=((S.rail||{}).map||{})[RPICK],g=$('rpick').querySelector('.rgrid');
 if(g&&$('rpick').dataset.r===RPICK){g.querySelectorAll('.rface').forEach(b=>{const on=b.dataset.face===now;b.classList.toggle('on',on);b.setAttribute('aria-pressed',on)});return}
 $('rpick').dataset.r=RNAMES&&RNAMES.length?RPICK:'';
 $('rpick').innerHTML=`<h2>${esc(RPICK)} 동물 고르기</h2>`+(!RNAMES?'<p>동물을 불러오는 중이에요</p>':!RNAMES.length?'<p>동물 그림이 아직 없어요. ~/Library/Application Support/Retto/task-faces 폴더에 SVG 그림을 넣고 레토를 다시 켜면 고를 수 있어요.</p>'
  :`<div class="rgrid">${RNAMES.map(n=>`<button class="rface${n===now?' on':''}" data-face="${esc(n)}" aria-pressed="${n===now}" aria-label="${esc(n)}" title="${esc(n)}"><img src="${RART[n]||''}" alt=""></button>`).join('')}</div>`)}
function railFaces(d){Object.assign(RART,d.art);RNAMES=d.names;if(RPICK!==null){$('rpick').dataset.r='';$('rpick').innerHTML='';drawRpick();rpickFocus()}}
$('rrl').onclick=e=>{const b=e.target.closest('button');if(!b)return;if(b.dataset.radd!=null){post('cmd',{c:'addRepo'});return}
 const v=b.dataset.rall!=null?null:b.dataset.r;if(v&&S.scope===v&&!win.classList.contains('shut')){rpick(RPICK===v?null:v);return}
 rpick(null);post('scopeTo',v===null?{}:{v});if(win.classList.contains('shut'))post('toggle')};
$('rrl').oncontextmenu=e=>{const b=e.target.closest('[data-r]');if(!b||!b.dataset.r)return;e.preventDefault();rpick(b.dataset.r)};
$('rpick').onclick=e=>{const b=e.target.closest('[data-face]');if(!b)return;const r=RPICK;rpick(null);post('repoFace',{r,f:b.dataset.face})};
$('rpick').onkeydown=e=>{const d={ArrowLeft:-1,ArrowRight:1,ArrowUp:-6,ArrowDown:6}[e.key];if(!d)return;e.preventDefault();const b=[...$('rpick').querySelectorAll('.rface')],n=b[b.indexOf(document.activeElement)+d];if(n)n.focus()};
document.addEventListener('mousedown',e=>{if(RPICK!==null&&!e.target.closest('#rpick,#rrl,.sign'))rpick(null)});
/* 찾기, 설정처럼 다른 창이 커서를 가져가면 닫음 */
document.addEventListener('focusin',e=>{if(RPICK!==null&&!e.target.closest('#rpick,#rrl,.sign'))rpick(null)});
window.addEventListener('blur',()=>rpick(null));
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&RPICK!==null){e.preventDefault();e.stopPropagation();const r=RPICK;rpick(null);const b=[...document.querySelectorAll('#rrl [data-r]')].find(x=>x.dataset.r===r);if(b)b.focus()}},true);
"""#
