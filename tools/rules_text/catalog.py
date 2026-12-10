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


# The file each kind lives in, and where in it (for locate()).
FILES = {"statuses.json": "status", "auras.json": "aura", "zones.json": "zone",
         "spells.json": "spell", "perks.json": "perk", "traits.json": "trait",
         "upgrades.json": "upgrade", "items.json": "item"}


def locate(path: tuple, entry: dict):
    """(kind, id, entry) for the entry at a JSON address such as
    ("resources/data/perks.json", "skill_perks", "parry"), given the entry
    found there; None if no rules-text kind lives at that address."""
    kind = FILES.get(str(path[0]).rsplit("/", 1)[-1])
    if kind is None or not isinstance(entry, dict):
        return None
    if kind == "trait":
        return (kind, path[1], entry) if len(path) == 2 else None
    if len(path) != 3:
        return None
    if kind == "status":
        return kind, entry.get("name"), entry
    if path[1] in ("item_types", "rarities", "categories", "base_bonuses"):
        return None
    return kind, path[-1], entry
