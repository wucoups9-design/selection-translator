# 本地翻译服务契约

`POST /translate`

请求：
```json
{"text":"The result is significant.","targetLanguage":"zh-CN","sourceLanguage":"auto"}
```

响应：
```json
{"translation":"这个结果很重要。","sourceLanguage":"en"}
```

建议服务端支持：超时 8 秒、最近 100 条缓存、术语表替换、API key 只保存在本机钥匙串或环境变量。
