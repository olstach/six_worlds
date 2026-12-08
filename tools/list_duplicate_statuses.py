#!/usr/bin/env python3
"""List statuses that do the same thing under different names (normalization
loose ends, Task 7).

Two statuses are duplicates when what they do while they last is equal:
while_active, periodic, triggers, flags, stacking, upkeep and aura (spec
5.5), and spread and save. Their frame (duration, categories, polarity, how they are cured) may
still differ, and is shown. Each group is printed with where every member is
named (spells, items, perks, zones, auras, enemies, events ...), so Olaf can
rule merge or differentiate.

    python3 tools/list_duplicate_statuses.py            # the groups
    python3 tools/list_duplicate_statuses.py --markdown # as TODO lines
"""
import json, sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# What a status does, including how it spreads and how it is escaped (save):
# two statuses alike in all of these are one effect (Olaf, 2026-12-09: one
# status, one name, for one effect). How long and where it lasts are not what
# it does: the applier says how long.
ACTS = ["while_active", "periodic", "triggers", "flags", "stacking", "upkeep", "aura",
        "spread", "save"]
WRITING = {"name", "icon", "description", "notes", "_comment", "_note"}


def statuses():
    return json.loads((ROOT / "resources/data/statuses.json").read_text())["statuses"]


def mechanics(st: dict) -> str:
    """What a status does while it lasts, as one comparable string ("" when
    it does nothing by itself: a marker another rule reads)."""
    acts = {k: st[k] for k in ACTS if k in st}
    return json.dumps(acts, sort_keys=True) if acts else ""


def frame_differences(members: list) -> list[str]:
    """The fields outside ACTS and the writing on which the members differ."""
    keys = sorted({k for st in members for k in st} - set(ACTS) - WRITING)
    return [k for k in keys if len({json.dumps(st.get(k), sort_keys=True) for st in members}) > 1]


def references(name: str, files: dict) -> list[str]:
    """Each data file that names the status (as a JSON string), once."""
    needle = json.dumps(name)
    return sorted(rel for rel, text in files.items()
                  if rel != "resources/data/statuses.json" and needle in text)


def main() -> None:
    files = {p.relative_to(ROOT).as_posix(): p.read_text(encoding="utf-8")
             for p in sorted((ROOT / "resources/data").rglob("*.json"))}
    groups = defaultdict(list)
    by_name = {}
    for st in statuses():
        by_name[st["name"]] = st
        if mechanics(st):
            groups[mechanics(st)].append(st["name"])
    dupes = [(m, names) for m, names in groups.items() if len(names) > 1]
    dupes.sort(key=lambda g: (-len(g[1]), g[1][0]))
    md = "--markdown" in sys.argv
    for m, names in dupes:
        acts = json.loads(m)
        if md:
            refs = "; ".join(f"{n} ({', '.join(Path(r).stem for r in references(n, files)) or 'unused'})"
                             for n in names)
            diff = ", ".join(frame_differences([by_name[n] for n in names])) or "nothing"
            print(f"- [ ] {' = '.join(names)} (differ in: {diff}) — {refs}")
        else:
            print(f"{len(names)} alike: {', '.join(names)}")
            print(f"   does: {json.dumps(acts)[:300]}")
            print(f"   differs in: {', '.join(frame_differences([by_name[n] for n in names])) or 'nothing'}")
            for n in names:
                print(f"   {n}: {', '.join(references(n, files)) or '(named nowhere in data)'}")
    print(f"\n{len(dupes)} groups, {sum(len(n) for _, n in dupes)} statuses", file=sys.stderr)


if __name__ == "__main__":
    main()
