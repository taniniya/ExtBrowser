import UIKit
import WebKit
import UniformTypeIdentifiers

final class BrowserViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler, UIDocumentPickerDelegate {
    private var webView: WKWebView!
    private let addressBar = UITextField()
    private var currentScriptsURL: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "TaniBrowser"
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "拡張", style: .plain, target: self, action: #selector(showExtensions)),
            UIBarButtonItem(title: "設定", style: .plain, target: self, action: #selector(showSettings)),
        ]
        addressBar.borderStyle = .roundedRect
        addressBar.autocapitalizationType = .none; addressBar.autocorrectionType = .no
        addressBar.keyboardType = .URL; addressBar.returnKeyType = .go
        addressBar.placeholder = "URL または検索"
        addressBar.addTarget(self, action: #selector(goAddress), for: .editingDidEndOnExit)
        let bar = UIStackView(arrangedSubviews: [
            makeButton("‹", #selector(goBack)), makeButton("›", #selector(goForward)),
            addressBar, makeButton("↻", #selector(reloadPage)), makeButton("＋拡張", #selector(importExtension)),
        ])
        bar.spacing = 6; bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        NSLayoutConstraint.activate([bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
                                     bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
                                     bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8)])
        makeWebView()
        NotificationCenter.default.addObserver(self, selector: #selector(listsChanged), name: .adBlockListsChanged, object: nil)
        load(URL(string: "https://example.com")!)
    }
    private func makeButton(_ t: String, _ a: Selector) -> UIButton { let b = UIButton(type: .system); b.setTitle(t, for: .normal); b.addTarget(self, action: a, for: .touchUpInside); return b }

    private func makeWebView() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        AdBlockEngine.shared.attach(to: cfg) // ネイティブ遮断 (第1層)
        cfg.userContentController.add(self, name: "runtimeMessage")
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = self; wv.translatesAutoresizingMaskIntoConstraints = false
        if let old = webView { old.removeFromSuperview() }
        view.addSubview(wv); webView = wv
        NSLayoutConstraint.activate([wv.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 48),
                                     wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                                     wv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                     wv.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
    }
    @objc private func listsChanged() { // フィルタ更新後は作り直して新しい ContentRuleList を効かせる
        let url = webView?.url; makeWebView(); if let url { load(url) }
    }

    func load(_ url: URL) {
        currentScriptsURL = url
        // 拡張 content_scripts + コスメティックは URL 依存なので、遷移前に付け替える
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        ExtensionManager.shared.userScripts(for: url).forEach { ucc.addUserScript($0) }
        if let cs = AdBlockEngine.shared.cosmeticScript(for: url) { ucc.addUserScript(cs) }
        webView.load(URLRequest(url: url))
    }
    func webView(_ wv: WKWebView, decidePolicyFor nav: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = nav.request.url, url.scheme == "tani-ext" { decisionHandler(.cancel); return }
        if let url = nav.request.url, nav.navigationType == .linkActivated { load(url) }
        decisionHandler(.allow)
    }
    func webView(_ wv: WKWebView, didFinish nav: WKNavigation!) { addressBar.text = wv.url?.absoluteString }

    // chrome.runtime.sendMessage の中継 (content -> background)
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let extId = body["extId"] as? String,
              let bg = ExtensionManager.shared.backgroundWebViews[extId] else { return }
        let json = String(data: try! JSONSerialization.data(withJSONObject: body["message"] ?? [:]), encoding: .utf8)!
        bg.evaluateJavaScript("window.__taniOnMessage && window.__taniOnMessage(\(json))")
    }

    @objc private func goAddress() {
        let t = addressBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        if t.hasPrefix("http") { if let u = URL(string: t) { load(u) } }
        else if t.contains("."), !t.contains(" ") { load(URL(string: "https://" + t)!) }
        else if let q = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) { load(URL(string: "https://duckduckgo.com/?q=" + q)!) }
    }
    @objc private func goBack() { webView.goBack() }
    @objc private func goForward() { webView.goForward() }
    @objc private func reloadPage() { webView.reload() }

    @objc private func importExtension() {
        var types: [UTType] = [.zip]; if let crx = UTType(filenameExtension: "crx") { types.append(crx) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
        picker.delegate = self; present(picker, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { let ext = try ExtensionManager.shared.install(from: url)
            toast("拡張を追加: \(ext.manifest.name)") } catch { toast("失敗: \(error.localizedDescription)") }
    }
    @objc private func showExtensions() {
        let msg = ExtensionManager.shared.extensions.map { "• \($0.manifest.name) v\($0.manifest.version)" }.joined(separator: "\n")
        let ac = UIAlertController(title: "拡張機能", message: msg.isEmpty ? "まだありません。「＋拡張」から .zip / .crx を選んでください" : msg, preferredStyle: .alert)
        for ext in ExtensionManager.shared.extensions where ext.manifest.popupPath != nil {
            ac.addAction(UIAlertAction(title: "\(ext.manifest.name) の popup", style: .default) { _ in self.showPopup(ext) })
        }
        ac.addAction(UIAlertAction(title: "閉じる", style: .cancel)); present(ac, animated: true)
    }
    private func showPopup(_ ext: InstalledExtension) {
        guard let popup = ext.manifest.popupPath else { return }
        let vc = UIViewController(); let cfg = WKWebViewConfiguration()
        cfg.userContentController.addUserScript(WKUserScript(source: ChromeShim.js(extId: ext.id), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let wv = WKWebView(frame: .zero, configuration: cfg); vc.view = wv
        let dir = ExtensionManager.shared.rootDir.appendingPathComponent(ext.dirName)
        wv.loadFileURL(dir.appendingPathComponent(popup), allowingReadAccessTo: dir)
        vc.preferredContentSize = CGSize(width: 360, height: 480); vc.modalPresentationStyle = .formSheet
        present(vc, animated: true)
    }
    @objc private func showSettings() {
        let s = AdBlockEngine.shared.stats
        let msg = "広告ブロック: \(AdBlockEngine.shared.enabled ? "ON" : "OFF")\n有効リスト塊: \(s.blockedLists) / 変換できず除外: \(s.droppedRules)件\nフィルタは3日ごとに自動更新"
        let ac = UIAlertController(title: "設定", message: msg, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: AdBlockEngine.shared.enabled ? "広告ブロック OFF" : "広告ブロック ON", style: .default) { _ in
            AdBlockEngine.shared.enabled.toggle(); UserDefaults.standard.set(AdBlockEngine.shared.enabled, forKey: "adblock"); self.listsChanged()
        })
        ac.addAction(UIAlertAction(title: "フィルタ今すぐ更新", style: .default) { _ in AdBlockEngine.shared.updateFilters { self.toast("フィルタ更新完了") } })
        ac.addAction(UIAlertAction(title: "閉じる", style: .cancel)); present(ac, animated: true)
    }
    private func toast(_ s: String) { let ac = UIAlertController(title: nil, message: s, preferredStyle: .alert); present(ac, animated: true); DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { ac.dismiss(animated: true) } }
}
