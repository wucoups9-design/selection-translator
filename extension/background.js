const DEFAULT_TARGET = 'zh-CN';
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.type !== 'translate') return;
  (async () => {
    const {targetLanguage = DEFAULT_TARGET} = await chrome.storage.sync.get({targetLanguage: DEFAULT_TARGET});
    const query = new URLSearchParams({client:'gtx', sl:'auto', tl:targetLanguage, dt:'t', q:message.text});
    const response = await fetch('https://translate.googleapis.com/translate_a/single?' + query);
    if (!response.ok) throw new Error('翻译服务暂时不可用');
    const data = await response.json();
    sendResponse({translation: (data[0] || []).map(part => part[0]).join(''), sourceLanguage: data[2] || 'auto'});
  })().catch(error => sendResponse({error: error.message}));
  return true;
});
