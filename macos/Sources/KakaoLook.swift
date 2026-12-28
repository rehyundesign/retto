import Foundation

// 카톡 탭의 겉모양: 밝은 터미널에 주민이 말한 줄이 "└" 아래로 붙음. 색과 글씨체는 레토 터미널(TCOL)과 같음.
// 읽고 보내는 일은 KakaoBridge 가 함. 여기는 kakaoCSS 뒤에 붙어 모양만 덮어씀.
let kakaoLookCSS = #"""
/* 카톡: 밝은 터미널 */
.kk{background:#FBF6E9;color:#3F2E1F;font-family:ui-monospace,SFMono-Regular,Menlo,"Apple SD Gothic Neo",monospace;font-size:14.5px}
.kk button,.kk input,.kk textarea{font-family:inherit}
.kk[data-v=list] .kkl{order:1}
.kk[data-v=list] .kkh{order:2;flex-wrap:wrap;gap:2px 8px;padding:10px 16px 12px;border-bottom:0;border-top:1.5px dashed #D9CBA6}
.kk[data-v=list] .kkh:focus-within{background:#F1EFD8}
.kk[data-v=list] .kkh:before{content:"찾기 ❯";font-weight:700;color:#3F6B22}
.kk[data-v=list] .kkh:after{content:"↑↓ 고르기   Enter 열기";flex-basis:100%;white-space:pre;font-size:12.5px;color:#75604B}
.kk[data-v=list] .kkh input,.kk[data-v=list] .kkh input:focus{height:28px;padding:0;border:0;border-radius:0;outline:0;background:none;caret-color:#5F8A3A;-webkit-appearance:none}
.kkspin,.kkm>.kkspin{margin:0;padding-top:64px}.kkspin b{display:inline-flex;align-items:center;gap:1ch;font-size:14.5px;font-weight:600;color:#3F6B22}
/* 주민은 그림을 받은 뒤에만 보임(폴더가 없으면 글자 스피너만) */
.kkhop{display:none;width:64px;height:64px;margin:0 auto 14px;background:center/contain no-repeat;transform-origin:50% 100%;animation:kkhop .9s ease-in-out infinite}
@keyframes kkhop{0%,100%{transform:translateY(0) scale(1.06,.93)}18%{transform:translateY(0) scale(.97,1.04)}50%{transform:translateY(-16px) scale(1)}82%{transform:translateY(0) scale(.97,1.04)}}
.kkbr{display:block;width:1ch;height:20px;overflow:hidden;font-style:normal;font-size:18px;font-weight:400;line-height:20px}
.kkbr:before{content:"⠋\A⠙\A⠹\A⠸\A⠼\A⠴\A⠦\A⠧\A⠇\A⠏";display:block;white-space:pre;animation:kkbr .8s steps(10) infinite}
@keyframes kkbr{to{transform:translateY(-200px)}}
@media (prefers-reduced-motion:reduce){.kkhop{animation:none}.kkbr:before{animation-duration:3s}}
.kkl{padding:8px 8px 14px}
.kkr{position:relative;grid-template-columns:42px minmax(0,max-content) minmax(max-content,1fr);gap:3px 10px;align-items:baseline;padding:9px 10px 9px 28px;border-radius:9px}
.kkr:hover{background:#F3EDD9}.kkr:focus,.kkr:focus-visible,.kk:has(#kkq:focus) .kkr:first-child{background:#E6EDCF;outline:0}
.kkr:focus:before,.kk:has(#kkq:focus) .kkr:first-child:before{content:"❯";position:absolute;left:10px;top:10px;font-weight:700;color:#3F6B22}
.kkr .kkp{grid-row:1/4;align-self:start;width:42px;height:42px;border-radius:0;background-color:transparent!important;background-size:contain}
.kkr>i:not(.kkp){display:none}
.kkr time{text-align:left;font-size:12.5px}
.kkr b small:after{content:"명"}
.kkr span{grid-column:2/4;width:0;min-width:100%;font-size:14px;color:#69543F}.kkr span:before,.kkb:before{content:"└ ";color:#8A7A66}
.kkr em{grid-column:2/4;justify-self:start;padding:0 0 0 2ch;border-radius:0;background:none;color:#3F6B22;font-size:13px;text-align:left}.kkr em:before{content:"+ 새 글 "}.kkr em:after{content:"개"}
/* 입력칸: "보내기 ❯" 가 곧 보내기 단추. 보내는 중, 파일 개수도 그 자리에 나옴 */
.kkf{flex-wrap:wrap;align-items:flex-start;gap:0 8px;padding:6px 16px 12px}.kkf:focus-within{background:#F1EFD8}
.kkf [type=submit]{order:-1;padding:0;border-radius:6px;background:none;color:#3F6B22}.kkf [type=submit]:after{content:" ❯"}.kkf [type=submit]:disabled{opacity:1;color:#75604B}.kkf [type=submit]:not(:disabled):hover{text-decoration:underline;text-underline-offset:4px}
.kkf textarea,.kkf textarea:focus{padding:10px 0;border:0;border-radius:0;outline:0;background:none;caret-color:#5F8A3A}
.kkf .kkadd{order:1;width:32px;background:none;color:#3F6B22}.kkf .kkadd:hover{background:#E6EDCF}
.kkf:after{content:"Enter 보내기   ⇧Enter 줄바꿈";order:2;flex-basis:100%;white-space:pre;font-size:12.5px;color:#75604B}
/* 탭 줄의 카톡 자리. 이름 "목록"은 화면 읽기용 */
.ptab.kktab{flex:0 0 auto;max-width:100%;background:none;box-shadow:none;font-family:ui-monospace,SFMono-Regular,Menlo,"Apple SD Gothic Neo",monospace;font-size:14.5px;color:#3F6B22}
.kktab [data-tab]:last-child{flex:0 1 auto;display:flex;align-items:baseline;gap:7px;padding:0 6px;line-height:32px}.kktab b{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-weight:700;color:#3F2E1F}.kktab small{flex:none;font-size:12.5px;font-weight:400;color:#75604B}
.kktab [data-kk=back]{flex:none;display:grid;place-items:center;width:32px;height:32px;border-radius:9px}.kktab [data-kk=back]:hover{background:#E4DAC0}
.kktab [data-kk=back]:before{content:"";width:9px;height:9px;margin-left:4px;border-left:2.2px solid;border-bottom:2.2px solid;border-radius:1px;transform:rotate(45deg)}
.kkout{flex:none;height:30px;padding:0 10px;border-radius:9px;background:#F3E4BF;font-size:13px;font-weight:600;color:#4A3827}.kkout:hover{background:#EBD8A8}.kkout[hidden]{display:none}
.kkm{gap:5px;padding:14px 16px;background:#FBF6E9}
.kkd{align-self:stretch;margin:12px 0 4px;text-align:left;color:#75604B}.kkd:before{content:"# "}
.kkw{margin:9px 0 0;font-size:14px;font-weight:700;color:#3F6B22}
.kkb,.kkb.me{align-self:stretch;flex-direction:row;align-items:baseline;gap:8px;max-width:none}
.kkb:before{flex:none}.kkb small,.kkb.me small{margin-left:auto;padding-left:6px;text-align:right;color:#75604B}
.kkb p,.kkb.me p{padding:0;border-radius:0;background:none}
.kkm>.kkb.me:not(:first-child){margin-top:6px;margin-bottom:6px}
.kkl:focus{outline:0}
.kkb.me{margin-left:-8px;margin-right:-8px;padding:6px 8px;border-radius:9px;background:#E6EDCF}.kkb.me:before{content:"❯";font-weight:700;color:#3F6B22}.kkb.me small{color:#5F4D3B}
.kkb.held{flex-wrap:wrap;background:#FBF0CF}.kkb.held:before{content:"!"}.kkb.held small{flex-basis:100%;margin-left:2ch;text-align:left;color:#5E430A}.kkb.held button{margin-top:5px;padding:3px 9px;border-radius:7px;background:#F3E4BF;font-size:12.5px;font-weight:600;color:#4A3827}
.kkb small i:before{content:"안 읽음 "}.kkb small i{font-weight:600}
/* 사진과 파일 칸(.kkg)은 rehyundesign/retto-kakao 에서 들어옴 */
.kkg,.kkb.me .kkg{padding:0;border-radius:0;background:none}
.kkb:has(.kkg){align-items:flex-start}.kkg div:not(:last-child){margin-bottom:10px}
.kkf{border-top:1.5px dashed #D9CBA6}
"""#

let kakaoLookJS = #"""
/* 고르던 방의 지금 자리. 이름과 인원이 같은 방이 둘 이상이거나 고를 때 그랬으면 마지막 말까지 같아야 함. 하나가 아니면 -1 */
function kkFind(c){const l=KK.rooms||[];if(!c)return -1;let a=l.map((r,i)=>i).filter(i=>kkKey(l[i])===c.k);if(c.d||a.length>1)a=a.filter(i=>l[i].v===c.v);return a.length===1?a[0]:-1}
/* 카톡 목록 방향키. 찾기 칸에서 Enter 는 맨 위 방을 엶. 친 글자의 결과가 아직 안 왔으면 엉뚱한 방이 열리지 않게 기다림 */
$('pane').addEventListener('keydown',e=>{const q=$('kkq'),t=e.target,row=t.closest&&t.closest('[data-kkr]');
 if(!q||(t!==q&&t!==$('kkl')&&!row)||e.isComposing||e.keyCode===229||e.metaKey||e.ctrlKey||e.altKey)return;
 const l=[...document.querySelectorAll('[data-kkr]')],i=row?l.indexOf(row):-1;
 if(e.key==='ArrowDown'){e.preventDefault();(l[row?i+1:t===q?Math.min(1,l.length-1):0]||row||q).focus()}
 else if(e.key==='ArrowUp'&&row){e.preventDefault();(l[i-1]||q).focus()}
 else if(e.key==='Enter'&&t===q){e.preventDefault();if(KK.rooms&&q.value.trim()===KK.q&&l[0])l[0].click()}});
$('pane').addEventListener('focusin',e=>{const b=e.target.closest('[data-kkr]'),r=b&&(KK.rooms||[])[+b.dataset.kkr];if(r)KK.cur={k:kkKey(r),v:r.v,d:KK.rooms.filter(x=>kkKey(x)===kkKey(r)).length>1}});
"""#
