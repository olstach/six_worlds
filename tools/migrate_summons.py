#!/usr/bin/env python3
"""Summons built like enemies (normalization loose ends, Task 3; spec
docs/superpowers/specs/2026-12-07-normalization-loose-ends-design.md 5.2).

Rewrites resources/data/summon_templates.json from the old hand-scaled shape
(base_hp, base_damage, base_dodge ...) into the archetype shape
EnemySystem.build_summon reads: a spending plan for an XP budget.

    name, summoned: true, attribute_weights, skill_priorities,
    guaranteed_spells, guaranteed_perks, equipment_template (natural weapon
    only), resistances, tags, actions, ai_template, innate, auras,
    movement_mode, mover, fixed_hp

Calibration from each template's old numbers (spec: "from the template's own
numbers and tags"):
- weights: HP -> Constitution (doubled), damage -> Strength, dodge and initiative ->
  Finesse, mana, initiative and accuracy -> Awareness, mana of a magic
  creature -> Focus, crit -> Luck; scaled to 0-4 like an enemy archetype's;
- skills: the school of its damage element, armor when its old armour was
  heavy, then unarmed (first, damage outgrew HP; not at all, it fell short);
- natural weapon: the old base damage as its range (half to whole), its
  damage type (Strength brings the rest, from the budget);
- an object (no attack: 0 actions or 0 damage) is Constitution only, no
  skills, the `inert` AI; anything with 0 movement that is not a mover gets
  the innate Immovable.

Also adds `summons.level_base` (levels 1-9) to encounter_budgets.json if it is
missing (a placeholder; tools/verify_loose_ends.tscn -- --fit-summons prints
the fitted numbers).

Re-runnable: a template already in the new shape (no base_hp) is left alone.
Backups go to .superpowers/backups/ (pre_loose3) before anything is written.

Usage: python3 tools/migrate_summons.py
"""
import json
import os
import shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEMPLATES = "resources/data/summon_templates.json"
BUDGETS = "resources/data/enemies/encounter_budgets.json"

# A damage element -> the magic school a creature of it trains.
SCHOOL = {"fire": "fire_magic", "ice": "water_magic", "lightning": "air_magic",
          "space": "space_magic", "black": "black_magic", "white": "white_magic",
          "poison": "black_magic"}
MAGIC = set(SCHOOL)


def path(p):
    return os.path.join(ROOT, p)


def load(p):
    with open(path(p), encoding="utf-8") as f:
        return json.load(f)


def save(p, data):
    with open(path(p), "w", encoding="utf-8") as f:
        f.write(json.dumps(data, indent="\t", ensure_ascii=False) + "\n")


def backup(p):
    dst = path(".superpowers/backups/" + p.replace("/", "__") + ".pre_loose3")
    if not os.path.exists(dst):
        shutil.copy(path(p), dst)


def is_object(t):
    return int(t.get("actions", 2)) == 0 or int(t.get("base_damage", 0)) == 0


def weights_for(t):
    if is_object(t):
        return {"strength": 0, "constitution": 1, "finesse": 0, "awareness": 0,
                "focus": 0, "charm": 0, "luck": 0}
    dtype = str(t.get("damage_type", "physical"))
    raw = {
        "strength": 3.0 * t.get("base_damage", 0),
        # Doubled: the old HP was mostly the spell bonus (x2), which now
        # comes from the budget, and Constitution is where it lands.
        "constitution": 2.0 * t.get("base_hp", 0),
        "finesse": 2.0 * t.get("base_dodge", 0) + t.get("base_initiative", 0),
        "awareness": 0.5 * t.get("base_mana", 0) + t.get("base_initiative", 0) + t.get("base_accuracy", 0),
        "focus": 0.5 * t.get("base_mana", 0) if dtype in MAGIC else 0.0,
        "charm": 0.0,
        "luck": float(t.get("base_crit", 0)),
    }
    top = max(raw.values()) or 1.0
    out = {k: int(round(4.0 * v / top)) for k, v in raw.items()}
    out["constitution"] = max(1, out["constitution"])
    return out


def skills_for(t):
    if is_object(t):
        return []
    # Unarmed last: first, it made damage outgrow HP as the budget rose;
    # not at all, the blows fell to half the old damage.
    out = []
    school = SCHOOL.get(str(t.get("damage_type", "")))
    if school:
        out.append(school)
    if int(t.get("base_armor", 0)) >= 8:
        out.append("armor")
    out.append("unarmed")
    return out


def migrate(tid, t):
    new = {"name": t.get("display_name", tid.replace("_", " ")), "summoned": True,
           "attribute_weights": weights_for(t), "skill_priorities": skills_for(t),
           "guaranteed_spells": [], "guaranteed_perks": []}
    if not is_object(t):
        dmg = max(1, int(t.get("base_damage", 1)))
        new["equipment_template"] = {"natural_weapon": {
            "name": "Strike", "damage_min": max(1, dmg // 2), "damage_max": dmg,
            "damage_type": str(t.get("damage_type", "crushing")), "skill_tag": "unarmed"}}
    new["resistances"] = dict(t.get("resistances", {}))
    new["tags"] = list(t.get("tags", []))
    new["actions"] = int(t.get("actions", 2))
    if is_object(t):
        new["ai_template"] = "inert"
    innate = list(t.get("innate", []))
    if int(t.get("base_movement", 3)) == 0 and "mover" not in t and "Immovable" not in innate:
        innate.append("Immovable")
    # An image that was hard to hit stays so (its old dodge was the point).
    if is_object(t) and int(t.get("base_dodge", 0)) >= 50 and "Illusory" not in innate:
        innate.append("Illusory")
    if innate:
        new["innate"] = innate
    for key in ("auras", "movement_mode", "mover"):
        if key in t:
            new[key] = t[key]
    if t.get("fixed_hp"):
        new["fixed_hp"] = int(t.get("base_hp", 1))
    return new


def main():
    data = load(TEMPLATES)
    table = data["templates"]
    changed = 0
    objects = []
    for tid in list(table):
        t = table[tid]
        if not isinstance(t, dict) or tid.startswith("_") or "base_hp" not in t:
            continue
        if is_object(t):
            objects.append(tid)
        table[tid] = migrate(tid, t)
        changed += 1
    if changed:
        backup(TEMPLATES)
        data["comment"] = ("Summons, built like enemies (EnemySystem.build_summon): each is a spending plan "
                           "for an XP budget, CombatManager.summon_budget = summons.level_base[level] x "
                           "(1 + spell bonus/100) x budget_pct/100 x (1 + stat.summon_budget_pct/100). "
                           "No birth, no background, no loot; natural weapon only.")
        save(TEMPLATES, data)
    budgets = load(BUDGETS)
    if "summons" not in budgets:
        backup(BUDGETS)
        budgets["summons"] = {
            "_comment": "A summon's XP budget before the spell bonus, by the summoning spell's level "
                        "(index 1-9; 0 unused). Fitted so a reference caster's summons come out near "
                        "their pre-ladder HP and damage (tools/verify_loose_ends.tscn -- --fit-summons).",
            "level_base": [0, 100, 200, 300, 400, 500, 600, 700, 800, 900],
        }
        save(BUDGETS, budgets)
    print(f"{changed} templates migrated; {len(objects)} objects: {objects}")


if __name__ == "__main__":
    main()
