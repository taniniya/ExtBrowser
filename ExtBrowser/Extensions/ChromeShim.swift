import Foundation
/// chrome.* / browser.* シム。WKWebView には無い API を JS で吸収する。
/// storage は localStorage (拡張IDで名前空間分離), runtime.sendMessage は
/// ネイティブ経由で background 隠しWebView へ中継する (BrowserViewController が処理)。
enum ChromeShim {
    static func js(extId: String) -> String {
        """
        (() => {
          if (window.__taniShim) return; window.__taniShim = true;
          const EXT_ID = "\(extId)";
          const store = {
            get(k, cb){ const o={}; const keys = k==null?[]:(Array.isArray(k)?k:[k]);
              keys.forEach(key=>{ const v = localStorage.getItem('ext:'+EXT_ID+':'+key); if(v!==null){ try{o[key]=JSON.parse(v)}catch(e){o[key]=v} } });
              if (cb) cb(o); return Promise.resolve(o); },
            set(o, cb){ Object.entries(o).forEach(([k,v])=>localStorage.setItem('ext:'+EXT_ID+':'+k, JSON.stringify(v))); if(cb)cb(); return Promise.resolve(); },
            remove(k, cb){ (Array.isArray(k)?k:[k]).forEach(key=>localStorage.removeItem('ext:'+EXT_ID+':'+key)); if(cb)cb(); return Promise.resolve(); }
          };
          const listeners = [];
          window.chrome = window.browser = {
            runtime: {
              id: EXT_ID,
              getURL: p => 'tani-ext://' + EXT_ID + '/' + String(p).replace(/^\\//,''),
              sendMessage(msg, cb){ window.webkit?.messageHandlers?.runtimeMessage?.postMessage({extId: EXT_ID, message: msg});
                if (cb) setTimeout(()=>cb(undefined), 0); return Promise.resolve(undefined); },
              onMessage: { addListener(fn){ listeners.push(fn); } },
              lastError: undefined
            },
            storage: { local: store, sync: store, onChanged: { addListener(){} } },
            tabs: {
              query(q, cb){ const t=[{id:1, active:true, url: location.href, title: document.title}]; if(cb)cb(t); return Promise.resolve(t); },
              sendMessage(id, msg, cb){ listeners.forEach(f=>f(msg, {tab:{id:1}}, ()=>{})); if(cb)cb(); }
            },
            // webRequest blocking は WKWebView に無い。登録だけ受けて無害化する
            // (これが無いと uBlock 等が例外で丸ごと起動失敗する)。実際の遮断は内蔵 AdBlock が担う。
            webRequest: { onBeforeRequest: { addListener(){}, removeListener(){} },
                          onHeadersReceived: { addListener(){}, removeListener(){} } },
            declarativeNetRequest: { getEnabledRulesets: async () => [], updateEnabledRulesets: async () => {} },
            action: { setBadgeText(){}, onClicked: { addListener(){} } },
            browserAction: { setBadgeText(){}, onClicked: { addListener(){} } },
            i18n: { getMessage: (k) => k },
            permissions: { contains: (p, cb)=>{ if(cb)cb(true); return Promise.resolve(true); } }
          };
          window.__taniOnMessage = (msg) => { listeners.forEach(f=>{ try{f(msg,{id:EXT_ID},()=>{})}catch(e){} }); };
        })();
        """
    }
}
