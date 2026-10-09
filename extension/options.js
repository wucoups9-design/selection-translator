const target = document.querySelector('#target');
const save = document.querySelector('#save');
const status = document.querySelector('#status');
chrome.storage.sync.get({targetLanguage: 'zh-CN'}, value => { target.value = value.targetLanguage; });
save.addEventListener('click', () => chrome.storage.sync.set({targetLanguage: target.value}, () => { status.textContent = '已保存'; setTimeout(() => status.textContent = '', 1600); }));
