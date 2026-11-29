import Foundation
import WebKit
import ZIPFoundation

/// 拡張の読み込み・保持・注入。起動しない事例対策:
/// - manifest 解析失敗は拡張単位で隔離し、他に波及させない
/// - content script はファイル欠落を事前チェックし、欠けたものだけスキップしてログに残す
final class ExtensionManager: NSObject {
    static let shared = ExtensionManager()
    private(set) var extensions: [InstalledExtension] = []
    var backgroundWebViews: [String: WKWebView] = [:]
    var rootDir: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Extensions") }

    func loadInstalled() {
        try? FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        guard let dirs = try? FileManager.default.contentsOfDirectory(at: rootDir, includingPropertiesForKeys: nil) else { return }
        extensions = dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
                  let m = try? JSONDecoder().decode(Manifest.self, from: data) else {
                NSLog("[Ext] manifest unreadable, skipped: %@", dir.lastPathComponent); return nil
            }
            return InstalledExtension(id: dir.lastPathComponent, dirName: dir.lastPathComponent, manifest: m)
        }
        extensions.forEach(startBackground)
    }

    /// .zip (展開済み拡張を固めたもの) / .crx (先頭ヘッダを読み飛ばす) を取り込む
    func install(from url: URL) throws -> InstalledExtension {
        let data = try Data(contentsOf: url)
        var zipData = data
        if url.pathExtension.lowercased() == "crx" { zipData = Self.stripCRXHeader(data) }
        let id = UUID().uuidString.prefix(8).lowercased()
        let dest = rootDir.appendingPathComponent(String(id))
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).zip")
        try zipData.write(to: tmp)
        try FileManager.default.unzipItem(at: tmp, to: dest)
        // フォルダが1階層余分な場合を吸収
        let mf = findManifest(in: dest) ?? dest.appendingPathComponent("manifest.json")
        guard let mdata = try? Data(contentsOf: mf),
              let m = try? JSONDecoder().decode(Manifest.self, from: mdata) else {
            throw NSError(domain: "Ext", code: 1, userInfo: [NSLocalizedDescriptionKey: "manifest.json が読めませんでした"])
        }
        let ext = InstalledExtension(id: String(id), dirName: String(id), manifest: m)
        extensions.append(ext); startBackground(ext)
        return ext
    }
    /// データから直接インストール (Web Store の CRX 用)。crxID があればそれを ID/フォルダ名にして上書き更新できる
    func installFromData(_ data: Data, crxID: String? = nil) throws -> InstalledExtension {
        var zipData = data
        if data.count > 4, data[0] == 0x43, data[1] == 0x72, data[2] == 0x32, data[3] == 0x34 { zipData = Self.stripCRXHeader(data) }
        let id = crxID ?? String(UUID().uuidString.prefix(8).lowercased())
        let dest = rootDir.appendingPathComponent(id)
        // 更新時は旧フォルダと旧エントリを消してから展開
        try? FileManager.default.removeItem(at: dest)
        extensions.removeAll { $0.id == id }
        if let bg = backgroundWebViews[id] { bg.stopLoading(); backgroundWebViews[id] = nil }
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).zip")
        try zipData.write(to: tmp)
        try FileManager.default.unzipItem(at: tmp, to: dest)
        // manifest が1階層下にある場合は中身を持ち上げる
        if !FileManager.default.fileExists(atPath: dest.appendingPathComponent("manifest.json").path),
           let mf = findManifest(in: dest) {
            let sub = mf.deletingLastPathComponent()
            for item in (try? FileManager.default.contentsOfDirectory(at: sub, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.moveItem(at: item, to: dest.appendingPathComponent(item.lastPathComponent))
            }
            try? FileManager.default.removeItem(at: sub)
        }
        guard let mdata = try? Data(contentsOf: dest.appendingPathComponent("manifest.json")),
              let m = try? JSONDecoder().decode(Manifest.self, from: mdata) else {
            throw NSError(domain: "Ext", code: 1, userInfo: [NSLocalizedDescriptionKey: "manifest.json が読めませんでした"])
        }
        let ext = InstalledExtension(id: id, dirName: id, manifest: m)
        extensions.append(ext); startBackground(ext)
        return ext
    }
    /// その ID の拡張が入っているか
    func isInstalled(id: String) -> Bool { extensions.contains { $0.id == id } }

    private func findManifest(in dir: URL) -> URL? {
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent("manifest.json").path) { return dir.appendingPathComponent("manifest.json") }
        if let subs = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for s in subs { if FileManager.default.fileExists(atPath: s.appendingPathComponent("manifest.json").path) { return s.appendingPathComponent("manifest.json") } }
        }
        return nil
    }
    static func stripCRXHeader(_ d: Data) -> Data {
        guard d.count > 16, d[0]==0x43, d[1]==0x72, d[2]==0x32, d[3]==0x34 else { return d } // Cr24
        let version = d.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) }
        if version == 3 {
            let headerLen = d.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self) }
            return d.subdata(in: Int(12+headerLen)..<d.count)
        }
        let pub = d.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self) }
        let sig = d.withUnsafeBytes { $0.load(fromByteOffset: 12, as: UInt32.self) }
        return d.subdata(in: Int(16+pub+sig)..<d.count)
    }

    func startBackground(_ ext: InstalledExtension) {
        guard ext.enabled else { return }
        let files = ext.manifest.background?.scripts ?? ext.manifest.background?.service_worker.map { [$0] } ?? []
        guard !files.isEmpty else { return }
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.addUserScript(WKUserScript(source: ChromeShim.js(extId: ext.id), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let wv = WKWebView(frame: .zero, configuration: cfg)
        let dir = rootDir.appendingPathComponent(ext.dirName)
        var html = "<html><body>"
        for f in files { if let js = try? String(contentsOf: dir.appendingPathComponent(f)) { html += "<script>\(js)</script>" } }
        html += "</body></html>"
        wv.loadHTMLString(html, baseURL: dir)
        backgroundWebViews[ext.id] = wv // 隠しWebViewで常駐させる（WKWebViewはこれが無いとJSが止まる）
    }

    /// ページに注入すべき user scripts を URL から組み立てる
    func userScripts(for url: URL) -> [WKUserScript] {
        var out: [WKUserScript] = []
        for ext in extensions where ext.enabled {
            let dir = rootDir.appendingPathComponent(ext.dirName)
            for cs in ext.manifest.content_scripts ?? [] {
                guard cs.matches.contains(where: { matchPattern($0, matchesURL: url) }) else { continue }
                let time: WKUserScriptInjectionTime = cs.run_at == "document_start" ? .atDocumentStart : .atDocumentEnd
                out.append(WKUserScript(source: ChromeShim.js(extId: ext.id), injectionTime: time, forMainFrameOnly: !(cs.all_frames ?? false)))
                for css in cs.css ?? [] { if let s = try? String(contentsOf: dir.appendingPathComponent(css)) {
                    out.append(WKUserScript(source: "(()=>{const st=document.createElement('style');st.textContent=\(jsonString(s));document.documentElement.appendChild(st)})()", injectionTime: time, forMainFrameOnly: !(cs.all_frames ?? false))) } }
                for js in cs.js ?? [] {
                    if let s = try? String(contentsOf: dir.appendingPathComponent(js)) {
                        out.append(WKUserScript(source: s, injectionTime: time, forMainFrameOnly: !(cs.all_frames ?? false)))
                    } else { NSLog("[Ext] missing content script %@ in %@", js, ext.manifest.name) }
                }
            }
        }
        return out
    }
    func jsonString(_ s: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [s])
        let arr = String(data: data, encoding: .utf8)!
        return String(arr.dropFirst().dropLast())
    }
}
