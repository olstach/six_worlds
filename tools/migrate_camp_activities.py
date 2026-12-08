#!/usr/bin/env python3
"""Normalization loose ends, Task 6: the camp menu becomes data.

Reads the old ACTIVITIES table out of scripts/autoload/camp_system.gd (a
GDScript literal) and writes resources/data/camp_activities.json: the same
rows with each activity's `_exec_*` body said as an effect list (EFFECTS
below), plus `requires`, `cost_cut` and `message` where an activity needs
them. Run once, before camp_system.gd loses its table:

    python3 tools/migrate_camp_activities.py            # dry run
    python3 tools/migrate_camp_activities.py --write
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# The old table, from git (camp_system.gd no longer holds it):
#   git show d210697:scripts/autoload/camp_system.gd > old.gd; CAMP = Path("old.gd")
CAMP = ROOT / "scripts/autoload/camp_system.gd"
OUT = ROOT / "resources/data/camp_activities.json"


def boon(status: str, value: int) -> dict:
    """A party boon until the next fight (CharacterSystem.boon_effect)."""
    return {"op": "status", "action": "apply", "status": status, "duration": 1, "value": value,
            "to": "party"}


def spend(kind: str, n: int) -> dict:
    return {"op": "grant", "what": "supply", "kind": kind, "amount": n, "spend": True}


def sadhana_tier(tier: int, conds: list) -> dict:
    """One rung of the sadhana: what it burns, the purification, the calm,
    the trait purge, the count and the mark the rites leave."""
    burn = {1: spend("herbs", 2), 2: spend("reagents", 2), 3: spend("reagents", 3)}
    effects = [burn[tier]] if tier in burn else []
    by = [{"skill": "yoga", "min": 5}]
    if tier >= 1:
        by.append({"skill": "ritual"})
    purge = {"op": "purge_trait", "by": by}
    if tier == 3:
        purge["ease"] = 2
    effects += [
        {"op": "purify_karma", "skill": "yoga", "tier": tier, "site": True},
        {"op": "calm", "amount": 150, "to": "party", "site": True},
        purge,
        {"op": "count", "name": "sadhana_count", "by": 1},
        {"op": "grant", "what": "trait", "id": "ash_marked",
         "if": [{"count_at_least": {"sadhana_count": 12}}]},
    ]
    branch = {"effects": effects}
    if conds:
        branch["if"] = conds
    return branch


def item_pool(ids: list, count) -> dict:
    return {"op": "grant", "what": "item", "one_of": ids, "count": count}


COATINGS = ["poison_oil", "paralyzing_oil", "whetstone_oil"]
COATINGS_MASTER = ["poison_oil", "paralyzing_oil", "warding_oil", "void_oil"]
CHARM_SCHOOLS = ["fire_magic", "water_magic", "earth_magic", "air_magic", "space_magic",
                 "white_magic", "black_magic", "sorcery", "enchantment", "summoning"]
YIELD = {"from": "caster.derived.crafting_yield_pct", "per": 100, "add": 1, "chance_rest": True}

# Each activity's effects (and anything else it needs beyond the old row).
EFFECTS = {
    "sadhana": {
        "message": "{performer} sits for the sadhana.",
        "effects": [{"op": "first_of", "of": [
            sadhana_tier(3, [{"skill_at_least": {"ritual": 6}}, {"skill_at_least": {"yoga": 5}},
                             {"supply_at_least": {"reagents": 3}}]),
            sadhana_tier(2, [{"skill_at_least": {"ritual": 4}}, {"supply_at_least": {"reagents": 2}}]),
            sadhana_tier(1, [{"skill_at_least": {"ritual": 2}}, {"supply_at_least": {"herbs": 2}}]),
            sadhana_tier(0, []),
        ]}],
    },
    "mantra_recitation": {
        "message": "{performer} sits in quiet recitation.",
        "effects": [
            {"op": "count", "name": "mantra_count", "by": {"from": "caster.skill.yoga", "min": 1},
             "site": True},
            {"op": "calm", "amount": 20},
            {"op": "grant", "what": "trait", "id": "mantra_worn",
             "if": [{"count_at_least": {"mantra_count": 250}}]},
            {"op": "grant", "what": "trait", "id": "steady_practice",
             "if": [{"count_at_least": {"mantra_count": 40}}]},
        ],
    },
    "spiritual_cleansing": {
        "message": "{performer} performs a purification rite.",
        "effects": [{"op": "cure", "kind": "spirit", "skill": "ritual"}],
    },
    "herb_preparation": {
        "message": "{performer} prepares the herbs carefully. Next rest heals +15% more HP.",
        "effects": [{"op": "grant", "what": "flag", "name": "herb_prep_bonus", "value": True}],
    },
    "field_surgery": {
        "message": "{performer} performs field surgery.",
        "effects": [{"op": "first_of", "of": [
            {"if": [{"has_unlock": "camp:surgery_all"}],
             "effects": [{"op": "cure", "kind": "wounds", "skill": "medicine", "all": True}]},
            {"effects": [{"op": "cure", "kind": "wounds", "skill": "medicine"}]},
        ]}],
    },
    "brew_potions": {
        "message": "{performer} brews at camp.",
        "effects": [item_pool(["health_potion", "greater_health_potion", "mana_potion"],
                              {"from": "caster.skill.alchemy", "per": 3, "add": 1, "cap": 3})],
    },
    "brew_combat": {
        "message": "{performer} brews combat supplies.",
        "effects": [item_pool(["fire_bomb", "poison_bomb", "acid_bomb"],
                              {"from": "caster.skill.alchemy", "per": 6, "add": 1, "cap": 2})],
    },
    "deep_repair": {
        "message": "All equipped items restored to full durability.",
        # Smithing makes it cheaper, never free (CombatStats repair_efficiency_pct).
        "cost_cut": {"from": "caster.derived.repair_efficiency_pct", "cap": 75},
        "effects": [{"op": "repair", "to": "party"}],
    },
    "weapon_work": {
        "message": "Weapons honed. Party gains +4 accuracy next combat.",
        "effects": [boon("Map_Boon_Accuracy", 4)],
    },
    "night_music": {
        "message": "{performer} plays long into the night. Old tensions dissolve in the sound.",
        "effects": [
            {"op": "calm", "amount": 50, "to": "party", "site": True},
            {"op": "camp_event", "chance": 20},
        ],
    },
    "campfire_story": {
        "message": "{performer} tells stories around the fire. Tension fades from the party.",
        "effects": [{"op": "calm", "amount": 30, "to": "party", "site": True}],
    },
    "encouraging_words": {
        "message": "The party rallies. +2 Initiative and Finesse next combat.",
        "effects": [boon("Map_Boon_Initiative", 2), boon("Map_Boon_Finesse", 2)],
    },
    "study": {
        "message": "{performer} reflects on recent events.",
        "effects": [{"op": "grant", "what": "xp", "own": True,
                     "amount": {"from": "caster.skill.learning", "pct": 500, "add": 10}}],
    },
    "forage": {
        "message": "{performer} forages.",
        "effects": [{"op": "forage", "skill": "logistics", "per": 3}],
    },
    "scout": {
        "message": "Scout secures the perimeter. No disturbance this rest. Nearby area revealed.",
        "effects": [{"op": "reveal", "what": "terrain", "radius": 4, "shape": "diamond"}],
    },
    "guile_work": {
        "message": "False trails set, signs obscured. The camp is harder to find. Next rest: "
                   "−20% disturbance. Next combat: −25% ambush chance.",
        "effects": [{"op": "grant", "what": "flag", "name": "guile_work_done", "value": True}],
    },
    "sharpen": {
        "message": "{performer} sharpens their weapons. +4 accuracy next combat.",
        "effects": [boon("Map_Boon_Accuracy", 4)],
    },
    "spar": {
        "message": "{performer} spars in the firelight.",
        "effects": [{"op": "grant", "what": "xp", "own": True, "amount": 8}],
    },
    "drill": {
        "message": "The party runs drills until the fire burns low. +3 Initiative next combat.",
        "effects": [boon("Map_Boon_Initiative", 3)],
    },
    # rope, torch, bandage and arrowhead are not items (they never were: the
    # old activity spent scrap and made nothing), so the activity is a stub
    # until they exist. TODO.md.
    "craft_item": {
        "stub": True,
        "notes": "rope, torch, bandage, arrowhead are not items yet; a stub until they exist",
        "message": "{performer} works the scrap into useful kit.",
        "effects": [item_pool(["rope", "torch", "bandage", "arrowhead"],
                              {"from": "caster.skill.smithing", "per": 5, "add": 1, "cap": 2})],
    },
    "scout_ahead": {
        "message": "{performer} reads the land.",
        "effects": [{"op": "reveal", "what": "terrain", "shape": "diamond",
                     "radius": {"from": "caster.skill.logistics", "per": 3, "add": 8}}],
    },
    "guided_practice": {
        "message": "{performer} gives a lesson.",
        "effects": [{"op": "teach_spell", "needed": True}],
    },
    "reinforce": {
        "message": "{performer} works a piece of equipment over.",
        "effects": [{"op": "improve_item", "pct": 10, "needed": True,
                     "slots": ["weapon_main", "armor", "weapon_off", "helmet", "shield",
                               "gauntlets", "greaves", "boots", "robe"]}],
    },
    "inspiring_sermon": {
        "message": "{performer} speaks, and the party stands a little straighter.",
        # Twice between rests (the rest sets sermon_stacks back to 0).
        "requires": [{"none_of": [{"flag_at_least": {"sermon_stacks": 2}}]}],
        "effects": [
            {"op": "grant", "what": "flag", "name": "sermon_stacks", "add": 1},
            boon("Map_Boon_Damage", 5),
            {"op": "grant", "what": "flag", "name": "sermon_skill_bonus", "add": 10},
        ],
    },
    "brew_coatings": {
        "message": "{performer} works the herbs down to a residue.",
        "effects": [{"op": "first_of", "of": [
            {"if": [{"skill_at_least": {"alchemy": 7}}], "effects": [item_pool(COATINGS_MASTER, YIELD)]},
            {"effects": [item_pool(COATINGS, YIELD)]},
        ]}],
    },
    "craft_charm": {
        "message": "{performer} binds reagents and mantra into a charm.",
        "effects": [{"op": "grant", "what": "charm", "schools": CHARM_SCHOOLS, "skill": "ritual",
                     "min": 3, "middling_at": 10, "needed": True}],
    },
    "set_snares": {
        "message": "{performer}'s snares catch well overnight.",
        "effects": [
            {"op": "grant", "what": "supply", "kind": "food",
             "amount": {"from": "caster.skill.smithing", "or_from": ["caster.skill.thievery"],
                        "add": 3, "cap": 10}},
            {"op": "grant", "what": "supply", "kind": "herbs", "amount": {"min": 1, "max": 2},
             "chance": 25},
            {"op": "camp_event", "chance": 15},
        ],
    },
}


def old_table() -> list:
    src = CAMP.read_text()
    start = src.index("const ACTIVITIES: Array = [") + len("const ACTIVITIES: Array = ")
    end = src.index("\n]\n", start) + 2
    lit = re.sub(r"#[^\n]*", "", src[start:end])
    lit = re.sub(r",(\s*[\]}])", r"\1", lit)
    return json.loads(lit)


def main() -> None:
    rows = old_table()
    missing = [r["id"] for r in rows if r["id"] not in EFFECTS]
    if missing:
        sys.exit(f"no effects for: {missing}")
    for row in rows:
        row.update(EFFECTS[row["id"]])
    print(f"{len(rows)} activities")
    if "--write" in sys.argv:
        OUT.write_text(json.dumps({
            "_comment": "The camp menu (CampSystem). Each activity: who can do it (skill_req, "
                        "skill_req_any, skill_req_any_weapon, unlock_req, min_tier), what it "
                        "costs, `requires` (conditions checked before any cost), and `effects` "
                        "run by EffectResolver.resolve_world with the performer as caster. "
                        "tools/migrate_camp_activities.py made it from the old table.",
            "activities": rows}, indent="\t", ensure_ascii=False) + "\n")
        print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
