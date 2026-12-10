"""The atlas: every piece of content in resources/data, read-only, as one
index the editor's page asks questions of (content editor phase 3, spec
docs/superpowers/specs/2026-12-09-content-editor-design.md 5.8).

    atlas = Atlas()               # reads the disk
    atlas.kinds()                 # the tabs, with counts
    atlas.listing("perk")         # id, name, description state, per entry
    atlas.entry("perk", "parry")  # the entry, its draft, links both ways
    atlas.search("op:damage fire")
    atlas.gaps(); atlas.coverage(); atlas.changed()

It grows no rules of its own: what an entry means is read from the data,
its rules text from tools/rules_text, its checks from the same Checker
validate_data.py runs. Nothing here writes a file.
"""
import glob
import json
import os
import subprocess
import sys
from collections import Counter, defaultdict

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
DATA = os.path.join(ROOT, "resources", "data")
if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

from rules_text import catalog, check, containers, states, tokens  # noqa: E402

import edit  # noqa: E402  (version and stored: what the page must send back)


# ── Reading data, from the disk or from git HEAD ─────────────────────────────

def read_disk(name: str):
    with open(os.path.join(DATA, name), encoding="utf-8") as fh:
        return json.load(fh)


def read_head(name: str):
    """The file as it is in HEAD; {} if it is new (so every entry in it reads
    as added)."""
    rel = "resources/data/" + name
    try:
        text = subprocess.run(["git", "show", "HEAD:" + rel], cwd=ROOT, capture_output=True,
                              text=True, check=True).stdout
    except (subprocess.CalledProcessError, FileNotFoundError):
        return {}
    return json.loads(text)


def _dicts(d) -> dict:
    """The entries of a table: dict values, skipping `_comment` keys."""
    if not isinstance(d, dict):
        return {}
    return {k: v for k, v in d.items() if isinstance(v, dict) and not k.startswith("_")}


def _realm_files(read, folder: str, suffix: str, key: str) -> dict:
    """Entries spread over one file per realm (enemies/hell_archetypes.json
    ...), each tagged with the file and realm it came from."""
    out = {}
    for path in sorted(glob.glob(os.path.join(DATA, folder, "*" + suffix))):
        name = folder + "/" + os.path.basename(path)
        realm = os.path.basename(path)[: -len(suffix)]
        for eid, e in _dicts((read(name) or {}).get(key)).items():
            out[eid] = dict(e, _file=name, _realm=realm)
    return out


# ── The kinds: one tab each ──────────────────────────────────────────────────
# (kind, tab label, the file(s) it lives in, loader(read) -> {id: entry},
#  rules-text kind or None). The tabs are spec 5.8's list, plus wounds and
#  worlds, which are content tables too.

def _rules(kind):
    return lambda read: catalog.entries(kind, read)


def _techniques(read):
    return {k: v for k, v in catalog.entries("perk", read).items() if isinstance(v.get("technique"), dict)}


def _item_tables(read):
    out = {}
    for name in ("equipment_tables.json", "talisman_tables.json"):
        for key, val in (read(name) or {}).items():
            if not key.startswith("_"):
                out["%s:%s" % (name[:-12], key)] = {"name": key, "table": val, "_file": name}
    return out


def _glossary(read):
    terms = (read("vocab.json") or {}).get("Glossary", {}).get("TERMS", {})
    return {k: {"name": k.replace("_", " "), "description": v} for k, v in terms.items()}


def _shops(read):
    data = read("shops.json") or {}
    out = {k: dict(v) for k, v in _dicts(data.get("shops")).items()}
    for k, v in _dicts(data.get("shop_types")).items():
        out["type:" + k] = dict(v, _shop_type=True)
    return out


def _races(read):
    return _dicts((read("races.json") or {}).get("races"))


def _backgrounds(read):
    return _dicts((read("races.json") or {}).get("backgrounds"))


def _list_by_id(file_name, key):
    def load(read):
        return {r["id"]: r for r in (read(file_name) or {}).get(key, []) if isinstance(r, dict) and "id" in r}
    return load


def _table(file_name, key):
    return lambda read: _dicts((read(file_name) or {}).get(key))


def _bands(read):
    return {b["id"]: b for b in (read("relationships.json") or {}).get("bands", [])}


KINDS = [
    ("perk", "Perks", ["perks.json"], _rules("perk"), "perk"),
    ("technique", "Techniques", ["perks.json"], _techniques, "perk"),
    ("spell", "Spells", ["spells.json"], _rules("spell"), "spell"),
    ("status", "Statuses", ["statuses.json"], _rules("status"), "status"),
    ("aura", "Auras", ["auras.json"], _rules("aura"), "aura"),
    ("zone", "Zones", ["zones.json"], _rules("zone"), "zone"),
    ("item", "Items", ["items.json"], _rules("item"), "item"),
    ("item_table", "Item tables", ["equipment_tables.json", "talisman_tables.json"], _item_tables, None),
    ("upgrade", "Upgrades", ["upgrades.json"], _rules("upgrade"), "upgrade"),
    ("trait", "Traits", ["traits.json"], _rules("trait"), "trait"),
    ("race", "Races", ["races.json"], _races, None),
    ("background", "Backgrounds", ["races.json"], _backgrounds, None),
    ("companion", "Companions", ["companions.json"], _table("companions.json", "companions"), None),
    ("enemy", "Enemies", ["enemies/"], lambda r: _realm_files(r, "enemies", "_archetypes.json", "archetypes"), None),
    ("encounter", "Encounters", ["enemies/"], lambda r: _realm_files(r, "enemies", "_encounters.json", "encounters"), None),
    ("summon", "Summons", ["summon_templates.json"], _table("summon_templates.json", "templates"), None),
    ("terrain", "Terrain", ["terrain.json"], _table("terrain.json", "terrain"), None),
    ("camp", "Camp", ["camp_activities.json"], _list_by_id("camp_activities.json", "activities"), None),
    ("shop", "Shops", ["shops.json"], _shops, None),
    ("wound", "Wounds", ["wounds.json"], _table("wounds.json", "wounds"), None),
    ("world", "Worlds", ["worlds.json"], _table("worlds.json", "worlds"), None),
    ("band", "Relationship bands", ["relationships.json"], _bands, None),
    ("glossary", "Glossary", ["vocab.json"], _glossary, None),
    ("event", "Events", ["events/"], lambda r: _realm_files(r, "events", "_events.json", "events"), None),
    ("quest", "Quests", ["quests.json"], _table("quests.json", "quests"), None),
]
KIND = {k[0]: k for k in KINDS}
# Read-only even once the editor edits (spec 5.8): their writing is edited in
# CONTENT.md, their structure by hand.
READ_ONLY = {"event", "quest"}


# ── References ───────────────────────────────────────────────────────────────
# A string names another entry when it sits under one of these keys and is an
# id of that kind. Both conditions: "parry" under `requires_perks` is a perk;
# the same word in a `tags` list is not. Read off the data (every key whose
# strings are ids), not off a schema, so a new key that names things needs a
# line here; the atlas test lists the keys that look like references and are
# not in this table.

REF_KEYS = {
    "status": {"status", "names", "target_lacks", "innate", "grants_statuses", "target_has_status",
               "source_has", "caster_has_status", "target_has", "target_had_recently"},
    "perk": {"requires_perks", "guaranteed_perks", "perk"},
    "spell": {"spells", "guaranteed_spells", "spell_id", "fixed_spells", "starting_spells", "random_spells",
              "known_spells"},
    "aura": {"aura", "auras"},
    "zone": {"zone"},
    "summon": {"as", "raise"},
    "trait": {"traits", "trait", "starting_traits", "opposed_traits", "requires_trait"},
    "item": {"fixed_items", "items", "item_id", "guaranteed_drops", "consumables",
             # equipment templates (companions, summons, enemies)
             "main", "chest", "base_weapon", "weapon_main", "weapon_upgrade", "secondary_weapon",
             "one_of", "random_bonus"},
}


def _strings(x, key=None):
    """(key, string) for every string leaf, and for every key of a dict held
    under a reference key (a shop's `items: {id: count}`)."""
    if isinstance(x, dict):
        for k, v in x.items():
            if k.startswith("_"):
                continue
            if any(k in keys for keys in REF_KEYS.values()) and isinstance(v, dict):
                for kk in v:
                    yield k, kk
            yield from _strings(v, k)
    elif isinstance(x, list):
        for v in x:
            yield from _strings(v, key)
    elif isinstance(x, str):
        yield key, x


def _leaves(x, key=None):
    """(key, value) for every scalar leaf, and (key, None) for every key, so a
    search can find a field whatever it holds."""
    if isinstance(x, dict):
        for k, v in x.items():
            yield k, None
            yield from _leaves(v, k)
    elif isinstance(x, list):
        for v in x:
            yield from _leaves(v, key)
    else:
        yield key, x


class Atlas:
    def __init__(self, read=read_disk):
        self.read = read
        self.data = {}
        for kind, _label, _files, load, _rk in KINDS:
            try:
                self.data[kind] = load(read)
            except (OSError, KeyError, ValueError):
                self.data[kind] = {}
        self.checker = check.Checker() if read is read_disk else None
        self._drafts = {}
        self._states = {}
        self._refs()

    # ── links ──
    def _refs(self):
        ids = {k: set(self.data.get(k, {})) for k in REF_KEYS}
        ids["summon"] = set(self.data["summon"])
        self.out = defaultdict(set)    # (kind, id) -> {(kind, id)}
        self.inn = defaultdict(set)
        for kind, entries in self.data.items():
            if kind == "technique":     # the same perks again
                continue
            for eid, e in entries.items():
                here = (kind, eid)
                found = set()
                for key, s in _strings(e):
                    for target, keys in REF_KEYS.items():
                        if key in keys and s in ids[target] and (target, s) != here:
                            found.add((target, s))
                for text in (e.get("description"), e.get("flavor")):
                    for t in tokens.parse(str(text or "")):
                        if t.kind == "status" and t.name in ids["status"]:
                            found.add(("status", t.name))
                for f in found:
                    self.out[here].add(f)
                    self.inn[f].add(here)

    # ── tabs and lists ──
    def kinds(self) -> list:
        return [{"kind": k, "label": label, "count": len(self.data[k]), "files": files,
                 "rules": rk is not None, "read_only": k in READ_ONLY}
                for k, label, files, _l, rk in KINDS]

    def name(self, kind: str, eid: str) -> str:
        e = self.data.get(kind, {}).get(eid) or {}
        n = e.get("name") or e.get("display_name") or e.get("title") or eid
        return n if isinstance(n, str) else eid

    def draft(self, kind: str, eid: str) -> str:
        rk = KIND[kind][4]
        key = (rk, eid)
        if key not in self._drafts:
            self._drafts[key] = containers.describe(rk, self.data[kind][eid], eid)
        return self._drafts[key]

    def state(self, kind: str, eid: str) -> str:
        """states.state, with the draft computed once per entry."""
        rk = KIND[kind][4]
        if rk is None:
            return ""
        key = (rk, eid)
        if key not in self._states:
            e = self.data[kind][eid]
            desc = e.get("description")
            draft = self.draft(kind, eid)
            record = self.checker.record if self.checker else {}
            if not desc:
                s = states.NONE
            elif desc == draft or desc == tokens.plain(draft):
                s = states.GENERATED
            else:
                s = states.state(rk, eid, e, record)
            self._states[key] = s
        return self._states[key]

    def listing(self, kind: str) -> list:
        out = []
        for eid, e in self.data[kind].items():
            out.append({"id": eid, "name": self.name(kind, eid), "state": self.state(kind, eid),
                        "group": self._group(kind, e)})
        return out

    def _group(self, kind: str, e: dict) -> str:
        """What the list groups an entry under: a perk's skill, a spell's
        first school, a status's first category, an enemy's realm ..."""
        if kind in ("perk", "technique"):
            return str(e.get("skill") or "cross")
        if kind == "spell":
            return str((e.get("schools") or ["?"])[0])
        if kind == "status":
            return str((e.get("categories") or ["?"])[0])
        if kind == "item":
            return str(e.get("type") or "?")
        if kind in ("enemy", "encounter", "event"):
            return str(e.get("_realm") or "?")
        if kind == "camp":
            return str(e.get("category") or "?")
        return ""

    # ── one entry ──
    def entry(self, kind: str, eid: str) -> dict:
        e = self.data[kind].get(eid)
        if e is None:
            return {}
        rk = KIND[kind][4]
        out = {"kind": kind, "id": eid, "name": self.name(kind, eid), "data": e,
               "description": e.get("description", ""), "flavor": e.get("flavor", ""),
               "file": e.get("_file") or KIND[kind][2][0], "read_only": kind in READ_ONLY,
               "version": edit.version(edit.stored(kind, e)), "editable": kind not in READ_ONLY,
               "uses": self._links(self.out.get(self._key(kind, eid), ())),
               "used_by": self._links(self.inn.get(self._key(kind, eid), ()))}
        if rk:
            out["draft"] = self.draft(kind, eid)
            out["state"] = self.state(kind, eid)
            out["problems"] = self.checker.problems(rk, eid, e) if self.checker else []
        return out

    @staticmethod
    def _key(kind: str, eid: str):
        return ("perk" if kind == "technique" else kind, eid)

    def _links(self, keys) -> list:
        return sorted(({"kind": k, "id": i, "name": self.name(k, i)} for k, i in keys),
                      key=lambda x: (x["kind"], x["name"]))

    # ── the review queue ──
    def review(self, kind: str) -> dict:
        """The untriaged descriptions of one kind, each beside its draft
        (spec 5.8). A perk that is only a description, waiting on a system
        (p3_triage), says so: its text is the design, and keep is the
        answer."""
        waiting = self._waiting()
        rows = []
        for eid, e in self.data[kind].items():
            if self.state(kind, eid) != states.UNTRIAGED:
                continue
            rows.append({"id": eid, "name": self.name(kind, eid), "description": e.get("description", ""),
                         "flavor": e.get("flavor", ""), "draft": self.draft(kind, eid),
                         "version": edit.version(edit.stored(kind, e)),
                         "waits_on": waiting.get(eid, "") if KIND[kind][4] == "perk" else ""})
        counts = {k: sum(1 for i in self.data[k] if self.state(k, i) == states.UNTRIAGED)
                  for k, _l, _f, _ld, rk in KINDS if rk and k != "technique"}
        return {"kind": kind, "entries": rows, "counts": counts}

    @staticmethod
    def _waiting() -> dict:
        try:
            with open(os.path.join(TOOLS, "fixtures", "p3_triage.json"), encoding="utf-8") as fh:
                triage = json.load(fh).get("perks", {})
        except OSError:
            return {}
        return {pid: t.get("system", "") for pid, t in triage.items() if t.get("class") == "system"}

    # ── search ──
    def search(self, query: str, limit: int = 500) -> dict:
        """Every entry that matches all the terms. A term is
            word          an id, name, key or value containing it
            key:value     a field `key`, anywhere, whose value contains value
            key=value     ... whose value is exactly value
            key:          an entry that has the field at all
            kind:perk     only that kind (tab)
            ref:Burning   an entry that names Burning (the links above)
            state:stale   description state
        Case is ignored. It searches the data, not the rules text, so
        `op:damage type:fire` finds what deals fire damage however it is
        worded."""
        terms = [t for t in query.lower().split() if t]
        kinds = [t[5:] for t in terms if t.startswith("kind:")]
        terms = [t for t in terms if not t.startswith("kind:")]
        hits = []
        for kind, entries in self.data.items():
            if kind == "technique" or (kinds and kind not in kinds):
                continue
            for eid, e in entries.items():
                if all(self._match(kind, eid, e, t) for t in terms):
                    hits.append({"kind": kind, "id": eid, "name": self.name(kind, eid)})
                    if len(hits) >= limit:
                        return {"hits": hits, "truncated": True}
        return {"hits": hits, "truncated": False}

    def _match(self, kind, eid, e, term) -> bool:
        if term.startswith("ref:"):
            want = term[4:]
            return any(i.lower() == want for _k, i in self.out.get((kind, eid), ()))
        if term.startswith("state:"):
            return KIND[kind][4] is not None and self.state(kind, eid) == term[6:]
        for sep in ("=", ":"):
            if sep in term:
                key, val = term.split(sep, 1)
                for k, v in _leaves(e):
                    if k is None or k.lower() != key:
                        continue
                    if v is None:
                        if not val:
                            return True
                        continue
                    sv = str(v).lower()
                    if (sep == "=" and sv == val) or (sep == ":" and val in sv):
                        return True
                return False
        if term in eid.lower() or term in self.name(kind, eid).lower():
            return True
        for k, v in _leaves(e):
            if (k and term in str(k).lower()) or (v is not None and term in str(v).lower()):
                return True
        return False

    # ── gaps ──
    def gaps(self) -> dict:
        out = {}
        # Perks that are only a description, by the system they wait on.
        try:
            with open(os.path.join(TOOLS, "fixtures", "p3_triage.json"), encoding="utf-8") as fh:
                triage = json.load(fh).get("perks", {})
        except OSError:
            triage = {}
        waiting = defaultdict(list)
        for pid, t in triage.items():
            if t.get("class") == "system" and pid in self.data["perk"]:
                waiting[t.get("system", "?")].append({"kind": "perk", "id": pid, "name": self.name("perk", pid)})
        out["perks_waiting"] = sorted(({"system": s, "entries": v} for s, v in waiting.items()),
                                      key=lambda g: (-len(g["entries"]), g["system"]))
        # Statuses nothing names (innate counts: an enemy carries it).
        out["statuses_unused"] = [{"kind": "status", "id": s, "name": s} for s in self.data["status"]
                                  if not self.inn.get(("status", s))]
        # Description states, per rules-text kind.
        by_state = {}
        for kind, _l, _f, _ld, rk in KINDS:
            if rk is None or kind == "technique":
                continue
            c = defaultdict(list)
            for eid in self.data[kind]:
                c[self.state(kind, eid)].append({"kind": kind, "id": eid, "name": self.name(kind, eid)})
            by_state[kind] = {s: v for s, v in c.items()}
        out["descriptions"] = by_state
        # What the checks report (the same list validate_data.py fails on).
        out["problems"] = self.checker.all_problems() if self.checker else []
        # What each realm has, from the files kept per realm and `realm` fields.
        out["realms"] = self.realms()
        out["duplicate_statuses"] = self._duplicates()
        return out

    def realms(self) -> list:
        rows = []
        per = {"event": "events", "enemy": "enemies", "encounter": "encounters"}
        for wid, w in self.data["world"].items():
            row = {"id": wid, "name": w.get("name", wid)}
            for kind, label in per.items():
                row[label] = sum(1 for e in self.data[kind].values() if e.get("_realm") == wid)
            row["quests"] = sum(1 for q in self.data["quest"].values() if q.get("realm") == wid)
            row["map"] = os.path.isfile(os.path.join(DATA, "map_configs", wid + ".json"))
            rows.append(row)
        return rows

    def _duplicates(self) -> list:
        try:
            import list_duplicate_statuses as lds
        except ImportError:
            return []
        groups = defaultdict(list)
        for st in self.data["status"].values():
            m = lds.mechanics(st)
            if m:
                groups[m].append(st["name"])
        return sorted((sorted(n) for n in groups.values() if len(n) > 1), key=lambda n: (-len(n), n))

    # ── coverage ──
    def coverage(self) -> dict:
        """Grids whose empty cells are holes: perks per skill per level,
        spells per school per level, statuses per category."""
        perks = defaultdict(Counter)
        for e in self.data["perk"].values():
            perks[str(e.get("skill") or "cross")][str(e.get("required_level", "?"))] += 1
        spells = defaultdict(Counter)
        for e in self.data["spell"].values():
            for school in e.get("schools") or ["?"]:
                spells[school][str(e.get("level", "?"))] += 1
        cats = Counter()
        for e in self.data["status"].values():
            for c in e.get("categories") or ["(none)"]:
                cats[c] += 1
        return {"perks": self._grid(perks, "skill", "level"),
                "spells": self._grid(spells, "school", "level"),
                "statuses": [{"category": c, "count": n} for c, n in sorted(cats.items())]}

    @staticmethod
    def _grid(table, row_name, col_name) -> dict:
        cols = sorted({c for r in table.values() for c in r}, key=lambda c: (not c.isdigit(), int(c) if c.isdigit() else 0, c))
        return {"row": row_name, "col": col_name, "cols": cols,
                "rows": [{"name": r, "cells": [table[r].get(c, 0) for c in cols]} for r in sorted(table)]}

    # ── what changed ──
    def changed(self) -> dict:
        """Entries added, removed or changed since HEAD, per kind (git is the
        undo; this is what a commit would hold)."""
        try:
            names = subprocess.run(["git", "status", "--porcelain", "--", "resources/data"], cwd=ROOT,
                                   capture_output=True, text=True, check=True).stdout
        except (subprocess.CalledProcessError, FileNotFoundError):
            return {"files": [], "entries": []}
        files = sorted({line[3:].strip() for line in names.splitlines() if line.strip()})
        if not files:
            return {"files": [], "entries": []}
        head = Atlas.__new__(Atlas)
        head.read = read_head
        head.data = {}
        for kind, _label, _f, load, _rk in KINDS:
            try:
                head.data[kind] = load(read_head)
            except (OSError, KeyError, ValueError):
                head.data[kind] = {}
        rows = []
        for kind, _l, _f, _ld, _rk in KINDS:
            if kind == "technique":
                continue
            now, then = self.data[kind], head.data[kind]
            for eid in sorted(set(now) | set(then)):
                a, b = then.get(eid), now.get(eid)
                if a == b:
                    continue
                what = "added" if a is None else "removed" if b is None else "changed"
                rows.append({"kind": kind, "id": eid, "name": self.name(kind, eid) if b else eid,
                             "change": what, "fields": _changed_fields(a or {}, b or {})})
        return {"files": files, "entries": rows}

    def diff(self, kind: str, eid: str) -> dict:
        """One entry as it is in HEAD and as it is now."""
        then = KIND[kind][3](read_head).get(eid)
        return {"head": then, "now": self.data[kind].get(eid)}


def _changed_fields(a: dict, b: dict) -> list:
    return sorted(k for k in set(a) | set(b) if a.get(k) != b.get(k))
