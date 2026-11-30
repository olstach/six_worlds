#!/usr/bin/env python3
"""Stage 4 Tasks 10-11: mantras become statuses
(docs/superpowers/plans/2026-11-30-effect-normalization-stage4.md).

A chanted mantra is a status on the chanter, `Mantra_<Name>`: one stack when
the chant begins, one more at each of its turn starts, up to 5. Its self part
is `while_active` (numbers per stack); its field is an aura that
`scales_with_stacks`; at 5 stacks a turn_start trigger (once a fight) fires
the Deity Yoga burst and puts on `Mantra_<Name>_Deity`, the lasting form.
Interrupting the chant ends both (category `mantra`).

MANTRAS below is the one table: per perk, the status, its self holds, its
auras, the Deity Yoga burst and the Deity status's auras or holds. The numbers
are what the old _apply_mantra_tick / _trigger_deity_yoga did. Re-runnable: a mantra
already written is replaced with the same thing. Dry run by default; --write.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATUSES = ROOT / "resources/data/statuses.json"
AURAS = ROOT / "resources/data/auras.json"
PERKS = ROOT / "resources/data/perks.json"


def mod(value, amount, mode="fortify", **kw):
    return {"op": "modify", "value": value, "mode": mode, "amount": amount, **kw}


def status(name, duration, to=None, **kw):
    e = {"op": "status", "action": "apply", "status": name, "duration": duration, **kw}
    if to:
        e["to"] = to
    return e


def sp(pct):
    """pct% of the chanter's spellpower, rounded up (as the old ceili did)."""
    return {"from": "caster.stat.spellpower", "pct": pct, "round": "up"}


def max_hp(pct):
    return {"pct_of": "target.max_hp", "value": pct, "round": "up"}


def both(e):
    """The same effect on the chanter and on its allies in the area."""
    return [dict(e, to="caster"), dict(e, to="allies_in_area")]


def burst(effects, radius=None, los=False):
    t = {"effects": effects}
    if radius:
        t["radius"] = radius
    if los:
        t["line_of_sight"] = True
    return t


def tick(effects, radius=None, los=False):
    """What the chant does at each of the chanter's turn starts (numbers per
    stack: the status's stack count multiplies them)."""
    return burst(effects, radius, los)


def aura(name, radius, affects, effects, scales=True, self_included=False, los=False):
    a = {"name": name, "radius": radius, "affects": affects, "while_inside": effects}
    if self_included:
        a["self_included"] = True
    if scales:
        a["scales_with_stacks"] = True
    if los:
        a["line_of_sight"] = True
    return a


def drain(resource, pct):
    return mod("resource." + resource, {"pct_of": "target.max_" + resource, "value": pct, "round": "up"},
               mode="drain")


def restore(resource, pct):
    return mod("resource." + resource, {"pct_of": "target.max_" + resource, "value": pct, "round": "up"},
               mode="restore")


def dmg(amount, kind, to="enemies_in_area"):
    return {"op": "damage", "amount": amount, "type": kind, "to": to}


def saved(effect, stat, dc, per_stack=0, on="fail"):
    sv = {"stat": stat, "dc": dc}
    if per_stack:
        sv["dc_per_stack"] = per_stack
    out = dict(effect, save=sv)
    if on != "fail":
        out["on_save"] = on
    return out


E = "enemies_in_area"
# Small one-turn boons the Wishfulfilling Jewel picks from, one per ally a turn.
BOONS = {"dodge": "Dodge", "armor": "Armor", "initiative": "Initiative",
         "crit_chance": "Crit", "spellpower": "Spellpower"}
EXTRA_STATUSES = [
    {"name": "Jewel_Boon_" + word, "icon": "\U0001F48E", "polarity": "positive",
     "categories": ["magical"], "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "stacking": {"mode": "refresh"}, "while_active": [mod("stat." + stat, 5)]}
    for stat, word in BOONS.items()]

# perk id -> definition:
#   self        the chanter's holds, per stack
#   aura        {id: aura}: the chant's field (most scale with the stacks)
#   tick        [trigger]: what happens at each of the chanter's turn starts
#   deity_self / deity_aura / deity_flags   the lasting Deity Yoga form
#   burst       [trigger]: what happens the moment Deity Yoga comes on
MANTRAS = {
    # ---- SPACE ----
    "lady_of_the_turquoise_mirror_mantra": {
        "name": "Mantra_Turquoise_Mirror",
        "self": [mod("stat.dodge", 5), mod("resist.magic", 5)],
        "burst": [burst([status("Reflect", 3, to="caster")])],
        "deity_aura": {"mantra_turquoise_mirror_deity": aura(
            "Hall of Reflections", 3, "allies", [mod("stat.dodge", 25)], scales=False)},
    },
    "diamond_nail_mantra": {
        "name": "Mantra_Diamond_Nail",
        "aura": {"mantra_diamond_nail": aura("Diamond Nail", 3, "enemies",
                                             [status("Slowed", 2)], scales=False)},
        "burst": [burst([dmg(sp(50), "space"), status("Rooted", 2, to=E)], radius=4)],
    },
    # ---- WHITE ----
    "lotus_refuge_mantra": {
        "name": "Mantra_Lotus_Refuge",
        "aura": {"mantra_lotus_refuge": aura("Lotus Refuge", 3, "allies",
                                             [{"op": "heal", "amount": max_hp(3)}], self_included=True)},
        "burst": [burst(both({"op": "heal", "amount": max_hp(20)}) + both(status("Fortified", 2)),
                        radius=3)],
    },
    "golden_wheel_mantra": {
        "name": "Mantra_Golden_Wheel",
        "aura": {"mantra_golden_wheel": aura("Golden Wheel", 99, "enemies", [status("Weakened", 2)],
                                             scales=False, los=True)},
        "burst": [burst(both(status("Inspired", 3)) + [status("Weakened", 3, to=E)], radius=99)],
    },
    "immovable_light_mantra": {
        "name": "Mantra_Immovable_Light",
        "self": [mod("stat.armor", 5)],
        "burst": [burst([status("Invincible", 3, to="caster"), status("Fortified", 3, to="allies_in_area")],
                        radius=3)],
    },
    # ---- BLACK ----
    "mantra_of_the_great_black_one": {
        "name": "Mantra_Great_Black_One",
        "tick": [tick([status("Weakened", 2, to=E), dict(drain("stamina", 3), to=E),
                       dict(drain("mana", 3), to=E)], radius=3)],
        "burst": [burst([status("Weakened", 3, to=E), status("Slowed", 3, to=E),
                         dict(drain("stamina", 8), to=E), dict(drain("mana", 8), to=E)],
                        radius=99, los=True)],
    },
    "mantra_of_the_blood_drinkers": {
        "name": "Mantra_Blood_Drinkers",
        "tick": [tick([dmg(sp(5), "black")], radius=99, los=True),
                 tick(both({"op": "heal", "amount": sp(2.5)}), radius=2)],
        "burst": [burst([dmg(sp(25), "black")], radius=99, los=True),
                  burst(both({"op": "heal", "amount": sp(12.5)}), radius=99)],
    },
    "mantra_of_the_lord_of_death": {
        "name": "Mantra_Lord_of_Death",
        "tick": [tick([dmg(sp(3), "black")], radius=4)],
        "aura": {"mantra_lord_of_death": aura(
            "Lord of Death", 4, "own_summons",
            [{"op": "heal", "amount": max_hp(10), "if": [{"target_is": "black"}]}], scales=False)},
        "burst": [burst([dmg(sp(20), "black"), status("Feared", 3, to=E)], radius=4)],
        "deity_flags": ["commands_the_dead"],
    },
    # ---- YOGA ----
    "mantra_of_the_white_saviouress": {
        "name": "Mantra_White_Saviouress",
        "tick": [tick(both({"op": "heal", "amount": max_hp(1)}) + both(restore("mana", 1))
                      + both(restore("stamina", 1)), radius=3)],
        "burst": [burst(both(status("Resolute", 3)), radius=3)],
    },
    "mantra_of_the_lotus_pinnacle": {
        "name": "Mantra_Lotus_Pinnacle",
        "aura": {"mantra_lotus_pinnacle": aura("Lotus Pinnacle", 3, "allies",
                                               [mod("resist.all", 3)], self_included=True)},
        "burst": [burst([saved(status("Pacified", 2, to=E), "focus", 15),
                         saved(status("Weakened", 2, to=E), "focus", 15, on="pass")],
                        radius=99, los=True)],
    },
    # ---- AIR ----
    "mantra_of_the_green_saviouress": {
        "name": "Mantra_Green_Saviouress",
        "aura": {"mantra_green_saviouress": aura("Green Saviouress", 3, "allies",
                                                 [mod("stat.accuracy", 5)], self_included=True)},
        "deity_self": [mod("stat.accuracy", 20)],
        "deity_aura": {"mantra_green_saviouress_deity": aura(
            "All-Accomplishing Wisdom", 3, "allies", [mod("stat.accuracy", 10)], scales=False)},
    },
    "mantra_of_the_roaring_one": {
        "name": "Mantra_Roaring_One",
        "aura": {"mantra_roaring_one": aura("Roaring One", 3, "allies",
                                            [mod("stat.movement", 1), mod("stat.crit_chance", 3)],
                                            self_included=True)},
        "deity_aura": {"mantra_roaring_one_deity": aura(
            "Lord of Hosts", 3, "allies", [mod("stat.movement", 5), mod("stat.crit_chance", 15)],
            scales=False, self_included=True)},
        "burst": [burst([{"op": "summon", "as": "rudra", "count": 2, "to": "caster"}])],
    },
    # ---- RITUAL ----
    "mantra_of_interdependent_arising": {
        "name": "Mantra_Interdependent_Arising",
        "tick": [tick(both(restore("mana", 2)), radius=3)],
        "deity_aura": {"mantra_interdependent_arising_deity": aura(
            "The Rainbow Web", 3, "allies",
            [mod("stat.spellpower_pct", 50), mod("stat.mana_cost_pct", 50, mode="drain")],
            scales=False, self_included=True)},
    },
    "mantra_of_multiplying": {
        "name": "Mantra_Multiplying",
        "self": [mod("stat.spellpower_pct", 5)],
        "deity_self": [mod("stat.spellpower_pct", 50)],
    },
    # ---- FIRE ----
    "mantra_of_the_lotus_blaze": {
        "name": "Mantra_Lotus_Blaze",
        "tick": [tick([saved(status("Burning", 2, to=E), "constitution", 10, per_stack=2)],
                      radius=99, los=True)],
        "burst": [burst([dict(dmg(max_hp(10), "fire"), **{"if": [{"target_has_status": "Burning"}]})],
                        radius=99)],
    },
    "mantra_of_the_red_lotus_lady": {
        "name": "Mantra_Red_Lotus_Lady",
        "tick": [tick([saved(status("Charmed", 2, to=E), "focus", 10, per_stack=2)], radius=3)],
        "burst": [burst([saved(status("Charmed", 3, to=E), "focus", 15)], radius=99)],
    },
    "mantra_of_the_horse_lord": {
        "name": "Mantra_Horse_Lord",
        "aura": {"mantra_horse_lord": aura("Horse Lord", 3, "allies",
                                           [mod("stat.initiative", 2), mod("stat.movement", 1)],
                                           self_included=True)},
        "deity_aura": {"mantra_horse_lord_deity": aura(
            "The Neigh that Shakes the Steppe", 3, "allies",
            [mod("stat.initiative", 10), mod("stat.movement", 5), mod("stat.accuracy", 20)],
            scales=False, self_included=True)},
        "burst": [burst([status("Weakened", 3, to=E)], radius=99)],
    },
    # ---- SORCERY ----
    "mantra_of_the_lionheaded_curse_devourer": {
        "name": "Mantra_Lionheaded_Curse_Devourer",
        "aura": {"mantra_lionheaded_curse_devourer": aura(
            "Curse Devourer", 3, "allies", [mod("resist.magic", 5), mod("resist.debuffs", 5)],
            self_included=True)},
        "deity_aura": {"mantra_lionheaded_curse_devourer_deity": aura(
            "She Would Drink the Blood of the World", 3, "allies", [mod("stat.armor", 20)],
            scales=False, self_included=True)},
        "burst": [burst(both({"op": "status", "action": "remove", "select": {"tag": "negative", "count": 1}}),
                        radius=3),
                  burst([status("Weakened", 3, to=E)], radius=99)],
    },
    # ---- WATER ----
    "mantra_of_the_medicine_buddha": {
        "name": "Mantra_Medicine_Buddha",
        "tick": [tick([{"op": "heal", "amount": sp(5), "to": "weakest_ally"}], radius=3)],
        "aura": {"mantra_medicine_buddha": aura("Medicine Buddha", 3, "allies",
                                                [mod("resist.poison", 5), mod("resist.disease", 5)],
                                                self_included=True)},
        "burst": [burst(both({"op": "heal", "amount": max_hp(50)})
                        + both({"op": "status", "action": "remove", "select": {"tag": "all_negative"}}),
                        radius=3)],
    },
    "mantra_of_the_unshakeable_one": {
        "name": "Mantra_Unshakeable_One",
        "tick": [tick([dmg(sp(3), "ice"), status("Slowed", 2, to=E)], radius=3)],
        "aura": {"mantra_unshakeable_one": aura("Unshakeable One", 3, "allies",
                                                [mod("resist.all", 3)], self_included=True)},
        "burst": [burst([dmg(sp(30), "ice"), status("Frozen", 2, to=E)], radius=99, los=True),
                  burst(both(status("Fortified", 3)), radius=3)],
    },
    # ---- ENCHANTMENT ----
    "mantra_of_the_wishfulfilling_jewel": {
        "name": "Mantra_Wishfulfilling_Jewel",
        "tick": [tick([{"op": "pick_one", "to": to,
                        "of": [status("Jewel_Boon_" + w, 1) for w in BOONS.values()]}
                       for to in ("caster", "allies_in_area")], radius=3)],
        "deity_aura": {"mantra_wishfulfilling_jewel_deity": aura(
            "The Gem That Grants All Prayers", 3, "allies",
            [mod("stat.dodge", 25), mod("stat.armor", 25), mod("stat.initiative", 10),
             mod("stat.crit_chance", 10), mod("stat.accuracy", 25)],
            scales=False, self_included=True)},
    },
    "mantra_of_the_binding_word": {
        "name": "Mantra_Binding_Word",
        "aura": {"mantra_binding_word": aura("Binding Word", 99, "enemies", [status("Weakened", 2)],
                                             scales=False, los=True)},
        "burst": [burst([status("Weakened", 3, to=E), status("Slowed", 3, to=E), status("Dazed", 3, to=E)],
                        radius=99, los=True)],
    },
    # ---- EARTH ----
    "mantra_of_the_earth_store_bodhisattva": {
        "name": "Mantra_Earth_Store_Bodhisattva",
        "aura": {"mantra_earth_store_bodhisattva": aura("Earth Store", 3, "allies",
                                                        [mod("stat.armor", 5)], self_included=True)},
        "tick": [tick([status("Weakened", 2, to=E)], radius=3)],
        "deity_aura": {"mantra_earth_store_bodhisattva_deity": aura(
            "He Who Bears the Weight of All Worlds", 3, "allies", [mod("stat.armor", 25)],
            scales=False, self_included=True)},
        "burst": [burst(both({"op": "heal", "amount": max_hp(20)}), radius=3)],
    },
    "mantra_of_the_jeweled_mountain": {
        "name": "Mantra_Jeweled_Mountain",
        "aura": {"mantra_jeweled_mountain": aura("Jeweled Mountain", 3, "allies",
                                                 [mod("stat.armor", 5)], self_included=True)},
        "tick": [tick([status("Weakened", 2, to=E)], radius=3)],
        "deity_aura": {"mantra_jeweled_mountain_deity": aura(
            "The Mountain That Does Not Bend", 3, "allies", [mod("stat.armor", 30)],
            scales=False, self_included=True)},
        "burst": [burst([dmg(sp(25), "crushing")], radius=4)],
    },
    # ---- SUMMONING ----
    "mantra_of_the_four_guardian_kings": {
        "name": "Mantra_Four_Guardian_Kings",
        "tick": [tick([{"op": "summon", "as": "spirit_guardian", "max_owned": 4, "to": "caster"}])],
        "deity_aura": {"mantra_four_guardian_kings_deity": aura(
            "The Four Walls of Heaven", 3, "allies", [mod("stat.armor", 25), mod("stat.accuracy", 25)],
            scales=False, self_included=True)},
        "burst": [burst([{"op": "summon", "as": "stone_guardian", "count": 4, "to": "caster"}])],
    },
    "mantra_of_the_jeweled_pagoda": {
        "name": "Mantra_Jeweled_Pagoda",
        "self": [mod("stat.spellpower", 5)],
        "aura": {"mantra_jeweled_pagoda": aura(
            "Jeweled Pagoda", 99, "own_summons",
            [mod("stat.damage", 3), mod("stat.armor", 3), mod("stat.dodge", 3)])},
        "deity_flags": ["empowers_next_summon"],
    },
}


def build(perk_id, m):
    """The statuses and auras one mantra needs: Mantra_<Name> and its Deity
    Yoga form Mantra_<Name>_Deity (applied at 5 stacks; its `applied`
    triggers are the burst, so the burst is not multiplied by the stacks)."""
    name = m["name"]
    auras = dict(m.get("aura", {}))
    auras.update(m.get("deity_aura", {}))
    deity = {"name": name + "_Deity", "icon": "☸", "polarity": "positive",
             "categories": ["mantra"], "scope": "combat",
             "duration": {"kind": "permanent"}, "stacking": {"mode": "refresh"}}
    if m.get("deity_self"):
        deity["while_active"] = m["deity_self"]
    if m.get("deity_aura"):
        ids = list(m["deity_aura"])
        deity["aura"] = ids[0] if len(ids) == 1 else ids
    if m.get("deity_flags"):
        deity["flags"] = m["deity_flags"]
    if m.get("burst"):
        deity["triggers"] = [dict(t, on="applied") for t in m["burst"]]
    st = {"name": name, "icon": "\U0001F549", "polarity": "positive", "categories": ["mantra"],
          "scope": "combat", "duration": {"kind": "permanent"},
          "stacking": {"mode": "stack", "max": 5, "grow": {"on": "turn_start", "by": 1}}}
    if m.get("self"):
        st["while_active"] = m["self"]
    if m.get("aura"):
        ids = list(m["aura"])
        st["aura"] = ids[0] if len(ids) == 1 else ids
    triggers = [dict(t, on="turn_start") for t in m.get("tick", [])]
    triggers.append({"on": "turn_start", "if": [{"stacks_at_least": 5}],
                     "limit": {"per": "combat", "count": 1},
                     "effects": [status(deity["name"], 999, to="caster")]})
    st["triggers"] = triggers
    return [st, deity], auras


def _perk(perks, perk_id):
    found = []

    def walk(o):
        if isinstance(o, dict):
            for k, v in o.items():
                if k == perk_id and isinstance(v, dict) and v.get("is_mantra"):
                    found.append(v)
                else:
                    walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
    walk(perks)
    if len(found) != 1:
        raise SystemExit(f"mantra perk {perk_id!r} found {len(found)} times")
    return found[0]


def main(write):
    statuses = json.loads(STATUSES.read_text(encoding="utf-8"))
    auras = json.loads(AURAS.read_text(encoding="utf-8"))
    perks = json.loads(PERKS.read_text(encoding="utf-8"))
    by_name = {s["name"]: i for i, s in enumerate(statuses["statuses"])}
    for extra in EXTRA_STATUSES:
        if extra["name"] in by_name:
            statuses["statuses"][by_name[extra["name"]]] = extra
        else:
            statuses["statuses"].append(extra)
            by_name[extra["name"]] = len(statuses["statuses"]) - 1
    for perk_id, m in MANTRAS.items():
        sts, new_auras = build(perk_id, m)
        for st in sts:
            if st["name"] in by_name:
                statuses["statuses"][by_name[st["name"]]] = st
            else:
                statuses["statuses"].append(st)
                by_name[st["name"]] = len(statuses["statuses"]) - 1
        auras["auras"].update(new_auras)
        _perk(perks, perk_id)["status"] = m["name"]
        print(f"{perk_id}: {', '.join(s['name'] for s in sts)}; auras {', '.join(new_auras) or '-'}")
    if write:
        STATUSES.write_text(json.dumps(statuses, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8")
        AURAS.write_text(json.dumps(auras, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        PERKS.write_text(json.dumps(perks, indent=_indent(PERKS), ensure_ascii=False) + "\n", encoding="utf-8")
    else:
        print("(dry run; --write applies)")


def _indent(path):
    head = path.read_text(encoding="utf-8")[:200]
    return "\t" if "\n\t" in head else 2


if __name__ == "__main__":
    main("--write" in sys.argv)
