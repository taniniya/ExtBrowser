# TaniBrowser for iOS 15
Chrome拡張が使える iOS 15 向けブラウザ（互換レイヤー方式）

## なぜ普通には動かないか
- iOS 15 のブラウザは全て WebKit (WKWebView) 必須。Chromium は入れられない。
- Chrome拡張の `chrome.webRequest` (blocking) は WKWebView に無い → uBlock Origin 等はそのままでは起動しない/効かない事例が多い。
- MV3 の service worker は WKWebView に無い。

## 工夫（このアプリの方式）
1. **拡張互換レイヤー**: manifest.json を読み、content_scripts をマッチパターンで注入。`chrome.storage / runtime / tabs` 等を JS シムで提供。popup.html は小窓 WebView で表示。background は隠し WebView で常駐（アプリ起動中のみ）。
2. **広告ブロック 3層併用**（拡張が起動しなくても効くよう、ブラウザ本体に内蔵）:
   - 第1層: フィルタリスト (EasyList / EasyPrivacy / AdGuard Japanese / uBlock filters) を **WKContentRuleList** に変換してネイティブでリクエスト遮断。ページ読み込み前に止まるので速く、バッテリーも食わない。
   - 第2層: コスメティックフィルタ `##selector` を JS+MutationObserver で注入し、広告枠を隠す。後から差し込まれる広告にも追従。
   - 第3層: scriptlet (`##+js(...)`) の主要なもの (set-constant, abort-on-property-read 等) と YouTube 用 ad-skip を独自実装で注入。広告検知回避の定番処理も含む。
   - 変換できない複雑なルールは捨てずに記録し、分割コンパイル (WKContentRuleList は 1リストあたり上限があるため 40,000件ごとに分割) で「リストが大きすぎて全部無効化」事故を防ぐ。1リストがコンパイル失敗しても他は有効なままにする。
3. **declarativeNetRequest 互換**: 拡張の DNR ルールセットを読み、block/redirect ルールを WKContentRuleList に合流させる。

## 対応状況
- ◎ content_scripts 型拡張（Dark Reader 系、ユーザースクリプト系、ページ改変系の多く）
- ◎ popup / options ページ、chrome.storage.local/sync, runtime.sendMessage
- ○ background scripts (MV2) — 隠しWebViewで実行。MV3 service_worker は background ページとして実行する互換モード
- × webRequest blocking に全面依存する拡張（本家 uBlock Origin 等）→ 代わりに内蔵AdBlockを使う設計。uBlock のフィルタリスト自体は取り込める
- × native messaging, debugger, proxy API 依存の拡張

## ビルド (Mac不要)
このフォルダを GitHub リポジトリに push すると Actions (macOS) が unsigned IPA を作る。
iOS 15 への入れ方: SideStore / AltStore で署名してインストール、または TrollStore 対応機種ならそのまま。
Xcode がある場合は `brew install xcodegen && xcodegen generate && open ExtBrowser.xcodeproj`

## フィルタ更新
アプリ内 設定 > 広告ブロック > フィルタ更新。既定リスト:
- EasyList, EasyPrivacy
- AdGuard Japanese filter
- uBlock filters (変換可能なものだけ取り込む)
初回起動時は同梱済みの最小リストで即ブロック開始し、裏で完全版をDL/コンパイルする（「起動直後は効かない」対策）。

## Chrome Web Store から直接インストール (v0.3.0〜)

- ストアの詳細ページを開くとインストール確認ダイアログが出ます
- メニュー → 拡張機能 →「Chrome Web Store を開く」「ストアのURL / IDから追加」も使えます
- 取得は Chrome 公式の update2/crx 配信から CRX をダウンロードし、ID をフォルダ名にして保存するので再インストール=更新になります
- ファイル取り込み (.zip/.crx) も従来通り使えます
