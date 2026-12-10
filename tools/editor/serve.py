#!/usr/bin/env python3
"""The content editor's server (content editor phase 3: the atlas, read-only).

    python3 tools/editor/serve.py            # then open http://127.0.0.1:8765
    python3 tools/editor/serve.py --port 9000

Python standard library only, so it runs anywhere the repository is (WSL at
work included), with no Godot and nothing to install. It listens on
127.0.0.1 only. In this phase it writes nothing: every endpoint reads.

    GET /api/kinds                       the tabs
    GET /api/list?kind=perk              one tab's entries
    GET /api/entry?kind=perk&id=parry    one entry, its draft, links both ways
    GET /api/search?q=op:damage+fire     entries matching every term
    GET /api/gaps                        what is missing
    GET /api/coverage                    the grids
    GET /api/changed                     entries changed since HEAD
    GET /api/diff?kind=perk&id=parry     one entry in HEAD and now
    GET /api/glossary                    term -> its explanation (token hovers)

The data is read again whenever a file under resources/data (or the
descriptions record) changes, so an edit made elsewhere shows on the next
click.
"""
import argparse
import glob
import json
import os
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import atlas as atlas_mod  # noqa: E402

STATIC = os.path.join(HERE, "static")
TYPES = {".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
         ".css": "text/css; charset=utf-8", ".svg": "image/svg+xml"}


class Data:
    """The atlas, rebuilt when the files under it change."""

    def __init__(self):
        self._lock = threading.Lock()
        self._stamp = None
        self._atlas = None

    @staticmethod
    def stamp():
        paths = glob.glob(os.path.join(atlas_mod.DATA, "**", "*.json"), recursive=True)
        paths.append(os.path.join(atlas_mod.TOOLS, "descriptions_record.json"))
        return max((os.path.getmtime(p) for p in paths if os.path.exists(p)), default=0), len(paths)

    def get(self) -> "atlas_mod.Atlas":
        with self._lock:
            s = self.stamp()
            if self._atlas is None or s != self._stamp:
                self._atlas = atlas_mod.Atlas()
                self._stamp = s
            return self._atlas


DATA = Data()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):  # quiet: one line per request is noise
        pass

    def _send(self, code: int, body: bytes, ctype: str):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _json(self, obj, code: int = 200):
        self._send(code, json.dumps(obj, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

    def do_GET(self):
        url = urlparse(self.path)
        if url.path.startswith("/api/"):
            q = {k: v[0] for k, v in parse_qs(url.query).items()}
            try:
                self._json(self.api(url.path[5:], q))
            except KeyError as e:
                self._json({"error": "unknown %s" % e}, 404)
            except Exception as e:  # a bug shows in the page, not as a hung request
                self._json({"error": "%s: %s" % (type(e).__name__, e)}, 500)
            return
        self.static(url.path)

    def api(self, name: str, q: dict):
        a = DATA.get()
        if name == "kinds":
            return a.kinds()
        if name == "list":
            return a.listing(q["kind"])
        if name == "entry":
            e = a.entry(q["kind"], q["id"])
            if not e:
                raise KeyError("%s:%s" % (q["kind"], q["id"]))
            return e
        if name == "search":
            return a.search(q.get("q", ""))
        if name == "gaps":
            return a.gaps()
        if name == "coverage":
            return a.coverage()
        if name == "changed":
            return a.changed()
        if name == "glossary":
            return {k: v["description"] for k, v in a.data["glossary"].items()}
        if name == "diff":
            return a.diff(q["kind"], q["id"])
        raise KeyError(name)

    def static(self, path: str):
        rel = "index.html" if path in ("", "/") else path.lstrip("/")
        full = os.path.normpath(os.path.join(STATIC, rel))
        if not full.startswith(STATIC + os.sep) or not os.path.isfile(full):
            self._send(404, b"not found", "text/plain")
            return
        with open(full, "rb") as fh:
            self._send(200, fh.read(), TYPES.get(os.path.splitext(full)[1], "application/octet-stream"))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", type=int, default=8765)
    args = ap.parse_args()
    DATA.get()  # build once before the first click
    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print("Six Worlds content editor (read-only atlas): http://127.0.0.1:%d" % args.port)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
