(() => {
  const d = document.createElement('div');
  d.textContent = '拡張OK';
  d.style.cssText = 'position:fixed;right:12px;bottom:12px;z-index:999999;background:#111;color:#fff;padding:6px 10px;border-radius:999px;font:13px sans-serif';
  document.documentElement.appendChild(d);
  chrome.storage.local.set({ lastVisit: location.href });
})();
