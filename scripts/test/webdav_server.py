#!/usr/bin/env python3
"""Winziger WebDAV-Server für st-selftest (nur 127.0.0.1). Aufruf: webdav_server.py ORDNER [--tls CERT KEY]
Gibt den Port aus. Fehlerfälle über den ersten Pfadteil: /nomove (MOVE 403), /short (falsche Größe), /redirect (302), /full (507).
Lesen mit ETag und Range; /flaky bricht jedes GET nach 200 kB ab, /swap tauscht die Datei beim ersten GET gegen NAME.neu, /noetag ohne ETag."""
import base64, http.server, os, re, socketserver, ssl, sys, urllib.parse

ROOT = os.path.abspath(sys.argv[1])
AUTH = "Basic " + base64.b64encode("tester:geheim-für-test".encode()).decode()


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        with open(ROOT + ".log", "a") as f: f.write(f"{self.command} {self.path} auth={'Authorization' in self.headers}\n")

    def reply(self, code, headers=None, length=0):
        self.send_response(code)
        for k, v in (headers or {}).items(): self.send_header(k, v)
        self.send_header("Content-Length", str(length)); self.end_headers()

    def local(self, url):
        p = os.path.normpath(ROOT + urllib.parse.unquote(urllib.parse.urlparse(url).path))
        assert p == ROOT or p.startswith(ROOT + os.sep)
        return p

    def handle_any(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)) if "Content-Length" in self.headers else self.chunked()
        if self.path.startswith("/redirect"): return self.reply(302, {"Location": "/ok/"})
        if self.headers.get("Authorization") != AUTH: return self.reply(401, {"WWW-Authenticate": 'Basic realm="test", charset="UTF-8"'})
        p, c = self.local(self.path), self.command
        if c == "PROPFIND": return self.reply(207 if os.path.isdir(p) else 404)
        if c == "MKCOL":
            if not os.path.isdir(os.path.dirname(p.rstrip("/"))): return self.reply(409)
            os.mkdir(p); return self.reply(201)
        if c == "PUT":
            if self.path.startswith("/full"): return self.reply(507)
            with open(p, "wb") as f: f.write(body[:-5] if self.path.startswith("/short") else body)
            return self.reply(201)
        if c == "HEAD": return self.reply(200, self.info(p), os.path.getsize(p)) if os.path.isfile(p) else self.reply(404)
        if c == "GET": return self.get(p)
        if c == "DELETE":
            if not os.path.isfile(p): return self.reply(404)
            os.remove(p); return self.reply(204)
        if c == "MOVE":
            if self.path.startswith("/nomove"): return self.reply(403)
            os.replace(p, self.local(self.headers["Destination"])); return self.reply(201)
        self.reply(405)

    def info(self, p):
        st = os.stat(p); h = {"Last-Modified": self.date_time_string(int(st.st_mtime))}
        return h if self.path.startswith("/noetag") else h | {"ETag": f'"{st.st_ino:x}-{st.st_mtime_ns:x}"'}

    def get(self, p):
        if not os.path.isfile(p): return self.reply(404)
        h = self.info(p); data = open(p, "rb").read()
        m = re.match(r"bytes=(\d+)-", self.headers.get("Range") or "")
        start = int(m[1]) if m and self.headers.get("If-Range") in (None, h.get("ETag"), h["Last-Modified"]) else 0
        if start: h["Content-Range"] = f"bytes {start}-{len(data) - 1}/{len(data)}"
        self.reply(206 if start else 200, h, len(data) - start)
        self.wfile.write(data[start:start + 200_000] if self.path.startswith("/flaky") else data[start:])
        if self.path.startswith("/flaky"): self.close_connection = True
        if self.path.startswith("/swap") and os.path.exists(p + ".neu"): os.replace(p + ".neu", p)

    def chunked(self):
        out = b""
        if self.headers.get("Transfer-Encoding") == "chunked":
            while n := int(self.rfile.readline(), 16): out += self.rfile.read(n); self.rfile.readline()
            self.rfile.readline()
        return out

    do_PROPFIND = do_MKCOL = do_PUT = do_HEAD = do_DELETE = do_MOVE = do_GET = handle_any


class Server(http.server.ThreadingHTTPServer):
    def server_bind(self):   # ohne socket.getfqdn(): die Namensauflösung dauert je nach Netz über 30 s
        socketserver.TCPServer.server_bind(self); self.server_name, self.server_port = self.server_address[:2]


s = Server(("127.0.0.1", 0), H)
if "--tls" in sys.argv:
    i = sys.argv.index("--tls"); c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(sys.argv[i + 1], sys.argv[i + 2])
    s.socket = c.wrap_socket(s.socket, server_side=True)
print(s.server_address[1], flush=True)
s.serve_forever()
