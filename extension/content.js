(() => {
  let card, press, pending, expiry;
  const distance = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
  const point = event => ({x: event.clientX, y: event.clientY, time: event.timeStamp});
  const plain = event => event.button === 0 &&
    !event.shiftKey && !event.ctrlKey && !event.metaKey && !event.altKey;
  const inCard = event => card?.contains(event.target);

  function forget() {
    clearTimeout(expiry);
    pending = null;
    press = null;
  }

  function removeCard() {
    card?.remove();
    card = null;
  }

  function leavePage() {
    forget();
    removeCard();
  }

  function stageSelection() {
    forget();
    const selection = window.getSelection();
    if (!selection?.rangeCount || selection.isCollapsed) return;
    const text = selection.toString().trim().replace(/\s+/g, ' ');
    if (!/[A-Za-z]/.test(text) || text.length > 2000) return;
    // The first tap may collapse the range. Store its text and position now.
    const {left, bottom} = selection.getRangeAt(0).getBoundingClientRect();
    pending = {text, left, bottom, url: location.href};
    expiry = setTimeout(forget, 12000);
  }

  function translate({text, left, bottom, url}) {
    removeCard();
    const panel = document.createElement('div');
    card = panel;
    panel.className = 'selection-translator-card';
    panel.textContent = '翻译中…';
    panel.style.left = Math.max(12, Math.min(left, innerWidth - 392)) + 'px';
    panel.style.top = Math.max(12, Math.min(bottom + 10, innerHeight - 140)) + 'px';
    document.body.appendChild(panel);
    chrome.runtime.sendMessage({type: 'translate', text}, result => {
      const error = chrome.runtime.lastError?.message || result?.error;
      if (card !== panel) return;
      if (location.href !== url) return removeCard();
      if (error || !result?.translation) {
        panel.textContent = error ? '翻译失败，' + error : '没有返回翻译';
        return;
      }
      panel.textContent = result.translation;
      const copy = document.createElement('button');
      copy.className = 'selection-translator-copy';
      copy.textContent = '复制';
      copy.onclick = async event => {
        event.stopPropagation();
        await navigator.clipboard.writeText(result.translation);
        copy.textContent = '已复制';
      };
      panel.append(document.createElement('br'), copy);
    });
  }

  document.addEventListener('mousedown', event => {
    if (!event.isTrusted) return;
    if (!plain(event) || inCard(event) ||
        event.target.closest?.('input, textarea, select, button, a[href], [contenteditable="true"]')) {
      forget();
      return;
    }
    press = point(event);
  }, true);

  document.addEventListener('mouseup', event => {
    if (!event.isTrusted || !press) return;
    const down = press;
    press = null;
    if (!plain(event) || inCard(event)) return forget();
    if (distance(down, point(event)) > 5) return stageSelection();

    removeCard();
    if (!pending || pending.url !== location.href) return forget();
    // A drag release may count as a click in the browser. Require two
    // distinct taps *after* the drag, regardless of that click count.
    if (!pending.first) {
      pending.first = down;
      return;
    }
    const candidate = pending;
    forget();
    const elapsed = down.time - candidate.first.time;
    if (elapsed > 0 && elapsed <= 1000 && event.detail >= 2 &&
        distance(candidate.first, down) <= 8) translate(candidate);
  }, true);

  for (const type of ['copy', 'cut', 'dragstart', 'pointercancel']) {
    document.addEventListener(type, forget, true);
  }
  document.addEventListener('scroll', forget, {capture: true, passive: true});
  window.addEventListener('blur', forget);
  window.addEventListener('pagehide', leavePage);
  window.addEventListener('popstate', leavePage);
  window.addEventListener('hashchange', leavePage);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) forget();
  });
})();
