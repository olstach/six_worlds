#!/usr/bin/env python3
"""The content editor's server (content editor phases 3-4: the atlas, and
editing numbers, descriptions and flavor; the review queue).

    python3 tools/editor/serve.py            # then open http://127.0.0.1:8765
    python3 tools/editor/serve.py --port 9000

Python standard library only, so it runs anywhere the repository is (WSL at
work included), with no Godot and nothing to install. It listens on
127.0.0.1 only. Only the POST endpoints write, through tools/editor/edit.py
(each save is checked by validate_data.py and put back if it fails; git is
the undo).

    GET /api/kinds                       the tabs
    GET /api/list?kind=perk              one tab's entries
    GET /api/entry?kind=perk&id=parry    one entry, its draft, links both ways
    GET /api/search?q=op:damage+fire     entries matching every term
    GET /api/gaps                        what is missing
    GET /api/coverage                    the grids
    GET /api/changed                     entries changed since HEAD
    GET /api/diff?kind=perk&id=parry     one entry in HEAD and now
    GET /api/glossary                    term -> its explanation (token hovers)
    GET /api/review?kind=perk            the untriaged descriptions, with drafts
    GET /api/status                      has CONTENT.md changed since the last sync?
    POST /api/save   {kind, id, version, changes}   numbers, description, flavor
    POST /api/review {kind, id, version, action}    keep | take | to_flavor | still_true
    POST /api/sync                       content_sync --write now

A POST must carry the header X-Six-Worlds: 1. A page on another site cannot
send that header to this server without its permission, which it never
gives, so only the editor's own page can write.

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
import edit as edit_mod  # noqa: E402
from content import sync as content_sync  # noqa: E402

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
EDITOR = edit_mod.Editor()
WRITE_LOCK = threading.Lock()
CONTENT_MD = os.path.join(atlas_mod.ROOT, "CONTENT.md")


class Sync:
    """When CONTENT.md was last synced, so the page can say it changed."""
    stamp = 0.0

    @classmethod
    def run(cls):
        report = content_sync.run(atlas_mod.ROOT, write=True)
        cls.mark()
        return report

    @classmethod
    def mark(cls):
        cls.stamp = os.path.getmtime(CONTENT_MD) if os.path.exists(CONTENT_MD) else 0.0

    @classmethod
    def changed(cls) -> bool:
        return os.path.exists(CONTENT_MD) and os.path.getmtime(CONTENT_MD) != cls.stamp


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
        if name == "review":
            return a.review(q["kind"])
        if name == "status":
            return {"content_md_changed": Sync.changed()}
        if name == "diff":
            return a.diff(q["kind"], q["id"])
        raise KeyError(name)

    def do_POST(self):
        url = urlparse(self.path)
        if self.headers.get("X-Six-Worlds") != "1":
            self._json({"error": "missing X-Six-Worlds header"}, 403)
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
            body = json.loads(self.rfile.read(length) or b"{}")
        except ValueError:
            self._json({"error": "the body is not JSON"}, 400)
            return
        with WRITE_LOCK:
            try:
                if url.path == "/api/save":
                    out = EDITOR.save(body["kind"], body["id"], body["version"], dict(body.get("changes") or {}))
                elif url.path == "/api/review":
                    out = EDITOR.save(body["kind"], body["id"], body["version"], {"review": body["action"]})
                elif url.path == "/api/sync":
                    r = content_sync.run(atlas_mod.ROOT, write=True)
                    out = {"imported": len(r.imported), "conflicts": [str(c) for c in r.conflicts],
                           "message": r.message}
                else:
                    self._json({"error": "unknown %s" % url.path}, 404)
                    return
                Sync.mark()
                self._json(out)
            except edit_mod.EditError as e:
                Sync.mark()
                self._json({"error": str(e), "details": e.details}, e.code)
            except KeyError as e:
                self._json({"error": "missing %s" % e}, 400)
            except Exception as e:
                self._json({"error": "%s: %s" % (type(e).__name__, e)}, 500)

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
    # Edits made in CONTENT.md since the last sync come in first (spec 5.8).
    report = Sync.run()
    if report.conflicts or report.message:
        print("content_sync: CONTENT.md and the data disagree; settle it with "
              "tools/content_sync.py before saving from the editor")
    elif report.imported:
        print("content_sync: imported %d edit(s) from CONTENT.md" % len(report.imported))
    DATA.get()  # build once before the first click
    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print("Six Worlds content editor: http://127.0.0.1:%d" % args.port)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
