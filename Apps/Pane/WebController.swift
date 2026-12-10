import SwiftUI
import UIKit
import WebKit

/// A link that would take you to a different site while Focus is on.
struct LeaveRequest: Identifiable {
    let url: URL
    let fromHost: String
    let toHost: String
    var id: String { url.absoluteString }
}

/// Owns the single WKWebView. Pane never opens a second one: new windows load here.
final class WebController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var webView: WKWebView
    /// Bumped when the web view is replaced, so the SwiftUI wrapper rebuilds.
    @Published private(set) var generation = 0

    @Published private(set) var url: URL?
    @Published private(set) var title = ""
    @Published private(set) var progress: Double = 0
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    /// False shows the start screen.
    @Published private(set) var hasPage = false
    /// Host of a blocked site we refused to open.
    @Published var blockedHost: String?
    @Published var leaveRequest: LeaveRequest?

    let store: PaneStore
    private var observations: [NSKeyValueObservation] = []
    /// One-time pass for a link you confirmed with "Go" (or typed yourself).
    private var approved: URL?
    private weak var refresh: UIRefreshControl?

    init(store: PaneStore) {
        self.store = store
        self.webView = WebController.makeWebView()
        super.init()
        attach()
        if store.restoreLast, let last = store.lastURL { open(last) }
    }

    private static func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.allowsBackForwardNavigationGestures = true
        wv.isOpaque = false
        wv.backgroundColor = Ink.uiBg
        wv.scrollView.backgroundColor = Ink.uiBg
        wv.scrollView.keyboardDismissMode = .interactive
        return wv
    }

    private func attach() {
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.pageZoom = CGFloat(store.zoom)

        let rc = UIRefreshControl()
        rc.addTarget(self, action: #selector(pulled), for: .valueChanged)
        webView.scrollView.refreshControl = rc
        refresh = rc

        observations = [
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    self?.progress = wv.estimatedProgress
                }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    self?.isLoading = wv.isLoading
                    if !wv.isLoading { self?.refresh?.endRefreshing() }
                }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    self?.canGoBack = wv.canGoBack
                }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    self?.canGoForward = wv.canGoForward
                }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    self?.url = wv.url
                }
            },
            webView.observe(\.title, options: [.initial, .new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    self?.title = wv.title ?? ""
                }
            }
        ]
    }

    @objc private func pulled() { reload() }

    // MARK: Actions

    /// Load something you asked for directly (typed, a Place, a link from another app).
    func open(_ url: URL) {
        approved = url
        hasPage = true
        blockedHost = nil
        webView.load(URLRequest(url: url))
    }

    func goBack() {
        if blockedHost != nil { blockedHost = nil; return }
        if webView.canGoBack { webView.goBack() } else { closePage() }
    }

    func goForward() { webView.goForward() }

    func reload() {
        if webView.url == nil, let last = store.lastURL { open(last) } else { webView.reload() }
    }

    func stop() { webView.stopLoading() }

    func setZoom(_ z: Double) {
        let clamped = min(2.0, max(0.6, (z * 20).rounded() / 20))
        store.zoom = clamped
        webView.pageZoom = CGFloat(clamped)
    }

    /// Ends this page: fresh web view, empty back/forward list, back to the start screen.
    func closePage() {
        webView.stopLoading()
        observations.removeAll()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView = WebController.makeWebView()
        attach()
        generation += 1
        hasPage = false
        blockedHost = nil
        leaveRequest = nil
        store.lastURL = nil
    }

    /// Clears cookies, caches, storage and the back/forward list.
    func clearData(_ done: @escaping () -> Void) {
        closePage()
        let dataStore = WKWebsiteDataStore.default()
        dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
            URLCache.shared.removeAllCachedResponses()
            done()
        }
    }

    func confirmLeave(_ request: LeaveRequest) {
        leaveRequest = nil
        approved = request.url
        webView.load(URLRequest(url: request.url))
    }

    // MARK: Gate

    private enum Verdict { case allow, blocked(String), ask(LeaveRequest) }

    private func verdict(for url: URL, followingLink: Bool) -> Verdict {
        if let approved, approved == url {
            self.approved = nil
            if let host = url.host, store.isBlocked(host) { return .blocked(host) }
            return .allow
        }
        guard let host = url.host else { return .allow }
        if store.isBlocked(host) { return .blocked(host) }
        if followingLink, store.focus, let current = webView.url?.host,
           Site.root(current) != Site.root(host) {
            return .ask(LeaveRequest(url: url, fromHost: Site.root(current), toHost: Site.root(host)))
        }
        return .allow
    }

    private static let webSchemes: Set<String> = ["http", "https", "about", "blob", "data", "file"]
    private static let handOff: Set<String> = ["mailto", "tel", "sms", "facetime", "facetime-audio"]

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        let scheme = url.scheme?.lowercased() ?? ""
        if !WebController.webSchemes.contains(scheme) {
            // Mail and calls go to their apps; app links (App Store, YouTube app…) stay closed.
            if WebController.handOff.contains(scheme) { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
            return
        }

        let link = navigationAction.navigationType == .linkActivated
        guard let frame = navigationAction.targetFrame else {
            // target=_blank: no new window, open it right here.
            decisionHandler(.cancel)
            handleNewWindow(url)
            return
        }

        guard frame.isMainFrame else {
            // Embeds from blocked sites stay out too.
            if let host = url.host, store.isBlocked(host) { decisionHandler(.cancel) } else { decisionHandler(.allow) }
            return
        }

        switch verdict(for: url, followingLink: link) {
        case .allow:
            decisionHandler(.allow)
        case .blocked(let host):
            decisionHandler(.cancel)
            blockedHost = host
            Haptics.warning()
        case .ask(let request):
            decisionHandler(.cancel)
            leaveRequest = request
        }
    }

    private func handleNewWindow(_ url: URL) {
        switch verdict(for: url, followingLink: true) {
        case .allow:
            approved = url
            webView.load(URLRequest(url: url))
        case .blocked(let host):
            blockedHost = host
            Haptics.warning()
        case .ask(let request):
            leaveRequest = request
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasPage = true
        blockedHost = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refresh?.endRefreshing()
        if let url = webView.url, url.scheme?.hasPrefix("http") == true { store.lastURL = url }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refresh?.endRefreshing()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        refresh?.endRefreshing()
        let ns = error as NSError
        // Cancelled loads (our own blocks, quick taps) are not errors worth a page.
        guard ns.code != NSURLErrorCancelled, !(ns.domain == "WebKitErrorDomain" && ns.code == 102) else { return }
        let message = ns.localizedDescription
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
        let html = """
        <html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body{font:-apple-system-body;font-family:-apple-system;margin:0;padding:48px 28px;
        background:#F2F2F2;color:#0A0A0A}@media(prefers-color-scheme:dark){body{background:#0B0B0B;color:#F4F4F4}}
        h1{font-weight:800;font-size:30px;margin:0 0 8px}p{color:#8A8A8A;font-size:16px;line-height:1.4}</style></head>
        <body><h1>Can't open this page.</h1><p>\(message)</p></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // MARK: WKUIDelegate

    /// window.open(): never a new window.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { handleNewWindow(url) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        present(title: frame.request.url?.host, message: message, actions: [("OK", .default, completionHandler)])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        present(title: frame.request.url?.host, message: message, actions: [
            ("Cancel", .cancel, { completionHandler(false) }),
            ("OK", .default, { completionHandler(true) })
        ])
    }

    private func present(title: String?, message: String, actions: [(String, UIAlertAction.Style, () -> Void)]) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for (name, style, handler) in actions {
            alert.addAction(UIAlertAction(title: name, style: style) { _ in handler() })
        }
        guard let top = UIApplication.topViewController else {
            actions.first?.2()
            return
        }
        top.present(alert, animated: true)
    }
}

extension UIApplication {
    /// Front-most view controller, for UIKit alerts and the share sheet.
    static var topViewController: UIViewController? {
        let scenes = shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// SwiftUI wrapper around the controller's current web view.
struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
