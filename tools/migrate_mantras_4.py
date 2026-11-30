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
TEMPLATES = ROOT / "resources/data/summon_templates.json"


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
A = "allies_in_area"
DEITY_ALLIES = "allies"


def pct_dmg(pct):
    """pct% of the recipient's sheet damage, for a read-time aura (+30% damage)."""
    return {"pct_of": "target.damage", "value": pct}


def flagged(name, icon, polarity, flags, duration=2, holds=None, triggers=None, cats=None):
    """A small status an aura keeps up each round (refresh), or a mantra gives."""
    st = {"name": name, "icon": icon, "polarity": polarity,
          "categories": cats or ["magical"], "scope": "combat",
          "duration": {"kind": "turns", "base": duration}, "stacking": {"mode": "refresh"}}
    if flags:
        st["flags"] = flags
    if holds:
        st["while_active"] = holds
    if triggers:
        st["triggers"] = triggers
    return st


# Small boons and banes a chant hands out one at a time. They stack and last
# until the chanter's chant ends (category `mantra`: CombatManager
# _release_mantra_gifts), as the Wishfulfilling Jewel and the Binding Word say.
BOONS = {"dodge": "Dodge", "armor": "Armor", "initiative": "Initiative",
         "crit_chance": "Crit", "spellpower": "Spellpower"}
BANES = {"dodge": "Dodge", "armor": "Armor", "initiative": "Initiative",
         "accuracy": "Accuracy", "damage": "Damage"}
EXTRA_STATUSES = [
    {"name": "Jewel_Boon_" + word, "icon": "\U0001F48E", "polarity": "positive",
     "categories": ["magical", "mantra"], "scope": "combat", "duration": {"kind": "permanent"},
     "stacking": {"mode": "stack"}, "while_active": [mod("stat." + stat, 5)]}
    for stat, word in BOONS.items()] + [
    {"name": "Binding_Bane_" + word, "icon": "\U0001F4DC", "polarity": "negative",
     "categories": ["magical", "mantra"], "scope": "combat", "duration": {"kind": "permanent"},
     "stacking": {"mode": "stack"}, "while_active": [mod("stat." + stat, 5, mode="drain")]}
    for stat, word in BANES.items()] + [
    # The Golden Wheel's judgement of those who strike: -5 attack and damage a
    # stack, up to 5, while they keep attacking.
    {"name": "Wheel_Judged", "icon": "☸", "polarity": "negative", "categories": ["magical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "stacking": {"mode": "stack", "max": 5},
     "while_active": [mod("stat.accuracy", 5, mode="drain"), mod("stat.damage", 5, mode="drain")]},
    # Turning the Law: who strikes takes back 30% as white; the Wheel's allies
    # find them easier to hit (-20 dodge: what +20% attack against them does).
    flagged("Law_Turned", "☸", "negative", None, holds=[mod("stat.dodge", 20, mode="drain")],
            triggers=[{"on": "hit", "effects": [
                {"op": "damage", "amount": {"from": "event.damage", "pct": 30, "round": "down"},
                 "type": "white", "to": "caster"}]}]),
    flagged("Law_Unresisted", "☸", "positive", ["statuses_unresistable"], duration=1),
    # Immovable Light's pillar keeps the ground's harm away within 4.
    flagged("Pillar_Sheltered", "\U0001F54B", "positive",
            ["immune_to_ground_effects", "immune_to_terrain_hazards"]),
    # The Horse Lord's steppe fire: a melee blow sets its foe burning.
    flagged("Steppe_Fire", "\U0001F40E", "positive", None, triggers=[{"on": "hit", "effects": [
        {"op": "status", "action": "apply", "status": "Burning", "duration": 2, "to": "source",
         "if": [{"target_within": 1}]}]}]),
    # The Medicine Buddha: every heal on its allies is tripled for 2 turns.
    flagged("Boundless_Healing", "⚕", "positive", None,
            holds=[mod("stat.healing_taken", 3, mode="multiply")]),
    # Mirror of Still Water: whoever hurts the carrier takes half of it back.
    flagged("Still_Water", "\U0001F30A", "positive", None, triggers=[{"on": "damaged", "effects": [
        {"op": "damage", "amount": {"from": "event.damage", "pct": 50, "round": "down"},
         "type": "ice", "to": "source"}]}]),
    # The Gem That Grants All Prayers / Nothing Escapes the Word.
    flagged("Jewel_Sealed", "\U0001F48E", "positive", ["buffs_undispellable"]),
    flagged("Word_Bound", "\U0001F4DC", "negative", ["debuffs_uncleansable", "buffs_suppressed"]),
    # He Who Bears the Weight of All Worlds.
    flagged("Earth_Held", "⛰", "positive",
            ["hp_cannot_drop_below_1", "immune:Pushed", "immune:Prone", "immune:Knocked_Down"]),
    # The Mountain That Does Not Bend: a crystal ward whose pool (its value,
    # 50% of the chanter's spellpower) soaks damage; +20 to everything while
    # it holds (hp_shield ends the status when the pool is spent).
    {"name": "Crystal_Barrier", "icon": "\U0001F48E", "polarity": "positive",
     "categories": ["magical", "shield", "mantra"], "scope": "combat", "duration": {"kind": "permanent"},
     "stacking": {"mode": "refresh"}, "flags": ["hp_shield"],
     "while_active": [mod("stat." + st, 20) for st in ("dodge", "armor", "accuracy", "damage", "initiative")]},
]

# Auras that belong to a creature a chant calls (summon_templates.json `auras`).
EXTRA_AURAS = {
    # A Four Guardian Kings spirit guards the ally nearest it.
    "guardian_spirit_ward": aura("Spirit Ward", 99, "nearest_ally", [mod("stat.armor", 3)], scales=False),
    # A Jeweled Mountain crystal: +5 to everything for allies beside it.
    "crystal_resonance": aura("Crystal Resonance", 1, "allies",
                              [mod("stat." + st, 5) for st in ("dodge", "armor", "accuracy", "damage", "initiative")],
                              scales=False),
}
KINGS = {"north": ("Guardian King of the North", "ice"), "south": ("Guardian King of the South", "fire"),
         "east": ("Guardian King of the East", "lightning"), "west": ("Guardian King of the West", "space")}
for side, (title, element) in KINGS.items():
    EXTRA_AURAS["guardian_king_" + side] = aura(title, 3, "allies",
                                               [mod("stat.armor", 10), mod("resist." + element, 10)],
                                               scales=False, self_included=True)

# Summon templates the chants call: the four Kings (each its element) and the
# Jeweled Mountain's crystal; the spirit guardian gains its ward.
TEMPLATE_AURAS = {"spirit_guardian": ["guardian_spirit_ward"]}
NEW_TEMPLATES = {
    "crystal_formation": {"display_name": "Crystal Formation", "base_hp": 30, "base_mana": 0,
                          "base_stamina": 0, "actions": 0, "base_damage": 0, "damage_type": "crushing",
                          "base_initiative": 1, "base_movement": 0, "base_dodge": 0, "base_armor": 10,
                          "base_crit": 0, "base_accuracy": 0, "resistances": {"crushing": -25},
                          "tags": ["earth", "construct", "crystal"], "auras": ["crystal_resonance"]},
}
for side, (title, element) in KINGS.items():
    NEW_TEMPLATES["guardian_king_" + side] = {
        "display_name": title, "base_hp": 80, "base_mana": 0, "base_stamina": 50, "actions": 2,
        "base_damage": 15, "damage_type": "crushing", "base_initiative": 8, "base_movement": 2,
        "base_dodge": 5, "base_armor": 18, "base_crit": 5, "base_accuracy": 80,
        "resistances": {"crushing": 25, "physical": 15, element: 25},
        "tags": ["earth", "construct", "guardian"], "auras": ["guardian_king_" + side]}

# Statuses whose kind is a mind's (resist.mental, immune:mental reach them).
# One list for every use: resist.mental, immune:mental and the mental_negative
# cleanse (StatusOps) all read the category.
MENTAL = ["Feared", "Charmed", "Confused", "Dominated", "Pacified", "Berserk", "Demoralized",
          "Forgetful", "Chaotic", "Gloomy", "Lured"]

# perk id -> definition:
#   self        the chanter's holds, per stack;  flags  its rule flags
#   aura        {id: aura}: the chant's field (most scale with the stacks)
#   tick        [trigger]: what happens at each of the chanter's turn starts
#   deity_self / deity_aura / deity_flags   the lasting Deity Yoga form
#   burst       [trigger]: what happens the moment Deity Yoga comes on
#   deity_tick  [trigger]: what the Deity form does every turn, the first
#               included (as `applied` and `turn_start` triggers)
#   deity_triggers  [trigger]: the Deity form's other triggers, as written
MANTRAS = {
    # ---- SPACE ----
    "lady_of_the_turquoise_mirror_mantra": {
        "name": "Mantra_Turquoise_Mirror",
        "self": [mod("stat.dodge", 5), mod("resist.magic", 5)],
        "deity_triggers": [{"on": ev, "chance": 60, "effects": [{"op": "reflect"}]}
                           for ev in ("incoming_attack", "incoming_spell")],
        "deity_aura": {"mantra_turquoise_mirror_deity": aura(
            "Hall of Reflections", 3, "allies", [mod("stat.dodge", 25)], scales=False)},
    },
    "diamond_nail_mantra": {
        "name": "Mantra_Diamond_Nail",
        "aura": {"mantra_diamond_nail": aura("Diamond Nail", 3, "enemies",
                                             [mod("stat.movement", 1, mode="drain"),
                                              mod("stat.dodge", 5, mode="drain"),
                                              mod("stat.teleport_block", 10)])},
        "burst": [burst([status("Rooted", 2, to=E)], radius=4)],
        "deity_tick": [tick([dmg(sp(50), "space")], radius=4)],
    },
    # ---- WHITE ----
    "lotus_refuge_mantra": {
        "name": "Mantra_Lotus_Refuge",
        "aura": {"mantra_lotus_refuge": aura("Lotus Refuge", 3, "allies",
                                             [{"op": "heal", "amount": max_hp(3)},
                                              mod("resist.Feared", 10), mod("resist.Demoralized", 10)],
                                             self_included=True)},
        "burst": [burst(both({"op": "heal", "amount": max_hp(20)}) + both(status("Fortified", 2)),
                        radius=3)],
        "deity_aura": {"mantra_lotus_refuge_deity": aura(
            "Field of Refuge", 3, "allies",
            [mod("resist.Feared", 100), mod("resist.Demoralized", 100),
             mod("stat.damage_redirect_pct", 30), mod("stat.healing_taken", 1.25, mode="multiply")],
            scales=False)},
    },
    "golden_wheel_mantra": {
        "name": "Mantra_Golden_Wheel",
        "tick": [tick([dict(status("Wheel_Judged", 2, to=E), **{"if": [{"target_attacked_recently": True}]})],
                      radius=99, los=True)],
        "burst": [burst(both(status("Inspired", 3)) + [status("Weakened", 3, to=E)], radius=99),
                  burst(both(status("Law_Unresisted", 1)), radius=99)],
        "deity_aura": {"mantra_golden_wheel_deity": aura(
            "Turning the Law", 99, "enemies", [status("Law_Turned", 2)], scales=False, los=True)},
    },
    "immovable_light_mantra": {
        "name": "Mantra_Immovable_Light",
        "self": [mod("stat.armor", 5), mod("resist.all", 5)],
        "flags": ["immune:Pushed"],
        "deity_flags": ["hp_cannot_drop_below_1"],
        "deity_aura": {"mantra_immovable_light_deity": aura(
                           "Pillar of the World", 3, "allies", [mod("resist.all", 30)], scales=False),
                       "mantra_immovable_light_shelter": aura(
                           "Pillar's Shelter", 4, "allies", [status("Pillar_Sheltered", 2)],
                           scales=False, self_included=True)},
    },
    # ---- BLACK ----
    "mantra_of_the_great_black_one": {
        "name": "Mantra_Great_Black_One",
        "aura": {"mantra_great_black_one": aura("Great Black One", 3, "enemies",
                                                [mod("stat.armor", 5, mode="drain"),
                                                 mod("resist.all", 5, mode="drain")])},
        "tick": [tick([dict(drain("stamina", 3), to=E), dict(drain("mana", 3), to=E)], radius=3)],
        "deity_aura": {"mantra_great_black_one_deity": aura(
            "Abyssal Gaze", 99, "enemies",
            [mod("stat.accuracy", 20, mode="drain"), mod("stat.armor", 20, mode="drain"),
             mod("stat.initiative", 5, mode="drain")], scales=False, los=True)},
        "deity_tick": [tick([dict(drain("stamina", 8), to=E), dict(drain("mana", 8), to=E)],
                            radius=99, los=True)],
    },
    "mantra_of_the_blood_drinkers": {
        "name": "Mantra_Blood_Drinkers",
        # What the chant draws from every enemy in sight comes back, half of
        # it, to the chanter and the allies within 2.
        "tick": [tick([dmg(sp(5), "black"),
                       {"op": "heal", "amount": {"from": "trigger.damage_dealt", "pct": 50, "round": "down"},
                        "to": "caster"},
                       {"op": "heal", "amount": {"from": "trigger.damage_dealt", "pct": 50, "round": "down"},
                        "to": A, "if": [{"target_within": 2}]}],
                      radius=99, los=True)],
        "burst": [burst([dmg(sp(25), "black")], radius=99, los=True),
                  burst(both({"op": "heal", "amount": sp(12.5)}), radius=99)],
        "deity_aura": {"mantra_blood_drinkers_deity": aura(
            "Wrathful Dance", 99, "enemies", [mod("stat.armor", 20, mode="drain")], scales=False, los=True)},
        "deity_triggers": [{"on": "enemy_damaged", "radius": 99, "line_of_sight": True,
                            "effects": both({"op": "heal", "amount": {"from": "event.damage", "pct": 50,
                                                                       "round": "down"}})}],
    },
    "mantra_of_the_lord_of_death": {
        "name": "Mantra_Lord_of_Death",
        "tick": [tick([dmg(sp(3), "black")], radius=4)],
        "aura": {"mantra_lord_of_death": aura(
            "Lord of Death", 4, "own_summons",
            [{"op": "heal", "amount": max_hp(10), "if": [{"target_is": "black"}]}], scales=False)},
        "burst": [burst([dmg(sp(20), "black"), status("Feared", 3, to=E)], radius=4)],
        "deity_flags": ["commands_the_dead"],
        "deity_aura": {"mantra_lord_of_death_deity": aura(
            "Nowhere to Run", 99, "own_summons", [mod("stat.damage", pct_dmg(30))], scales=False)},
    },
    # ---- YOGA ----
    "mantra_of_the_white_saviouress": {
        "name": "Mantra_White_Saviouress",
        "tick": [tick(both({"op": "heal", "amount": max_hp(1)}) + both(restore("mana", 1))
                      + both(restore("stamina", 1)), radius=3)],
        "burst": [burst(both(status("Resolute", 3)), radius=3)],
        "deity_aura": {"mantra_white_saviouress_deity": aura(
            "Tranquil Flow", 99, "allies", [mod("resist.mental", 100), mod("resist.debuffs", 50)],
            scales=False, self_included=True)},
    },
    "mantra_of_the_lotus_pinnacle": {
        "name": "Mantra_Lotus_Pinnacle",
        "aura": {"mantra_lotus_pinnacle": aura("Lotus Pinnacle", 3, "allies",
                                               [mod("resist.all", 3)], self_included=True)},
        "deity_tick": [tick([saved(status("Pacified", 2, to=E), "focus", 15),
                             saved(status("Weakened", 2, to=E), "focus", 15, on="pass")],
                            radius=99, los=True)],
    },
    # ---- AIR ----
    "mantra_of_the_green_saviouress": {
        "name": "Mantra_Green_Saviouress",
        "aura": {"mantra_green_saviouress": aura("Green Saviouress", 3, "allies",
                                                 [mod("stat.roll_bonus", 1)], self_included=True)},
        "deity_self": [mod("stat.roll_bonus", 10)],
        "deity_flags": ["no_critical_fail"],
    },
    "mantra_of_the_roaring_one": {
        "name": "Mantra_Roaring_One",
        "aura": {"mantra_roaring_one": aura("Roaring One", 3, "allies",
                                            [mod("stat.movement", 1), mod("stat.crit_chance", 3)],
                                            self_included=True)},
        "deity_aura": {"mantra_roaring_one_deity": aura(
            "Lord of Hosts", 3, "allies", [mod("stat.movement", 5), mod("stat.crit_chance", 15)],
            scales=False, self_included=True)},
        "deity_tick": [burst([{"op": "summon", "as": "rudra", "count": 2, "max_owned": 6,
                               "acts_now": True, "to": "caster"}])],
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
        "deity_self": [mod("stat.spellpower_pct", 50), mod("skills.magic", 5, mode="raise_to")],
    },
    # ---- FIRE ----
    "mantra_of_the_lotus_blaze": {
        "name": "Mantra_Lotus_Blaze",
        "tick": [tick([saved(status("Burning", 2, to=E), "constitution", 10, per_stack=2)],
                      radius=99, los=True)],
        # Every burning foe explodes: 10% of its max HP per Burning stack, on
        # it and on its own side within 1.
        "deity_tick": [burst([{"op": "damage", "amount": 0, "type": "fire", "to": E,
                               "scale": {"per": "status_stack:Burning", "amount": max_hp(10)},
                               "if": [{"target_has_status": "Burning"}], "splash": 1}],
                             radius=99)],
    },
    "mantra_of_the_red_lotus_lady": {
        "name": "Mantra_Red_Lotus_Lady",
        # One save: in Deity Yoga a critical failure is Dominated, any other
        # failure Charmed (the Dominated are not charmed as well).
        "tick": [tick([dict(saved(status("Dominated", 2, to=E), "focus", 10, per_stack=2, on="crit_fail"),
                            **{"if": [{"caster_has_status": "Mantra_Red_Lotus_Lady_Deity"}]}),
                       dict(saved(status("Charmed", 2, to=E), "focus", 10, per_stack=2),
                            **{"if": [{"target_lacks": "Dominated"}]})], radius=3)],
        "burst": [burst([saved(status("Charmed", 3, to=E), "focus", 15)], radius=99)],
        "deity_triggers": [{"on": ev, "effects": [{"op": "negate", "save": {"stat": "focus", "dc": 15}}]}
                           for ev in ("incoming_attack", "incoming_spell")],
    },
    "mantra_of_the_horse_lord": {
        "name": "Mantra_Horse_Lord",
        "aura": {"mantra_horse_lord": aura("Horse Lord", 3, "allies",
                                           [mod("stat.initiative", 2), mod("stat.movement", 1)],
                                           self_included=True)},
        "deity_aura": {"mantra_horse_lord_deity": aura(
            "The Neigh that Shakes the Steppe", 3, "allies",
            [mod("stat.initiative", 10), mod("stat.movement", 5), mod("stat.accuracy", 20),
             mod("stat.damage", pct_dmg(20)), status("Steppe_Fire", 2)],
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
        # The side's average share of HP lost, as that share of each enemy's
        # max HP; then every ally's debuffs go over to the enemies.
        "burst": [burst([dmg({"pct_of": "target.max_hp", "value": {"from": "allies.hp_lost_pct"},
                              "round": "down"}, "fire", to=E),
                         status("Weakened", 3, to=E)], radius=99),
                  burst([{"op": "status", "action": "transfer", "select": {"tag": "all_negative"},
                          "from": "all_allies", "onto": "all_enemies", "to": "caster"}])],
    },
    # ---- WATER ----
    "mantra_of_the_medicine_buddha": {
        "name": "Mantra_Medicine_Buddha",
        "tick": [tick([{"op": "heal", "amount": sp(5), "to": "weakest_ally"}], radius=3)],
        "aura": {"mantra_medicine_buddha": aura("Medicine Buddha", 3, "allies",
                                                [mod("resist.poison", 5), mod("resist.disease", 5)],
                                                self_included=True)},
        "burst": [burst(both({"op": "heal", "amount": max_hp(50)})
                        + both({"op": "status", "action": "remove", "select": {"tag": "all_negative"}})
                        + both(status("Boundless_Healing", 2)),
                        radius=3)],
    },
    "mantra_of_the_unshakeable_one": {
        "name": "Mantra_Unshakeable_One",
        "tick": [tick([dmg(sp(3), "ice")], radius=3)],
        "aura": {"mantra_unshakeable_one": aura("Unshakeable One", 3, "allies",
                                                [mod("resist.all", 3)], self_included=True),
                 "mantra_unshakeable_one_cold": aura("Unshakeable Cold", 3, "enemies",
                                                     [mod("stat.movement", 1, mode="drain")])},
        "burst": [burst([dmg(sp(30), "ice"), status("Frozen", 1, to=E)], radius=99, los=True),
                  burst(both(status("Fortified", 3)), radius=3)],
        "deity_aura": {"mantra_unshakeable_one_deity": aura(
            "Mirror of Still Water", 3, "allies", [status("Still_Water", 2)],
            scales=False, self_included=True)},
    },
    # ---- ENCHANTMENT ----
    "mantra_of_the_wishfulfilling_jewel": {
        "name": "Mantra_Wishfulfilling_Jewel",
        "tick": [tick([{"op": "pick_one", "to": to,
                        "of": [status("Jewel_Boon_" + w, 999) for w in BOONS.values()]}
                       for to in ("caster", A)], radius=3)],
        "deity_aura": {"mantra_wishfulfilling_jewel_deity": aura(
            "The Gem That Grants All Prayers", 3, "allies",
            [mod("stat.dodge", 25), mod("stat.armor", 25), mod("stat.initiative", 10),
             mod("stat.crit_chance", 10), mod("stat.accuracy", 25), status("Jewel_Sealed", 2)],
            scales=False, self_included=True)},
    },
    "mantra_of_the_binding_word": {
        "name": "Mantra_Binding_Word",
        "tick": [tick([{"op": "pick_one", "to": E,
                        "of": [status("Binding_Bane_" + w, 999) for w in BANES.values()]}],
                      radius=99, los=True)],
        "burst": [burst([status("Weakened", 3, to=E), status("Slowed", 3, to=E), status("Dazed", 3, to=E)],
                        radius=99, los=True)],
        "deity_aura": {"mantra_binding_word_deity": aura(
            "Nothing Escapes the Word", 99, "enemies",
            [mod("stat.dodge", 25, mode="drain"), mod("stat.armor", 25, mode="drain"),
             mod("stat.initiative", 10, mode="drain"), mod("stat.crit_chance", 10, mode="drain"),
             mod("stat.accuracy", 25, mode="drain"), status("Word_Bound", 2)],
            scales=False, los=True)},
    },
    # ---- EARTH ----
    "mantra_of_the_earth_store_bodhisattva": {
        "name": "Mantra_Earth_Store_Bodhisattva",
        "aura": {"mantra_earth_store_bodhisattva": aura("Earth Store", 3, "allies",
                                                        [mod("stat.armor", 3), mod("resist.physical", 3)],
                                                        self_included=True),
                 "mantra_earth_store_ground": aura("Blessed Ground", 3, "allies",
                                                   [{"op": "heal", "amount": max_hp(2)}],
                                                   scales=False, self_included=True)},
        "tick": [tick([status("Weakened", 2, to=E)], radius=3)],
        "deity_aura": {"mantra_earth_store_bodhisattva_deity": aura(
            "He Who Bears the Weight of All Worlds", 3, "allies",
            [mod("stat.armor", 40), status("Earth_Held", 2)], scales=False, self_included=True)},
        "burst": [burst(both({"op": "heal", "amount": max_hp(20)}), radius=3)],
        "deity_tick": [burst([dict(dmg(sp(20), "crushing"), **{"if": [{"target_lacks": "Flying"}]})],
                             radius=99)],
    },
    "mantra_of_the_jeweled_mountain": {
        "name": "Mantra_Jeweled_Mountain",
        "tick": [tick([{"op": "summon", "as": "crystal_formation", "max_owned": 5, "to": "caster"}])],
        "deity_aura": {"mantra_jeweled_mountain_deity": aura(
            "The Mountain That Does Not Bend", 3, "allies", [mod("stat.armor", 30)],
            scales=False, self_included=True)},
        "burst": [burst([dmg(sp(25), "crushing")], radius=4),
                  burst(both(dict(status("Crystal_Barrier", 999), value=sp(50))), radius=4)],
    },
    # ---- SUMMONING ----
    "mantra_of_the_four_guardian_kings": {
        "name": "Mantra_Four_Guardian_Kings",
        "tick": [tick([{"op": "summon", "as": "spirit_guardian", "max_owned": 4, "to": "caster"}])],
        "burst": [burst([{"op": "summon", "as": "guardian_king_" + side, "count": 1, "to": "caster"}
                         for side in KINGS])],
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
    dtrig = [dict(t, on="applied") for t in m.get("burst", [])]
    for t in m.get("deity_tick", []):
        dtrig.append(dict(t, on="applied"))
        dtrig.append(dict(t, on="turn_start"))
    dtrig += m.get("deity_triggers", [])
    if dtrig:
        deity["triggers"] = dtrig
    st = {"name": name, "icon": "\U0001F549", "polarity": "positive", "categories": ["mantra"],
          "scope": "combat", "duration": {"kind": "permanent"},
          "stacking": {"mode": "stack", "max": 5, "grow": {"on": "turn_start", "by": 1}}}
    if m.get("self"):
        st["while_active"] = m["self"]
    if m.get("flags"):
        st["flags"] = m["flags"]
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
    for st in statuses["statuses"]:
        if st["name"] in MENTAL and "mental" not in st.get("categories", []):
            st["categories"] = st.get("categories", []) + ["mental"]
    templates = json.loads(TEMPLATES.read_text(encoding="utf-8"))
    for tid, auras_of in TEMPLATE_AURAS.items():
        templates["templates"][tid]["auras"] = auras_of
    templates["templates"].update(NEW_TEMPLATES)
    auras["auras"].update(EXTRA_AURAS)
    # A mantra's auras are all written below; any other "mantra_" aura is
    # left over from an earlier shape of the table.
    made = set()
    for perk_id, m in MANTRAS.items():
        made.update(m.get("aura", {}))
        made.update(m.get("deity_aura", {}))
    for stale in [k for k in auras["auras"] if k.startswith("mantra_") and k not in made]:
        del auras["auras"][stale]
        print(f"removed stale aura {stale}")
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
        TEMPLATES.write_text(json.dumps(templates, indent=_indent(TEMPLATES), ensure_ascii=False) + "\n",
                             encoding="utf-8")
    else:
        print("(dry run; --write applies)")


def _indent(path):
    head = path.read_text(encoding="utf-8")[:200]
    return "\t" if "\n\t" in head else 2


if __name__ == "__main__":
    main("--write" in sys.argv)
