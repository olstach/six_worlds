#!/usr/bin/env python3
"""Normalization loose ends, Task 5: the item special cases become vocabulary.

  Damaru   special_mechanic rhythm_charge, charge_max 3, charge_discount 0.4
           -> a worn `casts` trigger that adds a stack of Damaru_Rhythm
              (statuses.json: max 3; at 3 it becomes Damaru_Peak, the next
              cast's 40% discount, spent by that cast)
  Urumi    special_attack sweep, sweep_accuracy_penalty -15
           -> while_equipped propagation.cleave holds on its blows
  Chakram  pass_through 1 -> a propagation.pierce.count hold on its blows;
           retrievable -> dropped (nothing uses a thrown weapon up)
  fragile  -> dropped (obsidian's material already wears 3x iron)

Usage: python3 tools/migrate_item_specials.py [--write]
Writes resources/data/items.json (backup .superpowers/backups/*.pre_loose5).
"""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ITEMS = ROOT / "resources/data/items.json"
BACKUP = ROOT / ".superpowers/backups/resources__data__items.json.pre_loose5"

# The trigger a Damaru wears (also written by tools/generate_implements.py).
DAMARU_TRIGGER = {"on": "casts", "effects": [
    {"op": "status", "action": "apply", "status": "Damaru_Rhythm", "to": "caster"}]}
# An Urumi's sweep: every other foe next to the one struck, at 0.65 of the
# blow (the old 0.75 with its -15 accuracy roll folded in).
URUMI_HOLDS = [
    {"op": "modify", "value": "propagation.cleave.count", "mode": "fortify", "amount": 8,
     "applies_to": {"attack": True}},
    {"op": "modify", "value": "propagation.cleave.power", "mode": "fortify", "amount": 0.15,
     "applies_to": {"attack": True}},
]


def pierce_holds(count: int) -> list:
    return [{"op": "modify", "value": "propagation.pierce.count", "mode": "fortify",
             "amount": count, "applies_to": {"attack": True}}]


def migrate(item: dict) -> list:
    """Change one item in place; the list of what changed."""
    did = []
    if item.get("special_mechanic") == "rhythm_charge":
        for k in ("special_mechanic", "charge_max", "charge_discount"):
            item.pop(k, None)
        item.setdefault("triggers", []).append(json.loads(json.dumps(DAMARU_TRIGGER)))
        did.append("damaru")
    if item.get("special_attack") == "sweep":
        item.pop("special_attack")
        item.pop("sweep_accuracy_penalty", None)
        item.setdefault("while_equipped", []).extend(json.loads(json.dumps(URUMI_HOLDS)))
        did.append("urumi")
    if "pass_through" in item:
        item.setdefault("while_equipped", []).extend(pierce_holds(int(item.pop("pass_through"))))
        did.append("chakram")
    if item.pop("retrievable", None) is not None:
        did.append("retrievable dropped")
    if item.pop("fragile", None) is not None:
        did.append("fragile dropped")
    return did


def main() -> None:
    text = ITEMS.read_text()
    data = json.loads(text)
    items = data.get("items", data)
    counts = {}
    for item in items.values():
        if isinstance(item, dict):
            for d in migrate(item):
                counts[d] = counts.get(d, 0) + 1
    print(counts)
    if "--write" in sys.argv:
        if not BACKUP.exists():
            BACKUP.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ITEMS, BACKUP)
        indent = "\t" if text.startswith("{\n\t") else 2
        ITEMS.write_text(json.dumps(data, indent=indent, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
