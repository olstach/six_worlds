#!/usr/bin/env python3
"""Carry out Olaf's duplicate-status ruling (2026-12-09, loose ends Task 7):
one status, one name, for one effect.

Each old name below is folded into the kept one: its definition goes, every
place in the data that names it names the kept status instead (a list that
then holds the kept name twice keeps it once). The spells Ancestral Guidance
and Blood Hunger go too (Clarity and Lifelink stay), with their places in
shops and enemy spell lists. A save holding an old name maps it on load
(SaveManager.RENAMED_STATUSES).

    python3 tools/merge_duplicate_statuses.py           # dry run
    python3 tools/merge_duplicate_statuses.py --write
"""
import json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from content.jsonio import canonical_dumps, detect_indent  # noqa: E402

# old name -> the status kept for that effect
MERGE = {
    "Imprisoned": "Held",
    "Physical_Resist": "Armored_Major",
    "Phasing": "Armored_Major",
    "Movement_Debuff": "Slowed",
    "Slowed_After_Escape": "Slowed",
    "Ancestral_Guidance": "Awareness_Buff",
    "Guarding": "Armored_Minor",
    "Bloodlust": "Strengthened",
    "Hastened": "Hasted",
    "Blood_Hunger": "Lifelink",
    "Resolute": "Mental_Immunity",
    "Flurry": "Momentum",
    "Prone": "Knocked_Down",
    "Pinned": "Rooted",
    # Where a status lasts is not what it does (Olaf: the duration is the
    # applier's): Rain of Revival's initiative is Encouraged, for the fight.
    "Initiative_Buff": "Encouraged",
}
DROP_SPELLS = ["ancestral_guidance", "blood_hunger"]
# The kept status's writing, where the old one was about one user only.
DESCRIPTIONS = {"Momentum": "Each blow carries into the next."}


# Writing, never a status reference (the spell Phasing is named "Phasing").
WRITING_KEYS = {"name", "description", "text", "flavor", "flavour", "message",
                "effect_desc", "notes", "_note", "title", "bio"}


def rename(node):
    """`node` with every string that is an old name made the kept one; a list
    keeps each name once; a list entry naming a dropped spell goes."""
    if isinstance(node, dict):
        return {k: (v if k in WRITING_KEYS or k.startswith("_comment") else rename(v))
                for k, v in node.items()}
    if isinstance(node, list):
        out = []
        for v in node:
            if isinstance(v, str) and v in DROP_SPELLS:
                continue
            nv = rename(v)
            if isinstance(nv, str) and nv in MERGE.values() and nv in out:
                continue
            out.append(nv)
        return out
    if isinstance(node, str) and node in MERGE:
        return MERGE[node]
    return node


def main():
    write = "--write" in sys.argv
    changed = []
    for path in sorted((ROOT / "resources/data").rglob("*.json")):
        text = path.read_text(encoding="utf-8")
        data = json.loads(text)
        rel = path.relative_to(ROOT).as_posix()
        if rel == "resources/data/statuses.json":
            data["statuses"] = [s for s in data["statuses"] if s.get("name") not in MERGE]
            for s in data["statuses"]:
                if s.get("name") in DESCRIPTIONS:
                    s["description"] = DESCRIPTIONS[s["name"]]
        if rel == "resources/data/spells.json":
            spells = data.get("spells", data)
            for sid in DROP_SPELLS:
                spells.pop(sid, None)
        new = rename(data)
        # Only a file whose data changed is written (never a mere reformat).
        if new != json.loads(text):
            out = canonical_dumps(new, detect_indent(text))
            changed.append(rel)
            if write:
                path.write_text(out, encoding="utf-8")
    print(("wrote " if write else "would change ") + ", ".join(changed))


if __name__ == "__main__":
    main()
