"""Perk normalization P1's data migrator (docs/superpowers/plans/
2026-12-01-perk-normalization-p1.md). Re-runnable: each group writes the
shape it owns, whatever was there. Dry run by default; --write applies.

    python3 tools/migrate_perks_p1.py [--write]

Groups, one function each, added task by task:
  typed   Task 3: the old typed `effects` list, `non_combat` and
          `grants_movement_ability` become effects / while_active /
          triggers / unlocks.
  stats   Task 4: get_continuous_stat_bonus, _calculate_hit_chance,
          _calculate_physical_damage, heavy armour, walking meditation.
  blows   Task 5: on hit, crit, kill, dodge and move: triggers, flags, holds.
  spells  Task 6: after a spell lands, spell damage/healing, mana cost,
          status durations, chanting through a cast.
  states  Task 7: status resistances, turn start, combat start, stealth,
          oils, wounds, examining.
  world   Task 8: camp, rest and shop: unlocks and world values.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PERKS = ROOT / "resources/data/perks.json"
STATUSES = ROOT / "resources/data/statuses.json"
AURAS = ROOT / "resources/data/auras.json"


def _mod(value, amount, mode="fortify", cond=None):
    m = {"op": "modify", "value": value, "mode": mode, "amount": amount}
    if cond:
        m["if"] = list(cond)
    return m


ELEMENTS = ["fire", "ice", "lightning", "space"]

# ── Task 3: the typed perks ─────────────────────────────────────────────────
# perk -> the fields it gets (the typed `effects` list is replaced).
TYPED = {
    "calm_mind": {"effects": [_mod("stat.mental_resistance_pct", 15)]},
    "aegis_of_tranquility": {"effects": [_mod(f"resist.{e}", 20) for e in ELEMENTS]},
    # A live condition (did it move this turn?), so a fight hold.
    "patient_aim": {"while_active": [_mod("stat.accuracy", 8, cond=["did_not_move", "wielding_ranged"])]},
    # What is worn is known from the sheet: a sheet modify with a sheet `if`.
    "armored_skin": {"effects": [_mod(f"resist.{e}", 10, cond=["wearing_heavy_armor"]) for e in ELEMENTS]},
    "stone_body": {"effects": [_mod("resist.bleed", 25), _mod("resist.poison", 25)]},
    # A melee blow missed it, bare-handed: +20 crit on its next landed blow.
    "borrowed_opening": {"triggers": [{"on": "dodged", "effects": [
        {"op": "status", "action": "apply", "status": "Seized_Opening", "duration": 1,
         "to": "caster", "if": ["unarmed"]}]}]},
}

# The status Borrowed Opening applies: spent by the carrier's next landed blow.
SEIZED_OPENING = {
    "name": "Seized_Opening", "icon": "↗", "polarity": "positive",
    "categories": ["physical", "stance"], "scope": "combat",
    "duration": {"kind": "attacks", "base": 1},
    "while_active": [_mod("stat.crit_chance", 20)],
    "description": "An opening seen in a missed blow: the next strike that lands is likelier to crit.",
}

# perk -> its `unlocks` (replacing non_combat / grants_movement_ability).
UNLOCKS = {
    "guided_practice": ["camp:guided_practice"],
    "scout_ahead": ["camp:scout_ahead"],
    "reinforce": ["camp:reinforce"],
    "inspiring_sermon": ["camp:inspiring_sermon"],
    "investment": ["shop:investment"],
    "sure_step": ["movement:surefoot_forest", "movement:surefoot_hills", "movement:surefoot_ruins"],
    # forage: the activity is everyone's, the perk improves it (Task 8);
    # supply_and_demand: not built yet (P3). Both just lose the flag.
}


def _perk(perks, pid):
    for section in ("skill_perks", "cross_perks"):
        if pid in perks[section]:
            return perks[section][pid]
    raise KeyError(pid)


def typed(perks, statuses):
    for pid, fields in TYPED.items():
        p = _perk(perks, pid)
        if any(isinstance(e, dict) and "type" in e for e in p.get("effects", [])):
            p.pop("effects")
        p.update(json.loads(json.dumps(fields)))
        print(f"typed: {pid} -> {', '.join(fields)}")
    for section in ("skill_perks", "cross_perks"):
        for pid, p in perks[section].items():
            for k in ("non_combat", "grants_movement_ability"):
                if k in p:
                    del p[k]
                    print(f"typed: {pid} drops {k}")
    for pid, unlocks in UNLOCKS.items():
        _perk(perks, pid)["unlocks"] = list(unlocks)
    rows = statuses["statuses"]
    names = [s["name"] for s in rows]
    if SEIZED_OPENING["name"] in names:
        rows[names.index(SEIZED_OPENING["name"])] = SEIZED_OPENING
    else:
        rows.append(SEIZED_OPENING)


# ── Task 4: the stat perks ──────────────────────────────────────────────────
def _pct(stat, pct, live=False, src=None):
    """A share of the unit's own number: its sheet's, or (live) its getter's."""
    a = {"pct_of": src or f"caster.sheet.{stat}", "value": pct, "round": "down"}
    if live:
        a["live"] = True
    return a


ADJ_ALLY = {"units_near": {"side": "ally", "range": 1, "at_least": 1}}
ONE_FOE = {"units_near": {"side": "enemy", "range": 1, "at_least": 1, "at_most": 1}}
ISOLATED = {"against": [{"units_near": {"side": "ally", "range": 1, "at_most": 0}}]}
WATER_DEBUFFS = {"against": [{"target_status_count": {
    "names": ["Slowed", "Frozen", "Chilled", "Rooted"], "at_least": 2}}]}
STUNNED_OR_DAZED = {"against": [{"any_of": [{"target_has": "Stunned"}, {"target_has": "Dazed"}]}]}

# perk -> its fight holds (while_active), replacing the hard-coded branches.
STATS = {
    # get_continuous_stat_bonus
    "parry": [_mod("stat.armor", _pct("accuracy", 20, live=True, src="caster.accuracy"), cond=["wielding_sword"])],
    "improved_parry": [_mod("stat.armor", _pct("accuracy", 20, live=True, src="caster.accuracy"), cond=["wielding_sword"])],
    "stone_adept": [_mod("stat.armor", _pct("armor", 10))],
    "iron_shirt_technique": [_mod("stat.armor", _pct("damage", 30, live=True, src="caster.damage"),
                                  cond=["unarmored"])],
    "disciplined_formation": [_mod("stat.armor", _pct("armor", 10), cond=[ADJ_ALLY]),
                              _mod("stat.damage", _pct("damage", 10), cond=[ADJ_ALLY]),
                              _mod("stat.accuracy", 10, cond=[ADJ_ALLY])],
    "grounded": [_mod("stat.armor", _pct("armor", 15), cond=["did_not_move"])],
    "all_in": [_mod("stat.damage", _pct("damage", 25), cond=["below_half_hp", "wielding_axe"])],
    "weapon_master": [_mod("stat.damage", _pct("damage", 10))],
    "commitment": [_mod("stat.damage", _pct("damage", 20), cond=["did_not_move", "wielding_axe"])],
    "centered_stance": [_mod("stat.initiative", _pct("initiative", 10), cond=["wielding_sword"])],
    "wind_adept": [_mod("stat.movement", 1)],
    "flowing_footwork": [_mod("stat.movement", 1, cond=["unarmored_or_light"]),
                         _mod("stat.dodge", 10, cond=["unarmored_or_light"])],
    "open_the_gate": [_mod("stat.crit_chance", 15, cond=["moved_this_turn"])],
    "short_range_violence": [_mod("stat.crit_chance", 10, cond=["unarmed"])],
    "summoners_bond": [_mod("stat.dodge", 5, cond=[{"units_near": {"side": "ally", "range": 99,
                                                                    "at_least": 1, "tag": "summoned"}}])],
    # _calculate_hit_chance (hit chance is 80 + accuracy - dodge: a point each)
    "close_and_personal": [_mod("stat.accuracy", 15, cond=[ONE_FOE]),
                           _mod("stat.blow_power", 1.15, "multiply", cond=[ONE_FOE])],
    "water_finds_the_gap": [_mod("stat.accuracy", 15, cond=["wielding_spear", "target_moved"]),
                            _mod("stat.blow_armor", 0.85, "multiply", cond=["wielding_spear", "target_moved"])],
    "offhand_jab": [_mod("stat.accuracy", 10, cond=["wielding_dagger", {"offhand_wielding": "dagger"}]),
                    _mod("stat.crit_chance", 5, cond=["wielding_dagger", {"offhand_wielding": "dagger"}])],
    # "guaranteed hit": past the 95 ceiling whatever the dodge
    "too_fast_to_count": [_mod("stat.accuracy", 1000, cond=["wielding_dagger", "first_attack_turn"])],
    "one_breath_one_arrow": [_mod("stat.accuracy", 15, cond=["wielding_ranged", "first_attack_turn"]),
                             _mod("stat.blow_armor", 0, "set",
                                  cond=["wielding_ranged", "first_attack_turn", "critical_blow"])],
    "crushing_depths": [_mod("stat.accuracy", 15, cond=[WATER_DEBUFFS])],
    "wall_of_points": [_mod("stat.dodge", 10, cond=["wielding_spear", {"against": [{"target_within": 2}]}])],
    # _calculate_physical_damage
    "cheap_shot": [_mod("stat.crit_chance", 15, cond=["first_hit_on_target"])],
    "clean_line": [_mod("stat.crit_chance", 10, cond=["wielding_ranged", ISOLATED])],
    "backstab": [_mod("stat.crit_chance", 35, cond=["wielding_dagger", "from_stealth", "from_behind"]),
                 _mod("stat.crit_chance", 25, cond=["wielding_dagger", "from_stealth", "from_flank"]),
                 _mod("stat.crit_multiplier", 2.0, "set",
                      cond=["wielding_dagger", "from_stealth", {"any_of": ["from_behind", "from_flank"]}])],
    "anatomy_knowledge": [_mod("stat.blow_power", 1.10, "multiply",
                               cond=[{"against": [{"target_is": "biological"}]}])],
    "hard_knuckles": [_mod("stat.blow_armor", 0.75, "multiply", cond=["unarmed"])],
    "between_the_ribs": [_mod("stat.blow_armor", 0.75, "multiply", cond=["wielding_dagger"])],
    "steady_aim": [_mod("stat.blow_damage", 1.10, "multiply", cond=["wielding_ranged", "did_not_move"])],
    "sudden_end": [_mod("stat.blow_damage", 2.0, "multiply", cond=["from_stealth"])],
    "skull_crack": [_mod("stat.blow_damage", 1.20, "multiply", cond=["wielding_mace", STUNNED_OR_DAZED])],
    # CombatUnit._walking_meditation_bonus
    "walking_meditation": [_mod("stat.movement", 2, cond=["chanting"])],
}

# Sheet modifies (effects) of the group.
STATS_SHEET = {
    # ItemSystem.calculate_equipment_stats: heavy armour's penalties halved.
    "heavy_armor_training": [_mod("stat.armor_penalty", 0.5, "multiply")],
}

# No One Left Behind: an aura from whoever owns it, over every ally and
# itself, counted once however many own it.
NO_ONE_LEFT_BEHIND_AURA = {
    "name": "No One Left Behind",
    "radius": 99, "affects": "allies", "self_included": True, "one_source": True,
    "while_inside": [_mod("stat.armor", {"pct_of": "target.armor", "value": 20}, cond=[
        {"target_hp_pct_at_most": 30}])],
}


def stats(perks, statuses):
    for pid, holds in STATS.items():
        p = _perk(perks, pid)
        p["while_active"] = json.loads(json.dumps(holds))
    for pid, effects in STATS_SHEET.items():
        _perk(perks, pid)["effects"] = json.loads(json.dumps(effects))
    _perk(perks, "no_one_left_behind")["aura"] = "no_one_left_behind"
    auras = json.loads(AURAS.read_text(encoding="utf-8"))
    auras["auras"]["no_one_left_behind"] = NO_ONE_LEFT_BEHIND_AURA
    if WRITE[0]:
        AURAS.write_text(json.dumps(auras, indent=_indent(AURAS), ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"stats: {len(STATS)} perks' holds, {len(STATS_SHEET)} sheet, 1 aura")


# ── Task 5: the blow perks ──────────────────────────────────────────────────
def _st(name, dur=1, to="source", **kw):
    e = {"op": "status", "action": "apply", "status": name, "duration": dur, "to": to}
    e.update(kw)
    return e


def _pick(names, dur, to="source", **kw):
    e = {"op": "pick_one", "of": [{"op": "status", "action": "apply", "status": n, "duration": dur}
                                  for n in names], "to": to}
    e.update(kw)
    return e


def _trig(on, effects, cond=None, **kw):
    t = {"on": on, "effects": effects}
    if cond:
        t["if"] = list(cond)
    t.update(kw)
    return t


def _share_dmg(pct, kind, to="source"):
    return {"op": "damage", "to": to, "type": kind,
            "amount": {"from": "event.damage", "pct": pct, "round": "down", "min": 1}}


def _remove(name, cond=None):
    e = {"op": "status", "action": "remove", "select": {"names": [name]}, "to": "caster"}
    if cond:
        e["if"] = list(cond)
    return e


FELL = {"source_fell": True}
MELEE = {"target_within": 1}

# Statuses the blow perks put on someone (each: what the old stat modifier or
# flag did, as a status).
BLOW_STATUSES = [
    {"name": "Breathless", "icon": "\U0001f62e", "polarity": "negative", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.dodge", 5, "drain"), _mod("stat.initiative", 2, "drain")],
     "description": "Battered without pause: slower to dodge and to act."},
    {"name": "Hewn", "icon": "\U0001fa93", "polarity": "negative", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.armor", {"pct_of": "target.armor", "value": 5, "round": "down"}, "drain")],
     "description": "Armour hacked open by an axe."},
    {"name": "Guard_Broken", "icon": "\U0001f6e1", "polarity": "negative", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 3},
     "while_active": [_mod("stat.armor", {"pct_of": "target.armor", "value": 10, "round": "down"}, "drain")],
     "description": "A mace has bent the armour out of true."},
    {"name": "Exposed", "icon": "\U0001f3af", "polarity": "negative", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.dodge", {"pct_of": "target.dodge", "value": 15, "round": "down"}, "drain")],
     "description": "Wounded where it cannot cover itself."},
    {"name": "Advancing", "icon": "\u23e9", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.movement", 1)], "description": "Pressing forward behind the blow."},
    {"name": "Tide_Surge", "icon": "\U0001f30a", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.movement", 2)], "description": "Carried on by the kill."},
    {"name": "Pressing", "icon": "\U0001f6a9", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.initiative", 3),
                      _mod("stat.damage", {"pct_of": "target.damage", "value": 10, "round": "down"})],
     "description": "A comrade's kill lifts the line."},
    {"name": "Borrowed_Force", "icon": "\U0001f4a5", "polarity": "positive", "categories": ["physical", "stance"],
     "scope": "combat", "duration": {"kind": "attacks", "base": 1},
     "while_active": [_mod("stat.damage", {"pct_of": "target.damage", "value": 30, "round": "down"})],
     "description": "The force of a dodged blow, ready to be returned."},
    {"name": "Hit_Back", "icon": "\U0001f44a", "polarity": "positive", "categories": ["physical", "stance"],
     "scope": "combat", "duration": {"kind": "attacks", "base": 1}, "stacking": {"mode": "refresh"},
     "while_active": [_mod("stat.blow_damage", 1.20, "multiply", cond=[{"against": [MELEE]}])],
     "description": "Hurt, and ready to answer it in kind."},
    {"name": "Momentum", "icon": "\U0001f300", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.damage", {"pct_of": "caster.sheet.damage", "value": 10, "round": "down"})],
     "description": "Each axe blow carries into the next."},
    {"name": "Flurry", "icon": "\U0001f91c", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.damage", {"pct_of": "caster.sheet.damage", "value": 10, "round": "down"})],
     "description": "Each bare-handed blow carries into the next."},
    {"name": "Storm_Charged", "icon": "\u26a1", "polarity": "positive", "categories": ["aura"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2}, "stacking": {"mode": "refresh"},
     "triggers": [_trig("hit", [_share_dmg(5, "lightning"), _st("Stunned", 1, chance=10)])],
     "description": "Weapons crackle with the storm's power."},
]

BLOW_FIGHT = {
    "flame_fist": {"triggers": [_trig("crit", [_st("Burning", 3)], ["unarmed"])]},
    "sudden_end": {"triggers": [_trig("hit", [_st("Bleeding", 3, value={"pct_of": "target.max_hp", "value": 10,
                                                                     "round": "up"})], ["from_stealth"])]},
    "relentless": {"triggers": [_trig("crit", [{"op": "attack"}], ["unarmed"])]},
    "thunder_breaker": {"triggers": [_trig("hit", [_st("Silenced", 1, **{"if": [{"target_has": "Stunned"}]})],
                                           ["wielding_mace"])]},
    "curseblade": {"triggers": [_trig("crit", [_pick(["Weakened", "Blinded", "Slowed"], 2)], ["wielding_dagger"],
                                      chance=30)]},
    "rattle_the_cage": {"triggers": [_trig("crit", [_st("Stunned", 1)], ["unarmed"])]},
    "see_stars": {"triggers": [_trig("hit", [_pick(["Knocked_Down", "Blinded", "Stunned"], 1, **{"if": [
        {"target_status_count": {"at_least": 1}}]})], ["unarmed"], chance=25)]},
    "no_time_to_breathe": {"triggers": [_trig("hit", [_st("Breathless", 2)], ["unarmed"])]},
    "heavy_swing": {"triggers": [_trig("hit", [_st("Hewn", 1)], ["wielding_axe"])]},
    "wide_arc": {"triggers": [_trig("hit", [_share_dmg(50, "slashing", "random_enemy_in_area")], ["wielding_axe"],
                                    radius=1)]},
    "concussive_force": {"triggers": [_trig("hit", [_st("Dazed", 1)], ["wielding_mace"], chance=20)]},
    "shieldbreaker": {"triggers": [_trig("hit", [_st("Guard_Broken", 3)], ["wielding_mace"])]},
    "thunderous_impact": {"triggers": [_trig("crit", [_st("Knocked_Down", 1), _st("Dazed", 2)], ["wielding_mace"])]},
    "relentless_advance": {"triggers": [_trig("hit", [_st("Advancing", 1, "caster")], ["wielding_mace"])]},
    "exposed_target": {"triggers": [_trig("crit", [_st("Exposed", 2)], ["wielding_ranged"])]},
    "knife_storm": {"triggers": [_trig("hit", [{"op": "attack", "power_pct": 75}],
                                      ["wielding_dagger"], chance=25, limit={"per": "turn", "count": 1})]},
    "flowing_tide": {"triggers": [_trig("hit", [_st("Tide_Surge", 1, "caster")], ["wielding_spear", FELL])]},
    "put_your_weight_into_it": {"triggers": [_trig("hit", [_pick(["Knocked_Down", "Stunned"], 1,
                                                                 **{"if": [MELEE]})], chance=15, ritual=True)]},
    "play_dirty": {"triggers": [_trig("hit", [_pick(["Weakened", "Slowed", "Blinded", "Dodge_Debuff",
                                                     "Damage_Debuff"], 1)], chance=20, ritual=True)]},
    "nothing_wasted": {"triggers": [_trig("hit", [_share_dmg(50, "crushing", "random_enemy_in_area")], [FELL],
                                          radius=1)]},
    "press_the_advantage": {"triggers": [_trig("hit", [
        _st("Pressing", 2, "allies_in_area"),
        {"op": "modify", "value": "pressure.earth", "mode": "fortify", "amount": 5, "to": "allies_in_area"},
        {"op": "modify", "value": "pressure.fire", "mode": "fortify", "amount": 3, "to": "allies_in_area"}],
        [FELL], radius=3)]},
    "static_edge": {"triggers": [_trig("hit", [_share_dmg(10, "lightning")])]},
    "one_mind_one_fist": {"triggers": [_trig("hit", [{"op": "chant", "advance": 1, "to": "caster"}],
                                             ["unarmed", "chanting"])]},
    "pressure_points": {"triggers": [_trig("hit", [_pick(["Damage_Debuff", "Dodge_Debuff", "Slowed"], 2, **{"if": [
        MELEE, {"target_is": "biological"}]})], chance=15)]},
    "blood_pact": {"while_active": [_mod("stat.lifesteal_pct", 1.25, "multiply")]},
    "momentum": {"triggers": [
        _trig("hit", [_st("Momentum", 1, "caster", **{"if": ["wielding_axe"]}),
                      _remove("Momentum", [{"none_of": ["wielding_axe"]}])]),
        _trig("misses", [_remove("Momentum")])]},
    "keep_hitting": {"triggers": [
        _trig("hit", [_st("Flurry", 1, "caster", **{"if": ["unarmed"]}),
                      _remove("Flurry", [{"none_of": ["unarmed"]}])]),
        _trig("misses", [_remove("Flurry")])]},
    "riposte": {"triggers": [_trig("dodged", [_st("Riposte_Ready", 2, "caster", value=25)], ["wielding_sword"])]},
    "borrowed_force": {"triggers": [_trig("dodged", [_st("Borrowed_Force", 1, "caster")])]},
    "opportunist": {"triggers": [_trig("dodged", [{"op": "attack", "power_pct": 75}],
                                       ["wielding_dagger"])]},
    "skirmisher": {"flags": ["disengages"]},
    "first_to_strike": {"triggers": [_trig("enemy_enters_reach", [{"op": "attack"}],
                                           ["wielding_spear"], reach=2)]},
    "frost_warden": {"triggers": [
        _trig("enemy_enters_reach", [_st("Slowed", 2)], ["wielding_spear", "did_not_move"], reach=3),
        _trig("enemy_enters_reach", [_st("Slowed", 2)], ["wielding_spear", "moved_this_turn"], reach=2)]},
    "sentinel": {"triggers": [_trig("enemy_leaves_reach", [{"op": "attack"}],
                                    [{"any_of": ["wielding_sword", "unarmed"]}], reach=1)]},
    "shadow_strike": {"triggers": [_trig("kills", [{"op": "stealth", "to": "caster"}])]},
    "ambush_predator": {"triggers": [_trig("kills", [{"op": "stealth", "to": "caster"}], ["from_stealth"])]},
    "gone_before_the_body_falls": {"triggers": [_trig("kills", [{"op": "action", "amount": 1, "to": "caster"}],
                                                      ["wielding_dagger"])]},
    "dharma_warrior": {"triggers": [_trig("kills", [{"op": "chant", "advance": 1, "to": "caster"}], ["chanting"])]},
    "necromancer": {"triggers": [_trig("kills", [
        {"op": "modify", "value": "resource.mana", "mode": "drain", "amount": 10, "to": "caster"},
        {"op": "raise", "hp_pct": 50, "to": "source"}], [{"has_resource": {"mana": 10}}],
        limit={"per": "combat", "count": 2})]},
    "shady_dealings": {"flags": ["ranged_keeps_stealth"]},
    "coordinated_strikes": {"flags": ["chain_redirects"]},
    "hit_back_harder": {"triggers": [_trig("damaged", [_st("Hit_Back", 1, "caster")])]},
    "cleave": {"triggers": [_trig("kills", [{"op": "attack", "to": "enemy_beside_source"}], ["wielding_axe"])]},
    "hardened": {"while_active": [_mod("stat.wound_ward_pct", 50)]},
    "every_opening_is_an_invitation": {"while_active": [_mod("stat.accuracy", 15, cond=["target_debuffed"]),
                                                        _mod("stat.crit_chance", 10, cond=["target_debuffed"])]},
    "living_fortress": {"while_active": [_mod("stat.crit_taken", 0, "set", cond=["wearing_heavy_armor"])]},
}
BLOW_SHEET = {
    "iron_cortex": [_mod("stat.sure_arms", 1)],
    "akimbo": [_mod("stat.arm_chance", 20)],
}


def blows(perks, statuses):
    for pid, fields in BLOW_FIGHT.items():
        p = _perk(perks, pid)
        for k, v in fields.items():
            if k == "while_active" and pid in STATS:
                v = STATS[pid] + v      # sudden_end keeps its Task 4 hold
            p[k] = json.loads(json.dumps(v))
    for pid, effects in BLOW_SHEET.items():
        _perk(perks, pid)["effects"] = json.loads(json.dumps(effects))
    rows = statuses["statuses"]
    names = [r["name"] for r in rows]
    for st in BLOW_STATUSES:
        if st["name"] in names:
            rows[names.index(st["name"])] = st
        else:
            rows.append(st)
    auras = json.loads(AURAS.read_text(encoding="utf-8"))
    storm = auras["auras"]["avatar_of_the_storm"]
    storm["while_inside"] = [e for e in storm["while_inside"] if e.get("op") != "status"] + [
        {"op": "status", "action": "apply", "status": "Storm_Charged", "duration": 2,
         "if": [{"target_lacks": "Storm_Charged"}]}]
    if WRITE[0]:
        AURAS.write_text(json.dumps(auras, indent=_indent(AURAS), ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"blows: {len(BLOW_FIGHT)} perks, {len(BLOW_SHEET)} sheet, {len(BLOW_STATUSES)} statuses")


# ── Task 6: the spell perks ─────────────────────────────────────────────────
def _lands(effects, cond=None, **kw):
    return _trig("spell_lands", effects, cond, **kw)


def SCH(s):
    return {"spell_school": s}


def DID(d):
    return {"spell_did": d}


FIRE = {"any_of": [{"spell_damage_type": "fire"}, {"spell_school": "fire"}]}
COLD = {"any_of": [{"spell_damage_type": "ice"}, {"spell_school": "water"}]}
WHITE = {"any_of": [{"spell_damage_type": "white"}, {"spell_school": "white"}]}
SPACE = {"any_of": [{"spell_damage_type": "space"}, {"spell_school": "space"}]}
ENC_THIRD = {"from": "caster.skill.enchantment", "pct": 33.34, "round": "down", "min": 1}

SPELL_STATUSES = [
    {"name": "Gloom_Touched", "icon": "\U0001f311", "polarity": "negative", "categories": ["magical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.movement", 1, "drain"), _mod("stat.initiative", 3, "drain")],
     "description": "A shadow clings to every step."},
    {"name": "Aftershocked", "icon": "\U0001f4ab", "polarity": "negative", "categories": ["magical", "mental"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.initiative", 3, "drain")], "description": "The mind still rings from the blow."},
    {"name": "Weighed_Down", "icon": "\U0001faa8", "polarity": "negative", "categories": ["magical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.movement", 1, "drain")], "description": "Cold or stone slows every step."},
    {"name": "Crystallized", "icon": "\U0001f48e", "polarity": "negative", "categories": ["magical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2},
     "while_active": [_mod("stat.armor", {"pct_of": "target.armor", "value": 15, "round": "down"}, "drain")],
     "description": "Armour grown brittle as glass."},
    {"name": "Shaken_Focus", "icon": "\U0001f300", "polarity": "negative", "categories": ["magical", "mental"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.spellpower", {"pct_of": "target.spellpower", "value": 25, "round": "down"}, "drain")],
     "description": "Thoughts scattered by a sudden spell."},
    {"name": "Startled", "icon": "\u2757", "polarity": "negative", "categories": ["magical", "mental"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.initiative", {"pct_of": "target.initiative", "value": 25, "round": "down"}, "drain")],
     "description": "Caught flat-footed."},
    {"name": "Knife_Ready", "icon": "\U0001f5e1", "polarity": "positive", "categories": ["magical"],
     "scope": "combat", "duration": {"kind": "casts", "base": 1}, "stacking": {"mode": "refresh"},
     "while_active": [_mod("stat.spellpower_pct", 50)], "description": "The last spell killed; the next cuts deeper."},
]

SPELL_FIGHT = {
    "touch_of_gloom": {"triggers": [_lands([_st("Gloom_Touched", 2)], [SCH("black"), DID("status")])]},
    "measured_radiance": {"triggers": [_lands([_st("Blinded", 1)], [WHITE, DID("damage")], chance=25)]},
    "mental_aftershock": {"triggers": [_lands([_st("Aftershocked", 2)], [SPACE, DID("damage")])]},
    "creeping_cold": {"triggers": [_lands([_st("Weighed_Down", 2)], [COLD, DID("damage")])]},
    "spell_like_a_knife": {"triggers": [_lands([_st("Knife_Ready", 1, "caster")],
                                               [SCH("sorcery"), DID("damage"), FELL])]},
    "nothing_burns_alone": {"triggers": [_lands([_st("Burning", 2, "enemies_in_area")],
                                                [FIRE, FELL, {"source_has": "Burning"}], radius=1, around="source")]},
    "tremor": {"triggers": [_lands([_st("Knocked_Down", 1)], [SCH("earth"), DID("damage"), {"spell_area": True}],
                                   chance=25)]},
    "ashes_remember_heat": {"triggers": [_lands([{"op": "terrain", "place": "fire", "turns": 3}],
                                                [FIRE, DID("damage"), FELL, {"source_has": "Burning"}])]},
    "scattering_gust": {"triggers": [_lands([_st("Knocked_Down", 1)], [SCH("air"), DID("push")], chance=25)]},
    "riptide": {"triggers": [_lands([_st("Knocked_Down", 1)], [SCH("water"), DID("push")], chance=40)]},
    "mystic_healer": {"triggers": [_lands([_pick(["Strengthened", "Hastened", "Shielded", "Inspired"], 2)],
                                          [SCH("white"), DID("heal")])]},
    "crystalline_edge": {"triggers": [_lands([_st("Crystallized", 2)], [SCH("earth"), DID("damage")], chance=20)]},
    "weight_of_the_mountain": {"triggers": [_lands([_st("Weighed_Down", 2)], [SCH("earth"), DID("damage")])]},
    "tidal_surge": {"triggers": [_trig("casts", [_st("Advancing", 1, "caster")], [SCH("water")])]},
    "weakening_gaze": {"while_active": [dict(_mod("stat.status_turns", ENC_THIRD),
                                             applies_to={"polarity": "negative", "school": "enchantment"})]},
    "lingering_touch": {"while_active": [dict(_mod("stat.status_turns", ENC_THIRD),
                                              applies_to={"polarity": "positive"})]},
    "kindled": {"while_active": [dict(_mod("stat.status_turns", 1), applies_to={"status": "Burning"})]},
    "sudden_silence": {"triggers": [_lands([_st("Shaken_Focus", 1)], [SCH("sorcery"), DID("damage")])]},
    "snap_decision": {"triggers": [_lands([_st("Startled", 1)], [SCH("sorcery"), DID("damage")])]},
    "no_follow_up_needed": {"triggers": [_lands([{"op": "modify", "value": "resource.mana", "mode": "restore",
                                                  "amount": {"from": "event.mana_cost", "pct": 50, "round": "down"},
                                                  "to": "caster"}], [SCH("sorcery"), DID("damage"), FELL])]},
    "fear_is_the_mindkiller": {"triggers": [_lands([_st("Feared", 2, chance=60, **{"if": [
        {"target_status_count": {"names": ["Weakened", "Blinded", "Slowed", "Silenced", "Cursed", "Doomed",
                                           "Damage_Debuff", "Dodge_Debuff", "Feared", "Demoralized"],
                                 "at_least": 2}},
        {"target_lacks": "Feared"}]})], [SCH("black"), DID("status")])]},
    "amplified_misfortune": {"triggers": [_lands([_st("event.statuses", 2, "random_enemy_in_area")],
                                                 [SCH("black"), DID("status")], radius=1, around="source")]},
    "chain_spark": {"triggers": [_lands([_share_dmg(50, "lightning", "random_enemy_in_area")],
                                        [{"spell_damage_type": "lightning"}, DID("damage")], chance=30,
                                        radius=2, around="source")]},
    "clean_cast": {"while_active": [dict(_mod("stat.mana_cost_pct", 10, "drain"), applies_to={"school": "sorcery"})]},
    "efficient_enchanting": {"while_active": [dict(_mod("stat.mana_cost_pct", 10, "drain"),
                                                   applies_to={"school": "enchantment"})]},
    "healing_waters": {"while_active": [dict(_mod("stat.spell_healing", 1.15, "multiply"),
                                             applies_to={"school": "water"})]},
    "lingering_warmth": {"triggers": [_lands([_st("Regenerating", 3, value={"from": "event.heal", "pct": 5,
                                                                          "round": "down", "min": 1})],
                                             [SCH("white"), DID("heal")])]},
    "purifying_stream": {"triggers": [_lands([{"op": "status", "action": "remove",
                                               "select": {"tag": "negative", "count": 1}, "to": "source"}],
                                             [SCH("water"), DID("heal")])]},
    "gentle_removal": {"triggers": [_lands([{"op": "heal", "to": "source", "amount": {
        "from": "caster.stat.spellpower", "pct": 20, "round": "down", "min": 1}}],
        [SCH("white"), DID("cleanse")])]},
    "chains_of_suffering": {"while_active": [dict(_mod("stat.spell_damage", 1.15, "multiply",
                                                       cond=[{"against": [{"target_status_count": {"at_least": 1}}]}]),
                                                  applies_to={"damage_type": "black"})]},
    "elementalist": {"while_active": [_mod("stat.spell_damage", 1.25, "multiply", cond=["target_weak"])]},
    "continuous_recitation": {"flags": ["chants_through_casting"]},
}


def spells(perks, statuses):
    for pid, fields in SPELL_FIGHT.items():
        p = _perk(perks, pid)
        for k, v in fields.items():
            p[k] = json.loads(json.dumps(v))
    rows = statuses["statuses"]
    names = [r["name"] for r in rows]
    for st in SPELL_STATUSES:
        if st["name"] in names:
            rows[names.index(st["name"])] = st
        else:
            rows.append(st)
    print(f"spells: {len(SPELL_FIGHT)} perks, {len(SPELL_STATUSES)} statuses")


# ── Task 7: the state perks ─────────────────────────────────────────────────
def _resist(names, amount, cond=None):
    return [_mod(f"resist.{n}", amount, cond=cond) for n in names]


MENTAL5 = ["Feared", "Charmed", "Confused", "Berserk"]
UNARMORED = ["unarmored"]

STATE_STATUSES = [
    {"name": "Patient", "icon": "\U0001f30a", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "permanent"}, "stacking": {"mode": "stack", "max": 3},
     "while_active": [_mod("stat.armor", {"pct_of": "caster.sheet.armor", "value": 5, "round": "down"}),
                      _mod("stat.damage", {"pct_of": "caster.sheet.damage", "value": 5, "round": "down"})],
     "description": "Still as deep water, and as hard to move."},
    {"name": "Roused", "icon": "\U0001f3ba", "polarity": "positive", "categories": ["physical"],
     "scope": "combat", "duration": {"kind": "turns", "base": 1},
     "while_active": [_mod("stat.initiative", 2)], "description": "Stirred to move first."},
    {"name": "Frost_Watched", "icon": "\u2744", "polarity": "neutral", "categories": ["aura"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2}, "stacking": {"mode": "refresh"},
     "triggers": [_trig("turn_start", [_st("Frozen", 2, "target", **{"if": [{"target_lacks": "Frozen"}]})],
                        [{"stat_at_most": {"movement": 0}}])],
     "description": "A foe who cannot move is at the mercy of the cold."},
    {"name": "Kindling", "icon": "\U0001f525", "polarity": "neutral", "categories": ["aura"],
     "scope": "combat", "duration": {"kind": "turns", "base": 2}, "stacking": {"mode": "refresh"},
     "triggers": [_trig("turn_start", [_st("Burning", 2, "random_ally_in_area",
                                           **{"if": [{"target_lacks": "Burning"}]})],
                        [{"target_has": "Burning"}], chance=25, radius=1)],
     "description": "A burning one here may set its neighbours alight."},
]

STATE_AURAS = {
    "avatar_of_the_wind": {"name": "Avatar of the Wind", "radius": 99, "affects": "allies",
                           "self_included": False, "one_source": True,
                           "while_inside": [_mod("stat.movement", 1), _mod("stat.initiative", 2),
                                            _mod("stat.dodge", 5)]},
    "deep_freeze": {"name": "Deep Freeze", "radius": 99, "affects": "enemies", "one_source": True,
                    "while_inside": [{"op": "status", "action": "apply", "status": "Frost_Watched",
                                      "duration": 2, "if": [{"target_lacks": "Frost_Watched"}]}]},
    "hungry_flames": {"name": "Hungry Flames", "radius": 99, "affects": "enemies", "one_source": True,
                      "while_inside": [{"op": "status", "action": "apply", "status": "Kindling",
                                        "duration": 2, "if": [{"target_lacks": "Kindling"}]}]},
    "unbroken_circle": {"name": "Unbroken Circle", "radius": 99, "affects": "allies", "self_included": True,
                        "one_source": True,
                        "while_inside": [_mod(f"resist.{n}", {"from": "allies.count", "pct": 300, "add": 9},
                                              cond=[{"units_near": {"side": "ally", "range": 99, "at_least": 2}}])
                                         for n in MENTAL5 + ["Demoralized"]]},
}

STATE_FIGHT = {
    "diamond_body": {"while_active": _resist(["Poisoned", "Diseased"], 100, UNARMORED)
                     + [_mod("resist.debuffs", 25, cond=UNARMORED)]},
    "undead_hunter": {"while_active": [_mod("resist.Diseased", 100, cond=[{"against": [
        {"any_of": [{"target_is": "undead"}, {"target_is": "diseased"}]}]}])]},
    "empty_center": {"while_active": _resist(MENTAL5, 20) + _resist(["Stunned", "Knocked_Down", "Pushed"], 25)},
    "centered_stance": {"while_active": STATS["centered_stance"] + _resist(MENTAL5, 15, ["wielding_sword"])},
    "laughing_at_the_abyss": {"while_active": _resist(["Feared", "Demoralized"], 100)},
    "bare_chest": {"while_active": _resist(["Feared"], 25, ["unarmored_or_light"])},
    "juggernaut": {"while_active": _resist(["Slowed", "Pushed", "Rooted"], 100, ["above_half_hp"])},
    "pain_is_just_information": {"while_active": _resist(["Stunned", "Knocked_Down"], 25)},
    "unbroken_circle": {"aura": "unbroken_circle"},
    "deep_freeze": {"aura": "deep_freeze"},
    "avatar_of_the_wind": {"aura": "avatar_of_the_wind"},
    "hungry_flames": {"aura": "hungry_flames"},
    "blood_in_the_wind": {"while_active": [_mod("stat.movement", 1, cond=[
        {"units_near": {"side": "enemy", "range": 99, "at_least": 1, "status": "Bleeding"}}])]},
    "tidal_patience": {"triggers": [
        _trig("turn_start", [_st("Patient", 999, "caster")], ["did_not_move"]),
        _trig("turn_start", [_remove("Patient")], ["moved_this_turn"])]},
    "rousing_display": {"triggers": [_trig("applied", [_st("Roused", 1, "allies_in_area")], radius=3)]},
    "soft_step": {"while_active": [_mod("stat.stealth_dc", 4)]},
    "now_you_see_me": {"triggers": [_trig("hides", [
        {"op": "status", "action": "remove", "select": {"tag": "any_negative", "duration_at_most": 1},
         "to": "caster"},
        {"op": "unmark", "to": "caster"}])]},
    "where_i_meant_to_be": {"triggers": [_trig("unhides", [_st("Inspired", 1, "caster"),
                                                           _st("Dodge_Buff", 1, "caster")])]},
    "blend_in": {"flags": ["stays_hidden"]},
    "field_surgeon": {"flags": ["treats_wounds"]},
    "poisoner": {"while_active": [_mod("stat.oil_attacks", 2, "multiply")]},
    "unbroken": {"flags": ["stands_fast"]},
}
STATE_SHEET = {
    "stubborn_body": [_mod("stat.wound_delay", 1)],
    "unbroken": [_mod("stat.wound_downgrade", 1)],
}
STATE_UNLOCKS = {"observe_carefully": ["examine:resistances"]}


def states(perks, statuses):
    for pid, fields in STATE_FIGHT.items():
        p = _perk(perks, pid)
        for k, v in fields.items():
            p[k] = json.loads(json.dumps(v))
    for pid, effects in STATE_SHEET.items():
        _perk(perks, pid)["effects"] = json.loads(json.dumps(effects))
    for pid, unlocks in STATE_UNLOCKS.items():
        _perk(perks, pid)["unlocks"] = list(unlocks)
    rows = statuses["statuses"]
    names = [r["name"] for r in rows]
    for st in STATE_STATUSES:
        if st["name"] in names:
            rows[names.index(st["name"])] = st
        else:
            rows.append(st)
    auras = json.loads(AURAS.read_text(encoding="utf-8"))
    auras["auras"].update(json.loads(json.dumps(STATE_AURAS)))
    if WRITE[0]:
        AURAS.write_text(json.dumps(auras, indent=_indent(AURAS), ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"states: {len(STATE_FIGHT)} perks, {len(STATE_STATUSES)} statuses, {len(STATE_AURAS)} auras")


# ── Task 8: the world perks ─────────────────────────────────────────────────
WORLD_UNLOCKS = {
    "applied_toxicology": ["camp:brew_coatings"],
    "wound_specialist": ["camp:surgery_all"],
    "safe_campsite": ["camp:safe_campsite"],
    "well_rested": ["rest:well_rested"],
}
WORLD_SHEET = {
    "forage": [_mod("world.forage_yield", 1.5, "multiply")],
    "lucid_rest": [_mod("world.rest_mantra_pct", 50)],
}


def world(perks, statuses):
    for pid, unlocks in WORLD_UNLOCKS.items():
        p = _perk(perks, pid)
        p["unlocks"] = sorted(set(p.get("unlocks", [])) | set(unlocks))
    for pid, effects in WORLD_SHEET.items():
        _perk(perks, pid)["effects"] = json.loads(json.dumps(effects))
    print(f"world: {len(WORLD_UNLOCKS)} unlocks, {len(WORLD_SHEET)} world values")


GROUPS = [typed, stats, blows, spells, states, world]
WRITE = [False]


def _indent(path):
    head = path.read_text(encoding="utf-8")[:200]
    return "\t" if "\n\t" in head else 2


def main(write):
    WRITE[0] = write
    perks = json.loads(PERKS.read_text(encoding="utf-8"))
    statuses = json.loads(STATUSES.read_text(encoding="utf-8"))
    for group in GROUPS:
        group(perks, statuses)
    if write:
        PERKS.write_text(json.dumps(perks, indent=_indent(PERKS), ensure_ascii=False) + "\n", encoding="utf-8")
        STATUSES.write_text(json.dumps(statuses, indent=_indent(STATUSES), ensure_ascii=False) + "\n",
                            encoding="utf-8")
    else:
        print("(dry run; --write applies)")


if __name__ == "__main__":
    main("--write" in sys.argv)
