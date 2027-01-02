import SwiftUI
import WebKit
import CryptoKit

@MainActor final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    let site: Site
    let startURL: URL
    let temporaryMusic: Bool
    private(set) var requestedVideo: String?
    private let controller = WKUserContentController()
    private var settings: [String:Bool] = [:]
    private var adRules: WKContentRuleList?
    private var observations = [NSKeyValueObservation]()
    @Published var address = ""
    @Published var pageColor = UIColor.systemBackground
    @Published var failure: String?
    @Published var external: URL?
    @Published var rulesFailed = false
    private var ready = false
    private let refresh = UIRefreshControl()

    /// Carries "watch", "browse" and "leave" requests from a YouTube view to the app.
    static var command: ((Browser,String,String) -> Void)?
    /// YouTube only: "browse" for the feed, "player" for the view that keeps playing.
    let role: String?

    init(site: Site, startURL: URL, player: Bool = false, temporaryMusic: Bool = false) {
        self.temporaryMusic = site.id == "ytmusic" && temporaryMusic
        role = site.id == "youtube" ? (player ? "player" : "browse") : nil
        self.site = site
        self.startURL = startURL
        requestedVideo = player ? YouTubeLink.id(startURL) : nil
        let config = WKWebViewConfiguration()
        // A fresh Music session leaves the shared YouTube sign-in and other
        // sites intact. Switching back discards only the temporary store.
        if self.temporaryMusic { config.websiteDataStore = .nonPersistent() }
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.userContentController = controller
        // Music can start the audio after an asynchronous track lookup.
        // In the video player the tap came from the separate feed view.
        if player || site.id == "ytmusic" { config.mediaTypesRequiringUserActionForPlayback = [] }
        self.web = WKWebView(frame:.zero, configuration:config)
        super.init()
        // The right edge is reserved for the site menu, even after going back.
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self
        web.uiDelegate = self
        refresh.addAction(UIAction { [weak self] _ in self?.reload() }, for:.valueChanged)
        if !player { web.scrollView.refreshControl = refresh }
        observations = [
            web.observe(\.url, options:[.new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.address = view.url?.host ?? ""
                    // Search, for example, belongs in the feed view.
                    guard let url = view.url, self.address == self.site.domain else { return }
                    let path = url.path + (url.query.map { "?" + $0 } ?? "")
                    if self.role == "player", let id = YouTubeLink.id(url) { self.requestedVideo = id }
                    self.lookUpSponsors(url)
                    if self.role == "player", url.path != "/watch" { Self.command?(self,"leave",path) }
                    // A video YouTube opened by itself, such as autoplay or a link
                    // in a description, still goes to the player.
                    if self.role == "browse", url.path == "/watch" {
                        view.pauseAllMediaPlayback(completionHandler:nil)
                        if view.canGoBack { view.goBack() } else { view.load(URLRequest(url:self.site.url())) }
                        Self.command?(self,"watch",path)
                    }
                }
            },
            web.observe(\.underPageBackgroundColor, options:[.initial,.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.pageColor = view.underPageBackgroundColor }
            }
        ]
    }

    func start(_ values: [String:Bool]) {
        guard !ready else { return }
        ready = true
        configure(values)
        let json = try! String(contentsOf:Bundle.main.url(forResource:"AdRules",withExtension:"json")!,encoding:.utf8)
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"QuietFeed-1", encodedContentRuleList:json) { [weak self] list, _ in
            guard let self else { return }
            self.adRules = list
            self.rulesFailed = list == nil
            self.installAdRules()
            if self.site.id == "ytmusic", UserDefaults.standard.bool(forKey:"musicFixture") {
                let html = """
                <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
                <body><ytmusic-app style="display:block;padding:42px">
                <button style="padding:30px" id="song">Test song</button>
                <button style="padding:30px" id="find">Search</button>
                <input hidden id="query"><div id="events"></div></ytmusic-app>
                <script>
                const out=document.getElementById('events');
                out.innerText=location.origin;
                window.onerror=(msg)=>out.innerText+=' error '+msg;
                for(const type of ['pointerdown','pointerup','touchstart','touchcancel','touchend','click']) {
                  document.addEventListener(type, e=>{
                    setTimeout(()=>out.innerText+=' '+type+' '+e.isTrusted,100);
                    if(type==='touchend'){e.preventDefault();e.stopImmediatePropagation()}
                  }, {passive:false,capture:true});
                }
                document.getElementById('song').onclick=e=>e.target.textContent=e.target.textContent==='Test song'?'Test pause':'Test song';
                document.getElementById('find').onclick=()=>{const q=document.getElementById('query');q.hidden=false;q.focus()};
                </script>
                """
                self.web.loadHTMLString(html,baseURL:self.startURL)
            } else { self.web.load(URLRequest(url:self.startURL)) }
        }
    }

    private func installAdRules() {
        controller.removeAllContentRuleLists()
        if let adRules, settings["ads"] == true { controller.add(adRules) }
    }

    func configure(_ values: [String:Bool]) {
        guard settings != values else { return }
        settings = values
        installAdRules()
        let script = try! String(contentsOf:Bundle.main.url(forResource:"Filters",withExtension:"js")!,encoding:.utf8)
        var model = String(decoding:try! JSONEncoder().encode(site), as:UTF8.self)
        if let role { model = "{\"role\":\"" + role + "\"," + model.dropFirst() }
        let config = String(decoding:try! JSONEncoder().encode(values), as:UTF8.self)
        let code = "void " + script + "(" + model + "," + config + ");"
        controller.removeAllUserScripts()
        if site.root == "youtube.com", let awake = try? String(contentsOf:Bundle.main.url(forResource:"Awake",withExtension:"js")!,encoding:.utf8) {
            controller.addUserScript(WKUserScript(source:awake,injectionTime:.atDocumentStart,forMainFrameOnly:true,in:.page))
        }
        if site.id == "ytmusic", let taps = try? String(contentsOf:Bundle.main.url(forResource:"MusicTaps",withExtension:"js")!,encoding:.utf8) {
            let enabled = values["directTaps"] != false
            let setup = "globalThis.quietFeedDirectTaps = \(enabled);"
            let mode = UserDefaults.standard.string(forKey:"checkMode") ?? "page"
            let world: WKContentWorld = mode.contains("page") ? .page : .defaultClient
            var js = taps
            if mode.contains("simple") {
                js = String(taps.prefix(upTo:taps.range(of:"element.dispatchEvent")!.lowerBound)) + "(element.click ? element : control).click(); },false);})();"
            }
            let debug = "window.addEventListener('error',e=>{document.getElementById('events').innerText+=' error '+e.message});"
            controller.addUserScript(WKUserScript(source:debug + setup + js,injectionTime:.atDocumentStart,forMainFrameOnly:true,in:world))
            if web.url != nil {
                web.evaluateJavaScript(setup, in:nil, in:.defaultClient, completionHandler:nil)
            }
        }
        controller.addUserScript(WKUserScript(source:code,injectionTime:.atDocumentStart,forMainFrameOnly:true,in:.defaultClient))
        if web.url != nil {
            web.evaluateJavaScript("globalThis.quietFeedApply?.(" + config + ")", in:nil, in:.defaultClient, completionHandler:nil)
        }
    }

    /// Like tapping the selected tab in a native app.
    func goHome() { failure = nil; web.load(URLRequest(url:site.url())) }
    func open(_ path: String) {
        failure = nil
        let url = site.url(path)
        if role == "player" { requestedVideo = YouTubeLink.id(url) }
        web.load(URLRequest(url:url))
    }

    func reload() {
        failure = nil
        if web.url == nil { web.load(URLRequest(url:startURL)) } else { web.reload() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        guard let url = action.request.url, url.scheme == "https", let host = url.host?.lowercased() else {
            decisionHandler(.cancel)
            if let url = action.request.url, url.scheme == "quietfeed", let kind = url.host, url.path.hasPrefix("/") {
                Self.command?(self,kind,url.path + (url.query.map { "?" + $0 } ?? ""))
                return
            }
            // Films that only play in the YouTube app link to it in the player.
            if action.navigationType == .linkActivated, action.request.url?.scheme == "vnd.youtube" { external = webView.url }
            return
        }
        let permitted = site.owns(host: host) ||
            ["accounts.google.com","consent.google.com","www.google.com","accountscenter.instagram.com","www.facebook.com","m.facebook.com","twitter.com","www.twitter.com","youtu.be"].contains(host)
        if !permitted {
            decisionHandler(.cancel)
            // App store and "open in app" links go nowhere instead of asking.
            if settings["app"] == true && Self.pushesApp(host) { return }
            if action.navigationType == .linkActivated || action.targetFrame == nil { external = url }
        } else if action.targetFrame == nil {
            decisionHandler(.cancel)
            webView.load(action.request)
        } else if settings["app"] == true {
            // A plain allow lets iOS hand the link to the installed YouTube or
            // Instagram app. This value (allow + 2, also used by other iOS
            // browsers) keeps it here.
            decisionHandler(WKNavigationActionPolicy(rawValue:WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow)
        } else { decisionHandler(.allow) }
    }
    private static func pushesApp(_ host: String) -> Bool {
        ["apps.apple.com","itunes.apple.com","play.google.com","app.adjust.com"].contains(host) ||
            [".app.link",".onelink.me",".app.goo.gl",".page.link"].contains { host.hasSuffix($0) }
    }
    @Published private(set) var loads = 0
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refresh.endRefreshing()
        loads += 1
        if let url = webView.url { lookUpSponsors(url) }
    }

    private var segments: [String:String] = [:]
    private var asking: Set<String> = []
    /// Fetches the open video's sponsor segments, then hands them to the page script.
    func lookUpSponsors(_ url: URL) {
        guard site.id == "youtube", settings["sponsor"] == true, url.path == "/watch",
              let id = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{ $0.name == "v" })?.value,
              id.range(of:#"^[A-Za-z0-9_-]{11}$"#,options:.regularExpression) != nil else { return }
        if let known = segments[id] { give(id,known); return }
        guard asking.insert(id).inserted else { return }
        Task { [weak self] in
            let found = await Sponsors.find(id)
            guard let self else { return }
            self.asking.remove(id)
            guard let found else { return }
            self.segments[id] = found
            self.give(id,found)
        }
    }
    private func give(_ id: String,_ list: String) {
        web.evaluateJavaScript("(globalThis.qfSeg ||= {})['\(id)'] = \(list)",in:nil,in:.defaultClient,completionHandler:nil)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { failure = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { report(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { report(error) }
    private func report(_ error: Error) {
        refresh.endRefreshing()
        let code = (error as NSError).code
        if code != NSURLErrorCancelled && code != 102 { failure = error.localizedDescription }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload() }
}

// Keeps the last few apps loaded, so switching returns to where you were.
@MainActor final class Pool {
    static let shared = Pool()
    private var open: [Browser] = []

    func browser(for site: Site, path: String?) -> Browser {
        if let index = open.firstIndex(where:{ $0.site.id == site.id }) {
            let browser = open.remove(at:index)
            open.append(browser)
            if let path { browser.open(path) }
            return browser
        }
        let browser = Browser(site:site,startURL:site.url(path ?? "/"))
        open.append(browser)
        // YouTube Music stays loaded, so a song keeps playing while you browse.
        if open.count > 3, let index = open.firstIndex(where:{ $0.site.id != "ytmusic" }) { open.remove(at:index) }
        return browser
    }
    func switchMusicSession(_ browser: Browser) {
        guard browser.site.id == "ytmusic", let index = open.firstIndex(where:{ $0 === browser }) else { return }
        browser.web.pauseAllMediaPlayback(completionHandler:nil)
        open[index] = Browser(site:browser.site,startURL:browser.site.url(),temporaryMusic:!browser.temporaryMusic)
    }

    func pauseAll() {
        for browser in open { browser.web.pauseAllMediaPlayback(completionHandler:nil) }
    }
    func empty() { open = [] }
}

struct Page: UIViewRepresentable {
    let web: WKWebView
    let onGesture: (SiteGesture) -> Void
    /// Leaves media playing when the page goes off screen.
    var keepsPlaying = false
    var useWebViewGestures = true

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onGesture: (SiteGesture) -> Void
        var edges: [UIScreenEdgePanGestureRecognizer] = []
        var keepsPlaying = false
        private var fired = false

        init(onGesture: @escaping (SiteGesture) -> Void) { self.onGesture = onGesture }

        // Acts as soon as the swipe is far enough, instead of waiting for the
        // finger to lift, so a video or a scroll can't swallow it.
        @objc func swipe(_ recognizer: UIScreenEdgePanGestureRecognizer) {
            guard let web = recognizer.view as? WKWebView else { return }
            if recognizer.state == .began { fired = false }
            guard !fired, [.changed,.ended].contains(recognizer.state) else { return }
            let delta = recognizer.translation(in: web)
            let speed = recognizer.state == .ended ? recognizer.velocity(in: web).x : 0
            if let action = SiteGesture.action(fromRight: recognizer.edges == .right, dx: delta.x, dy: delta.y,
                                               canGoBack: web.canGoBack, speed: speed) {
                fired = true
                onGesture(action)
            }
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onGesture: onGesture) }

    func makeUIView(context: Context) -> WKWebView {
        // Music uses the narrow UIKit strips outside the web view. Keep its
        // scroll and tap recognizers independent, including on a cached page.
        guard useWebViewGestures else { return web }
        for edge in [UIRectEdge.left, .right] {
            let pan = UIScreenEdgePanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipe(_:)))
            pan.edges = edge
            pan.delegate = context.coordinator
            web.addGestureRecognizer(pan)
            web.scrollView.panGestureRecognizer.require(toFail: pan)
            context.coordinator.edges.append(pan)
        }
        return web
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onGesture = onGesture
        context.coordinator.keepsPlaying = keepsPlaying
    }

    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        for pan in coordinator.edges { view.removeGestureRecognizer(pan) }
        if !coordinator.keepsPlaying { view.pauseAllMediaPlayback(completionHandler:nil) }
    }
}

/// The YouTube video that carries on in a corner while you browse.
@MainActor final class Player: ObservableObject {
    @Published private(set) var browser: Browser?
    @Published private(set) var small = false
    @Published private(set) var paused = false
    /// Where the video sits in the page, in points.
    @Published private(set) var top: CGFloat = 0
    @Published private(set) var height: CGFloat = 220

    func open(_ path: String, settings: [String:Bool]) {
        guard let site = Site.find("youtube") else { return }
        if let browser { browser.open(path) } else {
            let browser = Browser(site:site,startURL:site.url(path),player:true)
            self.browser = browser
            browser.start(settings)
        }
        paused = false
        expand()
    }
    func expand() {
        browser?.web.evaluateJavaScript("globalThis.quietFeedMini?.(false)",in:nil,in:.defaultClient,completionHandler:nil)
        withAnimation(.easeInOut(duration:0.25)) { small = false }
    }
    /// The page can still be loading when the video shrinks, so measure again after.
    func settle() {
        guard small else { return }
        measure()
        for wait in [0.5,1.5,4] { DispatchQueue.main.asyncAfter(deadline:.now() + wait) { [weak self] in if self?.small == true { self?.measure() } } }
    }
    func shrink() {
        guard browser != nil, !small else { return }
        measure { [weak self] in self?.settle() }
    }
    private func measure(then: (() -> Void)? = nil) {
        guard let browser else { return }
        browser.web.evaluateJavaScript("globalThis.quietFeedMini?.(true)",in:nil,in:.defaultClient) { [weak self] result in
            guard let self else { return }
            let parts = ((try? result.get()) as? String ?? "").split(separator:",").compactMap { Double($0).map { CGFloat($0) } }
            self.top = parts.count == 2 ? parts[0] : 0
            self.height = parts.count == 2 ? parts[1] : browser.web.bounds.width * 9 / 16
            if let then { withAnimation(.easeInOut(duration:0.25)) { self.small = true }; then() }
        }
    }
    func toggle() {
        browser?.web.evaluateJavaScript("globalThis.quietFeedToggle?.()",in:nil,in:.defaultClient) { [weak self] result in
            self?.paused = (try? result.get()) as? String == "paused"
        }
    }
    func close() { browser = nil; small = false }
}

/// SponsorBlock lookup. Only the first 4 characters of the video ID's hash are
/// sent, which matches many videos, so the server can't tell which one is open.
enum Sponsors {
    static func find(_ id: String) async -> String? {
        let hash = SHA256.hash(data:Data(id.utf8)).map { String(format:"%02x",$0) }.joined()
        guard let url = URL(string:"https://sponsor.ajay.app/api/skipSegments/\(hash.prefix(4))?category=sponsor&actionType=skip"),
              let (data,response) = try? await URLSession(configuration:.ephemeral).data(from:url),
              let code = (response as? HTTPURLResponse)?.statusCode else { return nil }
        if code == 404 { return "[]" }
        guard code == 200, let list = (try? JSONSerialization.jsonObject(with:data)) as? [[String:Any]] else { return nil }
        let marked = list.first { $0["videoID"] as? String == id }?["segments"] as? [[String:Any]] ?? []
        var pairs: [String] = []
        for item in marked {
            guard let pair = item["segment"] as? [NSNumber], pair.count == 2 else { continue }
            let start = pair[0].doubleValue, end = pair[1].doubleValue
            if start >= 0 && end > start { pairs.append("[\(start),\(end)]") }
        }
        return "[" + pairs.joined(separator:",") + "]"
    }
}
