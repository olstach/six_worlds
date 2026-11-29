#!/usr/bin/env python3
"""Stage 3a, Task 8: no number in a status name.

Renames the 15 statuses whose names carry a number, everywhere a name is
written: the data (resources/data), game scripts, the verifiers, CONTENT.md and
tools/content_base.json. The data holds the number and the tooltip shows it.

Re-runnable: once the names are changed it finds nothing to do. It also writes
tools/fixtures/status_renames.json, the one place the verifiers read the
old -> new table from (the captured fixtures keep the old names).

    python3 tools/rename_statuses.py          # apply
    python3 tools/rename_statuses.py --check  # exit 1 if any old name remains
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Old name -> new name. Reasoning for the choices is in the task 8 report.
RENAMES = {
    "Water_Vulnerable_25": "Water_Vulnerable_Minor",
    "Water_Vulnerable_50": "Water_Vulnerable_Major",
    # Fire_Vulnerable already exists (same effect, same strength): the plain
    # name would collide, so this one takes the tier word.
    "Fire_Vulnerable_50": "Fire_Vulnerable_Major",
    "Physical_Resist_50": "Physical_Resist",
    "Fire_Resistance_25": "Fire_Resistance",
    "Armor_Debuff_50": "Armor_Debuff",
    "Melee_Attack_Debuff_50": "Melee_Attack_Debuff",
    "Ranged_Attack_Debuff_50": "Ranged_Attack_Debuff",
    "Ranged_Damage_Debuff_50": "Ranged_Damage_Debuff",
    "Strength_Plus_2": "Strength_Up",
    "Finesse_Plus_2": "Finesse_Up",
    "Focus_Plus_3": "Focus_Up",
    "Awareness_Plus_3": "Awareness_Up",
    "Constitution_Minus_2": "Constitution_Down",
    "Focus_Minus_2": "Focus_Down",
}

FIXTURE = ROOT / "tools" / "fixtures" / "status_renames.json"

# Where names are rewritten. Fixtures are NOT here: they stay as captured.
GLOBS = [
    "resources/data/**/*.json", "scripts/**/*.gd", "tools/*.gd", "tools/*.py",
    "scenes/**/*.gd", "scenes/**/*.tscn", "CONTENT.md", "tools/content_base.json",
]
# The script itself, the save loader's old-name table and the one verifier that
# writes old names on purpose (to test that an old save loads) keep the old names.
SKIP = {"tools/rename_statuses.py", "scripts/autoload/save_manager.gd",
        "tools/verify_effects.gd"}

_PATTERN = re.compile(
    r"(?<![A-Za-z0-9_])(" + "|".join(map(re.escape, RENAMES)) + r")(?![A-Za-z0-9_])")


def files():
    seen = set()
    for g in GLOBS:
        for p in ROOT.glob(g):
            rel = p.relative_to(ROOT).as_posix()
            if p.is_file() and rel not in SKIP and rel not in seen:
                seen.add(rel)
                yield p


def main():
    check = "--check" in sys.argv
    left = 0
    for p in sorted(files()):
        text = p.read_text(encoding="utf-8")
        new, n = _PATTERN.subn(lambda m: RENAMES[m.group(1)], text)
        if n:
            left += n
            if not check:
                p.write_text(new, encoding="utf-8")
                print("%4d  %s" % (n, p.relative_to(ROOT)))
    if check:
        print("%d old status name(s) remain" % left)
        return 1 if left else 0
    FIXTURE.write_text(json.dumps(
        {"_comment": "Old status name -> new (Task 8). Written by "
                     "tools/rename_statuses.py; the captured fixtures keep the "
                     "old names and are read through this.",
         "renames": RENAMES}, indent="\t") + "\n", encoding="utf-8")
    print("wrote", FIXTURE.relative_to(ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
