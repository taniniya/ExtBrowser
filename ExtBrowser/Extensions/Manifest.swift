import Foundation
struct Manifest: Codable {
    var manifest_version: Int = 2
    var name: String = "extension"
    var version: String = "0"
    var description: String?
    struct ContentScript: Codable {
        var matches: [String] = []
        var exclude_matches: [String]?
        var js: [String]?; var css: [String]?
        var run_at: String? // document_start / document_end / document_idle
        var all_frames: Bool?
    }
    var content_scripts: [ContentScript]?
    struct Background: Codable { var scripts: [String]?; var service_worker: String?; var page: String? }
    var background: Background?
    struct Action: Codable { var default_popup: String?; var default_title: String? }
    var action: Action?; var browser_action: Action?; var page_action: Action?
    var options_page: String?
    var permissions: [String]?
    var declarative_net_request: DeclarativeNetRequest?
    struct DeclarativeNetRequest: Codable {
        struct RuleSet: Codable { var id: String; var enabled: Bool?; var path: String }
        var rule_resources: [RuleSet]?
    }
    var popupPath: String? { action?.default_popup ?? browser_action?.default_popup ?? page_action?.default_popup }
}
struct InstalledExtension: Codable {
    var id: String; var dirName: String; var manifest: Manifest
    var enabled: Bool = true
}
func matchPattern(_ pattern: String, matchesURL url: URL) -> Bool {
    // Chrome match pattern: <scheme>://<host>/<path>  (簡易実装: * はワイルドカード)
    if pattern == "<all_urls>" { return true }
    let esc = NSRegularExpression.escapedPattern(for: pattern)
        .replacingOccurrences(of: "\\*", with: ".*")
    let re = try? NSRegularExpression(pattern: "^" + esc + "$")
    let s = url.absoluteString
    return re?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
}
