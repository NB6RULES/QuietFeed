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
    @Published var progress = 0.0
    @Published var address = ""
    @Published var back = false
    @Published var forward = false
    @Published var failure: String?
    @Published var external: URL?
    @Published var rulesFailed = false
    private var ready = false

    init(site: Site, startURL: URL) {
        self.site = site
        self.startURL = startURL
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.userContentController = controller
        self.web = WKWebView(frame:.zero, configuration:config)
        super.init()
        web.allowsBackForwardNavigationGestures = true
        web.navigationDelegate = self
        web.uiDelegate = self
        observations = [
            web.observe(\.estimatedProgress, options:[.new]) { [weak self] view, _ in self?.progress = view.estimatedProgress },
            web.observe(\.url, options:[.new]) { [weak self] view, _ in self?.address = view.url?.host ?? "" },
            web.observe(\.canGoBack, options:[.new]) { [weak self] view, _ in self?.back = view.canGoBack },
            web.observe(\.canGoForward, options:[.new]) { [weak self] view, _ in self?.forward = view.canGoForward }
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

    func reload() {
        failure = nil
        if web.url == nil { web.load(URLRequest(url:startURL)) } else { web.reload() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        guard let url = action.request.url, url.scheme == "https", let host = url.host?.lowercased() else {
            decisionHandler(.cancel); return
        }
        let permitted = host == site.root || host.hasSuffix("." + site.root) ||
            ["accounts.google.com","consent.google.com","www.google.com","accountscenter.instagram.com","www.facebook.com","m.facebook.com","twitter.com","www.twitter.com","youtu.be"].contains(host)
        if !permitted {
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated || action.targetFrame == nil { external = url }
        } else if action.targetFrame == nil {
            decisionHandler(.cancel)
            webView.load(action.request)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { failure = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { report(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { report(error) }
    private func report(_ error: Error) {
        let code = (error as NSError).code
        if code != NSURLErrorCancelled && code != 102 { failure = error.localizedDescription }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload() }
}

struct Page: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context:Context) -> WKWebView { web }
    func updateUIView(_ view:WKWebView,context:Context) {}
    static func dismantleUIView(_ view:WKWebView,coordinator:()) {
        view.stopLoading()
        view.pauseAllMediaPlayback(completionHandler:nil)
    }
}
