#!/usr/bin/env python3
"""Tests for the content editor's atlas (tools/editor/atlas.py, phase 3).

    python3 tools/test_editor.py
"""
import collections
import os
import sys
import threading
import unittest
import urllib.request
import json

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "editor"))

import atlas  # noqa: E402

A = atlas.Atlas()

# Keys whose strings happen to equal an id of some kind without naming it:
# a perk called "masterwork" and an item quality "masterwork", a trait id
# that is also an event tag ... A key that names things belongs in
# atlas.REF_KEYS instead; this list is the rest, so a new key that names
# things fails the test below until it is put in one or the other.
NOT_REFS = {
    "id", "name", "name_suffix", "prefixes", "quality", "roles", "tags", "event_tags", "theme",
    "categories", "type", "attribute", "dc_stat", "stat", "damage_type", "spell_damage_type",
    "domain", "mode", "op", "what", "how", "spell_did", "ability", "available_races", "birth",
    "background", "typical_backgrounds", "body_plan_species", "movement_mode", "target_is",
    "grants_movement_ability",
    # races.json name parts, keyed by the word they hold
    "Bone", "Copper", "Golden", "Painted", "Spirit-bound", "Whispered",
}


class Atlas(unittest.TestCase):
    def test_every_tab_loads(self):
        for k in A.kinds():
            self.assertGreater(k["count"], 0, k["kind"])

    def test_rules_kinds_match_the_generator(self):
        from rules_text import catalog
        for kind in catalog.KINDS:
            self.assertEqual(set(A.data[kind]), set(catalog.entries(kind)), kind)

    def test_links_both_ways(self):
        burning = A.entry("status", "Burning")
        self.assertIn({"kind": "spell", "id": "fireball", "name": "Fireball"}, burning["used_by"])
        fireball = A.entry("spell", "fireball")
        self.assertIn("Burning", [x["id"] for x in fireball["uses"]])

    def test_perk_prerequisites_link(self):
        pid = next(p for p, e in A.data["perk"].items() if e.get("requires_perks"))
        req = A.data["perk"][pid]["requires_perks"][0]
        self.assertIn(pid, [x["id"] for x in A.entry("perk", req)["used_by"]])

    def test_every_key_that_names_things_is_known(self):
        ids = {k: set(A.data[k]) for k in atlas.REF_KEYS}
        ids["summon"] = set(A.data["summon"])
        known = set().union(*atlas.REF_KEYS.values()) | NOT_REFS
        unknown = collections.Counter()
        for es in A.data.values():
            for e in es.values():
                for key, s in atlas._strings(e):
                    if key not in known and any(s in v for v in ids.values()):
                        unknown[key] += 1
        self.assertEqual(dict(unknown), {}, "add these keys to atlas.REF_KEYS or NOT_REFS")

    def test_search(self):
        fire = {(h["kind"], h["id"]) for h in A.search("op:damage type=fire")["hits"]}
        self.assertIn(("spell", "fireball"), fire)
        self.assertNotIn(("spell", "frostbolt"), fire)
        only = A.search("kind:perk flanked")["hits"]
        self.assertTrue(only and all(h["kind"] == "perk" for h in only))
        self.assertIn(("spell", "fireball"), {(h["kind"], h["id"]) for h in A.search("ref:burning")["hits"]})
        self.assertTrue(A.search("trigger:")["hits"])

    def test_gaps_and_coverage(self):
        g = A.gaps()
        self.assertEqual(len(g["realms"]), 6)
        human = next(r for r in g["realms"] if r["id"] == "human")
        self.assertEqual(human["events"], 0)
        self.assertTrue(g["perks_waiting"])
        c = A.coverage()
        self.assertIn("Fire", [r["name"] for r in c["spells"]["rows"]])

    def test_nothing_is_written(self):
        """The atlas is read-only: building it and asking everything leaves
        the data files as they were."""
        stamp = {p: os.path.getmtime(p) for p in self._data_files()}
        a = atlas.Atlas()
        a.gaps(); a.coverage(); a.changed(); a.search("fire")
        for kind in ("perk", "status", "item"):
            for eid in list(a.data[kind])[:20]:
                a.entry(kind, eid)
        self.assertEqual(stamp, {p: os.path.getmtime(p) for p in self._data_files()})

    @staticmethod
    def _data_files():
        out = []
        for d, _s, fs in os.walk(atlas.DATA):
            out += [os.path.join(d, f) for f in fs if f.endswith(".json")]
        return out


class Server(unittest.TestCase):
    def test_endpoints(self):
        import serve
        from http.server import ThreadingHTTPServer
        srv = ThreadingHTTPServer(("127.0.0.1", 0), serve.Handler)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        base = "http://127.0.0.1:%d" % srv.server_address[1]
        try:
            def get(path):
                with urllib.request.urlopen(base + path) as r:
                    return r.status, r.read()
            for path in ("/api/review?kind=trait", "/api/status", "/api/kinds", "/api/list?kind=spell", "/api/entry?kind=perk&id=parry",
                         "/api/search?q=fire", "/api/gaps", "/api/coverage", "/api/changed",
                         "/api/glossary", "/api/diff?kind=perk&id=parry"):
                code, body = get(path)
                self.assertEqual(code, 200, path)
                json.loads(body)
            code, body = get("/")
            self.assertIn(b"content editor", body)
            # A write without the editor's header is refused (another site's
            # page cannot add it), before anything runs.
            req = urllib.request.Request(base + "/api/sync", data=b"{}", method="POST")
            with self.assertRaises(urllib.error.HTTPError) as cm:
                urllib.request.urlopen(req)
            self.assertEqual(cm.exception.code, 403)
            cm.exception.close()
            with self.assertRaises(urllib.error.HTTPError):
                get("/api/entry?kind=perk&id=no_such_perk")
            with self.assertRaises(urllib.error.HTTPError):
                get("/%2e%2e/serve.py")
        finally:
            srv.shutdown()
            srv.server_close()


# ── Editing (phase 4) ─────────────────────────────────────────────────────────
# Saves run against a copy of the repository: the editor writes the data,
# content_sync and validate_data read it, all relative to their own files,
# so the copy is a complete little repository and the real one is never
# touched. One script runs every scenario in it and prints what it saw.

EDIT_SCENARIOS = r"""
import json, sys
sys.path.insert(0, "tools/editor"); sys.path.insert(0, "tools")
import atlas, edit
ed = edit.Editor()
out = {}
def entry(k, i): return atlas.Atlas().entry(k, i)
def tryit(name, fn):
    try:
        out[name] = fn()
    except edit.EditError as e:
        out[name] = {"error": str(e), "code": e.code, "details": e.details}

P = ["periodic", "effects", 0, "amount", "default"]
tryit("take", lambda: ed.save("status", "Burning", entry("status", "Burning")["version"],
                              {"numbers": [{"path": P, "value": 6}], "review": "take"}))
out["after_take"] = entry("status", "Burning")["description"]
tryit("number", lambda: ed.save("status", "Burning", entry("status", "Burning")["version"],
                                {"numbers": [{"path": P, "value": 7}]}))
out["after_number"] = entry("status", "Burning")["description"]
tryit("conflict", lambda: ed.save("status", "Burning", "0000", {}))
raw = open("resources/data/statuses.json").read() + open("CONTENT.md").read()
tryit("rejected", lambda: ed.save("status", "Burning", entry("status", "Burning")["version"],
                                  {"numbers": [{"path": ["spread", "chance"], "value": 150}]}))
out["rejected_left_files"] = raw == open("resources/data/statuses.json").read() + open("CONTENT.md").read()
tryit("not_a_number", lambda: ed.save("status", "Burning", entry("status", "Burning")["version"],
                                      {"numbers": [{"path": ["spread", "to"], "value": 3}]}))
tryit("keep", lambda: ed.save("perk", "parry", entry("perk", "parry")["version"], {"review": "keep"}))
A = ["while_active", 0, "amount", "value"]
tryit("stale", lambda: ed.save("perk", "parry", entry("perk", "parry")["version"],
                               {"numbers": [{"path": A, "value": 25}]}))
tryit("still_true", lambda: ed.save("perk", "parry", entry("perk", "parry")["version"], {"review": "still_true"}))
tryit("to_flavor", lambda: ed.save("trait", "strong", entry("trait", "strong")["version"], {"review": "to_flavor"}))
t = entry("trait", "strong"); out["to_flavor_entry"] = {"flavor": t["flavor"], "description": t["description"], "draft": t["draft"]}
tryit("read_only", lambda: ed.save("event", next(iter(atlas.Atlas().data["event"])), "x", {}))
tryit("glossary", lambda: ed.save("glossary", "turn", entry("glossary", "turn")["version"], {"description": "One unit's go."}))
out["content_md_has_it"] = "One unit's go." in open("CONTENT.md").read() or "glossary not in CONTENT.md"
print(json.dumps(out))
"""


class Editing(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import shutil, subprocess, tempfile
        root = os.path.dirname(HERE)
        cls.tmp = tempfile.mkdtemp()
        ignore = shutil.ignore_patterns("__pycache__", "*.pyc", "descriptions_record.json")
        for d in ("tools", "scripts"):
            shutil.copytree(os.path.join(root, d), os.path.join(cls.tmp, d), ignore=ignore)
        shutil.copytree(os.path.join(root, "resources", "data"), os.path.join(cls.tmp, "resources", "data"))
        for f in ("CONTENT.md", "TODO.md"):
            shutil.copy(os.path.join(root, f), cls.tmp)
        subprocess.run(["git", "init", "-q"], cwd=cls.tmp, check=True)
        r = subprocess.run([sys.executable, "-c", EDIT_SCENARIOS], cwd=cls.tmp, capture_output=True, text=True)
        if r.returncode:
            raise RuntimeError(r.stderr)
        cls.out = json.loads(r.stdout.strip().splitlines()[-1])

    @classmethod
    def tearDownClass(cls):
        import shutil
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_take_the_draft_then_a_number_keeps_it_generated(self):
        self.assertEqual(self.out["take"]["state"], "generated")
        self.assertIn("{6|", self.out["after_take"])
        self.assertEqual(self.out["number"]["state"], "generated")
        self.assertIn("{7|", self.out["after_number"])

    def test_a_stale_page_is_refused(self):
        self.assertEqual(self.out["conflict"]["code"], 409)

    def test_a_save_the_checks_reject_changes_nothing(self):
        self.assertEqual(self.out["rejected"]["code"], 422)
        self.assertTrue(any("spread chance" in d for d in self.out["rejected"]["details"]))
        self.assertTrue(self.out["rejected_left_files"])

    def test_only_numbers_are_edited_as_numbers(self):
        self.assertEqual(self.out["not_a_number"]["code"], 400)

    def test_hand_written_goes_stale_and_back(self):
        self.assertEqual(self.out["keep"]["state"], "hand-written")
        self.assertEqual(self.out["stale"]["state"], "stale")
        self.assertTrue(self.out["stale"]["warnings"])
        self.assertEqual(self.out["still_true"]["state"], "hand-written")

    def test_move_to_flavor(self):
        e = self.out["to_flavor_entry"]
        self.assertEqual(self.out["to_flavor"]["state"], "generated")
        self.assertTrue(e["flavor"])
        self.assertEqual(e["description"], e["draft"])

    def test_events_are_read_only(self):
        self.assertEqual(self.out["read_only"]["code"], 403)

    def test_glossary_term_saves(self):
        self.assertIn("written", self.out["glossary"])


if __name__ == "__main__":
    unittest.main()
