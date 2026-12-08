#!/usr/bin/env python3
"""List statuses that do the same thing under different names (normalization
loose ends, Task 7).

Two statuses are duplicates when everything that acts is equal: every field
but the writing (name, icon, description, notes, comments). Each group is
printed with where every member is named (spells, items, perks, zones,
auras, enemies, events ...), so Olaf can rule merge or differentiate.

    python3 tools/list_duplicate_statuses.py            # the groups
    python3 tools/list_duplicate_statuses.py --markdown # as TODO lines
"""
import json, sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WRITING = {"name", "icon", "description", "notes", "_comment", "_note"}


def statuses():
    return json.loads((ROOT / "resources/data/statuses.json").read_text())["statuses"]


def mechanics(st: dict) -> str:
    """The acting part of a status as one comparable string."""
    return json.dumps({k: v for k, v in st.items() if k not in WRITING}, sort_keys=True)


def references(name: str, files: dict) -> list[str]:
    """Each data file that names the status (as a JSON string), once."""
    needle = json.dumps(name)
    return sorted(rel for rel, text in files.items()
                  if rel != "resources/data/statuses.json" and needle in text)


def main() -> None:
    files = {p.relative_to(ROOT).as_posix(): p.read_text(encoding="utf-8")
             for p in sorted((ROOT / "resources/data").rglob("*.json"))}
    groups = defaultdict(list)
    for st in statuses():
        groups[mechanics(st)].append(st["name"])
    dupes = [(m, names) for m, names in groups.items() if len(names) > 1]
    dupes.sort(key=lambda g: (-len(g[1]), g[1][0]))
    md = "--markdown" in sys.argv
    for m, names in dupes:
        acts = json.loads(m)
        if md:
            refs = "; ".join(f"{n} ({', '.join(Path(r).stem for r in references(n, files)) or 'unused'})"
                             for n in names)
            print(f"- [ ] {' = '.join(names)} — {refs}")
        else:
            print(f"{len(names)} alike: {', '.join(names)}")
            print(f"   does: {json.dumps(acts)[:300]}")
            for n in names:
                print(f"   {n}: {', '.join(references(n, files)) or '(named nowhere in data)'}")
    print(f"\n{len(dupes)} groups, {sum(len(n) for _, n in dupes)} statuses", file=sys.stderr)


if __name__ == "__main__":
    main()
