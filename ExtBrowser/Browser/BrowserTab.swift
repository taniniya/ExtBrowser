import UIKit
import WebKit

protocol BrowserTabDelegate: AnyObject {
    func tabDidUpdate(_ tab: BrowserTab)
    func tab(_ tab: BrowserTab, blockedCountChanged count: Int)
    func tab(_ tab: BrowserTab, requestNewTabWith url: URL)
    func tab(_ tab: BrowserTab, downloadFinished name: String)
}

final class BrowserTab: NSObject {
    let webView: WKWebView
    let isPrivate: Bool
    private(set) var blockedCount = 0
    var snapshot: UIImage?
    weak var delegate: BrowserTabDelegate?
    private var observations: [NSKeyValueObservation] = []

    var url: URL? { webView.url }
    var title: String { webView.title ?? "" }
    var displayTitle: String { title.isEmpty ? (url?.host ?? "新規タブ") : title }
    var isHome: Bool { webView.url == nil }

    private let handler = WeakHandler()
    init(isPrivate: Bool) {
        self.isPrivate = isPrivate
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = isPrivate ? .nonPersistent() : .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        AdBlockEngine.shared.attach(to: cfg)
        // ハンドラとユーザースクリプトは WKWebView 生成前に設定する (生成後の追加は無効)
        cfg.userContentController.add(handler, name: "runtimeMessage")
        cfg.userContentController.add(handler, name: "adblock")
        if UserDefaults.standard.bool(forKey: "darkWeb") {
            cfg.userContentController.addUserScript(WKUserScript(source: "(()=>{const s=document.createElement('style');s.textContent='html{filter:invert(1) hue-rotate(180deg);background:#000}img,video,picture{filter:invert(1) hue-rotate(180deg)}';document.documentElement.appendChild(s)})()", injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }
        let wv = WKWebView(frame: .zero, configuration: cfg)
        self.webView = wv
        super.init()
        handler.tab = self
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        observations = [
            wv.observe(\.url) { [weak self] _, _ in guard let self else { return }; self.refreshScripts(); self.delegate?.tabDidUpdate(self) },
            wv.observe(\.title) { [weak self] _, _ in guard let self else { return }; self.delegate?.tabDidUpdate(self) },
            wv.observe(\.estimatedProgress) { [weak self] _, _ in guard let self else { return }; self.delegate?.tabDidUpdate(self) },
            wv.observe(\.canGoBack) { [weak self] _, _ in guard let self else { return }; self.delegate?.tabDidUpdate(self) },
            wv.observe(\.canGoForward) { [weak self] _, _ in guard let self else { return }; self.delegate?.tabDidUpdate(self) },
        ]
    }

    func load(_ url: URL) {
        refreshScripts(for: url)
        webView.load(URLRequest(url: url))
    }
    func refreshScripts() { if let u = webView.url { refreshScripts(for: u) } }
    private func refreshScripts(for url: URL) {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        ExtensionManager.shared.userScripts(for: url).forEach { ucc.addUserScript($0) }
        if let cs = AdBlockEngine.shared.cosmeticScript(for: url) { ucc.addUserScript(cs) }
    }
    func captureSnapshot() {
        webView.takeSnapshot(with: nil) { [weak self] img, _ in if let img { self?.snapshot = img } }
    }
    static let safariDesktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
    static let chromeDesktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    /// Chrome Web Store はモバイルUAだと「パソコンでのみ利用可能」で弾くため、ストア表示中はデスクトップChrome UAにする
    static func isStoreHost(_ host: String?) -> Bool { host == "chromewebstore.google.com" || host == "chrome.google.com" }
    func effectiveUA(for url: URL?) -> String? {
        if Self.isStoreHost(url?.host) { return Self.chromeDesktopUA }
        return desktopUA ? Self.safariDesktopUA : nil
    }
    var desktopUA: Bool = false {
        didSet { webView.customUserAgent = effectiveUA(for: webView.url); webView.reload() }
    }
}

final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var tab: BrowserTab?
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) { tab?.handle(message) }
}

extension BrowserTab: WKScriptMessageHandler {
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) { handle(message) }
    func handle(_ message: WKScriptMessage) {
        if message.name == "adblock", let body = message.body as? [String: Any], let n = body["count"] as? Int {
            blockedCount += n
            delegate?.tab(self, blockedCountChanged: blockedCount)
            return
        }
        if message.name == "runtimeMessage", let body = message.body as? [String: Any],
           let extId = body["extId"] as? String, let bg = ExtensionManager.shared.backgroundWebViews[extId] {
            let json = String(data: (try? JSONSerialization.data(withJSONObject: body["message"] ?? [:])) ?? Data(), encoding: .utf8) ?? "{}"
            bg.evaluateJavaScript("window.__taniOnMessage && window.__taniOnMessage(\(json))")
        }
    }
}

extension BrowserTab: WKNavigationDelegate, WKUIDelegate {
    func webView(_ wv: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.targetFrame?.isMainFrame == true,
              let url = navigationAction.request.url,
              (navigationAction.request.httpMethod ?? "GET") == "GET" else { decisionHandler(.allow); return }
        let ua = effectiveUA(for: url)
        if wv.customUserAgent != ua {
            wv.customUserAgent = ua
            decisionHandler(.cancel)
            wv.load(URLRequest(url: url))
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ wv: WKWebView, didFinish navigation: WKNavigation!) {
        if !isPrivate, let u = wv.url { DataStore.shared.addHistory(title: wv.title ?? "", url: u.absoluteString) }
        captureSnapshot()
        delegate?.tabDidUpdate(self)
    }
    func webView(_ wv: WKWebView, createWebViewWith cfg: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = action.request.url { delegate?.tab(self, requestNewTabWith: u) }
        return nil
    }
    func webView(_ wv: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !navigationResponse.canShowMIMEType { decisionHandler(.download); return }
        decisionHandler(.allow)
    }
    func webView(_ wv: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ wv: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
}
extension BrowserTab: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dest = DataStore.shared.downloadsDir.appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: dest)
        completionHandler(dest)
    }
    func downloadDidFinish(_ download: WKDownload) { delegate?.tab(self, downloadFinished: download.originalRequest?.url?.lastPathComponent ?? "ファイル") }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {}
}
