"""Every entry that has rules text, by kind: id -> entry, read from the data.

    entries("perk") -> {"parry": {...}, ...}
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA = os.path.join(ROOT, "resources", "data")
KINDS = ("status", "aura", "zone", "spell", "perk", "trait", "upgrade", "item")


def _read(name: str):
    with open(os.path.join(DATA, name), encoding="utf-8") as fh:
        return json.load(fh)


_reader = _read


def _dicts(d: dict) -> dict:
    return {k: v for k, v in d.items() if isinstance(v, dict) and not k.startswith("_")}


def entries(kind: str, read=None) -> dict:
    """`read(name)` returns a data file parsed; the default reads the disk
    (the atlas passes one that reads git HEAD, to see what changed)."""
    _read = read or _reader
    if kind == "status":
        return {r["name"]: r for r in _read("statuses.json")["statuses"]}
    if kind == "aura":
        return _dicts(_read("auras.json")["auras"])
    if kind == "zone":
        return _dicts(_read("zones.json")["zones"])
    if kind == "spell":
        return _dicts(_read("spells.json")["spells"])
    if kind == "perk":
        p = _read("perks.json")
        out = dict(p["skill_perks"])
        out.update(p["cross_perks"])
        return _dicts(out)
    if kind == "trait":
        return _dicts(_read("traits.json"))
    if kind == "upgrade":
        return _dicts(_read("upgrades.json")["upgrades"])
    if kind == "item":
        return _dicts(_read("items.json")["items"])
    raise KeyError(kind)
