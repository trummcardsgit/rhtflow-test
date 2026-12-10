#!/usr/bin/env python3
"""FLOWI test bridge. No cloud requests, database credentials or conversation logs."""
import argparse
import ipaddress
import ssl
import hmac
import json
import secrets
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ORIGIN = "https://trummcardsgit.github.io"
HOST = "127.0.0.1:11435"
COMPANY_HOST = "flowi.rhtflow.test:11435"
PRIVATE_NETS = tuple(ipaddress.ip_network(n) for n in ("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16"))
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
def lan_config(bind_ip, allow_networks):
    address = ipaddress.ip_address(bind_ip)
    networks = tuple(ipaddress.ip_network(n, strict=True) for n in allow_networks)
    if address.version != 4 or not any(address in n for n in PRIVATE_NETS):
        raise ValueError("LAN-IP muss eine private IPv4-Adresse sein.")
    if not networks or any(n.version != 4 or not any(n.subnet_of(p) for p in PRIVATE_NETS) for n in networks):
        raise ValueError("Nur explizit erlaubte private IPv4-Netze sind zulaessig.")
    return str(address), networks

class FlowiServer(ThreadingHTTPServer):
    daemon_threads = True
    def __init__(self, address, networks, expected_host, tokens, tls=None):
        self.networks = networks
        self.expected_host = expected_host
        self.tokens = tuple(tokens)
        self.tls = tls
        self.slots = threading.BoundedSemaphore(16)
        super().__init__(address, Handler)
    def verify_request(self, request, client_address):
        return any(ipaddress.ip_address(client_address[0]) in n for n in self.networks)
    def get_request(self):
        sock, addr = super().get_request()
        try:
            sock.settimeout(15)
            if self.tls:
                sock = self.tls.wrap_socket(sock, server_side=True, do_handshake_on_connect=False)
            return sock, addr
        except (OSError, ssl.SSLError):
            sock.close()
            raise
    def process_request(self, request, client_address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.slots.release()
            raise
    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()
    def handle_error(self, request, client_address):
        pass # No request data or credentials in logs.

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
        return self.headers.get("Host") == self.server.expected_host and self.headers.get("Origin") == ORIGIN
    def authenticated(self):
        if not self.origin_ok(): return False
        auth = self.headers.get("Authorization", "").encode()
        return bool(sum(hmac.compare_digest(auth, ("Bearer "+token).encode()) for token in self.server.tokens))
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
    parser = argparse.ArgumentParser(description="FLOWI TEST: lokaler oder verschluesselter zentraler Connector")
    parser.add_argument("--lan-ip", help="Feste private IPv4 des KI-PCs")
    parser.add_argument("--allow-network", action="append", default=[], help="Erlaubtes Client-Netz (CIDR), wiederholbar")
    parser.add_argument("--cert", help="PEM-Zertifikatskette fuer flowi.rhtflow.test")
    parser.add_argument("--key", help="Privater PEM-Schluessel (niemals verteilen)")
    parser.add_argument("--clients", type=int, default=1, help="Anzahl separater Test-Verbindungscodes")
    args = parser.parse_args()
    if not 1 <= args.clients <= 20:
        parser.error("--clients muss zwischen 1 und 20 liegen")
    tls = None
    if args.lan_ip:
        if not args.cert or not args.key:
            parser.error("Zentraler Modus erfordert TLS-Zertifikat und Schluessel.")
        try:
            bind, networks = lan_config(args.lan_ip, args.allow_network)
            tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            tls.minimum_version = ssl.TLSVersion.TLSv1_2
            tls.load_cert_chain(args.cert, args.key)
        except (OSError, ValueError, ssl.SSLError) as exc:
            parser.error(str(exc))
        expected_host = COMPANY_HOST
        url = "https://" + expected_host
    else:
        if args.allow_network or args.cert or args.key or args.clients != 1:
            parser.error("LAN-Optionen erfordern --lan-ip")
        bind, networks, expected_host = "127.0.0.1", (ipaddress.ip_network("127.0.0.1/32"),), HOST
        url = "http://" + HOST
    tokens = tuple(secrets.token_urlsafe(32) for _ in range(args.clients))
    server = FlowiServer((bind,11435), networks, expected_host, tokens, tls)
    print("FLOWI Connector | TEST | " + url, flush=True)
    for i, token in enumerate(tokens, 1):
        print(f"Persoenlicher Verbindungscode {i} (nicht weitergeben): {token}", flush=True)
    print("Fenster offen lassen. Strg+C beendet die Verbindung.", flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()
if __name__=="__main__": main()
