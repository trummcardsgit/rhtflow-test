#!/usr/bin/env python3
"""FLOWI test bridge. No cloud requests, database credentials or conversation logs."""
import hmac
import json
import secrets
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ORIGIN = "https://trummcardsgit.github.io"
HOST = "127.0.0.1:11435"
MODEL = "qwen3.5:2b"
OLLAMA = "http://127.0.0.1:11434"
TOKEN = secrets.token_urlsafe(32)
MAX_BODY = 64000
LIMIT = threading.BoundedSemaphore(1)
SYSTEM = ("Du heisst FLOWI. Du bist der deutschsprachige lokale IT-Assistent von RHTFLOW. "
          "Antworte kurz und professionell. Du hast keinen Zugriff auf Tickets, Firmen, "
          "Passwoerter oder andere RHTFLOW-Daten. Erfinde keine Ticketdaten. "
          "Wenn du etwas nicht weisst, sage es klar. Fuehre keine Aktionen aus.")
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
def sanitize(data):
    if not isinstance(data, dict) or set(data) != {"messages"}:
        raise ValueError()
    msgs = data["messages"]
    if not isinstance(msgs, list) or not 1 <= len(msgs) <= 7:
        raise ValueError()
    for i, msg in enumerate(msgs):
        if not isinstance(msg, dict) or set(msg) != {"role", "content"}:
            raise ValueError()
        if msg["role"] != ("user" if i % 2 == 0 else "assistant"):
            raise ValueError()
        if not isinstance(msg["content"], str) or not 1 <= len(msg["content"]) <= 4000:
            raise ValueError()
    if msgs[-1]["role"] != "user":
        raise ValueError()
    budget = 6000
    chosen = [msgs[-1]]
    budget -= len(msgs[-1]["content"])
    for i in range(len(msgs)-3, -1, -2):
        pair = msgs[i:i+2]
        n = sum(len(m["content"]) for m in pair)
        if n > budget:
            break
        chosen = pair + chosen
        budget -= n
    return {"model": MODEL, "messages": [{"role":"system","content":SYSTEM}] + chosen,
            "stream":True,"think":False,"keep_alive":-1,
            "options":{"num_ctx":4096,"num_predict":512}}
class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    def log_message(self, *_): pass
    def setup(self):
        super().setup()
        self.connection.settimeout(15)
    def headers_out(self, code, content_type="application/json"):
        self.send_response(code)
        if self.headers.get("Origin") == ORIGIN:
            self.send_header("Access-Control-Allow-Origin", ORIGIN)
            self.send_header("Vary", "Origin")
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
    def reply(self, code, payload):
        self.headers_out(code)
        self.end_headers()
        self.wfile.write(json.dumps(payload).encode())
    def origin_ok(self):
        return self.headers.get("Host") == HOST and self.headers.get("Origin") == ORIGIN
    def authenticated(self):
        return self.origin_ok() and hmac.compare_digest(
            self.headers.get("Authorization", "").encode(), ("Bearer "+TOKEN).encode())
    def do_OPTIONS(self):
        if not self.origin_ok() or self.path not in ("/health","/chat"):
            self.reply(403, {"error":"Forbidden"}); return
        self.headers_out(204)
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
        self.send_header("Access-Control-Allow-Private-Network", "true")
        self.send_header("Access-Control-Max-Age", "300")
        self.end_headers()
    def do_GET(self):
        if not self.authenticated():
            self.reply(403, {"error":"Forbidden"}); return
        if self.path != "/health":
            self.reply(404, {"error":"Not found"}); return
        try:
            with OPENER.open(OLLAMA+"/api/tags",timeout=5) as r:
                models=json.loads(r.read(1000000)).get("models",[])
            ready=any(m.get("name")==MODEL or m.get("model")==MODEL for m in models)
            self.reply(200 if ready else 503, {"model":MODEL,"ready":ready})
        except (OSError,ValueError):
            self.reply(503, {"error":"Ollama not ready"})
    def do_POST(self):
        if not self.authenticated():
            self.reply(403, {"error":"Forbidden"}); return
        if self.path != "/chat":
            self.reply(404, {"error":"Not found"}); return
        try:
            if self.headers.get_content_type() != "application/json" or self.headers.get("Transfer-Encoding"):
                raise ValueError()
            length=int(self.headers.get("Content-Length","0"))
            if not 1 <= length <= MAX_BODY:
                raise ValueError()
            payload=sanitize(json.loads(self.rfile.read(length)))
        except (ValueError,TypeError,OSError):
            self.reply(400, {"error":"Invalid request"}); return
        if not LIMIT.acquire(blocking=False):
            self.reply(429, {"error":"Busy"}); return
        try:
            req=urllib.request.Request(OLLAMA+"/api/chat",data=json.dumps(payload).encode(),
                                       headers={"Content-Type":"application/json"},method="POST")
            try:
                upstream=OPENER.open(req,timeout=180)
            except (OSError,ValueError):
                self.reply(503, {"error":"Ollama unavailable"}); return
            with upstream:
                self.headers_out(200,"application/x-ndjson; charset=utf-8")
                self.end_headers()
                try:
                    for raw in upstream:
                        item=json.loads(raw)
                        if item.get("error"):
                            self.wfile.write(b'{"error":"Ollama error"}\n'); self.wfile.flush(); break
                        message=item.get("message",{})
                        safe={"message":{"content":str(message.get("content",""))},"done":item.get("done") is True}
                        self.wfile.write(json.dumps(safe,ensure_ascii=False).encode()+b"\n")
                        self.wfile.flush()
                        if safe["done"]: break
                except (OSError,ValueError,TypeError):
                    pass
        finally:
            LIMIT.release()
def main():
    server=ThreadingHTTPServer(("127.0.0.1",11435),Handler)
    print("FLOWI Connector | TEST | nur 127.0.0.1:11435",flush=True)
    print("Verbindungscode (nur in FLOWI im TESTSYSTEM eingeben):",flush=True)
    print(TOKEN,flush=True)
    print("Fenster offen lassen. Strg+C beendet die Verbindung.",flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()
if __name__=="__main__": main()
