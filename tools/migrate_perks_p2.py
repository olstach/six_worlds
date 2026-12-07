"""Perk normalization P2's data migrator (docs/superpowers/plans/
2026-12-06-perk-normalization-p2.md): an active perk's `combat_data` becomes
its `technique` (cost, target, area, save, effects, uses, action,
requires_weapon, statuses). Re-runnable: each group writes the techniques it
owns from the table below, whatever was there, and drops their combat_data.
Dry run by default; --write applies.

    python3 tools/migrate_perks_p2.py [--write]
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PERKS = ROOT / "resources/data/perks.json"


# ── Shapes ──────────────────────────────────────────────────────────────────
def mod(value, amount, mode="fortify"):
    return {"op": "modify", "value": value, "mode": mode, "amount": amount}


def held(*mods, turns=1, polarity="positive", flags=None, cats=None, extra=None):
    """An inline status (a technique's `statuses` entry): holds for `turns`."""
    st = {"polarity": polarity, "categories": cats or ["physical"], "scope": "combat",
          "duration": {"kind": "turns", "base": turns}}
    if mods:
        st["while_active"] = list(mods)
    if flags:
        st["flags"] = list(flags)
    if extra:
        st.update(extra)
    return st


def put(name, turns, to="target", **kw):
    e = {"op": "status", "action": "apply", "status": name, "duration": turns, "to": to}
    e.update(kw)
    return e


SELF = {"type": "single", "eligible": "self"}
PARTY = {"type": "party"}


def enemy(rng):
    return {"type": "single", "eligible": "enemy", "range": rng}


def ally(rng):
    return {"type": "single", "eligible": "ally", "range": rng}


def aoe(eligible):
    """Everyone `eligible` in the technique's area (an area round the user
    needs no aim)."""
    return {"type": "aoe", "eligible": eligible}


def ring(r):
    """An area round the user."""
    return {"shape": "circle", "size": r, "origin": "caster"}


ENEMY = {"target_side": "enemy"}
ALLY = {"target_side": "ally"}


def strike(**kw):
    """The user's weapon blow at the recipient: a hit roll and the weapon's
    damage, no procs (the old deals_damage)."""
    e = {"op": "strike"}
    e.update(kw)
    return e


LANDED = {"blow_landed": True}


def mine(pid, key):
    return f"technique:{pid}.{key}"


# perk -> its technique (without cost / uses / action / requires_weapon,
# which usage() derives from the perk's old combat_data).
G3 = {
    "stand_in_the_gap": {"target": SELF, "effects": [put("Guarding_The_Gap", 1, "caster")]},
    "counterstrike": {"target": SELF, "effects": [put("Counterstance", 1, "caster")]},
    "cloud_step": {"target": SELF, "effects": [put("Levitating", 1, "caster")]},
    "disrupting_palm": {"target": enemy(1),
        "statuses": {"debuff": held(mod("stat.armor", 15, "drain"), turns=2, polarity="negative")},
        "effects": [strike(), put(mine("disrupting_palm", "debuff"), 2, **{"if": [LANDED]})]},
    "heavenly_counterflow": {"target": SELF, "effects": [put("Heavenly_Counterflow", 1, "caster")]},
    "breath_easy": {"target": PARTY,
        "statuses": {"buff": held(mod("stat.armor", 90))},
        "effects": [put(mine("breath_easy", "buff"), 1), put("Mental_Immunity", 1)]},
    "compelling_proposal": {"target": enemy(6), "effects": [put("Dominated", 1)]},
    "intimidating_stance": {"target": aoe("enemy"), "area": ring(2), "save": {"stat": "focus", "dc_stat": "charm"},
        "effects": [put("Stunned", 1, on_save="fail", **{"if": [ENEMY]})]},
    "crowd_influence": {"target": aoe("all"), "area": ring(99), "save": {"stat": "focus", "dc_stat": "charm"},
        "statuses": {"rally": held(mod("stat.initiative", 3), mod("stat.armor", 10), turns=3),
                     "rout": held(mod("stat.initiative", 3, "drain"), mod("stat.armor", 10, "drain"),
                                  turns=3, polarity="negative")},
        "effects": [put(mine("crowd_influence", "rally"), 3, **{"if": [ALLY]}),
                    put(mine("crowd_influence", "rout"), 3, on_save="fail", **{"if": [ENEMY]})]},
    "pacify_the_confused": {"target": enemy(6), "effects": [put("Pacified", 3)]},
    "aimed_shot": {"target": SELF, "statuses": {"buff": held(mod("stat.accuracy", 25), mod("stat.damage", 20))},
        "effects": [put(mine("aimed_shot", "buff"), 1, "caster")]},
    "pinning_shot": {"target": enemy(8), "effects": [strike(), put("Immobilized", 1, **{"if": [LANDED]})]},
    "kill_zone": {"target": SELF, "effects": [put("Kill_Zone", 1, "caster")]},
    "no_safe_angle": {"target": SELF, "statuses": {"buff": held(mod("stat.crit_chance", 100))},
        "effects": [put(mine("no_safe_angle", "buff"), 1, "caster")]},
    "sharpened_aim": {"target": SELF,
        "statuses": {"buff": held(mod("stat.accuracy", 15), mod("stat.crit_chance", 10), turns=2)},
        "effects": [put(mine("sharpened_aim", "buff"), 2, "caster")]},
    "perfect_volley": {"target": PARTY,
        "statuses": {"buff": held(mod("stat.accuracy", 15), mod("stat.crit_chance", 10), turns=2)},
        "effects": [put(mine("perfect_volley", "buff"), 2)]},
    "grand_working": {"target": SELF,
        "statuses": {"overcast": held(mod("stat.spellpower_pct", 100), cats=["magical"],
                                      extra={"duration": {"kind": "casts", "base": 1}})},
        "effects": [put(mine("grand_working", "overcast"), 1, "caster")]},
    "crossdisciplinary_insight": {"target": ally(4),
        "statuses": {"buff": held(mod("stat.accuracy", 10), mod("stat.spellpower", 4), turns=3)},
        "effects": [put(mine("crossdisciplinary_insight", "buff"), 3)]},
    "that_was_supposed_to_miss": {"target": enemy(6), "effects": [put("Force_Miss", 2)]},
    "taunt": {"target": SELF, "statuses": {"taunt": held(turns=2, flags=["taunting"])},
        "effects": [put(mine("taunt", "taunt"), 2, "caster")]},
    "look_at_me": {"target": SELF, "statuses": {"taunt": held(turns=2, flags=["taunting"])},
        "effects": [put(mine("look_at_me", "taunt"), 2, "caster")]},
    "body_blow": {"target": enemy(1), "effects": [strike(), put("Knocked_Down", 1, **{"if": [LANDED]})]},
    "too_fast_to_react": {"target": SELF,
        "statuses": {"unresisted": held(flags=["spells_unresisted"], cats=["magical"],
                                        extra={"duration": {"kind": "casts", "base": 1}})},
        "effects": [put(mine("too_fast_to_react", "unresisted"), 1, "caster")]},
    "push_the_words": {"target": SELF,
        "statuses": {"overcast": held(mod("stat.spellpower_pct", 100), mod("stat.mana_cost_pct", 50),
                                      cats=["magical"], extra={"duration": {"kind": "casts", "base": 1}})},
        "effects": [put(mine("push_the_words", "overcast"), 1, "caster")]},
    "burn_the_breath": {"target": SELF,
        "statuses": {"overcast": held(mod("stat.spellpower_pct", 100), mod("stat.cast_burn_pct", 25),
                                      cats=["magical"], extra={"duration": {"kind": "casts", "base": 1}})},
        "effects": [put(mine("burn_the_breath", "overcast"), 1, "caster")]},
    "one_perfect_sentence": {"target": SELF,
        "statuses": {"overcast": held(mod("stat.spellpower_pct", 200), mod("stat.mana_cost_pct", 100),
                                      cats=["magical"], extra={"duration": {"kind": "casts", "base": 1}})},
        "effects": [put(mine("one_perfect_sentence", "overcast"), 1, "caster")]},
    "fullbody_strike": {"target": SELF, "statuses": {"buff": held(mod("stat.damage", 20))},
        "effects": [put(mine("fullbody_strike", "buff"), 1, "caster")]},
    "second_wind": {"target": SELF, "statuses": {"buff": held(mod("stat.armor", 10), turns=2)},
        "effects": [mod("resource.stamina", {"pct_of": "target.max_stamina", "value": 30, "round": "down"}, "restore")
                    | {"to": "caster"}, put(mine("second_wind", "buff"), 2, "caster")]},
    "break_through": {"target": SELF, "effects": [put("Levitating", 1, "caster")]},
    "call_the_shot": {"target": enemy(6), "effects": [{"op": "mark"}]},
    "bark_orders": {"target": ally(6),
        "statuses": {"buff": held(mod("stat.movement", 1), mod("stat.accuracy", 10), turns=2)},
        "effects": [put(mine("bark_orders", "buff"), 2)]},
    "rally_the_banner": {"target": aoe("ally"), "area": ring(3),
        "statuses": {"buff": held(mod("stat.initiative", 3), turns=2)},
        "effects": [{"op": "status", "action": "remove", "if": [ALLY], "select": {"names": [
                        "Stunned", "Feared", "Confused", "Charmed", "Dominated", "Demoralized"]}},
                    {"op": "status", "action": "remove", "if": [ALLY], "select": {"tag": "any_mental"}},
                    put(mine("rally_the_banner", "buff"), 2, **{"if": [ALLY]})]},
    "this_is_the_moment": {"target": aoe("ally"), "area": ring(6),
        "effects": [{"op": "action", "amount": 1, "beyond_max": True, "to": "allies_in_area", "nearest": 4,
                     "if": [{"target_is_self": False}]}]},
    "cutting_remark": {"target": enemy(6),
        "statuses": {"debuff": held(mod("stat.accuracy", 10, "drain"), turns=2, polarity="negative")},
        "effects": [put(mine("cutting_remark", "debuff"), 2), put("Demoralized", 2)]},
    "the_laughter_turns": {"target": aoe("enemy"), "area": ring(6), "save": {"stat": "focus", "dc_stat": "charm"},
        "effects": [put("Confused", 2, on_save="fail", **{"if": [ENEMY, {"target_has_flag": "counts_as_demoralized"}]})]},
    "set_for_charge": {"target": SELF, "effects": [put("Set_For_Charge", 1, "caster")]},
    "none_shall_pass": {"target": SELF, "effects": [put("None_Shall_Pass", 1, "caster")]},
    "pinning_thrust": {"target": enemy(2), "effects": [strike(), put("Immobilized", 2, **{"if": [LANDED]})]},
    "absolute_presence": {"target": aoe("ally"), "area": ring(99),
        "effects": [{"op": "status", "action": "share", "select": {"tag": "any_positive"}, "max_duration": 2,
                     "from": "caster",
                     "to": "allies_in_area", "if": [{"target_is_self": False}]}]},
    "unraveling": {"target": enemy(5),
        "effects": [{"op": "status", "action": "remove", "select": {"tag": "any_positive"}},
                    put("Cursed", 2, **{"if": [{"removed_any": True}]})]},
    "masterwork": {"target": ally(4),
        "effects": [{"op": "status", "action": "amplify", "select": {"tag": "any_positive"}, "factor": 2}]},
    "tumble": {"target": SELF, "effects": [put("Levitating", 1, "caster")]},
    "spring_step": {"target": SELF, "statuses": {"buff": held(mod("stat.movement", 2))},
        "effects": [put(mine("spring_step", "buff"), 1, "caster")]},
    "dance_of_the_river": {"target": SELF, "statuses": {"buff": held(mod("stat.dodge", 30), mod("stat.movement", 3))},
        "effects": [put(mine("dance_of_the_river", "buff"), 1, "caster")]},
    "field_medic": {"target": ally(1),
        "effects": [{"op": "heal", "amount": {"from": "caster.attribute.awareness", "pct": 25, "round": "down", "min": 1}}]},
    "booster_shot": {"target": ally(4), "statuses": {"buff": held(mod("stat.roll_bonus", 5), turns=3)},
        "effects": [put(mine("booster_shot", "buff"), 3)]},
    "quick_escape": {"target": SELF, "statuses": {"buff": held(mod("stat.movement", 3))},
        "effects": [put(mine("quick_escape", "buff"), 1, "caster")]},
    "shield_bash": {"target": enemy(1),
        "statuses": {"debuff": held(mod("stat.accuracy", 10, "drain"), turns=2, polarity="negative")},
        "effects": [strike(), put(mine("shield_bash", "debuff"), 2, **{"if": [LANDED]}),
                    {"op": "move", "mode": "push", "tiles": 1, "if": [LANDED]}]},
    "stalwart_guardian": {"target": ally(1),
        "statuses": {"guarded": held(turns=1, flags=["guarded"])},
        "effects": [put(mine("stalwart_guardian", "guarded"), 1, value=50), put("Guarding", 1, "caster")]},
    "shield_wall": {"target": SELF, "effects": [put("Shield_Wall", 1, "caster")]},
    "brace_for_impact": {"target": SELF, "statuses": {"buff": held(mod("stat.armor", 30))},
        "effects": [put(mine("brace_for_impact", "buff"), 1, "caster")]},
    "petrify": {"target": enemy(6), "effects": [put("Petrified", 3)]},
    "roots_of_the_world": {"target": PARTY, "statuses": {"buff": held(mod("stat.armor", 25), turns=3)},
        "effects": [put(mine("roots_of_the_world", "buff"), 3), put("Resolute", 3)]},
    "summoners_command": {"target": aoe("ally"), "area": ring(8),
        "effects": [{"op": "action", "amount": 1, "beyond_max": True, "to": "allies_in_area", "nearest": 1,
                     "if": [{"target_is_self": False}, {"target_is": "summon"}]}]},
    "field_repair": {"target": {"type": "single", "eligible": "ally_or_self", "range": 2},
        "statuses": {"buff": held(mod("stat.armor", {"pct_of": "target.sheet.armor", "value": 25,
                                                     "round": "down", "min": 2}), turns=3)},
        "effects": [put(mine("field_repair", "buff"), 3)]},
    "the_river_has_no_shape": {"target": SELF,
        "effects": [put("Levitating", 3, "caster"), put("Resolute", 3, "caster")]},
    "the_performance_of_a_lifetime": {"target": aoe("all"), "area": ring(99), "save": {"stat": "focus", "dc_stat": "charm"},
        "statuses": {"rally": held(mod("stat.damage", 25), turns=2),
                     "rout": held(mod("stat.accuracy", 25, "drain"), turns=2, polarity="negative")},
        "effects": [put(mine("the_performance_of_a_lifetime", "rally"), 2, **{"if": [ALLY]}),
                    put(mine("the_performance_of_a_lifetime", "rout"), 2, on_save="fail", **{"if": [ENEMY]})]},
    "terms_of_engagement": {"target": aoe("enemy"), "area": ring(10), "save": {"stat": "charm", "dc_stat": "charm"},
        "effects": [put("Pacified", 3, on_save="fail", **{"if": [ENEMY]})]},
    "fools_courage": {"target": PARTY,
        "effects": [mod("resource.stamina", {"pct_of": "target.max_stamina", "value": 15, "round": "down", "min": 1}, "restore"),
                    mod("pressure.air", 8), mod("pressure.space", 5)]},
}



def aimed(eligible, rng):
    """An area aimed at a tile within `rng`."""
    return {"type": "aoe", "eligible": eligible, "range": rng}


KILLED = {"blow_killed": True}

G4 = {
    "measured_strike": {"target": enemy(1),
        "statuses": {"guard": held(mod("stat.armor", 15))},
        "effects": [strike(accuracy=20), put(mine("measured_strike", "guard"), 1, "caster", **{"if": [LANDED]})]},
    "final_cut": {"target": enemy(1),
        "effects": [strike(armor_ignore_pct=50, resist_ignore_pct=50),
                    mod("resource.stamina", 4, "restore") | {"to": "caster", "if": [KILLED]}]},
    "sundering_blow": {"target": enemy(1),
        "statuses": {"sundered": held(mod("stat.armor", 30, "drain"), turns=3, polarity="negative")},
        "effects": [strike(), put(mine("sundering_blow", "sundered"), 3, **{"if": [LANDED]})]},
    "overhead_chop": {"target": enemy(1),
        "statuses": {"open": held(mod("stat.dodge", 15, "drain"), polarity="negative")},
        "effects": [strike(power_pct=130, armor_ignore_pct=15),
                    put(mine("overhead_chop", "open"), 1, "caster", **{"if": [LANDED]})]},
    "one_inch": {"target": enemy(1), "effects": [strike(power_pct=300, armor_ignore_pct=100, hit="sure")]},
    "overwhelming_blow": {"target": enemy(1),
        "effects": [strike(push={"tiles": 1, "blocked_damage_bonus_pct": 25})]},
    "mountain_falls": {"target": enemy(1), "effects": [strike(power_pct=200)]},
    "one_breath_one_kill": {"target": enemy(80), "effects": [strike(armor_ignore_pct=100, hit="sure")]},
    "holy_smite": {"target": enemy(1), "effects": [strike(power_pct=130)]},
    "lunge": {"target": enemy(3),
        "effects": [{"op": "move", "mode": "dash", "tiles": 2}, strike(power_pct=125)]},
    "whirling_advance": {"target": enemy(5),
        "effects": [{"op": "move", "mode": "dash", "tiles": 4}, strike()]},
    "volley": {"target": aimed("enemy", 6), "area": {"shape": "circle", "size": 1, "origin": "target"},
        "effects": [strike(power_pct=60, hit="always")]},
    "red_harvest": {"target": aimed("enemy", 1),
        "area": {"shape": "arc", "size": 1, "width": 3, "origin": "caster"},
        "effects": [strike(hit="always")]},
    "sweeping_strike": {"target": aimed("enemy", 2),
        "area": {"shape": "arc", "size": 2, "width": 3, "origin": "caster"},
        "effects": [strike(power_pct=75, hit="always")]},
    "impaling_strike": {"target": aimed("enemy", 2),
        "area": {"shape": "line", "size": 2, "width": 1, "origin": "caster", "falloff": [100, 60]},
        "effects": [strike(hit="always")]},
    "ground_slam": {"target": aimed("enemy", 1), "area": {"shape": "circle", "size": 1, "origin": "target"},
        "effects": [strike(power_pct=60, hit="always")]},
    "the_mountain_answers": {"target": aimed("enemy", 2), "area": {"shape": "circle", "size": 2, "origin": "target"},
        "effects": [strike(hit="always")]},
    "drowning_pressure": {"target": aimed("enemy", 5), "area": {"shape": "circle", "size": 3, "origin": "target"},
        "save": {"stat": "focus", "dc_stat": "focus"},
        "effects": [{"op": "damage", "type": "crushing",
                     "amount": {"from": "caster.stat.spellpower", "pct": 75, "round": "down"}},
                    put("Silenced", 2, on_save="fail")]},
    "brawlers_grapple": {"target": enemy(1),
        "effects": [strike(power_pct=0), put("Grappled", 99, **{"if": [LANDED]})]},
    "arcane_archer": {"target": SELF, "requires": ["wielding_ranged"], "effects": [{"op": "imbue"}]},
}


# The skills whose actives need their weapon in hand (CombatManager.
# get_required_weapon_types): the old use_active_skill checked it for all.
WEAPON_SKILLS = {"swords", "axes", "maces", "spears", "daggers", "ranged", "unarmed", "martial_arts"}


def usage(perk, cd):
    """cost / uses / action / requires_weapon from the old combat_data."""
    t = {}
    cost = {}
    if int(cd.get("stamina_cost", 0)) > 0:
        cost["stamina"] = int(cd["stamina_cost"])
    if int(cd.get("mana_cost", 0)) > 0:
        cost["mana"] = int(cd["mana_cost"])
    if cost:
        t["cost"] = cost
    uses = {}
    if cd.get("once_per_combat"):
        uses["once_per_combat"] = True
    elif cd.get("once_per_turn"):
        uses["once_per_turn"] = True
    elif int(cd.get("cooldown", 0)) > 0:
        uses["cooldown"] = int(cd["cooldown"])
    if uses:
        t["uses"] = uses
    if cd.get("free_action"):
        t["action"] = "free"
    elif cd.get("effect") == "stance" and cd.get("ends_turn", True):
        t["action"] = "ends_turn"
    if str(perk.get("skill", "")) in WEAPON_SKILLS:
        t["requires_weapon"] = True
    return t


def _perk(perks, pid):
    for section in ("skill_perks", "cross_perks"):
        if pid in perks[section]:
            return perks[section][pid]
    raise KeyError(pid)


def convert(perks, table, label):
    for pid, body in table.items():
        p = _perk(perks, pid)
        cd = p.get("combat_data") or p.get("_p2_combat_data") or {}
        t = usage(p, cd)
        t.update(json.loads(json.dumps(body)))
        p["technique"] = t
        p.pop("combat_data", None)
    print(f"{label}: {len(table)} techniques")


def ground(rng, **kw):
    """Any tile in reach (a technique that changes the ground)."""
    t = {"type": "aoe", "range": rng}
    t.update(kw)
    return t


def empty_tile(rng):
    """A free tile in reach (somewhere to stand or to set something)."""
    return {"type": "ground", "range": rng}


def circle(r):
    return {"shape": "circle", "size": r, "origin": "target"}


SPELLPOWER = "caster.stat.spellpower"

G5 = {
    "step_between_moments": {"target": empty_tile(3),
        "statuses": {"after": held(mod("stat.crit_chance", 20), mod("stat.dodge", 15))},
        "effects": [{"op": "move", "mode": "teleport", "tiles": 3, "to": "caster"},
                    put(mine("step_between_moments", "after"), 1, "caster")]},
    "everyone_is_somewhere_else_now": {"target": aoe("enemy"),
        "area": {"shape": "field_of_view", "origin": "caster"},
        "effects": [{"op": "move", "mode": "scatter", "tiles": 4}]},
    "inscribed_circle": {"target": SELF,
        "effects": [{"op": "zone", "zone": "inscribed_circle", "duration": 5,
                     "aoe": {"shape": "circle", "size": 0, "origin": "caster"}}]},
    "smoke_and_mirrors": {"target": SELF,
        "effects": [{"op": "summon", "as": "False_Image", "count": {"min": 1, "max": 3}, "duration": 3}]},
    "fog_of_war": {"target": ground(5), "area": circle(2),
        "effects": [{"op": "zone", "zone": "fog_of_war", "duration": 3},
                    {"op": "terrain", "place": "smoke", "turns": 3}]},
    "black_ice": {"target": ground(5), "area": circle(2),
        "effects": [{"op": "zone", "zone": "black_ice", "duration": 3},
                    {"op": "terrain", "place": "ice", "turns": 3}]},
    "gravity_well": {"target": ground(4), "area": circle(2),
        "effects": [{"op": "zone", "zone": "gravity_well", "duration": 3}]},
    "universal_solvent": {"target": ground(3, aim_holds="obstacle"),
        "effects": [{"op": "terrain", "topple": True}]},
    "raise_wall": {"target": ground(4),
        "effects": [{"op": "terrain", "obstacle": "pillar", "turns": 4,
                     "hp": {"from": SPELLPOWER, "pct": 150, "min": 10},
                     "aoe": {"shape": "wall", "size": 3, "origin": "target"}}]},
    "crumbling_avalanche": {"target": ground(6, eligible="enemy", aim_holds="own_obstacle"),
        "area": circle(2), "save": {"stat": "constitution", "dc": 13},
        "effects": [{"op": "terrain", "topple": True},
                    {"op": "damage", "amount": {"from": SPELLPOWER, "pct": 50, "min": 1}, "type": "crushing"},
                    put("Knocked_Down", 1, on_save="fail")]},
    "prepared_ground": {"target": ground(6),
        "effects": [{"op": "terrain", "obstacle": "barricade", "turns": 6, "hp": 20},
                    {"op": "zone", "zone": "caltrops", "duration": 6, "aoe": circle(1)},
                    {"op": "terrain", "place": "blessed", "turns": 6, "value": 5, "aoe": circle(1)}]},
    "strategic_withdrawal": {"target": SELF,
        "effects": [{"op": "move", "mode": "withdraw", "to": "caster"}]},
    "improvised_barricade": {"target": empty_tile(1),
        "effects": [{"op": "terrain", "obstacle": "barricade", "turns": 3, "hp": 20}]},
    "trap_maker": {"target": empty_tile(1),
        "effects": [{"op": "zone", "zone": "snare_trap", "duration": 6,
                     "aoe": {"shape": "circle", "size": 0, "origin": "target"}}]},
    "the_door_stands_open": {"target": ground(8),
        "effects": [{"op": "zone", "zone": "open_door", "gate": True, "duration": 3}]},
}


# Task 6: the odd ones.
G6 = {
    "observe_carefully": {"target": enemy(8), "effects": [{"op": "examine"}]},
    "diagnosis": {"target": {"type": "single", "eligible": "all", "range": 6},
        "effects": [{"op": "examine"}]},
    "attune_charm": {"target": SELF, "effects": [{"op": "choose", "default": 0, "of": [
        {"label": "power", "effects": [{"op": "attune", "adds": [mod("stat.spellpower_pct", 20)]}]},
        {"label": "duration", "effects": [{"op": "attune", "adds": [mod("stat.status_turns", 1)]}]},
        {"label": "aim", "effects": [{"op": "attune", "adds": [mod("stat.spellpower_pct", 10)]}]}]}]},  # Olaf 2026-12-07: spells never roll to hit
    "improvised_masterpiece": {"target": aoe("all"), "area": ring(3),
        "save": {"stat": "focus", "dc_stat": "strength"},
        "statuses": {
            "inspire": held(mod("stat.accuracy", 10), mod("stat.dodge", 10), mod("stat.damage", 10), turns=2),
            "demoralize": held(mod("stat.accuracy", 10, "drain"), mod("stat.dodge", 10, "drain"),
                               mod("stat.damage", 10, "drain"), turns=2, polarity="negative", cats=["mental"]),
            "distract": held(mod("stat.accuracy", 15, "drain"), turns=2, polarity="negative", cats=["mental"])},
        "effects": [{"op": "choose", "default": 0, "of": [
            {"label": "Inspire", "effects": [put(mine("improvised_masterpiece", "inspire"), 2, **{"if": [ALLY]})]},
            {"label": "Demoralize", "effects": [put(mine("improvised_masterpiece", "demoralize"), 2,
                                                    on_save="fail", **{"if": [ENEMY]})]},
            {"label": "Distract", "effects": [put(mine("improvised_masterpiece", "distract"), 2,
                                                  on_save="fail", **{"if": [ENEMY]})]}]}]},
    "magnetism": {"target": enemy(4), "save": {"stat": "charm", "dc": 13, "rolls": 2},
        "effects": [{"op": "recruit", "on_save": "fail"}, put("Pacified", 3, on_save="mixed")]},
    "miraculous_recovery": {"target": {"type": "single", "eligible": "corpse", "range": 2},
        "effects": [{"op": "resurrect", "tier": "revive", "hp_pct": 30, "cleanse": True}]},
    "the_invisible_hand": {"target": enemy(1), "effects": [{"op": "steal_item"}]},
}


def chod_technique(cost_pct):
    """A Kangling's Chöd offering: `cost_pct` of max mana (at least 1), what
    mana lacks from HP; half of it, rounded up, as spellpower for the fight."""
    paid = {"pct_of": "target.max_mana", "value": cost_pct, "round": "down", "min": 1}
    return {"target": SELF, "effects": [
        {"op": "modify", "value": "resource.mana", "mode": "drain", "amount": paid, "overflow_to": "hp"},
        {"op": "status", "action": "apply", "status": "Chod_Offering", "duration": 999, "value": dict(paid)}]}


def phurba_technique(mana, base, dc):
    """A Phurba thrown: any range, base + 2 per Sorcery, Focus save or Subjugated."""
    return {"cost": {"mana": mana}, "target": enemy(80), "save": {"stat": "focus", "dc": dc},
            "effects": [{"op": "damage", "amount": {"from": "caster.skill.sorcery", "pct": 200, "add": base},
                         "type": "physical"},
                        put("Subjugated", 3, on_save="fail")]}


def items_group():
    """The item actions (Kangling, Phurba) become the item's `technique`."""
    path = ROOT / "resources/data/items.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    n = 0
    for iid, it in data["items"].items():
        if not isinstance(it, dict):
            continue
        if it.get("special_mechanic") == "chod_offering":
            it["technique"] = chod_technique(round(float(it.pop("chod_cost_pct", 0.25)) * 100, 2))
            it.pop("special_mechanic")
            n += 1
        elif it.get("active_ability") == "throw_phurba":
            it["technique"] = phurba_technique(int(it.pop("throw_mana_cost", 15)),
                                               int(it.pop("throw_base_damage", 8)), int(it.pop("throw_save_dc", 16)))
            it.pop("active_ability")
            n += 1
    print(f"item actions: {n} items")
    return path, data


def group3(perks):
    convert(perks, G3, "buffs and debuffs")


def group4(perks):
    convert(perks, G4, "attacks")


def group5(perks):
    convert(perks, G5, "ground and movement")


def group6(perks):
    convert(perks, G6, "the odd ones")


GROUPS = [group3, group4, group5, group6]


def _indent(path):
    head = path.read_text(encoding="utf-8")[:200]
    return "\t" if "\n\t" in head else 2


def main(write):
    perks = json.loads(PERKS.read_text(encoding="utf-8"))
    # A re-run must still know each perk's old usage: keep the original
    # combat_data beside the technique (tools/fixtures, not the game).
    old = ROOT / "tools/fixtures/p2_combat_data.json"
    saved = json.loads(old.read_text(encoding="utf-8")) if old.exists() else {}
    for section in ("skill_perks", "cross_perks"):
        for pid, p in perks[section].items():
            if "combat_data" in p:
                saved[pid] = p["combat_data"]
            elif pid in saved:
                p["_p2_combat_data"] = saved[pid]
    for group in GROUPS:
        group(perks)
    for section in ("skill_perks", "cross_perks"):
        for p in perks[section].values():
            p.pop("_p2_combat_data", None)
    item_path, items = items_group()
    if write:
        item_path.write_text(json.dumps(items, indent=_indent(item_path), ensure_ascii=False) + "\n", encoding="utf-8")
        old.write_text(json.dumps(saved, indent="\t", sort_keys=True) + "\n", encoding="utf-8")
        PERKS.write_text(json.dumps(perks, indent=_indent(PERKS), ensure_ascii=False) + "\n", encoding="utf-8")
    else:
        print("(dry run; --write applies)")


if __name__ == "__main__":
    main("--write" in sys.argv)
