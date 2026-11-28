import Foundation
enum CosmeticInjector {
    /// 後から差し込まれる広告にも効くよう MutationObserver で再適用する。
    /// display:none の一括 style だけだと SPA で剥がされる事例があるため、実要素への style 付与も併用。
    static func js(selectors: [String]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: selectors)
        let json = String(data: data, encoding: .utf8)!
        return """
        (() => {
          const SEL = \(json);
          const hide = () => { let n = 0; for (const s of SEL) { try {
            document.querySelectorAll(s).forEach(el => { if (!el.hasAttribute('data-tani-hidden')) { n++; } el.style.setProperty('display','none','important'); el.setAttribute('data-tani-hidden','1'); });
          } catch(e){} } if (n > 0) { try { window.webkit.messageHandlers.adblock.postMessage({count: n}); } catch(e){} } };
          hide();
          new MutationObserver(() => hide()).observe(document.documentElement, {childList:true, subtree:true});
          document.addEventListener('DOMContentLoaded', hide);
        })();
        """
    }
}
enum Scriptlets {
    static func js(forHost host: String) -> String {
        var js = """
        (() => {
          // 代表的 scriptlet の互換実装: 広告系グローバルを無害化し、検知 bait を守る
          try { Object.defineProperty(window, 'adsbygoogle', { value: { push(){} }, writable:false }); } catch(e){}
          window.__taniAdBlock = true;
        })();
        """
        if host.contains("youtube.com") {
            js += """
            (() => {
              // YouTube: プレイヤー広告をスキップ/ミュートし、ad JSON を prune する
              const tick = () => {
                const skip = document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button-modern');
                if (skip) skip.click();
                const ad = document.querySelector('.ad-showing video');
                if (ad) { ad.muted = true; if (isFinite(ad.duration)) { try { ad.currentTime = ad.duration; } catch(e){} } }
                document.querySelectorAll('ytd-ad-slot-renderer, ytd-in-feed-ad-layout-renderer, #player-ads').forEach(el=>el.remove());
              };
              setInterval(tick, 800);
            })();
            """
        }
        return js
    }
}
