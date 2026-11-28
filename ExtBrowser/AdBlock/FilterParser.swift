import Foundation
/// Adblock Plus / uBlock 記法 → WKContentRuleList 変換。
/// 変換できないルール (正規表現の複雑なもの, $csp 等) は dropped として数え、黙って全体を壊さない。
enum FilterParser {
    struct Parsed {
        var contentRules: [[String: Any]] = []
        var cosmeticByDomain: [String: [String]] = [:]
        var globalCosmetic: [String] = []
        var dropped = 0
    }
    static func parse(_ text: String) -> Parsed {
        var p = Parsed()
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("!") || line.hasPrefix("[") { continue }
            if line.contains("#@#") { continue } // コスメティック例外は簡易版では未対応 (誤って隠すより安全)
            if let r = line.range(of: "##+js(") { // scriptlet は Scriptlets.swift 側で扱うためここでは数だけ
                _ = r; continue
            }
            if let r = line.range(of: "##") {
                let domainPart = String(line[..<r.lowerBound]); let selector = String(line[r.upperBound...])
                if selector.isEmpty || selector.contains(":style(") { p.dropped += 1; continue }
                if domainPart.isEmpty { p.globalCosmetic.append(selector) }
                else { for d in domainPart.split(separator: ",") { p.cosmeticByDomain[String(d), default: []].append(selector) } }
                continue
            }
            // ネットワークルール
            var rule = line; var isException = false
            if rule.hasPrefix("@@") { isException = true; rule = String(rule.dropFirst(2)) }
            var options: [String] = []
            if let idx = rule.lastIndex(of: "$") { options = rule[rule.index(after: idx)...].split(separator: ",").map(String.init); rule = String(rule[..<idx]) }
            guard let filter = urlFilter(from: rule) else { p.dropped += 1; continue }
            var trigger: [String: Any] = ["url-filter": filter]
            // $domain= の反映
            if let domOpt = options.first(where: { $0.hasPrefix("domain=") }) {
                let domains = domOpt.dropFirst(7).split(separator: "|").map { "*" + $0 + "*" }
                if !domains.isEmpty { trigger["if-domain"] = domains }
            }
            let resourceTypes = options.compactMap { opt -> String? in
                switch opt { case "script": return "script"; case "image": return "image"; case "stylesheet": return "style-sheet";
                             case "xmlhttprequest": return "raw"; case "media": return "media"; case "font": return "font"; default: return nil }
            }
            if !resourceTypes.isEmpty { trigger["resource-type"] = resourceTypes }
            if options.contains("third-party") { trigger["load-type"] = ["third-party"] }
            let actionType = isException ? "ignore-previous-rules" : "block"
            p.contentRules.append(["trigger": trigger, "action": ["type": actionType]])
        }
        return p
    }
    static func urlFilter(from rule: String) -> String? {
        var r = rule
        if r.contains("/") && r.hasPrefix("/") && r.hasSuffix("/") { return nil } // 正規表現ルールは WK 変換不可
        var out = ""
        if r.hasPrefix("||") { out = "^https?://([^/]+\\.)?"; r = String(r.dropFirst(2)) }
        else if r.hasPrefix("|") { out = "^"; r = String(r.dropFirst()) }
        for ch in r {
            switch ch {
            case "^": out += "([^a-zA-Z0-9_.%-]|$)"
            case "*": out += ".*"
            case "|": out += "$"
            case ".", "+", "?", "(", ")", "[", "]", "{", "}", "$": out += "\\" + String(ch)
            default: out.append(ch)
            }
        }
        return out.isEmpty ? nil : out
    }
}
