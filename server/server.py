#!/usr/bin/env python3
import json, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body):
        raw=json.dumps(body, ensure_ascii=False).encode(); self.send_response(code); self.send_header('Content-Type','application/json; charset=utf-8'); self.send_header('Access-Control-Allow-Origin','*'); self.send_header('Access-Control-Allow-Headers','Content-Type'); self.send_header('Content-Length',str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def do_OPTIONS(self): self._send(200,{})
    def do_POST(self):
        if self.path != '/translate': return self._send(404, {'error':'not found'})
        try:
            n=int(self.headers.get('Content-Length','0')); req=json.loads(self.rfile.read(n)); text=req.get('text','').strip()
            if not text: return self._send(400, {'error':'empty text'})
            q=urllib.parse.urlencode({'client':'gtx','sl':req.get('sourceLanguage','auto'),'tl':req.get('targetLanguage','zh-CN'),'dt':'t','q':text})
            with urllib.request.urlopen('https://translate.googleapis.com/translate_a/single?'+q, timeout=8) as resp: data=json.load(resp)
            translation=''.join(x[0] for x in data[0] if x[0]); source=data[2] if len(data)>2 else 'auto'
            self._send(200, {'translation':translation, 'sourceLanguage':source})
        except Exception as e: self._send(502, {'error':str(e)})
    def log_message(self,*args): pass

if __name__=='__main__':
    print('翻译服务已启动：http://127.0.0.1:8787')
    ThreadingHTTPServer(('127.0.0.1',8787), Handler).serve_forever()
