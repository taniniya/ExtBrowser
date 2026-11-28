import UIKit
import WebKit

/// ブックマーク / 履歴 / ダウンロード の共通リスト
final class ListViewController: UITableViewController {
    enum Kind { case bookmarks, history, downloads }
    let kind: Kind
    var onSelectURL: ((URL) -> Void)?
    init(kind: Kind) {
        self.kind = kind
        super.init(style: .insetGrouped)
        title = kind == .bookmarks ? "ブックマーク" : kind == .history ? "履歴" : "ダウンロード"
    }
    required init?(coder: NSCoder) { fatalError() }
    private var items: [(title: String, subtitle: String)] {
        switch kind {
        case .bookmarks: return DataStore.shared.bookmarks.map { ($0.title, $0.url) }
        case .history: return DataStore.shared.history.map { ($0.title, $0.url) }
        case .downloads: return DataStore.shared.downloads().map { ($0.lastPathComponent, ByteCountFormatter.string(fromByteCount: Int64((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), countStyle: .file)) }
        }
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        if kind == .history {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "消去", style: .plain, target: self, action: #selector(clearHistory))
        }
    }
    @objc private func clearHistory() { DataStore.shared.clearHistory(); tableView.reloadData() }
    override func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { max(items.count, 1) }
    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if items.isEmpty { cell.textLabel?.text = "まだありません"; cell.textLabel?.textColor = .secondaryLabel; return cell }
        cell.textLabel?.text = items[ip.row].title
        cell.detailTextLabel?.text = items[ip.row].subtitle
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.imageView?.image = UIImage(systemName: kind == .bookmarks ? "bookmark" : kind == .history ? "clock" : "arrow.down.circle")
        cell.imageView?.tintColor = .label
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) {
        guard !items.isEmpty else { return }
        if kind == .downloads {
            let url = DataStore.shared.downloads()[ip.row]
            let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            present(av, animated: true); return
        }
        if let u = URL(string: items[ip.row].subtitle) { onSelectURL?(u); dismiss(animated: true) }
    }
    override func tableView(_ tv: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        guard kind != .downloads, !items.isEmpty else { return nil }
        let del = UIContextualAction(style: .destructive, title: "削除") { _, _, done in
            if self.kind == .bookmarks { DataStore.shared.removeBookmark(at: ip.row) } else { DataStore.shared.removeHistory(at: ip.row) }
            tv.reloadData(); done(true)
        }
        return UISwipeActionsConfiguration(actions: [del])
    }
}

/// リーダーモード: 本文だけを美しいタイポグラフィで
final class ReaderViewController: UIViewController {
    private let webView = WKWebView()
    init(html: String, title: String, base: URL?) {
        super.init(nibName: nil, bundle: nil)
        self.title = title
        let css = """
        <style>
        body{font-family:-apple-system,Georgia,serif;font-size:19px;line-height:1.75;color:#1c1c1e;background:#fff;margin:0;padding:28px 22px 60px;max-width:720px;margin-inline:auto}
        @media (prefers-color-scheme: dark){body{background:#000;color:#f2f2f7}}
        img,video{max-width:100%;height:auto;border-radius:12px}
        a{color:#0a84ff;text-decoration:none}
        h1,h2,h3{font-family:-apple-system,sans-serif;line-height:1.3}
        </style>
        """
        let doc = "<html><head><meta name='viewport' content='width=device-width,initial-scale=1'>\(css)</head><body>\(html)</body></html>"
        webView.loadHTMLString(doc, baseURL: base)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() { view = webView }
}

/// 設定
final class SettingsViewController: UITableViewController {
    var onChanged: (() -> Void)?
    init() { super.init(style: .insetGrouped); title = "設定" }
    required init?(coder: NSCoder) { fatalError() }
    private let rows: [(title: String, symbol: String)] = [
        ("広告ブロック", "shield"),
        ("Webページをダークに", "moon.fill"),
    ]
    override func numberOfSections(in tv: UITableView) -> Int { 3 }
    override func tableView(_ tv: UITableView, titleForHeaderInSection s: Int) -> String? { ["プライバシーと表示", "検索エンジン", "フィルタ"][s] }
    override func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? rows.count : s == 1 ? SearchEngine.allCases.count : 1 }
    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        if ip.section == 0 {
            cell.textLabel?.text = rows[ip.row].title
            cell.imageView?.image = UIImage(systemName: rows[ip.row].symbol); cell.imageView?.tintColor = .label
            let sw = UISwitch()
            sw.isOn = ip.row == 0 ? AdBlockEngine.shared.enabled : UserDefaults.standard.bool(forKey: "darkWeb")
            sw.tag = ip.row; sw.addTarget(self, action: #selector(toggled(_:)), for: .valueChanged)
            cell.accessoryView = sw; cell.selectionStyle = .none
        } else if ip.section == 1 {
            let e = SearchEngine.allCases[ip.row]
            cell.textLabel?.text = e.rawValue
            cell.accessoryType = e == SearchEngine.current ? .checkmark : .none
        } else {
            cell.textLabel?.text = "広告フィルタを今すぐ更新"
            cell.imageView?.image = UIImage(systemName: "arrow.clockwise"); cell.imageView?.tintColor = .label
        }
        return cell
    }
    override func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) {
        tv.deselectRow(at: ip, animated: true)
        if ip.section == 1 { SearchEngine.current = SearchEngine.allCases[ip.row]; tv.reloadData(); onChanged?() }
        if ip.section == 2 { AdBlockEngine.shared.updateFilters { [weak self] in self?.showToast("フィルタを更新しました") } }
    }
    @objc private func toggled(_ sw: UISwitch) {
        if sw.tag == 0 { AdBlockEngine.shared.enabled = sw.isOn; UserDefaults.standard.set(sw.isOn, forKey: "adblock") }
        else { UserDefaults.standard.set(sw.isOn, forKey: "darkWeb") }
        onChanged?()
        showToast("再読み込みで反映されます")
    }
    private func showToast(_ s: String) {
        let ac = UIAlertController(title: nil, message: s, preferredStyle: .alert)
        present(ac, animated: true); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { ac.dismiss(animated: true) }
    }
}
