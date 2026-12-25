"""Künstliche Testdaten für den Windows-Test: Datenbank, verschlüsselte Datenbank, S3-Ordner mit Vorschaupaket und Originaldateien.
Formate: docs/DATABASE.md. Braucht das Paket „cryptography“."""
import base64, gzip, hashlib, json, os, pathlib, sqlite3, struct, zlib
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

ROOT = pathlib.Path(__file__).resolve().parents[2]
PASSWORD, SOURCE = "Grün-Käse-42-tüv", "/Users/anna/Pictures/Shots"
TEXTS = ["Hotel Lagune, Buchung 4711, Abfahrt Bahnhof", "Rechnung Fahrradladen 49,90 Euro", "Rezept Zwiebelkuchen", "Neue Notiz"]


def png(w, h, color):
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + bytes(color) * w) * h)) + chunk(b"IEND", b"")


def picture(i, kind): return png(*((160, 100) if kind == "thumb" else (800, 500)), ((200, 120, 60), (60, 120, 200), (90, 170, 90), (170, 90, 170))[i])


def seal(data, password=PASSWORD, chunk=1 << 20):
    salt, prefix = os.urandom(32), os.urandom(7)
    head = json.dumps({"v": 1, "kdf": "scrypt", "N": 1 << 15, "r": 8, "p": 1, "salt": base64.b64encode(salt).decode(), "cipher": "AES-256-GCM", "chunk": chunk, "prefix": base64.b64encode(prefix).decode()}).encode()
    aad = b"STVENC01" + struct.pack(">I", len(head)) + head
    box = AESGCM(hashlib.scrypt(password.encode(), salt=salt, n=1 << 15, r=8, p=1, dklen=32, maxmem=1 << 27))
    blocks = [data[i:i + chunk] for i in range(0, len(data), chunk)]
    return aad + b"".join(box.encrypt(prefix + struct.pack(">I", i) + bytes([i == len(blocks) - 1]), b, aad) for i, b in enumerate(blocks))


def database(path, n, stamp, pack=None):
    """`pack`: Zielordner der Vorschaupakete; dann enthält die Datenbank selbst keine Bilder."""
    path = pathlib.Path(path); path.unlink(missing_ok=True); db = sqlite3.connect(path); steps = (ROOT / "docs/schema.sql").read_text(encoding="utf-8").split("\n-- next migration --\n")
    for s in steps: db.executescript(s)
    meta = {"format": "screentool-db", "schema_version": len(steps), "db_uuid": "0f0f-test", "published_at": stamp, "updated_at": stamp, **({"variant": "text"} if pack else {})}
    for k, v in meta.items(): db.execute("INSERT OR REPLACE INTO meta VALUES (?, ?)", (k, str(v)))
    for i in range(n):
        raw, name, when = picture(i, "readable"), f"Bild {i + 1} Übersicht.png", f"2025-0{i + 1}-10T09:00:00Z"
        db.execute("INSERT INTO image(id, sha256, byte_size, uti, width, height, captured_at, first_indexed_at, updated_at) VALUES (?,?,?,?,800,500,?,?,?)", (i + 1, hashlib.sha256(raw).hexdigest(), len(raw), "public.png", when, when, when))
        db.execute("INSERT INTO file_location(image_id, source_root, rel_path, abs_path, filename, extension, first_seen_at, last_seen_at) VALUES (?,?,?,?,?,'png',?,?)", (i + 1, SOURCE, "2025/" + name, f"{SOURCE}/2025/{name}", name, when, when))
        db.execute("INSERT INTO ocr_result(image_id, engine, engine_version, text, is_primary, created_at) VALUES (?, 'test', '1', ?, 1, ?)", (i + 1, TEXTS[i], when))
        db.execute("INSERT INTO search_fts(rowid, filename, paths, ocr) VALUES (?,?,?,?)", (i + 1, name, SOURCE, TEXTS[i])); db.execute("INSERT INTO search_trigram(rowid, filename, paths) VALUES (?,?,?)", (i + 1, name, SOURCE))
        if not pack:
            for kind in ("thumb", "readable"): b = picture(i, kind); db.execute("INSERT INTO preview VALUES (?,?,'image/png',?,?,?,?,?)", (i + 1, kind, *((160, 100) if kind == "thumb" else (800, 500)), len(b), b, when))
    if pack:
        pathlib.Path(pack).mkdir(parents=True, exist_ok=True)
        for p, kind in enumerate(("thumb", "readable"), 1):
            key, name, body = os.urandom(32), os.urandom(16).hex(), b""; items = []
            for i in range(n):
                b = AESGCM(key).encrypt(struct.pack(">QI", 0, i), picture(i, kind), f"STVPACK1|{hashlib.sha256(picture(i, 'readable')).hexdigest()}|{kind}".encode())
                items.append((i + 1, kind, p, i, len(body), len(b), "image/png", 160 if kind == "thumb" else 800, 100 if kind == "thumb" else 500, stamp)); body += b
            (pathlib.Path(pack) / name).write_bytes(body)
            columns = {"id": p, "name": f"packs/{name}", "kind": kind, "byte_size": len(body), "sha256": hashlib.sha256(body).hexdigest(), "key": key, "is_full": 1, "created_at": stamp}
            have = {r[1] for r in db.execute("PRAGMA table_info(pack)")}; columns = {k: v for k, v in columns.items() if k in have}
            db.execute(f"INSERT INTO pack({', '.join(columns)}) VALUES ({', '.join('?' * len(columns))})", tuple(columns.values()))
            db.executemany('INSERT INTO pack_item(image_id, kind, pack_id, position, "offset", length, mime, width, height, preview_created_at) VALUES (?,?,?,?,?,?,?,?,?,?)', items)
    db.commit(); db.close()
    return path.read_bytes()


def build(folder):
    """Legt alles unter `folder` an und liefert die Pfade."""
    f = pathlib.Path(folder); shots = f / "Bilder" / "Shots" / "2025"; shots.mkdir(parents=True)
    for i in range(3): (shots / f"Bild {i + 1} Übersicht.png").write_bytes(picture(i, "readable"))
    s3 = f / "s3" / "test-bucket" / "ab lage"; s3.mkdir(parents=True)
    (s3 / "screentool-text.sqlite.gz.enc").write_bytes(seal(gzip.compress(database(f / "text.sqlite", 3, "2025-05-01T10:00:00Z", s3 / "packs"))))
    dav = f / "dav" / "ordner"; dav.mkdir(parents=True)
    (dav / "screentool.sqlite.enc").write_bytes(seal(database(f / "voll.sqlite", 3, "2025-05-01T10:00:00Z")))
    (f / "neu.enc").write_bytes(seal(database(f / "neu.sqlite", 4, "2025-05-02T10:00:00Z")))
    return f / "voll.sqlite"


if __name__ == "__main__":
    import sys; print(build(sys.argv[1]))
