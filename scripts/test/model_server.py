#!/usr/bin/env python3
"""Testserver für den Modell-Download (nur 127.0.0.1). Aufruf: model_server.py ORDNER. Gibt den Port aus.
Erster Pfadteil: /ok (Umleitung wie beim echten Anbieter), /flaky (bricht jede Antwort nach 300 kB ab), /norange (kein Fortsetzen),
/slow (gedrosselt), /down (503), /gone (404), /plain (Umleitung auf fremdes http)."""
import http.server, os, re, socketserver, sys, time

ROOT = os.path.abspath(sys.argv[1])


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_GET(self):
        with open(ROOT + ".log", "a") as f: f.write(f"{self.path} {self.headers.get('Range')}\n")
        _, mode, name = self.path.split("/", 2)
        if mode in ("down", "gone"): return self.send_error(503 if mode == "down" else 404)
        if mode in ("ok", "plain"):
            self.send_response(302)
            self.send_header("Location", f"/cdn/{name}" if mode == "ok" else f"http://example.invalid/{name}")
            self.send_header("Content-Length", "0"); return self.end_headers()
        data = open(os.path.join(ROOT, os.path.basename(name)), "rb").read()
        m = re.match(r"bytes=(\d+)-", self.headers.get("Range") or "")
        start = int(m[1]) if m and mode != "norange" else 0
        self.send_response(206 if start else 200)
        if start: self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
        self.send_header("Content-Length", str(len(data) - start)); self.end_headers()
        body = data[start:]
        if mode == "flaky": body = body[:300_000]
        try:
            for i in range(0, len(body), 50_000):
                self.wfile.write(body[i:i + 50_000]); self.wfile.flush()
                if mode == "slow": time.sleep(0.05)
        except (BrokenPipeError, ConnectionResetError): pass   # Abbruch durch den Test


class Server(http.server.ThreadingHTTPServer):
    def server_bind(self):   # ohne socket.getfqdn(), siehe webdav_server.py
        socketserver.TCPServer.server_bind(self); self.server_name, self.server_port = self.server_address[:2]


s = Server(("127.0.0.1", 0), H)
print(s.server_address[1], flush=True)
s.serve_forever()
