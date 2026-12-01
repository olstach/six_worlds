#!/usr/bin/env python3
"""Stage 5 Task 1: a creature's features are innate statuses
(docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md).

Enemy archetypes (resources/data/enemies/*_archetypes.json) and summon
templates (summon_templates.json) said what was unique about a creature in
formats of their own (`special`, `on_hit`, `on_turn_start_heal_allies`,
`ai_behavior: pack_bonus`, a template's `statuses`), most of which nothing
read. Each becomes a status in statuses.json (category `innate`) named in the
creature's `innate` list, which CombatManager.apply_innate puts on at the
fight's start or when the creature is summoned: for any sheet, on any side.

Re-runnable: a creature already migrated is left as it is. Dry run by
default; --write applies.
"""
import glob
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATUSES = ROOT / "resources/data/statuses.json"
AURAS = ROOT / "resources/data/auras.json"
TEMPLATES = ROOT / "resources/data/summon_templates.json"
ARCHETYPES = sorted(glob.glob(str(ROOT / "resources/data/enemies/*_archetypes.json")))


def innate(name, icon, **kw):
    st = {"name": name, "icon": icon, "polarity": "positive", "categories": ["innate"],
          "scope": "combat", "duration": {"kind": "permanent"}, "stacking": {"mode": "refresh"}}
    st.update(kw)
    return st


def apply_on_hit(status, chance, turns):
    return {"on": "hit", "effects": [{"op": "status", "action": "apply", "status": status,
                                      "duration": turns, "chance": chance, "to": "source"}]}


def modify(value, amount):
    return {"op": "modify", "value": value, "mode": "fortify", "amount": amount}


# +3 accuracy and dodge per packmate of the same kind beyond the first, at
# most +12: what CombatUnit.get_pack_bonus gave, read live from kin_count.
PACK = {"from": "kin_count", "pct": 300, "add": -3, "min": 0, "cap": 12}

NEW_AURAS = {
    "pack_hunter": {"name": "Pack Hunter", "radius": 0, "affects": "self",
                    "while_inside": [modify("stat.accuracy", PACK), modify("stat.dodge", PACK)]},
    "healing_presence": {"name": "Healing Presence", "radius": 2, "affects": "allies",
                         "while_inside": [{"op": "heal", "amount": 3}]},
    "greater_healing_presence": {"name": "Greater Healing Presence", "radius": 2, "affects": "allies",
                                 "while_inside": [{"op": "heal", "amount": 8}]},
}

NEW_STATUSES = [
    innate("Immovable", "\U0001F5FF", flags=["immune:Pushed"]),
    innate("Smoke_Imp_Spawner", "\U0001FA9E", triggers=[
        {"on": "turn_start", "if": [{"every_n_turns": 2}],
         "effects": [{"op": "summon", "as": "Smoke_Imp", "count": 2, "to": "caster"}]}]),
    innate("Mudling_Grip", "\U0001F7E4", triggers=[apply_on_hit("Slowed", 50, 2)]),
    innate("Smoke_Imp_Blinding", "\U0001F32B", triggers=[apply_on_hit("Blinded", 30, 1)]),
    innate("Smoke_Sight", "\U0001F441", flags=["see_through_smoke"]),
    innate("Pack_Hunter", "\U0001F43A", aura="pack_hunter"),
    innate("Healing_Presence", "✨", aura="healing_presence"),
    innate("Greater_Healing_Presence", "✨", aura="greater_healing_presence"),
    # A Glass Mine: hidden and untargetable until an enemy steps beside it;
    # then 25 slashing and Bleeding to the enemies within 2, and it is spent.
    innate("Hidden_Mine", "\U0001F4A0", flags=["grants_stealth", "cannot_be_targeted"], triggers=[
        {"on": "enemy_enters_reach", "reach": 1, "radius": 2, "limit": {"per": "combat", "count": 1},
         "effects": [{"op": "damage", "amount": 25, "type": "slashing", "to": "enemies_in_area"},
                     {"op": "status", "action": "apply", "status": "Bleeding", "duration": 3,
                      "to": "enemies_in_area"},
                     {"op": "kill", "to": "caster"}]}]),
]

# template id -> what it becomes
TEMPLATE_INNATE = {
    "Smoking_Mirror": ["Immovable", "Smoke_Imp_Spawner"],
    "Crystal_Guardian": ["Immovable"],
    "Glass_Mine": ["Immovable", "Hidden_Mine"],
    "Smoke_Imp": ["Smoke_Imp_Blinding", "Smoke_Sight"],
    "Mudling": ["Mudling_Grip"],
    "Guiding_Light": ["Healing_Presence"],
    "Symbol_of_Healing": ["Greater_Healing_Presence"],
}
ARCHETYPE_INNATE = {
    "domain_smoking_mirror": ["Immovable", "Smoke_Imp_Spawner"],
    "domain_mudling": ["Mudling_Grip"],
}
DROPPED_TEMPLATE_KEYS = ["special", "on_hit", "on_turn_start_heal_allies"]


def _add(lst, names):
    for n in names:
        if n not in lst:
            lst.append(n)


def migrate_template(tid, t):
    changed = False
    special = t.get("special", {})
    if "attack_damage_type" in special:
        t["damage_type"] = special["attack_damage_type"]
    if "statuses" in t:
        _add(t.setdefault("innate", []), t.pop("statuses"))
        changed = True
    if tid in TEMPLATE_INNATE:
        _add(t.setdefault("innate", []), TEMPLATE_INNATE[tid])
        changed = True
    for k in DROPPED_TEMPLATE_KEYS:
        if k in t:
            del t[k]
            changed = True
    return changed


def migrate_archetype(aid, a):
    changed = False
    if aid in ARCHETYPE_INNATE:
        _add(a.setdefault("innate", []), ARCHETYPE_INNATE[aid])
        changed = True
    if a.get("ai_behavior") == "pack_bonus":
        del a["ai_behavior"]
        _add(a.setdefault("innate", []), ["Pack_Hunter"])
        changed = True
    for k in ("special", "on_hit"):
        if k in a:
            del a[k]
            changed = True
    return changed


def _indent(path):
    """The file's own indent: the whitespace of its first indented line."""
    for line in Path(path).read_text(encoding="utf-8").splitlines()[1:]:
        lead = line[:len(line) - len(line.lstrip())]
        if lead:
            return "\t" if lead.startswith("\t") else len(lead)
    return 2


def _dump(path, data):
    Path(path).write_text(json.dumps(data, indent=_indent(path), ensure_ascii=False) + "\n", encoding="utf-8")


def main(write):
    statuses = json.loads(STATUSES.read_text(encoding="utf-8"))
    by_name = {s["name"]: i for i, s in enumerate(statuses["statuses"])}
    for st in NEW_STATUSES:
        if st["name"] in by_name:
            statuses["statuses"][by_name[st["name"]]] = st
        else:
            statuses["statuses"].append(st)
    auras = json.loads(AURAS.read_text(encoding="utf-8"))
    auras["auras"].update(NEW_AURAS)
    templates = json.loads(TEMPLATES.read_text(encoding="utf-8"))
    for tid, t in templates["templates"].items():
        if migrate_template(tid, t):
            print(f"template {tid}: innate {t.get('innate')}")
    arch_files = {}
    for path in ARCHETYPES:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        arch = data.get("archetypes", data)
        for aid, a in arch.items():
            if isinstance(a, dict) and migrate_archetype(aid, a):
                print(f"archetype {aid}: innate {a.get('innate')}")
        arch_files[path] = data
    if not write:
        print("(dry run; --write applies)")
        return
    STATUSES.write_text(json.dumps(statuses, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8")
    AURAS.write_text(json.dumps(auras, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    _dump(TEMPLATES, templates)
    for path, data in arch_files.items():
        _dump(path, data)


if __name__ == "__main__":
    main("--write" in sys.argv)
