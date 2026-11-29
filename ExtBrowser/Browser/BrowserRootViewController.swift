import UIKit
import WebKit
import UniformTypeIdentifiers

final class BrowserRootViewController: UIViewController {
    private var tabs: [BrowserTab] = []
    private var activeIndex = 0
    private var activeTab: BrowserTab { tabs[activeIndex] }

    private let webContainer = UIView()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let bottomBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let addressField = UITextField()
    private let pill = UIView()
    private var backBtn = UIButton(), forwardBtn = UIButton(), shareBtn = UIButton(), tabsBtn = UIButton(), menuBtn = UIButton(), shieldBtn = UIButton()
    private let startPage = StartPageView()
    private let suggestionsTable = UITableView()
    private var suggestions: [String] = []
    private var barBottomConstraint: NSLayoutConstraint!
    private var lastStorePromptID: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        buildLayout()
        let tab = BrowserTab(isPrivate: false); tab.delegate = self
        tabs = [tab]; attach(tab)
        showStartPage(true)
        NotificationCenter.default.addObserver(self, selector: #selector(listsChanged), name: .adBlockListsChanged, object: nil)
        ExtensionManager.shared.loadInstalled()
    }

    // MARK: Layout - Apple風: フローティングなブラー素材のボトムバー + カプセル型アドレスピル
    private func buildLayout() {
        webContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webContainer)
        NSLayoutConstraint.activate([
            webContainer.topAnchor.constraint(equalTo: view.topAnchor),
            webContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        startPage.translatesAutoresizingMaskIntoConstraints = false
        startPage.onSelectURL = { [weak self] u in self?.activeTab.load(u) }
        view.addSubview(startPage)
        NSLayoutConstraint.activate([
            startPage.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            startPage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            startPage.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            startPage.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.tintColor = .label; progressView.trackTintColor = .clear; progressView.alpha = 0
        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor), progressView.heightAnchor.constraint(equalToConstant: 2),
        ])
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.layer.cornerRadius = 26; bottomBar.clipsToBounds = true
        bottomBar.layer.shadowColor = UIColor.black.cgColor
        view.addSubview(bottomBar)
        barBottomConstraint = bottomBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        NSLayoutConstraint.activate([
            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            barBottomConstraint,
        ])
        let shadowWrap = bottomBar.contentView
        pill.backgroundColor = UIColor.secondarySystemFill
        pill.layer.cornerRadius = 20
        pill.translatesAutoresizingMaskIntoConstraints = false
        shadowWrap.addSubview(pill)
        addressField.placeholder = "検索 または URL"
        addressField.font = .systemFont(ofSize: 16)
        addressField.textAlignment = .center
        addressField.autocapitalizationType = .none; addressField.autocorrectionType = .no
        addressField.keyboardType = .webSearch; addressField.returnKeyType = .go
        addressField.clearButtonMode = .whileEditing
        addressField.addTarget(self, action: #selector(goAddress), for: .editingDidEndOnExit)
        addressField.addTarget(self, action: #selector(addressChanged), for: .editingChanged)
        addressField.addTarget(self, action: #selector(addressBegan), for: .editingDidBegin)
        addressField.addTarget(self, action: #selector(addressEnded), for: .editingDidEnd)
        addressField.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(addressField)
        let reload = UIButton(type: .system); reload.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        reload.tintColor = .secondaryLabel; reload.addTarget(self, action: #selector(reloadPage), for: .touchUpInside)
        reload.translatesAutoresizingMaskIntoConstraints = false; pill.addSubview(reload)
        NSLayoutConstraint.activate([
            pill.topAnchor.constraint(equalTo: shadowWrap.topAnchor, constant: 10),
            pill.leadingAnchor.constraint(equalTo: shadowWrap.leadingAnchor, constant: 12),
            pill.trailingAnchor.constraint(equalTo: shadowWrap.trailingAnchor, constant: -12),
            pill.heightAnchor.constraint(equalToConstant: 42),
            addressField.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 14),
            addressField.trailingAnchor.constraint(equalTo: reload.leadingAnchor, constant: -2),
            addressField.topAnchor.constraint(equalTo: pill.topAnchor), addressField.bottomAnchor.constraint(equalTo: pill.bottomAnchor),
            reload.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -6),
            reload.centerYAnchor.constraint(equalTo: pill.centerYAnchor), reload.widthAnchor.constraint(equalToConstant: 34),
        ])
        backBtn = navButton("chevron.backward", #selector(goBack))
        forwardBtn = navButton("chevron.forward", #selector(goForward))
        shieldBtn = navButton("shield", #selector(showShield))
        shareBtn = navButton("square.and.arrow.up", #selector(sharePage))
        tabsBtn = navButton("square.on.square", #selector(showTabs))
        menuBtn = navButton("ellipsis.circle", #selector(showMenu))
        let row = UIStackView(arrangedSubviews: [backBtn, forwardBtn, shieldBtn, shareBtn, tabsBtn, menuBtn])
        row.distribution = .fillEqually; row.translatesAutoresizingMaskIntoConstraints = false
        shadowWrap.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: pill.bottomAnchor, constant: 4),
            row.leadingAnchor.constraint(equalTo: shadowWrap.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: shadowWrap.trailingAnchor, constant: -8),
            row.bottomAnchor.constraint(equalTo: shadowWrap.bottomAnchor, constant: -6),
            row.heightAnchor.constraint(equalToConstant: 40),
        ])
        suggestionsTable.translatesAutoresizingMaskIntoConstraints = false
        suggestionsTable.isHidden = true; suggestionsTable.layer.cornerRadius = 18; suggestionsTable.clipsToBounds = true
        suggestionsTable.backgroundColor = .secondarySystemBackground
        suggestionsTable.dataSource = self; suggestionsTable.delegate = self
        suggestionsTable.register(UITableViewCell.self, forCellReuseIdentifier: "s")
        view.addSubview(suggestionsTable)
        NSLayoutConstraint.activate([
            suggestionsTable.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            suggestionsTable.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            suggestionsTable.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -8),
            suggestionsTable.heightAnchor.constraint(lessThanOrEqualToConstant: 264),
        ])
        let kb = NotificationCenter.default
        kb.addObserver(self, selector: #selector(keyboardWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        kb.addObserver(self, selector: #selector(keyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil)
    }
    private func navButton(_ symbol: String, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)), for: .normal)
        b.tintColor = .label; b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }
    @objc private func keyboardWillShow(_ n: Notification) {
        if let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            barBottomConstraint.constant = -(f.height - view.safeAreaInsets.bottom + 6)
            UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
        }
    }
    @objc private func keyboardWillHide() { barBottomConstraint.constant = -10; UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() } }

    // MARK: Tabs
    private func attach(_ tab: BrowserTab) {
        webContainer.subviews.forEach { $0.removeFromSuperview() }
        let wv = tab.webView
        wv.translatesAutoresizingMaskIntoConstraints = false
        webContainer.addSubview(wv)
        NSLayoutConstraint.activate([wv.topAnchor.constraint(equalTo: webContainer.topAnchor), wv.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor), wv.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor), wv.bottomAnchor.constraint(equalTo: webContainer.bottomAnchor)])
        wv.scrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 118, right: 0)
        updateChrome()
    }
    private func newTab(url: URL? = nil, isPrivate: Bool = false, switchToIt: Bool = true) {
        let tab = BrowserTab(isPrivate: isPrivate); tab.delegate = self
        tabs.append(tab)
        if switchToIt { activeIndex = tabs.count - 1; attach(tab) }
        if let url { tab.load(url) } else { showStartPage(true) }
        updateChrome()
    }
    private func showStartPage(_ show: Bool) {
        startPage.isHidden = !show
        if show { startPage.refresh() }
    }
    private func updateChrome() {
        let tab = activeTab
        if !addressField.isEditing { addressField.text = tab.isHome ? "" : (tab.url?.absoluteString ?? "") }
        backBtn.isEnabled = tab.webView.canGoBack; forwardBtn.isEnabled = tab.webView.canGoForward
        backBtn.tintColor = backBtn.isEnabled ? .label : .tertiaryLabel
        forwardBtn.tintColor = forwardBtn.isEnabled ? .label : .tertiaryLabel
        let p = Float(tab.webView.estimatedProgress)
        progressView.progress = p
        UIView.animate(withDuration: 0.3) { self.progressView.alpha = (p > 0 && p < 1) ? 1 : 0 }
        shieldBtn.setTitle(tab.blockedCount > 0 ? " \(tab.blockedCount)" : nil, for: .normal)
        shieldBtn.tintColor = AdBlockEngine.shared.enabled ? .systemGreen : .secondaryLabel
        showStartPage(tab.isHome)
        tabsBtn.setTitle(" \(tabs.count)", for: .normal)
    }

    // MARK: Actions
    @objc private func goAddress() {
        let t = addressField.text?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !t.isEmpty else { return }
        addressField.resignFirstResponder()
        if let u = URL(string: t), u.scheme?.hasPrefix("http") == true { activeTab.load(u) }
        else if t.contains("."), !t.contains(" ") { activeTab.load(URL(string: "https://" + t)!) }
        else { activeTab.load(SearchEngine.current.searchURL(t)) }
    }
    @objc private func addressBegan() { addressField.textAlignment = .left; if let u = activeTab.url { addressField.text = u.absoluteString } }
    @objc private func addressEnded() { addressField.textAlignment = .center; suggestionsTable.isHidden = true; updateChrome() }
    @objc private func addressChanged() {
        let q = addressField.text ?? ""
        guard q.count >= 1 else { suggestionsTable.isHidden = true; return }
        let hist = DataStore.shared.history.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.url.localizedCaseInsensitiveContains(q) }.prefix(3).map(\.url)
        fetchSuggestions(q) { [weak self] web in
            guard let self else { return }
            self.suggestions = Array(hist) + web.filter { !hist.contains($0) }
            self.suggestionsTable.isHidden = self.suggestions.isEmpty
            self.suggestionsTable.reloadData()
        }
    }
    private func fetchSuggestions(_ q: String, done: @escaping ([String]) -> Void) {
        guard let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://duckduckgo.com/ac/?q=\(enc)&type=json") else { done([]); return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            var out: [String] = []
            if let data, let arr = try? JSONSerialization.jsonObject(with: data) as? [Any], arr.count > 1, let list = arr[1] as? [String] { out = list }
            DispatchQueue.main.async { done(Array(out.prefix(6))) }
        }.resume()
    }
    @objc private func goBack() { activeTab.webView.goBack() }
    @objc private func goForward() { activeTab.webView.goForward() }
    @objc private func reloadPage() { if activeTab.isHome { return }; activeTab.webView.reload() }
    @objc private func sharePage() {
        guard let u = activeTab.url else { return }
        present(UIActivityViewController(activityItems: [u], applicationActivities: nil), animated: true)
    }
    @objc private func showShield() {
        let tab = activeTab
        let msg = "広告ブロック: \(AdBlockEngine.shared.enabled ? "ON" : "OFF")\nこのページでブロック: \(tab.blockedCount) 件\n有効なフィルタ塊: \(AdBlockEngine.shared.stats.blockedLists)"
        let ac = UIAlertController(title: "シールド", message: msg, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: AdBlockEngine.shared.enabled ? "OFFにする" : "ONにする", style: .default) { _ in
            AdBlockEngine.shared.enabled.toggle(); UserDefaults.standard.set(AdBlockEngine.shared.enabled, forKey: "adblock"); self.updateChrome()
        })
        ac.addAction(UIAlertAction(title: "閉じる", style: .cancel)); present(ac, animated: true)
    }
    @objc private func showTabs() {
        activeTab.captureSnapshot()
        let vc = TabsOverviewViewController(tabs: tabs, active: activeIndex)
        vc.onSelect = { [weak self] i in self?.activeIndex = i; if let t = self?.tabs[i] { self?.attach(t) }; self?.dismiss(animated: true) }
        vc.onClose = { [weak self] i in self?.closeTab(i) }
        vc.onNew = { [weak self] priv in self?.dismiss(animated: true); self?.newTab(isPrivate: priv) }
        present(UINavigationController(rootViewController: vc), animated: true)
    }
    private func closeTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        tabs.remove(at: i)
        if tabs.isEmpty { newTab(); return }
        activeIndex = min(activeIndex, tabs.count - 1); attach(tabs[activeIndex])
    }
    @objc private func showMenu() {
        let tab = activeTab
        let ac = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        func add(_ title: String, _ symbol: String, _ handler: @escaping () -> Void) {
            let a = UIAlertAction(title: title, style: .default) { _ in handler() }
            a.setValue(UIImage(systemName: symbol), forKey: "image"); ac.addAction(a)
        }
        add("新規タブ", "plus.square") { self.newTab() }
        add("新規シークレットタブ", "eye.slash") { self.newTab(isPrivate: true) }
        if let u = tab.url {
            let marked = DataStore.shared.isBookmarked(u.absoluteString)
            add(marked ? "ブックマークを削除" : "ブックマークに追加", marked ? "bookmark.fill" : "bookmark") {
                _ = DataStore.shared.toggleBookmark(title: tab.title, url: u.absoluteString); self.toast(marked ? "削除しました" : "追加しました")
            }
            add("リーダーモード", "doc.plaintext") { self.openReader() }
            add("ページ内検索", "magnifyingglass") { self.findInPage() }
            add(tab.desktopUA ? "モバイルサイトを表示" : "デスクトップサイトを表示", "desktopcomputer") { tab.desktopUA.toggle() }
        }
        add("ブックマーク", "bookmark") { self.showList(.bookmarks) }
        add("履歴", "clock") { self.showList(.history) }
        add("ダウンロード", "arrow.down.circle") { self.showList(.downloads) }
        add("拡張機能", "puzzlepiece.extension") { self.showExtensions() }
        add("設定", "gearshape") { self.showSettings() }
        ac.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        ac.popoverPresentationController?.sourceView = menuBtn
        present(ac, animated: true)
    }
    private func showList(_ kind: ListViewController.Kind) {
        let vc = ListViewController(kind: kind)
        vc.onSelectURL = { [weak self] u in self?.activeTab.load(u) }
        present(UINavigationController(rootViewController: vc), animated: true)
    }
    private func showSettings() {
        let vc = SettingsViewController(); vc.onChanged = { [weak self] in self?.updateChrome() }
        present(UINavigationController(rootViewController: vc), animated: true)
    }
    private func openReader() {
        let js = "(()=>{const c=document.cloneNode(true);c.querySelectorAll('script,style,nav,header,footer,aside,form,iframe,noscript').forEach(e=>e.remove());let b=c.querySelector('article')||c.querySelector('main');if(!b){let m=0;c.querySelectorAll('div,section').forEach(d=>{const t=(d.innerText||'').length;if(t>m){m=t;b=d}})}return {title:document.title,html:b?b.innerHTML:document.body.innerHTML}})()"
        activeTab.webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self, let dict = result as? [String: Any], let html = dict["html"] as? String else { self?.toast("本文を抽出できませんでした"); return }
            let vc = ReaderViewController(html: html, title: dict["title"] as? String ?? "", base: self.activeTab.url)
            self.present(UINavigationController(rootViewController: vc), animated: true)
        }
    }
    private func findInPage() {
        let ac = UIAlertController(title: "ページ内検索", message: nil, preferredStyle: .alert)
        ac.addTextField()
        ac.addAction(UIAlertAction(title: "検索", style: .default) { _ in
            guard let q = ac.textFields?.first?.text, !q.isEmpty else { return }
            let esc = q.replacingOccurrences(of: "'", with: "\\'")
            self.activeTab.webView.evaluateJavaScript("window.find('\(esc)', false, false, true)")
        })
        ac.addAction(UIAlertAction(title: "キャンセル", style: .cancel)); present(ac, animated: true)
    }
    @objc private func listsChanged() {
        for t in tabs { t.webView.configuration.userContentController.removeAllUserScripts(); if let u = t.url { t.refreshScripts() ; _ = u } }
        updateChrome()
    }
    private func toast(_ s: String) {
        let ac = UIAlertController(title: nil, message: s, preferredStyle: .alert)
        present(ac, animated: true); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { ac.dismiss(animated: true) }
    }
}

// MARK: - Suggestions
extension BrowserRootViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { suggestions.count }
    func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = tv.dequeueReusableCell(withIdentifier: "s", for: ip)
        cell.textLabel?.text = suggestions[ip.row]; cell.textLabel?.font = .systemFont(ofSize: 15)
        cell.imageView?.image = UIImage(systemName: "magnifyingglass"); cell.imageView?.tintColor = .secondaryLabel
        cell.backgroundColor = .secondarySystemBackground
        return cell
    }
    func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) {
        addressField.text = suggestions[ip.row]; goAddress()
    }
}

// MARK: - Tab delegate
extension BrowserRootViewController: BrowserTabDelegate {
    func tabDidUpdate(_ tab: BrowserTab) { if tab === activeTab { updateChrome(); checkWebStore(tab) } }
    func tab(_ tab: BrowserTab, blockedCountChanged count: Int) { if tab === activeTab { updateChrome() } }
    func tab(_ tab: BrowserTab, requestNewTabWith url: URL) { newTab(url: url) }
    func tab(_ tab: BrowserTab, downloadFinished name: String) { toast("ダウンロード完了: \(name)") }
}

// MARK: - Extensions
extension BrowserRootViewController: UIDocumentPickerDelegate {
    /// ストア詳細ページを開いたらインストール確認を出す (同じIDは連続で出さない)
    private func checkWebStore(_ tab: BrowserTab) {
        guard presentedViewController == nil, !addressField.isEditing,
              let url = tab.url, let id = WebStoreInstaller.extractID(from: url) else { return }
        guard id != lastStorePromptID else { return }
        lastStorePromptID = id
        let installed = ExtensionManager.shared.isInstalled(id: id)
        let ac = UIAlertController(
            title: installed ? "この拡張機能はインストール済みです" : "拡張機能をインストールしますか？",
            message: "Chrome Web Store の拡張機能です。\\nID: \(id)\\n\\n※ TaniBrowser の互換レイヤーで動かします。対応していない API を使う拡張は一部機能が動きません。",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: installed ? "再インストール (更新)" : "インストール", style: .default) { _ in self.performStoreInstall(id: id) })
        ac.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        present(ac, animated: true)
    }
    private func installByText() {
        let ac = UIAlertController(title: "ストアから追加", message: "Chrome Web Store の詳細ページURL、または拡張IDを貼り付けてください", preferredStyle: .alert)
        ac.addTextField { tf in tf.placeholder = "https://chromewebstore.google.com/detail/…"; tf.autocapitalizationType = .none; tf.autocorrectionType = .no }
        ac.addAction(UIAlertAction(title: "インストール", style: .default) { _ in
            let text = ac.textFields?.first?.text ?? ""
            guard let id = WebStoreInstaller.extractID(from: text) else { self.toast("URL / ID を読み取れませんでした"); return }
            self.performStoreInstall(id: id)
        })
        ac.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        present(ac, animated: true)
    }
    private func performStoreInstall(id: String) {
        let progress = UIAlertController(title: "ダウンロード中…", message: "Chrome Web Store から取得しています", preferredStyle: .alert)
        present(progress, animated: true)
        WebStoreInstaller.install(id: id) { [weak self] result in
            guard let self else { return }
            progress.dismiss(animated: true) {
                switch result {
                case .success(let ext): self.toast("インストール完了: \(ext.manifest.name) v\(ext.manifest.version)")
                case .failure(let e): self.toast("失敗: \(e.localizedDescription)")
                }
            }
        }
    }
    func showExtensions() {
        let msg = ExtensionManager.shared.extensions.map { "• \($0.manifest.name) v\($0.manifest.version)" }.joined(separator: "\n")
        let ac = UIAlertController(title: "拡張機能", message: msg.isEmpty ? "まだありません" : msg, preferredStyle: .alert)
        for ext in ExtensionManager.shared.extensions where ext.manifest.popupPath != nil {
            ac.addAction(UIAlertAction(title: "\(ext.manifest.name) の popup", style: .default) { _ in self.showPopup(ext) })
        }
        ac.addAction(UIAlertAction(title: "Chrome Web Store を開く", style: .default) { _ in self.newTab(url: WebStoreInstaller.storeHome) })
        ac.addAction(UIAlertAction(title: "ストアのURL / IDから追加", style: .default) { _ in self.installByText() })
        ac.addAction(UIAlertAction(title: "拡張を追加 (.zip/.crx)", style: .default) { _ in self.importExtension() })
        ac.addAction(UIAlertAction(title: "閉じる", style: .cancel)); present(ac, animated: true)
    }
    private func importExtension() {
        var types: [UTType] = [.zip]; if let crx = UTType(filenameExtension: "crx") { types.append(crx) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
        picker.delegate = self; present(picker, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { let ext = try ExtensionManager.shared.install(from: url); toast("拡張を追加: \(ext.manifest.name)") }
        catch { toast("失敗: \(error.localizedDescription)") }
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
}
