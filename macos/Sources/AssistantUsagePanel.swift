import AppKit
import WebKit

// 사용량 창. 고리는 맥 부품(입력칸) 안에 있어 대화 웹 화면으로는 그 위에 겹쳐 그릴 수 없다.
// 그래서 대화 창에 붙는 작은 투명 창에 따로 그린다. 모양은 목업의 .use 와 같다(CSS px, 창 배율 0.75).

/// 사용량 창 웹이 보내는 메시지를 넘김. 창을 약하게 잡아 서로 붙잡고 남지 않게.
private final class AssistantUsageProxy: NSObject, WKScriptMessageHandler {
    weak var target: AssistantUsagePanel?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        target?.receive(message.body)
    }
}

final class AssistantUsagePanel: NSObject, WKNavigationDelegate {
    /// 그림자가 잘리지 않게 사용량 상자 둘레에 두는 투명 여백(CSS px).
    private static let margin: CGFloat = 30
    private let scale: CGFloat
    private let panel: NSPanel
    private let web: WKWebView
    private let proxy = AssistantUsageProxy()
    private var ready = false
    private var pending: [String: Any]?
    private weak var parent: NSWindow?
    /// 화면 좌표. ring 이면 고리의 오른쪽 위, side 면 목록 아래 단추의 왼쪽 위.
    private var anchor = NSPoint.zero
    private var anchorKind = "ring"
    private var monitors: [Any] = []
    private(set) var closedAt = Date.distantPast
    /// 지금 열린 창이 기다리는 요청 번호. 늦게 온 다른 요청 값은 그리지 않음.
    private(set) var seq = 0
    var onDashboard: (() -> Void)?
    var isOpen: Bool { panel.isVisible }

    init(scale: CGFloat) {
        self.scale = scale
        let configuration = WKWebViewConfiguration()
        let controller = WKUserContentController()
        configuration.userContentController = controller
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 300), configuration: configuration)
        web.setValue(false, forKey: "drawsBackground")
        web.pageZoom = scale
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = web
        super.init()
        proxy.target = self
        controller.add(proxy, name: "usage")
        web.navigationDelegate = self
        web.loadHTMLString(Self.html, baseURL: nil)
    }

    deinit {
        monitors.forEach { NSEvent.removeMonitor($0) }
        web.configuration.userContentController.removeScriptMessageHandler(forName: "usage")
    }

    /// 창 열기. anchor 는 화면 좌표, kind 는 "ring" 또는 "side".
    func show(_ payload: [String: Any], in window: NSWindow, anchor: NSPoint, kind: String) {
        parent = window
        self.anchor = anchor
        anchorKind = kind
        seq = payload["seq"] as? Int ?? 0
        draw(payload)
        watch()
    }

    /// 늦게 온 서버 값. 같은 요청의 창이 열려 있을 때만 다시 그림.
    func update(_ payload: [String: Any]) {
        guard isOpen, payload["seq"] as? Int == seq else { return }
        draw(payload)
    }

    /// 닫기. 부모 창과 함께 숨겨졌어도 붙은 창과 감시를 늘 정리함.
    func close() {
        if isOpen { closedAt = Date() }
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
    }

    /// 미리보기용: 창 안 위치(아래가 0)와 그림.
    func snapshot(_ done: @escaping (NSImage?, NSRect) -> Void) {
        guard isOpen, let parent else { return done(nil, .zero) }
        let frame = NSRect(x: panel.frame.minX - parent.frame.minX, y: panel.frame.minY - parent.frame.minY,
                           width: panel.frame.width, height: panel.frame.height)
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        web.takeSnapshot(with: configuration) { image, _ in done(image, frame) }
    }

    private func draw(_ payload: [String: Any]) {
        guard ready else { pending = payload; return }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("draw(\(json))")
    }

    /// 바깥을 누르거나 Esc 면 닫음.
    private func watch() {
        guard monitors.isEmpty else { return }
        if let down = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self, self.isOpen, event.window !== self.panel else { return event }
            self.close()
            return event
        }) { monitors.append(down) }
        if let key = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, self.isOpen, event.keyCode == 53 else { return event }
            self.close()
            return nil
        }) { monitors.append(key) }
    }

    fileprivate func receive(_ body: Any) {
        guard let message = body as? [String: Any] else { return }
        switch message["a"] as? String {
        case "dash":
            close()
            onDashboard?()
        case "size":
            guard let width = message["w"] as? Double, let height = message["h"] as? Double else { return }
            place(width: CGFloat(width), height: CGFloat(height))
        default: break
        }
    }

    /// 목업 자리: 고리면 상자 왼쪽이 고리 오른쪽에서 216pt 앞, 아래가 고리 위 7pt. 단추면 왼쪽을 맞추고 아래가 단추 위 4.5pt.
    private func place(width: CGFloat, height: CGFloat) {
        guard let parent else { return }
        let size = NSSize(width: width * scale, height: height * scale)
        var origin = anchorKind == "side"
            ? NSPoint(x: anchor.x, y: anchor.y + 6 * scale)
            : NSPoint(x: anchor.x - 216, y: anchor.y + 7)
        let room = parent.frame
        origin.x = max(room.minX + 8, min(origin.x, room.maxX - size.width - 8))
        origin.y = max(room.minY + 8, min(origin.y, room.maxY - size.height - 8))
        let pad = Self.margin * scale
        panel.setFrame(NSRect(x: origin.x - pad, y: origin.y - pad, width: size.width + pad * 2, height: size.height + pad * 2), display: true)
        if panel.parent == nil { parent.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        if let pending { self.pending = nil; draw(pending) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        close()
        ready = false
        web.loadHTMLString(Self.html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // 처음 불러오는 빈 페이지만 허용. 링크나 다른 이동은 막음.
        decisionHandler(navigationAction.navigationType == .other && !ready ? .allow : .cancel)
    }

    private static let html = #"""
    <!doctype html><html><head><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
    <style>
    *{box-sizing:border-box}html,body{margin:0;background:transparent;overflow:hidden}
    body{color:#4A3827;font:17.3px/1.65 ui-rounded,"SF Pro Rounded",-apple-system,BlinkMacSystemFont,"Apple SD Gothic Neo",sans-serif;word-break:keep-all;overflow-wrap:anywhere;-webkit-user-select:none;user-select:none;cursor:default}
    button{font:inherit;color:inherit;border:0;cursor:pointer}
    .usebox{position:absolute;left:30px;top:30px;width:301px;padding:13px 16px;border-radius:17px;background:#FFFDF6;border:2px solid #E2D4AC;box-shadow:0 8px 26px rgba(110,75,40,.22);font-size:16px;line-height:23px}
    .usebox div{margin-bottom:12px}.usebox div:last-child{margin:0}
    .usebox b{display:flex;justify-content:space-between;gap:8px;font-size:15px}
    .usebox i{display:block;height:7px;margin:4px 0 3px;border-radius:4px;background:#EADFC6;overflow:hidden}
    .usebox i:after{content:"";display:block;height:100%;width:var(--v);background:#7FA35A;border-radius:4px}
    .usebox .warn i:after{background:#E39C5B}
    .usebox .sums{padding-top:12px;border-top:1px solid #EADFC6}.usebox .sums b{line-height:25px}
    .usebox .bad{color:#A5432F;font-size:15px}
    .usebox small{display:block;font-size:14px;line-height:20px;color:#75604B}
    .usebox button{display:flex;align-items:center;justify-content:center;width:100%;height:33px;margin-top:9px;border-radius:10px;background:#F3E4BF;font-weight:600}
    .usebox button:hover,.usebox button:focus-visible{background:#F8E2A0}
    </style></head><body><div class="usebox" id="u" role="dialog" aria-label="사용량"></div>
    <script>
    const esc=s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
    const post=o=>{try{webkit.messageHandlers.usage.postMessage(o)}catch(e){}};
    function draw(d){const u=document.getElementById('u'),r=d.relay;
     const bar=(t,v,sub)=>`<div${v>=80?' class="warn"':''}><b><span>${esc(t)}</span><span>${v}%</span></b><i style="--v:${Math.min(100,v)}%"></i><small>${esc(sub)}</small></div>`,line=(a,b)=>`<b><span>${esc(a)}</span><span>${esc(b)}</span></b>`,usd=n=>'$'+(+n).toFixed(2),big=n=>n>=1e6?(n/1e6).toFixed(1).replace(/\.0$/,'')+'M':n>=1e3?Math.round(n/1e3)+'k':String(Math.round(n));
     let h=bar('대화 길이',d.ctx||0,d.ctxSub||'');
     if(r&&r.limits)h+=r.limits.map(l=>bar(l.t,Math.round(l.u/l.l*100),`${usd(l.u)} / ${usd(l.l)}. 이 키에 정해 둔 금액이에요`)).join('');
     let sums='';
     if(d.bad)sums=`<small class="bad">${esc(d.bad)}</small>`;
     else if(d.loading)sums='<small>서버 사용량을 불러오는 중이에요</small>';
     else if(r){if(r.today){const t=r.today,x=[t.tokens!=null?'토큰 '+big(t.tokens):'',t.req!=null?'요청 '+Math.round(t.req)+'번':''].filter(Boolean).join(', ');sums+=line('오늘',t.cost!=null?usd(t.cost):'')+(x?`<small>${x}</small>`:'')}if(r.total!=null)sums+=line('누적',usd(r.total));if(r.rest)sums+=line(r.rest.t,usd(r.rest.v))}
     else if(d.note)sums=`<small>${esc(d.note)}</small>`;
     if(d.host)sums+=`<button data-dash>${esc(d.host)} 대시보드 열기</button>`;
     u.innerHTML=h+(sums?`<div class="sums">${sums}</div>`:'');
     const b=u.querySelector('[data-dash]');if(b)b.onclick=()=>post({a:'dash'});
     post({a:'size',w:u.offsetWidth,h:u.offsetHeight})}
    </script></body></html>
    """#
}
