(() => {
  let card;
  const text = () => window.getSelection()?.toString().trim().replace(/\s+/g, ' ') || '';
  function removeCard() { card?.remove(); card = null; }
  function position() {
    const range = window.getSelection()?.rangeCount ? window.getSelection().getRangeAt(0).getBoundingClientRect() : null;
    const left = Math.max(12, Math.min((range?.left || 20), innerWidth - 392));
    const top = Math.max(12, Math.min((range?.bottom || 20) + 10, innerHeight - 140));
    return {left, top};
  }
  function showLoading() {
    removeCard(); card = document.createElement('div'); card.className = 'selection-translator-card'; card.textContent = '翻译中…'; Object.assign(card.style, position()); document.body.appendChild(card);
  }
  function showResult(result) {
    if (!card) return;
    if (result?.error) { card.textContent = '翻译失败：' + result.error; return; }
    card.textContent = result.translation || '没有返回翻译';
    const copy = document.createElement('button'); copy.className = 'selection-translator-copy'; copy.textContent = '复制';
    copy.onclick = async (event) => { event.stopPropagation(); await navigator.clipboard.writeText(result.translation || ''); copy.textContent = '已复制'; };
    card.append(document.createElement('br'), copy);
  }
  function translateSelection() {
    const selected = text(); if (!selected || selected.length > 2000) return;
    showLoading(); chrome.runtime.sendMessage({type:'translate', text:selected}, showResult);
  }
  document.addEventListener('mouseup', () => setTimeout(translateSelection, 120));
  document.addEventListener('mousedown', event => { if (!event.target.closest('.selection-translator-card')) removeCard(); });
  document.addEventListener('scroll', removeCard, {passive:true});
})();
