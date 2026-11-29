import Foundation

/// Chrome Web Store から直接インストールするための取得まわり。
/// 仕組み: ストア詳細ページのURL末尾にある拡張ID (a-p の32文字) を取り出し、
/// Chrome の公式アップデート配信エンドポイント (update2/crx) から .crx 本体を取得する。
/// これは Chrome 以外のブラウザ (Chromium系やダウンローダ) が使う公開経路。
enum WebStoreInstaller {
    static let storeHome = URL(string: "https://chromewebstore.google.com/")!

    /// 拡張IDとして妥当な文字列か (Chrome の ID は a-p の32文字)
    static func isValidID(_ s: String) -> Bool {
        s.count == 32 && s.allSatisfy { $0 >= "a" && $0 <= "p" }
    }

    /// ストアのURL / ただのID文字列 のどちらからでも ID を抜く
    static func extractID(from text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isValidID(t) { return t }
        guard let url = URL(string: t) else { return nil }
        return extractID(from: url)
    }

    /// URL が Chrome Web Store の詳細ページなら、その拡張IDを返す
    static func extractID(from url: URL) -> String? {
        guard let host = url.host, host == "chromewebstore.google.com" || host == "chrome.google.com" else { return nil }
        // /detail/<name>/<id> または /webstore/detail/<name>/<id>
        for part in url.pathComponents where isValidID(part) { return part }
        return nil
    }

    /// CRX 本体をダウンロードする URL (公式 update2 エンドポイント)
    static func crxDownloadURL(id: String) -> URL {
        let x = "id%3D\(id)%26installsource%3Dondemand%26uc"
        return URL(string: "https://clients2.google.com/service/update2/crx?response=redirect&prodversion=120.0&acceptformat=crx2,crx3&x=\(x)")!
    }

    enum StoreError: LocalizedError {
        case badResponse(Int)
        case notCRX
        var errorDescription: String? {
            switch self {
            case .badResponse(let c): return "ストアから取得できませんでした (HTTP \(c))"
            case .notCRX: return "拡張の本体 (CRX) が返ってきませんでした"
            }
        }
    }

    /// CRX を取得してインストールまで行う
    static func install(id: String, completion: @escaping (Result<InstalledExtension, Error>) -> Void) {
        var req = URLRequest(url: crxDownloadURL(id: id))
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error { DispatchQueue.main.async { completion(.failure(error)) }; return }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                DispatchQueue.main.async { completion(.failure(StoreError.badResponse(http.statusCode))) }; return
            }
            guard let data, data.count > 4, data[0] == 0x43, data[1] == 0x72, data[2] == 0x32, data[3] == 0x34 else {
                DispatchQueue.main.async { completion(.failure(StoreError.notCRX)) }; return
            }
            DispatchQueue.main.async {
                do { completion(.success(try ExtensionManager.shared.installFromData(data, crxID: id))) }
                catch { completion(.failure(error)) }
            }
        }.resume()
    }
}
