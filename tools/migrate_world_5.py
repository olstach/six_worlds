#!/usr/bin/env python3
"""Stage 5 Task 5: map buffs, camp boons and the traits' world numbers are
effects (docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md).

- A map buff ({stat, amount, combats_remaining} in GameState.active_map_buffs,
  applied by hand to derived stats) becomes a status on each party member:
  Map_Boon_<Name>, scope world, duration kind `combats`, its amount the
  entry's value (status op `value`), independent stacking (two boons of one
  kind both count). CharacterSystem.BOON_STATUS maps a buff's stat to it.
- A trait's food_multiplier / rest_recovery_multiplier becomes a modify of
  world.food_use / world.rest_recovery in its `effects`.
- A status's grants_travel_speed_pct / grants_concealment becomes a hold of
  world.travel_speed_pct / the flag conceals_party.

Re-runnable. Dry run by default; --write applies.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATUSES = ROOT / "resources/data/statuses.json"
TRAITS = ROOT / "resources/data/traits.json"

# buff stat -> (status suffix, value path, extra modify fields)
BOONS = {
    "strength": ("Strength", "attribute.strength", {}),
    "constitution": ("Constitution", "attribute.constitution", {}),
    "finesse": ("Finesse", "attribute.finesse", {}),
    "focus": ("Focus", "attribute.focus", {}),
    "awareness": ("Awareness", "attribute.awareness", {}),
    "charm": ("Charm", "attribute.charm", {}),
    "luck": ("Luck", "attribute.luck", {}),
    "spellpower": ("Spellpower", "stat.spellpower", {}),
    "initiative": ("Initiative", "stat.initiative", {}),
    "armor": ("Armor", "stat.armor", {}),
    "dodge": ("Dodge", "stat.dodge", {}),
    "accuracy": ("Accuracy", "stat.accuracy", {}),
    "damage": ("Damage", "stat.damage", {}),
    "fire_resistance": ("Fire_Resistance", "resist.fire", {}),
    "xp_gain_pct": ("Xp_Gain", "stat.xp_gain_pct", {}),
    "loot_chance_pct": ("Loot_Chance", "stat.loot_chance_pct", {}),
    # +N fire spellpower was written to a derived key nothing read; built as
    # N x 5 % spellpower for fire spells (a +3 shrine is +15%).
    "spellpower_fire": ("Fire_Spellpower", "stat.spellpower_pct", {"applies_to": {"school": "fire"}}),
}


def boon_status(stat):
    suffix, value, extra = BOONS[stat]
    amount = {"from": "status.value", "default": 2}
    if stat == "spellpower_fire":
        amount = {"from": "status.value", "default": 2, "pct": 500}
    mod = {"op": "modify", "value": value, "mode": "fortify", "amount": amount}
    mod.update(extra)
    return {"name": "Map_Boon_" + suffix, "icon": "\U0001F33F", "polarity": "positive",
            "categories": ["blessing"], "scope": "world",
            "duration": {"kind": "combats", "base": 1}, "stacking": {"mode": "independent"},
            "while_active": [mod]}


def main(write):
    statuses = json.loads(STATUSES.read_text(encoding="utf-8"))
    by_name = {s["name"]: i for i, s in enumerate(statuses["statuses"])}
    for stat in BOONS:
        st = boon_status(stat)
        if st["name"] in by_name:
            statuses["statuses"][by_name[st["name"]]] = st
        else:
            statuses["statuses"].append(st)
            by_name[st["name"]] = len(statuses["statuses"]) - 1
    for st in statuses["statuses"]:
        if "grants_travel_speed_pct" in st:
            wa = st.setdefault("while_active", [])
            wa.append({"op": "modify", "value": "world.travel_speed_pct", "mode": "fortify",
                       "amount": st.pop("grants_travel_speed_pct")})
            print(f"status {st['name']}: travel speed is a world.travel_speed_pct hold")
        if st.pop("grants_concealment", False):
            fl = st.setdefault("flags", [])
            if "conceals_party" not in fl:
                fl.append("conceals_party")
            print(f"status {st['name']}: conceals_party")
    traits = json.loads(TRAITS.read_text(encoding="utf-8"))
    for tid, t in traits.items():
        if not isinstance(t, dict):
            continue
        for old, value in (("food_multiplier", "world.food_use"), ("rest_recovery_multiplier", "world.rest_recovery")):
            if old in t:
                t.setdefault("effects", []).append(
                    {"op": "modify", "value": value, "mode": "multiply", "amount": t.pop(old)})
                print(f"trait {tid}: {old} -> {value}")
    if not write:
        print("(dry run; --write applies)")
        return
    STATUSES.write_text(json.dumps(statuses, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8")
    TRAITS.write_text(json.dumps(traits, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main("--write" in sys.argv)
