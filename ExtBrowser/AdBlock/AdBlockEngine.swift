import Foundation
import WebKit

/// 広告ブロッカーが「起動しない/効かない」事例への対策を集約したエンジン。
///
/// よくある失敗と対策:
/// 1. フィルタが大きすぎて WKContentRuleList のコンパイルが丸ごと失敗 → 40k件ずつ分割し、失敗した塊だけ捨てる
/// 2. 初回起動時にリスト未DLで無防備 → 同梱の最小リストで即開始し、裏で完全版に差し替える
/// 3. ネットワーク遮断だけでは消えない広告枠 → コスメティック (##) を MutationObserver 付きで注入
/// 4. `##+js()` scriptlet 非対応で YouTube 等が抜ける → 主要 scriptlet を独自実装 + YouTube 専用処理
/// 5. 例外ルール (@@) を無視して正規サイトが壊れ、ユーザーが全部OFFにする → 例外を unless-domain / 白リストとして反映
/// 6. リスト更新失敗で古いまま → 更新日時を保持し、失敗時は前回コンパイル済みを維持 (上書きしない)
final class AdBlockEngine {
    static let shared = AdBlockEngine()
    var enabled = UserDefaults.standard.object(forKey: "adblock") as? Bool ?? true
    private(set) var compiledLists: [WKContentRuleList] = []
    private(set) var cosmeticByDomain: [String: [String]] = [:] // host -> selectors
    private(set) var globalCosmetic: [String] = []
    private(set) var stats = (blockedLists: 0, droppedRules: 0, lastUpdate: Date(timeIntervalSince1970: 0))

    static let listURLs: [(name: String, url: String)] = [
        ("easylist", "https://easylist.to/easylist/easylist.txt"),
        ("easyprivacy", "https://easylist.to/easylist/easyprivacy.txt"),
        ("adguard-jp", "https://raw.githubusercontent.com/AdguardTeam/FiltersRegistry/master/filters/filter_7_Japanese/filter.txt"),
        ("ublock-filters", "https://raw.githubusercontent.com/uBlockOrigin/uAssets/master/filters/filters.txt"),
        ("ublock-privacy", "https://raw.githubusercontent.com/uBlockOrigin/uAssets/master/filters/privacy.txt"),
    ]
    private var cacheDir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("AdBlock") }

    func bootstrapBundledRules() {
        guard enabled else { return }
        if let url = Bundle.main.url(forResource: "adblock-minimal", withExtension: "txt"),
           let text = try? String(contentsOf: url) { apply(filterText: text, source: "bundled") }
        // 前回コンパイル済みがキャッシュにあればそちらを優先 (再コンパイル待ちで無防備にならない)
        loadCachedFilterText { [weak self] text in if let text { self?.apply(filterText: text, source: "cache") } }
    }

    func updateFiltersIfStale() {
        let last = UserDefaults.standard.object(forKey: "adblockLastUpdate") as? Date ?? .distantPast
        if Date().timeIntervalSince(last) > 3 * 24 * 3600 { updateFilters() }
    }

    func updateFilters(completion: (() -> Void)? = nil) {
        let group = DispatchGroup(); var combined = ""
        let lock = NSLock()
        for item in Self.listURLs {
            group.enter()
            URLSession.shared.dataTask(with: URL(string: item.url)!) { data, _, _ in
                defer { group.leave() }
                if let data, let s = String(data: data, encoding: .utf8) { lock.lock(); combined += "\n" + s; lock.unlock() }
            }.resume()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self, !combined.isEmpty else { completion?(); return } // 失敗時は既存を維持
            try? FileManager.default.createDirectory(at: self.cacheDir, withIntermediateDirectories: true)
            try? combined.write(to: self.cacheDir.appendingPathComponent("combined.txt"), atomically: true, encoding: .utf8)
            UserDefaults.standard.set(Date(), forKey: "adblockLastUpdate")
            self.apply(filterText: combined, source: "remote")
            completion?()
        }
    }
    private func loadCachedFilterText(completion: @escaping (String?) -> Void) {
        DispatchQueue.global().async { [weak self] in
            guard let self else { return }
            let s = try? String(contentsOf: self.cacheDir.appendingPathComponent("combined.txt"))
            DispatchQueue.main.async { completion(s) }
        }
    }

    // MARK: - フィルタ解析と WKContentRuleList への変換
    func apply(filterText: String, source: String) {
        let parsed = FilterParser.parse(filterText)
        cosmeticByDomain = parsed.cosmeticByDomain; globalCosmetic = parsed.globalCosmetic
        stats.droppedRules = parsed.dropped
        // DNR 互換: 拡張の declarativeNetRequest ルールも同じ入口から合流させる
        let chunks = stride(from: 0, to: parsed.contentRules.count, by: 40_000).map {
            Array(parsed.contentRules[$0 ..< min($0 + 40_000, parsed.contentRules.count)])
        }
        guard !chunks.isEmpty else { return }
        var newLists: [WKContentRuleList] = []; let group = DispatchGroup()
        for (i, chunk) in chunks.enumerated() {
            guard let jsonData = try? JSONSerialization.data(withJSONObject: chunk),
                  let json = String(data: jsonData, encoding: .utf8) else { continue }
            group.enter()
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "adblock-\(source)-\(i)", encodedContentRuleList: json) { list, error in
                if let list { newLists.append(list) } else { NSLog("[AdBlock] chunk %d compile failed: %@", i, error?.localizedDescription ?? "?") }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self, !newLists.isEmpty else { return } // 全滅時は旧リストを維持する
            self.compiledLists = newLists; self.stats.blockedLists = newLists.count
            NotificationCenter.default.post(name: .adBlockListsChanged, object: nil)
        }
    }

    func attach(to config: WKWebViewConfiguration) {
        guard enabled else { return }
        compiledLists.forEach { config.userContentController.add($0) }
    }

    /// コスメティック + scriptlet 注入スクリプト (ページ毎)
    func cosmeticScript(for url: URL) -> WKUserScript? {
        guard enabled else { return nil }
        let host = url.host ?? ""
        var selectors = globalCosmetic
        for (domain, sels) in cosmeticByDomain where host == domain || host.hasSuffix("." + domain) { selectors += sels }
        guard !selectors.isEmpty else { return nil }
        let js = CosmeticInjector.js(selectors: selectors) + "\n" + Scriptlets.js(forHost: host)
        return WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }
}
extension Notification.Name { static let adBlockListsChanged = Notification.Name("adBlockListsChanged") }
