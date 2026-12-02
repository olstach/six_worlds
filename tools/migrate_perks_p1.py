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


GROUPS = [typed, stats]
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
