"""Saving from the editor (content editor phase 4): numbers, description,
flavor, and the review queue's three actions. The only module of the editor
that writes.

    ed = Editor()
    ed.save("perk", "parry", version, {"description": "...",
                                       "numbers": [{"path": ["while_active", 0, "amount"], "value": 3}]})
    ed.review("perk", "parry", version, "keep")   # or "take", "to_flavor"

Every save:
  1. runs content_sync --write first, so an edit made in CONTENT.md (in
     Obsidian) comes in and is never overwritten;
  2. refuses if the entry changed since the page read it (`version`);
  3. writes the entry through tools/content/jsonio.py (so a git diff shows
     only what changed), keeps generated descriptions generated (each one
     whose text was its draft gets the new draft) and records hand-written
     ones (tools/descriptions_record.json);
  4. runs validate_data.py; if it reports anything but this entry's own
     stale description, puts every file back and says why;
  5. runs content_sync --write again, so CONTENT.md shows the change.

Git is the undo. Nothing here decides what data means: the checks are
validate_data's, the wording the generator's.
"""
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
ROOT = os.path.dirname(TOOLS)
if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

from content import sync as content_sync  # noqa: E402
from content.jsonio import DataSet  # noqa: E402
from rules_text import catalog, containers, states, tokens  # noqa: E402

D = "resources/data/"
RECORD = os.path.join(TOOLS, "descriptions_record.json")

# The rules-text kind each tab's entries are described as (atlas.KINDS).
RULES = {"perk": "perk", "technique": "perk", "spell": "spell", "status": "status", "aura": "aura",
         "zone": "zone", "item": "item", "upgrade": "upgrade", "trait": "trait"}
READ_ONLY = {"event", "quest"}


class EditError(Exception):
    """A save refused; the message says why, for the page."""

    def __init__(self, message: str, code: int = 400, details=None):
        super().__init__(message)
        self.code = code
        self.details = details or []


def version(value) -> str:
    """What the page saw: a hash of the entry as stored."""
    text = json.dumps(value, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha1(text.encode("utf-8")).hexdigest()[:16]


def stored(kind: str, entry):
    """The entry as the file holds it, from the atlas's copy (which adds
    `_file`/`_realm` to per-realm entries and wraps tables and terms)."""
    if kind == "item_table":
        return entry.get("table")
    if kind == "glossary":
        return entry.get("description")
    if isinstance(entry, dict):
        return {k: v for k, v in entry.items() if k not in ("_file", "_realm", "_shop_type")}
    return entry


def _is_number(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


class Editor:
    def __init__(self, root: str = ROOT):
        # The repository this module lives in: the generator and the checks
        # read their own copy of the data, so another root would disagree.
        self.root = Path(root)
        self._regen_originals = {}
        self.record_path = str(self.root / "tools" / "descriptions_record.json")

    # ── where an entry lives ──
    def address(self, ds: DataSet, kind: str, eid: str) -> tuple:
        """The JSON address of kind:eid, e.g. (".../perks.json", "skill_perks", "parry")."""
        def keyed(file, *keys):
            node = ds.get_at((D + file,) + keys)
            if eid in node:
                return (D + file,) + keys + (eid,)
            raise EditError("no %s '%s'" % (kind, eid), 404)

        def indexed(file, key, field):
            for i, row in enumerate(ds.get_at((D + file, key))):
                if isinstance(row, dict) and row.get(field) == eid:
                    return (D + file, key, i)
            raise EditError("no %s '%s'" % (kind, eid), 404)

        if kind in ("perk", "technique"):
            perks = ds.get(D + "perks.json")
            for section in ("skill_perks", "cross_perks"):
                if eid in perks[section]:
                    return (D + "perks.json", section, eid)
            raise EditError("no perk '%s'" % eid, 404)
        if kind == "status":
            return indexed("statuses.json", "statuses", "name")
        simple = {"aura": ("auras.json", "auras"), "zone": ("zones.json", "zones"),
                  "spell": ("spells.json", "spells"), "item": ("items.json", "items"),
                  "upgrade": ("upgrades.json", "upgrades"), "race": ("races.json", "races"),
                  "background": ("races.json", "backgrounds"),
                  "companion": ("companions.json", "companions"),
                  "summon": ("summon_templates.json", "templates"), "terrain": ("terrain.json", "terrain"),
                  "wound": ("wounds.json", "wounds"), "world": ("worlds.json", "worlds")}
        if kind in simple:
            return keyed(*simple[kind])
        if kind == "trait":
            return keyed("traits.json")
        if kind == "camp":
            return indexed("camp_activities.json", "activities", "id")
        if kind == "band":
            return indexed("relationships.json", "bands", "id")
        if kind == "shop":
            if eid.startswith("type:"):
                eid2 = eid[5:]
                if eid2 in ds.get_at((D + "shops.json", "shop_types")):
                    return (D + "shops.json", "shop_types", eid2)
                raise EditError("no shop type '%s'" % eid2, 404)
            return keyed("shops.json", "shops")
        if kind == "item_table":
            file, _, key = eid.partition(":")
            rel = D + file + "_tables.json"
            if rel in ds.files() and key in ds.get(rel):
                return (rel, key)
            raise EditError("no item table '%s'" % eid, 404)
        if kind == "glossary":
            return keyed("vocab.json", "Glossary", "TERMS")
        if kind in ("enemy", "encounter"):
            key = "archetypes" if kind == "enemy" else "encounters"
            for rel in ds.files():
                if rel.startswith(D + "enemies/") and rel.endswith("_%s.json" % key):
                    if eid in (ds.get(rel).get(key) or {}):
                        return (rel, key, eid)
            raise EditError("no %s '%s'" % (kind, eid), 404)
        if kind in READ_ONLY:
            raise EditError("%s entries are read-only here: their writing is edited in CONTENT.md" % kind, 403)
        raise EditError("unknown kind '%s'" % kind, 404)

    # ── the rules-text bookkeeping ──
    def _generated_now(self) -> dict:
        """(kind, id) -> draft, for every description that is its draft today.
        Kept generated after the save even when another entry's change moves
        the draft (an aura's number shows in the status that carries it)."""
        out = {}
        for kind in catalog.KINDS:
            for eid, e in catalog.entries(kind).items():
                desc = e.get("description")
                if not desc:
                    continue
                draft = containers.describe(kind, e, eid)
                if desc == draft or desc == tokens.plain(draft):
                    out[(kind, eid)] = draft
        return out

    # ── saving ──
    def save(self, kind: str, eid: str, seen_version: str, changes: dict) -> dict:
        """changes: {"description": str, "flavor": str,
                     "numbers": [{"path": [...], "value": number}],
                     "review": "keep" | "take" | "to_flavor" | "still_true"}
        Returns {"written": [files], "state": ..., "warnings": [...]}."""
        if kind in READ_ONLY:
            raise EditError("%s entries are read-only here: their writing is edited in CONTENT.md" % kind, 403)
        pre = content_sync.run(self.root, write=True)
        if pre.conflicts or pre.invalid or pre.message:
            raise EditError("CONTENT.md and the data disagree; run tools/content_sync.py and settle it first",
                            409, [str(c) for c in pre.conflicts + pre.invalid] + ([pre.message] if pre.message else []))

        ds = DataSet.load(self.root)
        addr = self.address(ds, kind, eid)
        entry = ds.get_at(addr)
        if version(entry) != seen_version:
            raise EditError("this entry changed since the page read it (CONTENT.md, or another tab); "
                            "reload it and make the change again", 409)
        rk = RULES.get(kind)
        before_generated = self._generated_now() if rk else {}
        record = states.load_record(self.record_path)
        old_record = json.dumps(record, sort_keys=True)
        warnings = []

        # numbers
        for change in changes.get("numbers") or []:
            path, value = list(change.get("path") or []), change.get("value")
            if kind == "item_table" and path[:1] == ["table"]:
                path = path[1:]
            if not path:
                raise EditError("a number change needs a path")
            try:
                old = ds.get_at(addr + tuple(path))
            except (KeyError, IndexError, TypeError):
                raise EditError("no field %s in %s '%s'" % (".".join(map(str, path)), kind, eid))
            if not _is_number(old):
                raise EditError("%s is not a number (the effect builder, phase 5, edits the rest)" % ".".join(map(str, path)))
            if not _is_number(value):
                raise EditError("%s: %r is not a number" % (".".join(map(str, path)), value))
            if isinstance(old, int) and float(value).is_integer():
                value = int(value)
            if value != old:
                ds.set_at(addr + tuple(path), value)

        entry = ds.get_at(addr)
        if kind == "glossary":
            if "description" in changes:
                ds.set_at(addr, str(changes["description"]))
            return self._finish(ds, record, old_record, kind, eid, warnings)

        review = changes.get("review")
        old_desc = entry.get("description", "")
        if rk:
            draft = containers.describe(rk, entry, eid)
            if review == "take":
                changes["description"] = draft
            elif review == "to_flavor":
                flavor = entry.get("flavor", "")
                changes["flavor"] = (flavor + "\n\n" + old_desc).strip() if flavor else old_desc
                changes["description"] = draft
            elif "description" not in changes and (rk, eid) in before_generated:
                changes["description"] = draft          # generated stays generated
        for field in ("description", "flavor"):
            if field in changes and changes[field] != entry.get(field, ""):
                if changes[field] == "" and field not in entry:
                    continue
                ds.set_at(addr + (field,), changes[field])

        if rk:
            entry = ds.get_at(addr)
            desc = entry.get("description", "")
            draft = containers.describe(rk, entry, eid)
            if not desc or desc == draft or desc == tokens.plain(draft):
                (record.get(rk) or {}).pop(eid, None)
            elif review in ("keep", "still_true") or changes.get("description") not in (None, old_desc):
                states.mark_written(record, rk, eid, entry)
            elif states.state(rk, eid, entry, record) == states.STALE:
                warnings.append("the description was written for the data as it was; it is stale now: "
                                "say it is still true, take the draft, or rewrite it")
        return self._finish(ds, record, old_record, kind, eid, warnings, before_generated)

    def _finish(self, ds, record, old_record, kind, eid, warnings, before_generated=None) -> dict:
        originals = {rel: (self.root / rel).read_text(encoding="utf-8") for rel in ds._dirty}
        record_before = Path(self.record_path).read_text(encoding="utf-8") if os.path.exists(self.record_path) else None
        self._regen_originals = {}
        written = ds.write_dirty()
        if json.dumps(record, sort_keys=True) != old_record:
            states.save_record(record, self.record_path)
        # Other entries whose generated description moved with this change.
        if before_generated:
            written += self._regenerate(before_generated, (RULES[kind], eid))
        problems = self._validate()
        own_stale = "%s '%s': the description is stale" % (RULES.get(kind, kind), eid)
        blocking = [p for p in problems if own_stale not in p]
        if blocking:
            # regenerated files first: their saved text may already hold
            # this entry's change, which the originals then take back out
            self._restore_regenerated()
            for rel, text in originals.items():
                (self.root / rel).write_text(text, encoding="utf-8")
            if record_before is None:
                if os.path.exists(self.record_path):
                    os.remove(self.record_path)
            else:
                Path(self.record_path).write_text(record_before, encoding="utf-8")
            raise EditError("not saved: the checks found a problem", 422, blocking)
        content_sync.run(self.root, write=True)
        rk = RULES.get(kind)
        state = ""
        if rk:
            ds2 = DataSet.load(self.root)
            entry = ds2.get_at(self.address(ds2, kind, eid))
            state = states.state(rk, eid, entry, states.load_record(self.record_path))
        return {"written": sorted(set(written)), "state": state, "warnings": warnings}

    def _regenerate(self, before: dict, skip) -> list:
        """Every description that was its draft before the save and is not
        its draft now gets the new draft."""
        ds = DataSet.load(self.root)
        for (kind, eid), _old in before.items():
            if (kind, eid) == skip:
                continue
            try:
                addr = self.address(ds, kind, eid)
            except EditError:
                continue
            entry = ds.get_at(addr)
            draft = containers.describe(kind, entry, eid)
            if entry.get("description") not in (draft, tokens.plain(draft)):
                rel = addr[0]
                self._regen_originals.setdefault(rel, (self.root / rel).read_text(encoding="utf-8"))
                ds.set_at(addr + ("description",), draft)
        return ds.write_dirty()

    def _restore_regenerated(self):
        for rel, text in self._regen_originals.items():
            (self.root / rel).write_text(text, encoding="utf-8")
        self._regen_originals = {}

    def _validate(self) -> list:
        r = subprocess.run([sys.executable, str(self.root / "tools" / "validate_data.py")],
                           cwd=str(self.root), capture_output=True, text=True)
        if "TOTAL ISSUES:" not in r.stdout:
            # It stopped before reporting: that is a failure, never a pass.
            tail = (r.stderr.strip().splitlines() or ["(no output)"])[-1]
            return ["[validate_data] did not finish: " + tail]
        return [line for line in r.stdout.splitlines() if line.startswith("[")]
