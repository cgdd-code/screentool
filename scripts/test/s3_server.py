#!/usr/bin/env python3
"""Winziger S3-Server für Tests (nur 127.0.0.1), prüft SigV4-Signaturen im Header und in der URL. Aufruf: s3_server.py ORDNER
Gibt den Port aus. Objekte liegen unter ORDNER/BUCKET/SCHLÜSSEL, Protokoll in ORDNER.log.
Schlüssel: schreiber/geheim-schreiben-für-test (alles), leser/geheim-lesen-für-test (nur GET/HEAD).
ORDNER.json steuert Fehlerfälle: {"cors": false, "fail": {"PUT": [503, Anzahl]}, "only": "Teil des Namens", "noetag": true, "norange": true, "delay": Sekunden, "page": Objekte je Listenseite}."""
import datetime, hashlib, hmac, html, http.server, json, os, re, socketserver, sys, threading, time, urllib.parse

ROOT = os.path.abspath(sys.argv[1])
KEYS = {"schreiber": "geheim-schreiben-für-test", "leser": "geheim-lesen-für-test"}
LOCK = threading.Lock()
q = lambda s: urllib.parse.quote(s, safe="-_.~")


def sign(secret, date, region, text):
    k = ("AWS4" + secret).encode()
    for part in (date, region, "s3", "aws4_request"): k = hmac.new(k, part.encode(), hashlib.sha256).digest()
    return hmac.new(k, text.encode(), hashlib.sha256).hexdigest()


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a): pass

    def note(self, code):
        with LOCK, open(ROOT + ".log", "a") as f: f.write(f"{self.command} {urllib.parse.urlparse(self.path).path} {self.headers.get('Range')} {code}\n")

    def reply(self, code, body=b"", headers=None, length=None):
        self.note(code)
        self.send_response(code)
        if self.headers.get("Origin") and self.ctl.get("cors", True):
            for k in ("Origin", "Methods", "Headers"): self.send_header("Access-Control-Allow-" + k, "*")
            self.send_header("Access-Control-Expose-Headers", "*")
        for k, v in (headers or {}).items(): self.send_header(k, v)
        self.send_header("Content-Length", str(len(body) if length is None else length)); self.end_headers()
        if self.command != "HEAD": self.wfile.write(body)

    def error(self, code, name): self.reply(code, f"<?xml version='1.0'?><Error><Code>{name}</Code></Error>".encode(), {"Content-Type": "application/xml"})

    def verify(self, body):
        """Fehlername oder (None, Schlüssel-ID)."""
        u = urllib.parse.urlparse(self.path); query = urllib.parse.parse_qsl(u.query, keep_blank_values=True); d = dict(query)
        if "X-Amz-Signature" in d:
            cred, signed, given, when = d["X-Amz-Credential"], d["X-Amz-SignedHeaders"], d["X-Amz-Signature"], d["X-Amz-Date"]
            query = [(k, v) for k, v in query if k != "X-Amz-Signature"]; payload, limit = "UNSIGNED-PAYLOAD", int(d["X-Amz-Expires"])
        else:
            m = re.fullmatch(r"AWS4-HMAC-SHA256 Credential=([^,]+), ?SignedHeaders=([^,]+), ?Signature=([0-9a-f]{64})", self.headers.get("Authorization", ""))
            if not m: return "AccessDenied", None
            cred, signed, given = m.groups(); when, payload, limit = self.headers["x-amz-date"], self.headers["x-amz-content-sha256"], 900
            if payload != "UNSIGNED-PAYLOAD" and payload != hashlib.sha256(body).hexdigest(): return "XAmzContentSHA256Mismatch", None
        kid, date, region, _, _ = cred.split("/")
        if kid not in KEYS: return "InvalidAccessKeyId", None
        age = (datetime.datetime.now(datetime.UTC) - datetime.datetime.strptime(when, "%Y%m%dT%H%M%SZ").replace(tzinfo=datetime.UTC)).total_seconds()
        if age > limit or age < -900: return "RequestTimeTooSkewed", None
        canonical = "\n".join([self.command, "/".join(q(urllib.parse.unquote(p)) for p in u.path.split("/")), "&".join(sorted(f"{q(k)}={q(v)}" for k, v in query)),
                               "".join(f"{h}:{(self.headers.get(h) or '').strip()}\n" for h in signed.split(";")), signed, payload])
        text = "\n".join(["AWS4-HMAC-SHA256", when, f"{date}/{region}/s3/aws4_request", hashlib.sha256(canonical.encode()).hexdigest()])
        return (None, kid) if hmac.compare_digest(sign(KEYS[kid], date, region, text), given) else ("SignatureDoesNotMatch", None)

    def handle_any(self):
        try: self.ctl = json.load(open(ROOT + ".json"))
        except (OSError, ValueError): self.ctl = {}
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        c = self.command
        if c == "OPTIONS": return self.reply(200)
        if self.ctl.get("delay"): time.sleep(self.ctl["delay"])
        fail = self.ctl.get("fail", {}).get(c)
        if fail and fail[1] > 0 and self.ctl.get("only", "") in self.path:
            with LOCK:
                fail[1] -= 1; json.dump(self.ctl, open(ROOT + ".json", "w"))
            return self.error(fail[0], "SlowDown" if fail[0] >= 500 else "Test")
        problem, kid = self.verify(body)
        if problem: return self.error(403, problem)
        if c in ("PUT", "DELETE") and kid != "schreiber": return self.error(403, "AccessDenied")
        path = urllib.parse.unquote(urllib.parse.urlparse(self.path).path)
        p = os.path.normpath(ROOT + path); bucket = os.path.join(ROOT, path.split("/")[1])
        assert p.startswith(ROOT + os.sep)
        if not os.path.isdir(bucket): return self.error(404, "NoSuchBucket")
        if c == "PUT":
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p + ".tmp~", "wb") as f: f.write(body)
            os.replace(p + ".tmp~", p); return self.reply(200, headers={"ETag": f'"{hashlib.md5(body).hexdigest()}"'})
        if c == "DELETE":
            if os.path.isfile(p): os.remove(p)
            return self.reply(204)
        query = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(self.path).query))
        if p == bucket and query.get("list-type") == "2": return self.listing(bucket, query)
        if not os.path.isfile(p): return self.error(404, "NoSuchKey")
        data = open(p, "rb").read(); etag = f'"{hashlib.md5(data).hexdigest()}"'
        h = {"Last-Modified": self.date_time_string(int(os.stat(p).st_mtime)), "Accept-Ranges": "bytes"}
        if not self.ctl.get("noetag"): h["ETag"] = etag
        if self.headers.get("If-Match", etag) != etag: return self.error(412, "PreconditionFailed")
        m = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if m and not self.ctl.get("norange"):
            a = int(m[1]); b = min(int(m[2] or len(data) - 1), len(data) - 1)
            if a >= len(data): return self.error(416, "InvalidRange")
            return self.reply(206, data[a:b + 1], {**h, "Content-Range": f"bytes {a}-{b}/{len(data)}"})
        self.reply(200, data, h, len(data))

    def listing(self, bucket, query):
        keys = sorted(os.path.relpath(os.path.join(d, f), bucket) for d, _, fs in os.walk(bucket) for f in fs)
        keys = [k for k in keys if k.startswith(query.get("prefix", "")) and k > query.get("continuation-token", "")]
        n = self.ctl.get("page", 1000); more = len(keys) > n
        x = "".join(f"<Contents><Key>{html.escape(k)}</Key><Size>{os.path.getsize(os.path.join(bucket, k))}</Size></Contents>" for k in keys[:n])
        x += f"<IsTruncated>{str(more).lower()}</IsTruncated>" + (f"<NextContinuationToken>{html.escape(keys[n - 1])}</NextContinuationToken>" if more else "")
        self.reply(200, f'<?xml version="1.0" encoding="UTF-8"?><ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">{x}</ListBucketResult>'.encode(), {"Content-Type": "application/xml"})

    do_GET = do_HEAD = do_PUT = do_DELETE = do_OPTIONS = handle_any


class S(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    def handle_error(self, *a): pass   # abgebrochene Verbindungen


if __name__ == "__main__":
    s = S(("127.0.0.1", 0), H); print(s.server_port, flush=True); s.serve_forever()
