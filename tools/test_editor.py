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
            for path in ("/api/kinds", "/api/list?kind=spell", "/api/entry?kind=perk&id=parry",
                         "/api/search?q=fire", "/api/gaps", "/api/coverage", "/api/changed",
                         "/api/glossary", "/api/diff?kind=perk&id=parry"):
                code, body = get(path)
                self.assertEqual(code, 200, path)
                json.loads(body)
            code, body = get("/")
            self.assertIn(b"atlas", body)
            with self.assertRaises(urllib.error.HTTPError):
                get("/api/entry?kind=perk&id=no_such_perk")
            with self.assertRaises(urllib.error.HTTPError):
                get("/%2e%2e/serve.py")
        finally:
            srv.shutdown()
            srv.server_close()


if __name__ == "__main__":
    unittest.main()
