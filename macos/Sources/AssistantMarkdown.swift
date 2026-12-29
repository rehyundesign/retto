// 답 글(마크다운)을 화면 글로 바꾸는 부분. 대화, 나란히 보는 대화, md 파일 미리보기가 같이 씀.
//
// 글은 전부 esc 를 거치고, 답에 든 html 은 줄바꿈(<br>)만 받아들임. 바깥 그림은 불러오지 않고 링크로만 보임.

import Foundation

/// 표, 인용, 가로선, 할 일 칸 모양. 색은 답 카드와 코드 상자의 크림색을 따름.
let assistantMarkdownCSS = #"""
.tw{width:fit-content;max-width:100%;margin:8px 0 11px;overflow-x:auto;border:1.5px solid #E2D4AC;border-radius:12px}
.tw table{border-collapse:collapse;overflow-wrap:break-word;line-height:1.45}
.tw th,.tw td{min-width:4.2em;max-width:24em;padding:7px 13px;text-align:left;vertical-align:top;border-bottom:1px solid #E9DDBB}
.tw th{background:#F1E7CB;color:var(--ink2);font-weight:700}.tw tr>*+*{border-left:1px solid #E9DDBB}.tw tbody tr:last-child td{border-bottom:0}
.bub blockquote{margin:0 0 10px;padding:1px 0 1px 13px;border-left:3px solid #D9C48F;color:#75604B}.bub blockquote>:last-child,.bub li>:last-child{margin-bottom:0}
.bub hr{height:0;margin:13px 0;border:0;border-top:1.5px solid #E2D4AC}.bub .mh{margin:12px 0 4px}.bub .mh:first-child,.who+.mh{margin-top:0}
.bub li>ul,.bub li>ol{margin:3px 0 0}.bub li>p{margin:4px 0 0}.bub li.tk{list-style:none}.ck{display:inline-block;width:13px;height:13px;margin:0 7px 0 -19px;border-radius:4px;box-shadow:inset 0 0 0 1.5px #A98F62;vertical-align:-1px}
.ck.on{background:#93B56C url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none' stroke='white' stroke-width='4' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M5 12.500l4.500 4.500L19 7.500'/%3E%3C/svg%3E") center/11px no-repeat;box-shadow:none}
"""#

/// `inl` 은 한 줄 안, `blocks` 는 줄 묶음, `md` 는 전체.
let assistantMarkdownJS = #"""
// 한 줄 안: 코드, 링크, 굵게, 기울임, 취소선. 먼저 끝낸 조각은 번호로 맡겨 두었다가 마지막에 되돌림.
// 맡긴 조각은 [화면 글, 링크 없는 화면 글, 원래 글]. 링크 안에는 링크 없는 쪽을 씀.
const emph=x=>x.replace(/\*\*\*(?=[^\s*])([^\n]*?[^\s*])\*\*\*/g,'<strong><em>$1</em></strong>').replace(/\*\*(?=[^\s*])((?:(?!\*\*)[^\n])+)\*\*/g,'<strong>$1</strong>').replace(/(^|[^*\w])\*(?=[^\s*])([^*\n]*[^\s*])\*(?![\w*])/g,'$1<em>$2</em>').replace(/(^|[^~])~~(?=[^\s~])([^~\n]*[^\s~])~~(?!~)/g,'$1<del>$2</del>');
const JOSA=/^(?:(?:에서|에게|에|으로|로|까지|부터)(?:는|도|만|의)?|은|는|이|가|을|를|의|와|과|랑|이랑|도|만|처럼|보다|하고|이고|라고|이라고|예요|이에요|입니다)$/;
function inl(src){const kept=[],hold=(h,p,raw)=>{kept.push([h,p==null?h:p,raw==null?'':raw]);return '\uE000'+(kept.length-1)+'\uE001'};
 const back=(s,k)=>s.replace(/\uE000(\d+)\uE001/g,(m,i)=>kept[+i][k]),web=(u,h)=>`<a href="#" data-href="${esc(u)}">${h}</a>`;
 let s=String(src).replace(/[\uE000\uE001]/g,'');
 s=s.replace(/\\([\\`*_~|#>\[\]])|(`+)([^\n]*?[^`\n])\2(?!`)/g,(m,e,t,c)=>{if(e)return hold(esc(e),null,e);if(t.length>1)c=c.replace(/^ (.*) $/,'$1');const h='<code>'+esc(c)+'</code>';return hold(fl(c,h),h,m)});
 s=s.replace(/<br\s*\/?>/gi,()=>hold('<br>',' ',' '));
 s=s.replace(/(!?)\[((?:[^\[\]\n]|\[[^\[\]\n]*\])*)\]\((?:<([^>\n]+)>|((?:[^()\s]|\([^()\s]*\))+))(?:\s+"[^"\n]*")?\)/g,(m,pic,t,a,b)=>{const u=back(a||b,2),name=t||(pic?'그림':'');if(!name)return m;
  const text=back(emph(esc(name)),1);if(/^https?:\/\//i.test(u))return hold(web(u,text),text,m);if(u[0]==='#')return hold(text,null,m);
  const key=fileKey(u),linked=fl(key,text);return hold(linked!==text?linked:back(esc(name),2)===esc(u)?text:text+' ('+esc(u)+')',text,m)});
 s=s.replace(/<(https?:\/\/[^\s<>\uE000]+)>/gi,(m,u)=>hold(web(u,esc(u)),esc(u),u));
 s=s.replace(/(^|[^\w\/="'])(https?:\/\/[^\s<>*"\uE000\uE001]+)/gi,(m,a,u)=>{let tail='';const cut=r=>{const x=u.match(r);if(x&&x.index>8){tail=u.slice(x.index)+tail;u=u.slice(0,x.index);return true}};
  // 주소 뒤에 붙은 문장 부호, 짝 없는 괄호, 조사("…/12에서")는 주소가 아님. 한글로 된 주소 칸(/한글)은 그대로.
  while(cut(/[.,;:!?'\]}|~]+$/)||u.split(')').length>u.split('(').length&&cut(/\)$/)||/[A-Za-z0-9)#][가-힣]+$/.test(u)&&JOSA.test(u.match(/[가-힣]+$/)[0])&&cut(/[가-힣]+$/));
  return a+hold(web(u,esc(u)),esc(u),u)+tail});
 return back(emph(esc(s)),0)}
// 파일 링크 주소를 앱이 만든 표의 이름으로: %20 을 풀고, file:// 를 떼고, #L12 는 :12 로. Swift 의 assistantLinkToken 과 같은 규칙.
function fileKey(u){let k=u.replace(/^file:\/\/(localhost)?/,'');try{k=decodeURIComponent(k)}catch(e){}return k.replace(/#L(\d+).*$/,':$1')}
const FENCE=/^(\s*)(`{3,}(?=[^`]*$)|~{3,}(?=[^~]*$))\s*(.*)$/,OPEN=/^([^`]*[^`\s])\s*(`{3,})([\w+-]*)\s*$/,ITEM=/^(\s*)([-*+]|\d{1,9}[.)])(?:\s+(.*)|\s*)$/,RULE=/^\s{0,3}([-*_])(?:\s*\1){2,}\s*$/,SEP=/^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$/;
const pad=x=>x.match(/^\s*/)[0].replace(/\t/g,'    ').length,dedent=(x,n)=>{x=x.replace(/^\s*/,w=>w.replace(/\t/g,'    '));return x.slice(Math.min(n,pad(x)))};
const closes=(x,f)=>{const t=x.trim();return t.length>=f.length&&t===f[0].repeat(t.length)};
// 코드를 여는 줄인지. "글 ```js" 처럼 글 끝에 붙은 것은 닫는 줄이 뒤에 있을 때만.
const opens=(x,L,i)=>{const m=x.match(FENCE);if(m)return m;const o=x.match(OPEN);return o&&L.slice(i+1).some(y=>closes(y,o[2]))?o:null};
// 표 한 줄을 칸으로. 코드 안의 | 와 \| 는 칸을 나누지 않음.
function cells(x){const out=[''];for(const m of x.trim().match(/\\[^]|`[^`]*`|[^]/g)||[]){if(m==='|')out.push('');else out[out.length-1]+=m==='\\|'?'|':m}
 if(!out[0].trim()&&x.trim()[0]==='|')out.shift();if(out.length>1&&!out[out.length-1].trim())out.pop();return out.map(c=>c.trim())}
function table(L,i){if(i+1>=L.length||!L[i].includes('|')||!L[i+1].includes('|')||!SEP.test(L[i+1]))return null;
 const head=cells(L[i]),rule=cells(L[i+1]);if(head.length!==rule.length)return null;
 const at=rule.map(c=>/^:.*-:$/.test(c)?'center':/-:$/.test(c)?'right':''),row=(r,t)=>'<tr>'+head.map((_,n)=>`<${t}${t==='th'?' scope="col"':''}${at[n]?` style="text-align:${at[n]}"`:''}>${inl(r[n]||'')}</${t}>`).join('')+'</tr>';
 // 머리줄이 | 로 시작하면 표 줄도 | 로 시작해야 함. 바로 아래 붙은 목록이나 글은 표가 아님.
 const bar=/^\s*\|/,edge=bar.test(L[i]);let j=i+2,b='';while(j<L.length&&L[j].includes('|')&&!FENCE.test(L[j])&&(edge?bar.test(L[j]):!/^\s*>/.test(L[j])&&cells(L[j]).length>1))b+=row(cells(L[j++]),'td');
 return [`<div class="tw"><table><thead>${row(head,'th')}</thead>${b?`<tbody>${b}</tbody>`:''}</table></div>`,j]}
function codeBox(lang,code){return `<div class="code"><header><span>${esc(lang)||'code'}</span><button class="cpb" data-copy aria-label="코드 복사" title="복사">${COPY}</button></header><pre><code>${esc(code.replace(/\s+$/,''))}</code></pre></div>`}
function mdList(L,i,depth){const first=L[i].match(ITEM),base=pad(L[i]),num=/\d/.test(first[2]),same=m=>num?/\d/.test(m[2])&&m[2].slice(-1)===first[2].slice(-1):!/\d/.test(m[2]);
 const items=[];let j=i,fence=null;
 for(;j<L.length;j++){const x=L[j],it=items[items.length-1];
  if(fence){it.rest.push(x);if(closes(x,fence))fence=null;continue}
  if(!x.trim()){let n=j+1;while(n<L.length&&!L[n].trim())n++;if(n>=L.length)break;const m=L[n].match(ITEM),d=pad(L[n]);if(d>=base+2||m&&d>=base&&same(m)&&!RULE.test(L[n])){it.rest.push('');continue}break}
  const m=x.match(ITEM),d=pad(x);
  if(m&&d<base+2&&!RULE.test(x)){if(d<base||!same(m))break;items.push({text:m[3]||'',rest:[]});const f=opens(m[3]||'',L,j);if(f)fence=f[2];continue}
  if(it&&d>=base+2){it.rest.push(x);const f=x.match(FENCE);if(f)fence=f[2];continue}
  break}
 const h=items.map(it=>{const task=it.text.match(/^\[([ xX])\]\s+(.*)/),deep=Math.min(...it.rest.filter(x=>x.trim()&&pad(x)>=base+2).map(pad),99);
  const body=blocks([task?task[2]:it.text,...it.rest.map(x=>dedent(x,deep))],depth+1).replace(/^<p>([^]*?)<\/p>/,(m,t)=>t);
  return task?`<li class="tk"><i class="ck${task[1]===' '?'':' on'}" role="img" aria-label="${task[1]===' '?'아직':'끝남'}"></i>${body}</li>`:`<li>${body}</li>`}).join('');
 const n=num?parseInt(first[2],10):1;return [num?`<ol${n!==1?` start="${n}"`:''}>${h}</ol>`:`<ul>${h}</ul>`,j]}
function blocks(src,depth){const L=[...src];let out='',para=[];const flush=()=>{if(para.length)out+='<p>'+para.map(inl).join('<br>')+'</p>';para=[]};
 for(let i=0;i<L.length;){const x=L[i];let m;
  if(!x.trim()){flush();i++;continue}
  if(m=x.match(FENCE)){flush();const code=[],f=m[2];let j=i+1;while(j<L.length&&!closes(L[j],f))j++;
   // 닫는 줄이 따로 없으면 글과 붙은 닫는 표시라도 찾음. 그래도 없으면 아직 써지는 중이라 끝까지 코드.
   if(j>=L.length){const k=L.findIndex((y,n)=>n>i&&(y.trim().startsWith(f)||y.trim().endsWith(f)));if(k>0){const y=L[k].trim();if(y.startsWith(f))L.splice(k,1,f,y.slice(f.length).trim());else L.splice(k,1,y.slice(0,-f.length),f);j=L.indexOf(f,k)}}
   for(let n=i+1;n<j&&n<L.length;n++)code.push(dedent(L[n],pad(x)));out+=codeBox(m[3].trim(),code.join('\n'));i=j+1;continue}
  if(!ITEM.test(x)&&!/^\s{0,3}>/.test(x)&&(m=opens(x,L,i))){L.splice(i,1,m[1],m[2]+m[3]);continue}
  const t=table(L,i);if(t){flush();out+=t[0];i=t[1];continue}
  if(m=x.match(/^\s{0,3}(#{1,6})\s+(.*?)(?:\s+#+)?\s*$/)){flush();out+=`<p class="mh" role="heading" aria-level="${m[1].length}"><strong>${inl(m[2])}</strong></p>`;i++;continue}
  if(RULE.test(x)){flush();out+='<hr>';i++;continue}
  if(depth<8&&/^\s{0,3}>/.test(x)){flush();const q=[];while(i<L.length&&/^\s{0,3}>/.test(L[i]))q.push(L[i++].replace(/^\s{0,3}> ?/,''));out+='<blockquote>'+blocks(q,depth+1)+'</blockquote>';continue}
  if(depth<8&&ITEM.test(x)&&x.trim().length>1){flush();const r=mdList(L,i,depth);out+=r[0];i=r[1];continue}
  para.push(x);i++}
 flush();return out}
function md(t){return blocks(String(t||'').replace(/\r\n?/g,'\n').split('\n'),0)}
// 써지는 동안 답을 통째로 다시 그려도, 옆으로 밀어 둔 표와 코드 자리는 지킴.
function putMd(o,t){const q='.tw,.code pre',was=[...o.querySelectorAll(q)].map(x=>x.scrollLeft);o.innerHTML=md(t);if(was.some(x=>x))o.querySelectorAll(q).forEach((x,i)=>{if(was[i])x.scrollLeft=was[i]})}
"""#

/// 답 속 파일 링크 `[이름](경로)` 의 경로를 파일을 찾을 이름으로. 웹 주소와 문서 안 자리(#)는 뺌. 화면의 fileKey 와 같은 규칙.
func assistantLinkToken(_ raw: String) -> String? {
    guard raw.range(of: #"^(https?:|mailto:|#)"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
    var token = raw.replacingOccurrences(of: #"^file://(localhost)?"#, with: "", options: .regularExpression)
    token = token.replacingOccurrences(of: #"\\([\\`*_~|#>\[\]])"#, with: "$1", options: .regularExpression)
    token = token.removingPercentEncoding ?? token
    return token.replacingOccurrences(of: #"#L(\d+).*$"#, with: ":$1", options: .regularExpression)
}

/// 답 글에서 파일 링크의 경로를 모음.
func assistantLinkTokens(_ text: String) -> [String] {
    guard let pattern = try? NSRegularExpression(pattern: #"\]\((?:<([^>\n]{2,300})>|((?:[^()\s]|\([^()\s]*\)){2,300}))(?:\s+"[^"\n]*")?\)"#) else { return [] }
    let whole = text as NSString
    return pattern.matches(in: text, range: NSRange(location: 0, length: whole.length)).compactMap { match in
        let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        return assistantLinkToken(whole.substring(with: range))
    }
}

func assistantMarkdownSelfTest() -> Bool {
    assistantLinkTokens("[a](/x/b%20c.md) [b](<~/d e.md>) [c](README.md#L12) [d](https://a.com/b.md) [e](#top) ![f](file:///x/g.png \"제목\") [g](a\\_b.md)")
        == ["/x/b c.md", "~/d e.md", "README.md:12", "/x/g.png", "a_b.md"]
}

/// 창 시험이 실제 화면에서 돌리는 답 서식 확인: 이름, 돌릴 코드, 나와야 할 값.
let assistantMarkdownChecks: [(String, String, String)] = {
    /// 답 글을 화면 요소로 바꾸고 그 안에서 값을 읽음.
    func on(_ text: String, _ read: String) -> String {
        let quoted = (try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed)).map { String(decoding: $0, as: UTF8.self) } ?? "''"
        return "(()=>{const d=document.createElement('div');d.innerHTML=R.md(\(quoted));const all=q=>[...d.querySelectorAll(q)].map(x=>x.textContent).join(',');return \(read)})()"
    }
    let table = "| | 가 | 나 |\n| --- | :-: | --: |\n| 다 | **라** | `a|b` |\n| 짧은 줄 |\n뒤 글"
    return [
        ("표", on(table, "all('th')+'/'+all('td')+'/'+all('p')"), ",가,나/다,라,a|b,짧은 줄,,/뒤 글"),
        ("표 맞춤", on(table, "[...d.querySelectorAll('th')].map(x=>x.style.textAlign).join()"), ",center,right"),
        ("구분선 전에는 글 그대로", on("| 가 | 나 |\n| --", "d.querySelectorAll('table').length+all('p')"), "0| 가 | 나 || --"),
        ("겹친 목록", on("- 가\n  - 나\n    - 다\n- 라", "d.querySelectorAll('ul ul ul>li').length+'/'+d.firstChild.children.length"), "1/2"),
        ("번호 이어짐", on("1. 가\n\n2. 나\n\n글\n\n3. 다", "[...d.querySelectorAll('ol')].map(x=>x.start+':'+x.children.length).join()"), "1:2,3:1"),
        ("목록 안 코드", on("1. 가\n   ```sh\n   ls\n     x\n   ```\n2. 나", "all('ol>li pre')+'/'+d.querySelectorAll('ol>li').length"), "ls\n  x/2"),
        ("인용과 가로선", on("> 가\n> 나\n\n---\n다", "all('blockquote')+'/'+d.querySelectorAll('hr').length+all('.x')"), "가나/1"),
        ("할 일 칸", on("- [x] 가\n- [ ] 나", "[...d.querySelectorAll('.ck')].map(x=>x.getAttribute('aria-label')).join()"), "끝남,아직"),
        ("굵게 안 코드", on("**`가` 나**", "all('strong')+d.querySelectorAll('strong code').length"), "가 나1"),
        ("주소 뒤 조사", on("https://a.com/12에서 **https://b.com**", "[...d.querySelectorAll('a')].map(x=>x.dataset.href).join()"), "https://a.com/12,https://b.com"),
        ("html 은 글자로", on("<img src=x onerror=1> | <b>가</b>\n- | -\n<script>1</script> | [x](javascript:1)", "d.querySelectorAll('img,b,script,a').length"), "0"),
        ("표 아래 붙은 목록", on("| 가 | 나 |\n|---|---|\n| 1 | 2 |\n- `x|y`", "d.querySelectorAll('tbody tr').length+all('li')"), "1x|y"),
        ("한글로 끝나는 주소", on("https://a.com/2026년 https://a.com/12까지는", "[...d.querySelectorAll('a')].map(x=>x.dataset.href).join()"), "https://a.com/2026년,https://a.com/12"),
        ("글과 붙은 코드 표시", on("글 ```js\na\n```\n뒤\n\n```\nb\n``` 끝\n~~~가~~~", "all('pre')+'/'+all('p')"), "a,b/글,뒤,끝~~~가~~~"),
        ("인용 안 코드", on("> ```sh\n> ls\n> ```\n\n글\n\n```\nb\n```\n끝", "all('blockquote pre')+'/'+all('pre')+'/'+all('p')"), "ls/ls,b/글,끝"),
        ("목록 첫 줄에서 여는 코드", on("- ```sh ~/x\n  ls\n  ```\n- 둘", "all('li pre')+'/'+d.firstChild.children.length+d.children.length"), "ls/21"),
        ("띄어 쓴 굵게", on("**가 ** 나 **다**", "all('strong')"), "가 ,다"),
        ("md 파일의 표와 코드", "(()=>{const d=document.createElement('div');d.innerHTML=R.md(R.softWrap('이은\\n글\\n\\nA|B\\n---|---\\n1|2\\n\\n~~~sh\\nls\\npwd\\n~~~'));return d.querySelector('p').textContent+d.querySelectorAll('td').length+d.querySelector('pre').textContent})()", "이은 글2ls\npwd"),
        ("넓은 표는 표만 밀림", "(()=>{const o=document.getElementById('col'),m=document.createElement('div');m.className='msg ai';m.innerHTML='<div class=\"bub clay\">'+R.md('|'+'가나다라마바사 |'.repeat(30)+'\\n|'+'---|'.repeat(30))+'</div>';o.append(m);const t=m.querySelector('.tw'),r=[t.scrollWidth>t.clientWidth,m.getBoundingClientRect().right<=o.getBoundingClientRect().right+1];m.remove();return r.join()})()", "true,true"),
    ]
}()
