import SwiftUI
import WebKit

@MainActor final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    let site: Site
    let startURL: URL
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

    init(site: Site, startURL: URL) {
        self.site = site
        self.startURL = startURL
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.userContentController = controller
        self.web = WKWebView(frame:.zero, configuration:config)
        super.init()
        // The right edge is reserved for the site menu, even after going back.
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self
        web.uiDelegate = self
        refresh.addAction(UIAction { [weak self] _ in self?.reload() }, for:.valueChanged)
        web.scrollView.refreshControl = refresh
        observations = [
            web.observe(\.url, options:[.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.address = view.url?.host ?? "" }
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
            self.web.load(URLRequest(url:self.startURL))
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
        let model = String(decoding:try! JSONEncoder().encode(site), as:UTF8.self)
        let config = String(decoding:try! JSONEncoder().encode(values), as:UTF8.self)
        let code = "void " + script + "(" + model + "," + config + ");"
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(source:code,injectionTime:.atDocumentStart,forMainFrameOnly:true,in:.defaultClient))
        if web.url != nil {
            web.evaluateJavaScript("globalThis.quietFeedApply?.(" + config + ")", in:nil, in:.defaultClient, completionHandler:nil)
        }
    }

    /// Like tapping the selected tab in a native app.
    func goHome() { failure = nil; web.load(URLRequest(url:site.url())) }
    func open(_ path: String) { failure = nil; web.load(URLRequest(url:site.url(path))) }

    func reload() {
        failure = nil
        if web.url == nil { web.load(URLRequest(url:startURL)) } else { web.reload() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        guard let url = action.request.url, url.scheme == "https", let host = url.host?.lowercased() else {
            decisionHandler(.cancel)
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
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { refresh.endRefreshing() }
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
        if open.count > 3 { open.removeFirst() }
        return browser
    }
    func empty() { open = [] }
}

struct Page: UIViewRepresentable {
    let web: WKWebView
    let onGesture: (SiteGesture) -> Void

    @MainActor final class Coordinator: NSObject {
        var onGesture: (SiteGesture) -> Void
        var edges: [UIScreenEdgePanGestureRecognizer] = []

        init(onGesture: @escaping (SiteGesture) -> Void) { self.onGesture = onGesture }

        @objc func swipe(_ recognizer: UIScreenEdgePanGestureRecognizer) {
            guard recognizer.state == .ended, let web = recognizer.view as? WKWebView else { return }
            let delta = recognizer.translation(in: web)
            if let action = SiteGesture.action(fromRight: recognizer.edges == .right,
                                               dx: delta.x, dy: delta.y, canGoBack: web.canGoBack) {
                onGesture(action)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onGesture: onGesture) }

    func makeUIView(context: Context) -> WKWebView {
        for edge in [UIRectEdge.left, .right] {
            let pan = UIScreenEdgePanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipe(_:)))
            pan.edges = edge
            web.addGestureRecognizer(pan)
            web.scrollView.panGestureRecognizer.require(toFail: pan)
            context.coordinator.edges.append(pan)
        }
        return web
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onGesture = onGesture
    }

    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        for pan in coordinator.edges { view.removeGestureRecognizer(pan) }
        view.pauseAllMediaPlayback(completionHandler:nil)
    }
}
