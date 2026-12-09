#!/usr/bin/env python3
"""Perk normalization P3: the description-only perks, built from the vocabulary.

Each P3 task adds its perks to PERKS (id -> the mechanics keys written into
perks.json), the statuses they name to STATUSES and the auras to AURAS. The
hand-written description stays the tooltip's text; numbers a description does
not give are in the P3 ledger's number table for Olaf.

    python3 tools/build_perks_p3.py           # what it would change
    python3 tools/build_perks_p3.py --write   # write perks/statuses/auras.json

Re-running is safe: a perk's mechanics are replaced by the table's, a status
or aura by its row here; nothing else is touched.
"""
import json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from content.jsonio import canonical_dumps, detect_indent  # noqa: E402

MECHANICS = ["effects", "while_active", "triggers", "flags", "aura", "unlocks"]


def hold(value, amount, *conds, mode="fortify", **extra):
    out = {"op": "modify", "value": value, "mode": mode, "amount": amount}
    if conds:
        out["if"] = list(conds)
    out.update(extra)
    return out


def pct(path, value, live=False):
    out = {"pct_of": path, "value": value, "round": "down"}
    if live:
        out["live"] = True
    return out


def apply(status, duration, to="caster", **extra):
    out = {"op": "status", "action": "apply", "status": status, "duration": duration, "to": to}
    out.update(extra)
    return out


def on(event, effects, *conds, **extra):
    out = {"on": event}
    if conds:
        out["if"] = list(conds)
    out.update(extra)
    out["effects"] = effects
    return out


ONCE_A_FIGHT = {"per": "combat", "count": 1}
ONCE_A_TURN = {"per": "turn", "count": 1}
AFFINITIES = ["caster.affinity.space", "caster.affinity.air", "caster.affinity.fire",
              "caster.affinity.water", "caster.affinity.earth"]

# ── Task 2: weapons, armour and the body ─────────────────────────────────────
PERKS = {
    # Armour
    "shield_mastery": {"while_active": [
        hold("stat.armor", pct("caster.sheet.armor", 10), {"offhand_wielding": "shield"})]},
    "wear_it_well": {"triggers": [on("turn_start", [
        {"op": "modify", "value": "resource.stamina", "mode": "restore", "to": "caster",
         "amount": {"from": "armor.pieces", "pct": 50, "round": "up", "cap": 2}}])]},
    "deflection": {"triggers": [on("incoming_attack", [{"op": "negate"}],
                                   {"offhand_wielding": "shield"}, chance=15)]},
    "damage_control": {"while_active": [
        hold("stat.damage_soak", pct("caster.max_hp", 10, live=True))]},
    "fortified": {"while_active": [hold("stat.armor", pct("caster.sheet.armor", 15),
                                        "wearing_full_set")]},
    "tower_shield": {"triggers": [
        on("incoming_attack", [{"op": "negate"},
                               {"op": "damage", "to": "source", "type": "physical",
                                "amount": {"from": "source.stat.damage", "pct": 30, "round": "down",
                                           "min": 1}, "if": ["target_ranged"]}],
           {"offhand_wielding": "shield"}, chance=12)]},
    "armor_of_faith": {"while_active": [hold("stat.armor", {
        "from": AFFINITIES[0], "or_from": AFFINITIES[1:], "pct": 10, "round": "down"})]},
    "last_man_standing": {"while_active": [
        hold("stat.armor", pct("caster.sheet.armor", 50), {"target_hp_pct_at_most": 25}),
        hold("stat.save_bonus", 25, {"target_hp_pct_at_most": 25})]},
    # Axes
    "two_hands_no_regret": {"while_active": [
        hold("stat.damage", pct("caster.sheet.damage", 15), "wielding_axe", "two_handed")]},
    "find_the_gap": {"triggers": [on("misses", [apply("Opening", 1)], "wielding_axe")]},
    "crack_the_line": {"triggers": [on("crit", [apply("Feared", 1, to="source",
                                                      save={"stat": "focus", "tier": "medium"},
                                                      on_save="fail")],
                                       "wielding_axe")]},
    "breaking_point": {"triggers": [on("hit", [apply("Guard_Broken", 2, to="source")],
                                       "wielding_axe", {"damage_at_least_pct_of_hp": 30})]},
    "intimidating_force": {"aura": "intimidating_force"},
    "nothing_left_standing": {"triggers": [on("kills", [
        {"op": "attack", "to": "random_enemy_in_area"}], "wielding_axe",
        radius=1, limit={"per": "turn", "count": 2})]},
    "the_whole_arc": {"triggers": [on("hit", [
        {"op": "damage", "to": "random_enemy_in_area", "type": "slashing",
         "amount": {"from": "event.damage", "round": "down", "min": 1}}],
        "wielding_axe", {"caster_has_status": "Momentum"}, radius=1)]},
    # Daggers
    "aim_at_the_vitals": {"while_active": [
        hold("stat.crit_chance", 10, "wielding_dagger", "target_debuffed")]},
    "the_gap_in_the_guard": {"while_active": [
        hold("stat.blow_armor", 0, "wielding_dagger", {"any_of": ["target_not_acted", "from_stealth"]},
             mode="set")]},
    "opportunist_daggers": {"triggers": [on("dodged", [{"op": "attack"}], "wielding_dagger",
                                            {"target_within": 1})]},
    "where_you_thought_i_was": {"triggers": [on("dodged", [
        {"op": "move", "mode": "behind", "to": "source"},
        {"op": "attack", "power_pct": 50}], "wielding_dagger", chance=50)]},
    "thousand_cuts": {"triggers": [on("hit", [apply("Bleeding", 3, to="source")],
                                      "wielding_dagger", "target_bleeding")]},
    # Grace
    "light_on_your_feet": {"flags": ["ignores_difficult_terrain"]},
    "slippery": {"while_active": [hold("resist." + s, 15)
                                  for s in ("Grappled", "Entangled", "Rooted", "Held")]},
    "flowing_evasion": {"triggers": [on("dodged", [apply("Flowing", 1)])]},
    "terrain_mastery": {"while_active": [hold("stat.movement", 1, "on_high_ground")]},
    "read_the_flow": {"while_active": [hold("stat.save_bonus", 15, "against_area")]},
    "uncatchable": {"while_active": [hold("stat.dodge", 15, "target_ranged")]},
    "water_over_stone": {"while_active": [
        hold("stat.dodge", 5, {"units_near": {"side": "enemy", "range": 1, "at_least": n}})
        for n in (2, 3, 4, 5)]},
    "momentum_shift": {"triggers": [on("dodged", [
        {"op": "move", "mode": "withdraw", "tiles": 1, "to": "caster"}], {"target_within": 1})]},
    "perfect_balance": {"while_active": [hold("resist.Knocked_Down", 100)]},
    "the_water_finds_the_crack": {"flags": ["disengages", "cannot_be_flanked"]},
    # Maces
    "bone_breaker": {"triggers": [on("hit", [apply("Weighed_Down", 3, to="source")],
                                     "wielding_mace", {"against": [{"target_has_status": "Stunned"}]})]},
    "follow_through": {"triggers": [on("hit", [{"op": "attack", "to": "random_enemy_in_area",
                                                "power_pct": 75}],
                                       "wielding_mace",
                                       {"against": [{"target_hp_pct_at_most": 50}]},
                                       radius=1, limit=ONCE_A_TURN)]},
    "the_immovable_object": {"triggers": [on("damaged", [apply("Unyielding", 3)],
                                             {"target_hp_pct_at_most": 25}, limit=ONCE_A_FIGHT)]},
    # Martial arts
    "the_voice_carries_the_mind": {"while_active": [
        hold("stat.damage", pct("caster.spellpower", 25, live=True), "unarmed")]},
    "the_form_completes_itself": {"triggers": [on("hit", [
        {"op": "move", "mode": "push", "tiles": 1, "to": "source"}],
        "unarmed", {"none_of": ["first_attack_turn"]}, limit=ONCE_A_TURN)]},
    # Might
    "carry_the_world": {"effects": [hold("stat.weight_limit", 30)]},
    "hard_to_tire": {"while_active": [hold("stat.stamina_cost_pct", 15, mode="drain")]},
    "hold_the_line": {"while_active": [hold("resist.Pushed", 25)]},
    "welltempered": {"while_active": [hold("stat.status_turns_taken", 1, mode="drain",
                                           applies_to={"category": "control"})]},
    "breath_control": {"triggers": [on("turn_start", [
        {"op": "modify", "value": "resource.stamina", "mode": "restore", "to": "caster",
         "amount": {"pct_of": "target.max_stamina", "value": 5, "round": "up"}}])]},
    "still_standing": {"triggers": [on("applied", [apply("Last_Breath", 99)])]},
    "unmovable_object": {"while_active": [hold("resist.Pushed", 100)]},
    "what_cannot_be_carried": {
        "effects": [hold("stat.weight_limit", 1000)],
        "while_active": [hold("resist." + s, 100)
                         for s in ("Pushed", "Grappled", "Knocked_Down")]},
    # Ranged
    "measured_distance": {"while_active": [hold("stat.cover_ignore_pct", 50, "wielding_ranged")]},
    "walk_the_pattern": {"triggers": [on("hit", [apply("Ranging", 1)], "wielding_ranged")]},
    "hunters_eye": {"while_active": [hold("stat.damage", pct("caster.sheet.damage", 15),
                                          "wielding_ranged",
                                          {"against": [{"units_near": {"side": "ally", "range": 1,
                                                                       "at_most": 0}}]})]},
    "the_second_arrow": {"triggers": [on("hit", [{"op": "attack", "to": "source", "power_pct": 75}],
                                         "wielding_ranged", limit=ONCE_A_TURN)]},
    # Spears
    "long_memory": {"while_active": [hold("stat.damage", pct("caster.sheet.damage", 15),
                                          "reaction_blow")]},
    "point_control": {"aura": "point_control"},
    "the_line_holds": {"triggers": [on("enemy_enters_reach", [apply("Slowed", 1, to="source")],
                                       "wielding_spear")]},
    # Swords
    "read_the_line": {"while_active": [
        hold("stat.damage", pct("caster.sheet.damage", 15), "wielding_sword", "target_moved"),
        hold("stat.accuracy", 10, "wielding_sword", "target_moved")]},
    "dont_lose_the_momentum": {"triggers": [on("dodged", [
        {"op": "modify", "value": "resource.stamina", "mode": "restore", "to": "caster", "amount": 1}],
        "wielding_sword", limit=ONCE_A_TURN)]},
    "found_the_rhythm": {"while_active": [
        hold("stat.accuracy", 10, "wielding_sword", {"none_of": ["first_hit_on_target"]})]},
    "one_line_one_breath": {"while_active": [
        hold("stat.accuracy", 25, "wielding_sword", "first_attack_combat")]},
    "surgical": {"while_active": [hold("stat.damage", pct("caster.sheet.damage", 20),
                                       "wielding_sword",
                                       {"against": [{"target_hp_pct_at_most": 40}]})]},
    "the_blade_decides": {"triggers": [
        on("dodged", [apply("Measured", 99)], "wielding_sword"),
        on("crit", [apply("Measured", 99)], "wielding_sword"),
        on("damaged", [{"op": "status", "action": "remove", "select": {"names": ["Measured"]},
                        "to": "caster"}])]},
    # Unarmed
    "burning_blood": {"triggers": [on("damaged", [apply("Fleet", 1)], "target_ranged")]},
    "perfect_pressure": {"while_active": [hold("stat.blow_armor", 0.8, "unarmed",
                                               {"hits_on_target_at_least": 3}, mode="multiply")]},
    "empty_hand_full_world": {"triggers": [on("turn_start", [apply("Extra_Action", 1)], "unarmed")]},
}

STATUSES = {
    "Opening": {"icon": "🎯", "polarity": "positive", "categories": ["physical"],
                "scope": "combat", "duration": {"kind": "turns", "base": 1},
                "stacking": {"mode": "refresh"},
                "while_active": [hold("stat.accuracy", 25)],
                "description": "A miss showed where the guard is thin."},
    "Flowing": {"icon": "🌊", "polarity": "positive", "categories": ["physical"],
                "scope": "combat", "duration": {"kind": "turns", "base": 1},
                "stacking": {"mode": "stack", "max": 3},
                "while_active": [hold("stat.dodge", 10)],
                "description": "Each dodge flows into the next."},
    "Unyielding": {"icon": "🗿", "polarity": "positive", "categories": ["physical"],
                   "scope": "combat", "duration": {"kind": "turns", "base": 3},
                   "stacking": {"mode": "refresh"},
                   "while_active": [hold("stat.armor", pct("caster.sheet.armor", 30)),
                                    hold("stat.damage", pct("caster.sheet.damage", 30)),
                                    hold("resist.Stunned", 100)],
                   "description": "Pressed to the edge, it will not be moved."},
    "Last_Breath": {"icon": "🫁", "polarity": "positive", "categories": ["physical"],
                    "scope": "combat", "duration": {"kind": "permanent"},
                    "stacking": {"mode": "refresh"},
                    "flags": ["death_resistance"],
                    "description": "Once, a killing blow leaves one breath."},
    "Ranging": {"icon": "🏹", "polarity": "positive", "categories": ["physical"],
                "scope": "combat", "duration": {"kind": "turns", "base": 1},
                "stacking": {"mode": "stack", "max": 3},
                "while_active": [hold("stat.accuracy", 8)],
                "description": "Each shot finds the range for the next."},
    "Measured": {"icon": "📏", "polarity": "positive", "categories": ["physical"],
                 "scope": "combat", "duration": {"kind": "permanent"},
                 "stacking": {"mode": "stack", "max": 3},
                 "while_active": [hold("stat.damage", pct("caster.sheet.damage", 10)),
                                  hold("stat.armor", pct("caster.sheet.armor", 5))],
                 "description": "The blade has taken the measure of the fight."},
    "Fleet": {"icon": "💨", "polarity": "positive", "categories": ["physical"],
              "scope": "combat", "duration": {"kind": "turns", "base": 1},
              "stacking": {"mode": "refresh"},
              "while_active": [hold("stat.movement", 1.5, mode="multiply")],
              "description": "Stung into motion."},
}

AURAS = {
    "intimidating_force": {"name": "Intimidating Force", "radius": 1, "affects": "enemies",
                           "one_source": True,
                           "while_inside": [hold("stat.initiative", 3, mode="drain"),
                                            hold("stat.dodge", 10, mode="drain")]},
    "point_control": {"name": "Point Control", "radius": 2, "affects": "enemies",
                      "one_source": True,
                      "while_inside": [hold("stat.movement", 1, mode="drain"),
                                       hold("stat.dodge", 10, mode="drain")]},
}


# ── Task 3: the elemental schools ────────────────────────────────────────────
EARTHY = {"any_of": ["on_terrain_hills", "on_terrain_mountains", "on_terrain_ruins"]}
PERKS.update({
    # Air
    "gust_step": {"triggers": [on("casts", [apply("Hasted", 2)],
                                  {"spell_school": "air"}, {"spell_tag": "mobility"})]},
    "chorus_of_birds": {"triggers": [on("casts", [
        {"op": "pick_one", "to": "random_ally_in_area",
         "of": [{k: v for k, v in apply(s, 3).items() if k != "to"} for s in
                ("Jewel_Boon_Initiative", "Jewel_Boon_Dodge", "Jewel_Boon_Armor", "Hasted")]}],
        {"spell_school": "air"}, chance=20, radius=2)]},
    "swift_zephyr": {"while_active": [hold("stat.dodge", 10, {"any_of": [
        {"caster_has_status": "Hasted"}, {"caster_has_status": "Fleet"}]})]},
    "cyclone_mastery": {"while_active": [hold("stat.push_tiles", 1)]},
    "the_sky_leans_in": {"while_active": [
        hold("stat.spell_range", 1, applies_to={"school": "air"}),
        hold("stat.spell_area", 1, applies_to={"school": "air"})]},
    "conduit_of_rudra": {"aura": "conduit_of_rudra"},
    "conduit_of_vayu": {"aura": "conduit_of_vayu"},
    # Earth
    "iron_shirt_training": {"while_active": [hold("stat.spellpower_pct", 15,
                                                  applies_to={"school": "earth", "tag": "buff"})]},
    "bedrock": {"while_active": [hold("stat.armor", pct("caster.sheet.armor", 5), EARTHY),
                                 hold("resist.Pushed", 5, EARTHY)]},
    "root_and_summit": {"while_active": [hold("resist.Pushed", 100, EARTHY),
                                         hold("resist.all", 30, EARTHY)]},
    "earthquake": {"while_active": [hold("stat.spell_area", 1, applies_to={"school": "maces"})]},
    # Fire
    "pressure_before_impact": {"triggers": [on("spell_lands", [
        {"op": "move", "mode": "push", "tiles": 1, "to": "source"}],
        {"spell_school": "fire"}, {"spell_did": "damage"}, {"none_of": [{"source_has": "Burning"}]})]},
    "touch_the_flame": {"triggers": [on("spell_lands", [apply("Burning", 2, to="source")],
                                        {"spell_school": "fire"}, chance=15)]},
    "choking_heat": {"aura": "choking_heat"},
    "warm_smile": {"while_active": [hold("stat.status_turns", 1, applies_to={"status": "Charmed"})]},
    "feed_the_fire": {"while_active": [hold("stat.spell_damage", 1.2, mode="multiply",
                                            applies_to={"school": "fire"},
                                            **{"if": [{"against": [{"target_has_status": "Burning"}]}]})]},
    "blazing_mind": {"aura": "blazing_mind"},
    "spreading_heat": {"triggers": [on("kills", [
        apply("Flammable", 1, to="enemies_in_area", **{"if": [{"target_has_status": "Burning"}]})],
        {"source_has": "Burning"}, radius=2)]},
    "fire_sees_through_smoke": {"flags": ["see_through_smoke"]},
    "the_sun_does_not_ask": {"while_active": [hold("stat.spell_dc", 4, applies_to={"tag": "mental"})]},
    "where_there_is_smoke": {"aura": "where_there_is_smoke"},
    "the_fire_that_does_not_consume": {
        "while_active": [hold("stat.status_turns", 3, applies_to={"status": "Burning"})],
        "triggers": [on("kills", [{"op": "damage", "to": "enemies_in_area", "type": "fire",
                                   "amount": {"from": "event.damage", "pct": 50, "round": "down",
                                              "min": 1}}],
                        {"source_has": "Burning"}, radius=1)]},
    # Space
    "derealization": {"triggers": [on("spell_lands", [apply("Initiative_Debuff", 2, to="source")],
                                      {"spell_school": "space"},
                                      {"any_of": [{"spell_tag": "debuff"}, {"spell_tag": "cc"}]})]},
    "widened_space": {"while_active": [hold("stat.spell_range", 1, applies_to={"school": "space"}),
                                       hold("stat.push_tiles", 1, applies_to={"school": "space"})]},
    "crowded_mind": {"triggers": [on("spell_lands", [apply("Unsettled", 2, to="source")],
                                     {"spell_tag": "illusion"})]},
    "no_escape": {"aura": "no_escape"},
    # Water
    "spring_of_life": {"triggers": [on("ally_downed", [
        {"op": "resurrect", "tier": "revive", "hp_pct": 10, "to": "source"}], limit=ONCE_A_FIGHT)]},
    "permafrost": {
        "aura": "permafrost",
        "triggers": [on("kills", [{"op": "damage", "to": "enemies_in_area", "type": "ice",
                                   "amount": {"from": "event.damage", "pct": 25, "round": "down",
                                              "min": 1}}],
                        {"source_has": "Frozen"}, radius=1)]},
})

STATUSES.update({
    "Flammable": {"icon": "🔥", "polarity": "negative", "categories": ["magical"],
                  "scope": "combat", "duration": {"kind": "turns", "base": 1},
                  "stacking": {"mode": "refresh"},
                  "while_active": [hold("resist.fire", 20, mode="drain")],
                  "description": "The heat of a burning death spreads."},
    "Unsettled": {"icon": "🌀", "polarity": "negative", "categories": ["magical", "mental"],
                  "scope": "combat", "duration": {"kind": "turns", "base": 2},
                  "stacking": {"mode": "refresh"},
                  "while_active": [hold("resist.mental", 20, mode="drain")],
                  "description": "What it saw is still not sure it was there."},
})

FOES_ALL = {"radius": 99, "affects": "enemies", "one_source": True}
FRIENDS_ALL = {"radius": 99, "affects": "allies", "self_included": True, "one_source": True}
AURAS.update({
    "conduit_of_rudra": {"name": "Conduit of Rudra", **FRIENDS_ALL,
                         "while_inside": [hold("stat.damage", pct("target.sheet.damage", 5))]},
    "conduit_of_vayu": {"name": "Conduit of Vayu", **FRIENDS_ALL,
                        "while_inside": [hold("stat.movement", 1), hold("stat.initiative", 2),
                                         hold("stat.dodge", 5)]},
    "choking_heat": {"name": "Choking Heat", **FOES_ALL,
                     "while_inside": [hold("stat.accuracy", 15, {"target_in_terrain": "smoke"},
                                           mode="drain"),
                                      hold("stat.dodge", 10, {"target_in_terrain": "smoke"},
                                           mode="drain")]},
    "blazing_mind": {"name": "Blazing Mind", **FOES_ALL,
                     "while_inside": [hold("resist.fire", 30, {"any_of": [
                         {"target_has_status": "Charmed"}, {"target_has_status": "Berserk"}]},
                         mode="drain")]},
    "where_there_is_smoke": {"name": "Where There Is Smoke", **FOES_ALL,
                             "while_inside": [{**{k: v for k, v in apply("Burning", 1).items() if k != "to"}, "if": [
                                 {"target_in_terrain": "smoke"}, {"target_lacks": "Burning"}]}]},
    "no_escape": {"name": "No Escape", **FOES_ALL,
                  "while_inside": [hold("stat.save_bonus", 20, {"any_of": [
                      {"target_has_status": n} for n in ("Held", "Rooted", "Entangled", "Grappled")]},
                      mode="drain")]},
    "permafrost": {"name": "Permafrost", **FOES_ALL,
                   "while_inside": [hold("stat.physical_damage_taken", 1.3,
                                         {"target_has_status": "Frozen"}, mode="multiply"),
                                    hold("stat.magic_damage_taken", 1.3,
                                         {"target_has_status": "Frozen"}, mode="multiply")]},
})


# ── Task 4: sorcery, enchantment, white, black, summoning, ritual ────────────
def summons(value, amount, school=None, *conds, mode="fortify"):
    """A summons. hold: lent to every summon the holder owns (narrowed by the
    school of the spell that called it, when given)."""
    cs = ([{"summon_school": school}] if school else []) + list(conds)
    return hold("summons." + value, amount, *cs, mode=mode)


def splash(tiles, share, **applies_to):
    out = [hold("stat.spell_splash", tiles, applies_to=applies_to)]
    if share != 100:
        out.append(hold("stat.spell_splash_pct", share, applies_to=applies_to))
    return out


def restore_mana(pct_of_cost, **extra):
    return {"op": "modify", "value": "resource.mana", "mode": "restore",
            "amount": {"from": "event.mana_cost", "pct": pct_of_cost, "round": "down"},
            "to": "caster", **extra}


PERKS.update({
    # Black
    "tough_flesh": {"while_active": [summons("stat.max_hp", pct("caster.sheet.max_hp", 15), "black"),
                                     summons("stat.damage", 1.1, "black", mode="multiply")]},
    "legion_tactics": {"while_active": [summons("stat.initiative", 3, "black"),
                                        summons("stat.accuracy", 10, "black")]},
    "master_of_shadows": {"while_active": [summons("stat.accuracy", 20, "black"),
                                           summons("stat.damage", 1.2, "black", mode="multiply")]},
    "shared_hunger": {"while_active": splash(2, 50, tag="vampiric")},
    "what_the_mind_clings_to": {"triggers": [on("spell_lands", [
        apply("Feared", 1, to="source", save={"stat": "focus", "tier": "medium"}, on_save="fail")],
        {"spell_school": "black"}, {"spell_did": "status"},
        {"none_of": [{"source_has": "Feared"}]}, limit=ONCE_A_TURN)]},
    "soul_feast": {"triggers": [on("spell_lands", [
        {"op": "heal", "to": "caster", "amount": {"from": "event.damage", "pct": 15, "round": "down"}},
        {"op": "heal", "to": "allies_in_area",
         "amount": {"from": "event.damage", "pct": 10, "round": "down"}}],
        {"spell_school": "black"}, {"spell_did": "damage"}, radius=3)]},
    # Enchantment
    "sapping_touch": {"triggers": [on("spell_lands", [
        {"op": "modify", "value": "resource.mana", "mode": "drain", "to": "source",
         "amount": pct("target.sheet.max_mana", 5)}],
        {"spell_tag": "debuff"})]},
    "generous_spirit": {"while_active": splash(1, 75, tag="buff")},
    "spreading_warmth": {"while_active": splash(2, 60, tag="buff")},
    "the_binding_holds": {"while_active": [hold("stat.status_turns", 99,
                                                applies_to={"polarity": "positive"})]},
    # Fire, Earth, Space (moved from Task 3): a single-target spell spreads
    "shared_heat": {"while_active": splash(1, 100, school="fire", tag="buff")},
    "shared_strength": {"while_active": splash(1, 5, school="earth", tag="buff")},
    "hot_blooded": {"while_active": [summons("stat.accuracy", 15, "fire"),
                                     summons("stat.movement", 1, "fire")]},
    "deceptive_reach": {"while_active": splash(1, 100, tag="illusion")},
    "shared_step": {"while_active": splash(1, 100, school="space", tag="mobility")},
    "extended_binding": {"while_active": splash(1, 100, school="space", tag="cc")},
    # Ritual
    "residual_power": {"triggers": [on("casts", [{"op": "pick_one", "to": "caster", "of": [
        {k: v for k, v in restore_mana(n).items() if k != "to"} for n in (5, 6, 7, 8, 9, 10)]}])]},
    "symbolic_weight": {"while_active": [hold("stat.status_turns", 1)]},
    "layered_meaning": {"triggers": [on("spell_lands", [{"op": "pick_one", "to": "source", "of": [
        {k: v for k, v in apply(st, 2).items() if k != "to"}
        for st in ("Slowed", "Unsettled", "Initiative_Debuff")]}], {"spell_did": "status"})]},
    # Sorcery
    "blink_reflex": {"while_active": [hold("stat.spell_range", 2, applies_to={"tag": "mobility"})]},
    "now_im_there": {"triggers": [on("casts", [apply("Displaced", 1)], {"spell_tag": "mobility"})]},
    "where_the_web_thins": {"while_active": [
        hold("stat.spell_area", 1, applies_to={"school": "sorcery", "tag": "aoe"}),
        hold("stat.mana_cost_pct", 25, applies_to={"school": "sorcery", "tag": "aoe"})]},
    "calculated_intensity": {"while_active": [hold("stat.spellpower_pct", 8, "did_not_move")]},
    "no_warning": {"while_active": [hold("stat.spell_damage", 1.3, {"round_at_most": 1},
                                         mode="multiply", applies_to={"school": "sorcery"})]},
    "cascading_effect": {"while_active": [hold("stat.spell_damage", 1.1, mode="multiply",
                                               applies_to={"tag": "aoe"})]},
    "no_followup_needed": {"triggers": [on("spell_lands", [restore_mana(50)],
                                           {"spell_school": "sorcery"}, {"source_fell": True})]},
    # Summoning
    "resilient_summons": {"while_active": [summons("resist.all", 10)]},
    "pack_tactics": {"while_active": [summons("stat.accuracy", 10, None, {"any_of": [
        {"units_near": {"side": "ally", "range": 1, "tag": "summoned", "at_least": 1}},
        {"target_within": 1}]})]},
    "empowered_creatures": {"while_active": [summons("stat.accuracy", 15),
                                             summons("stat.damage", 1.1, mode="multiply")]},
    "horde_master": {"while_active": [hold("stat.mana_cost_pct", -15, applies_to={"tag": "summon"})]},
    # White
    "still_the_troubled_water": {"while_active": [hold("stat.spell_healing", 1.15, mode="multiply",
        applies_to={"school": "white"},
        **{"if": [{"against": [{"target_status_count": {"at_least": 1}}]}]})]},
    "shared_shelter": {"while_active": splash(1, 50, tag="defensive")},
    "widened_grace": {"while_active": splash(1, 50, tag="heal")},
    "unavoidable_truth": {"triggers": [on("spell_lands", [apply("Revealed", 3, to="source")],
                                          {"spell_school": "white"})]},
})

STATUSES.update({
    "Displaced": {"icon": "💨", "polarity": "positive", "categories": ["magical"],
                  "scope": "combat", "duration": {"kind": "turns", "base": 1},
                  "stacking": {"mode": "refresh"},
                  "while_active": [hold("stat.dodge", 15), hold("stat.initiative", 3)],
                  "description": "Not where the blow was aimed."},
})


# ── Task 5: leadership, performance, comedy, medicine, yoga, learning, guile ─
# "Morale" is emotional pressure on Air (fear is dark Air; Fool's Courage
# already lifts low morale as +Air): morale up is pressure.air fortify.
def nameless(effect):
    return {k: v for k, v in effect.items() if k != "to"}


DERIVED_PLUS_2 = ["stat.initiative", "stat.movement", "stat.accuracy", "stat.dodge",
                  "stat.damage", "stat.armor", "stat.crit_chance", "stat.spellpower"]
PERKS.update({
    # Comedy
    "comic_timing": {"triggers": [on("attacked_in_melee", [{"op": "negate"}], chance=15)]},
    "play_to_the_crowd": {"while_active": [
        hold("attribute.luck", 2, {"units_near": {"side": "ally", "range": 3, "at_least": 2}}),
        hold("attribute.luck", 2, {"units_near": {"side": "enemy", "range": 3, "at_least": 2}})]},
    "heckle": {"aura": "heckle"},
    "cosmic_banana_peel": {"aura": "cosmic_banana_peel"},
    "comic_relief": {"aura": "comic_relief"},
    # Guile
    "gadgeteer": {"while_active": [hold("stat.oil_attacks", 1.5, mode="multiply")]},
    # Leadership
    "formation_discipline": {"aura": "formation_discipline"},
    "chain_of_command": {"while_active": splash(1, 50, school="leadership")},
    "command_presence": {"aura": "command_presence",
                         "triggers": [on("turn_start", [
                             {"op": "modify", "value": "pressure.air", "mode": "fortify", "amount": 2,
                              "to": "allies_in_area"}], radius=99)]},
    "the_company_you_keep": {"aura": "the_company_you_keep"},
    # Learning
    "know_the_pattern": {"aura": "know_the_pattern"},
    # Medicine
    "preventive_care": {"triggers": [on("applied", [
        {"op": "modify", "value": "resource.temp_hp", "mode": "restore", "to": "allies_in_area",
         "amount": pct("target.sheet.max_hp", 10)}], radius=99)]},
    "the_physician_of_the_dead": {"triggers": [on("ally_downed", [
        {"op": "resurrect", "tier": "revive", "hp_pct": 1, "to": "source"}], limit=ONCE_A_FIGHT)]},
    # Performance
    "misdirection": {"while_active": [
        hold("stat.dodge", 15, {"target_has_flag": "taunting"})]},
    "stage_fright": {"aura": "stage_fright"},
    "heckle_the_will": {"aura": "heckle_the_will"},
    "lift_the_chorus": {"while_active": splash(2, 50, school="performance")},
    "all_the_world_a_stage": {"triggers": [on("turn_start", [
        {"op": "modify", "value": "pressure.air", "mode": "fortify", "amount": 3, "to": "allies_in_area"},
        {"op": "modify", "value": "pressure.air", "mode": "drain", "amount": 3, "to": "enemies_in_area"}],
        {"units_near": {"side": "enemy", "range": 99, "at_least": 1}}, radius=99)]},
    # Yoga
    "inner_focus": {"while_active": [hold("stat.status_turns_taken", -1,
                                          applies_to={"polarity": "negative"})]},
    "aura_of_peace": {"aura": "aura_of_peace"},
})

STATUSES.update({
    "Stumbling": {"icon": "🍌", "polarity": "negative", "categories": ["mental"],
                  "scope": "combat", "duration": {"kind": "turns", "base": 1},
                  "stacking": {"mode": "refresh"},
                  "while_active": [hold("stat.movement", 1, mode="drain"),
                                   hold("stat.armor", pct("target.sheet.armor", 5), mode="drain")],
                  "description": "Something on the ground that was not there a moment ago."},
})

AURAS.update({
    "heckle": {"name": "Heckle", **FOES_ALL,
               "while_inside": [hold("stat.accuracy", 15, {"any_of": [
                   {"target_has_status": "Taunt"}, {"target_has_status": "Confused"}]}, mode="drain")]},
    "cosmic_banana_peel": {"name": "Cosmic Banana Peel", **FOES_ALL,
                           "while_inside": [nameless(apply("Stumbling", 1, chance=10))]},
    "comic_relief": {"name": "Comic Relief", "radius": 3, "affects": "allies", "self_included": True,
                     "one_source": True,
                     "while_inside": [hold("stat.crit_taken", 0.8, mode="multiply")]},
    "formation_discipline": {"name": "Formation Discipline", "radius": 1, "affects": "allies",
                             "one_source": True,
                             "while_inside": [hold("stat.armor", pct("target.sheet.armor", 5)),
                                              hold("resist.all", 5)]},
    "command_presence": {"name": "Command Presence", **FRIENDS_ALL,
                         "while_inside": [hold("stat.accuracy", 5), hold("resist.all", 5)]},
    "the_company_you_keep": {"name": "The Company You Keep", "radius": 99, "affects": "allies",
                             "one_source": True,
                             "while_inside": [hold(v, 2) for v in DERIVED_PLUS_2]},
    "know_the_pattern": {"name": "Know the Pattern", **FRIENDS_ALL,
                         "while_inside": [hold("stat.accuracy", 10, {"against": [{"examined": True}]})]},
    "stage_fright": {"name": "Stage Fright", **FOES_ALL,
                     "while_inside": [hold("stat.initiative", 3, {"any_of": [
                         {"target_has_status": "Feared"}, {"target_has_status": "Demoralized"}]},
                         mode="drain")]},
    "heckle_the_will": {"name": "Heckle the Will", **FOES_ALL,
                        "while_inside": [nameless(apply("Stunned", 1, chance=20,
                            **{"if": [{"target_has_status": "Demoralized"}]}))]},
    "aura_of_peace": {"name": "Aura of Peace", "radius": 2, "affects": "enemies", "one_source": True,
                      "while_inside": [nameless(apply("Pacified", 2, chance=33,
                          save={"stat": "focus", "tier": "medium"}, on_save="fail",
                          **{"if": [{"target_lacks": "Pacified"}]}))]},
})


# ── Task 6: alchemy, smithing, trade, thievery, logistics, persuasion ────────
# The world halves: party-wide world. values, each the best member's
# (CharacterSystem.party_world_value), read where that system decides.
def world(name, amount, mode="fortify"):
    return hold("world." + name, amount, mode=mode)


PERKS.update({
    # Trade
    "merchant_prince": {"effects": [world("shop_price_pct", 10)]},
    "preferred_customer": {"effects": [world("restock_rate_pct", 50)]},
    "hired_help": {"effects": [world("mercenary_cost_pct", 15, mode="drain")]},
    "diversified_portfolio": {"effects": [world("investment_slots", 2),
                                          world("investment_return_pct", 50)]},
    "trade_empire": {"effects": [world("daily_gold_pct", 3), world("daily_gold_min", 50)]},
    # Logistics
    "quartermaster": {"effects": [world("wear_pct", 30, mode="drain")]},
    "efficient_packing": {"effects": [hold("stat.weight_limit", 20)]},
    "hurry_betrays_distraction": {"triggers": [on("applied", [
        {"op": "modify", "value": "resource.stamina", "mode": "restore", "to": "allies_in_area",
         "amount": pct("target.sheet.max_stamina", 5)},
        {"op": "modify", "value": "resource.mana", "mode": "restore", "to": "allies_in_area",
         "amount": pct("target.sheet.max_mana", 5)}], radius=99)]},
    # Thievery
    "opportunistic_grab": {"while_active": [hold("stat.loot_chance_pct", 20)]},
    # Alchemy
    "persistent_coating": {"while_active": [hold("stat.oil_attacks", 1.25, mode="multiply")]},
})


# ── Task 7: the cross perks (and Task 4's summon auras, built here) ─────────
PERKS.update({
    "axe_and_board": {"while_active": [hold("stat.blow_damage", 1.1, "wielding_axe",
        {"against": [{"target_has_status": "Stunned"}]}, mode="multiply")]},
    "field_commander": {"aura": "field_commander"},
    "flame_adept": {"while_active": [
        hold("stat.spell_damage", 1.15, mode="multiply", applies_to={"damage_type": "fire"}),
        hold("resist.Feared", 100), hold("resist.Demoralized", 100),
        hold("stat.status_turns", 1, applies_to={"school": "leadership"})]},
    "know_your_enemy": {"aura": "know_your_enemy"},
    "phalanx_fighter": {"aura": "phalanx_fighter"},
    "sacred_authority": {
        "while_active": [hold("stat.spell_healing", 1.25, mode="multiply", applies_to={"tag": "aoe"})],
        "triggers": [on("spell_lands", [apply("Emboldened", 1, to="source")], {"spell_did": "heal"})]},
    "stone_covenant": {"while_active": [hold("stat.status_turns", 2, applies_to={"tag": "defensive"})]},
    "storm_summoner": {"aura": "storm_summoner"},
    "supply_chain": {"effects": [world("restock_rate_pct", 50)]},
    "tactical_adaptation": {"aura": "tactical_adaptation"},
    "tide_adept": {"while_active": [hold("stat.spell_healing", 1.15, mode="multiply"),
                                    hold("stat.healing_taken", 1.15, mode="multiply"),
                                    hold("resist.ice", 20)]},
    "void_adept": {"while_active": [hold("stat.mana_cost_pct", -15, applies_to={"school": "space"})]},
    "void_necromancy": {"while_active": [hold("stat.status_turns", 1, applies_to={"polarity": "negative"})]},
    "war_chant": {"while_active": [hold("stat.status_turns", 1, applies_to={"school": "performance"})]},
    # Task 4, waiting on summon auras until now
    "host_of_the_winds": {"aura": "host_of_the_winds"},
    "spreading_flame": {"aura": "spreading_flame"},
})

STATUSES.update({
    "Emboldened": {"icon": "✊", "polarity": "positive", "categories": ["magical"],
                   "scope": "combat", "duration": {"kind": "attacks", "base": 1},
                   "stacking": {"mode": "refresh"},
                   "while_active": [hold("stat.blow_damage", 1.1, mode="multiply")],
                   "description": "Mended, and minded to answer for it."},
})

WORN = {"worn_by": "summons", "one_source": False}
AURAS.update({
    "field_commander": {"name": "Field Commander", **FRIENDS_ALL,
                        "while_inside": [hold("stat.movement", 1, {"round_at_most": 1})]},
    "know_your_enemy": {"name": "Know Your Enemy", **FOES_ALL,
                        "while_inside": [hold("stat.physical_damage_taken", 1.1, {"examined": True},
                                              mode="multiply"),
                                         hold("stat.magic_damage_taken", 1.1, {"examined": True},
                                              mode="multiply")]},
    "phalanx_fighter": {"name": "Phalanx Fighter", "radius": 1, "affects": "allies", "one_source": True,
                        "while_inside": [hold("stat.armor", pct("target.sheet.armor", 15),
                                              "wielding_spear", "wielding_shield")]},
    "tactical_adaptation": {"name": "Tactical Adaptation", **FRIENDS_ALL,
                            "while_inside": [hold("stat.accuracy", 5, {"none_of": [{"round_at_most": 1}]}),
                                             hold("stat.dodge", 5, {"none_of": [{"round_at_most": 1}]})]},
    "storm_summoner": {"name": "Storm Summoner", "radius": 1, "affects": "enemies", **WORN,
                       "while_inside": [{"op": "damage", "type": "lightning",
                                         "amount": pct("caster.sheet.spellpower", 10)}]},
    "host_of_the_winds": {"name": "Host of the Winds", "radius": 2, "affects": "allies",
                          "summon_school": "air", **WORN,
                          "while_inside": [hold("stat.dodge", 5), hold("stat.initiative", 2)]},
    "spreading_flame": {"name": "Spreading Flame", "radius": 1, "affects": "enemies",
                        "summon_school": "fire", **WORN,
                        "while_inside": [{"op": "damage", "type": "fire", "amount": 2}]},
})


def _write(path: Path, data, text: str) -> bool:
    out = canonical_dumps(data, detect_indent(text))
    if out == text:
        return False
    path.write_text(out, encoding="utf-8")
    return True


def main() -> None:
    write = "--write" in sys.argv
    perks_path = ROOT / "resources/data/perks.json"
    text = perks_path.read_text(encoding="utf-8")
    perks = json.loads(text)
    changed = 0
    for pid, body in PERKS.items():
        sec = "skill_perks" if pid in perks["skill_perks"] else "cross_perks"
        perk = perks[sec].get(pid)
        if perk is None:
            sys.exit(f"no perk {pid}")
        before = {k: perk.get(k) for k in MECHANICS}
        for k in MECHANICS:
            perk.pop(k, None)
        perk.update(json.loads(json.dumps(body)))
        if before != {k: perk.get(k) for k in MECHANICS}:
            changed += 1
    st_path = ROOT / "resources/data/statuses.json"
    st_text = st_path.read_text(encoding="utf-8")
    statuses = json.loads(st_text)
    by_name = {s["name"]: i for i, s in enumerate(statuses["statuses"])}
    for name, body in STATUSES.items():
        row = {"name": name, **json.loads(json.dumps(body))}
        if name in by_name:
            statuses["statuses"][by_name[name]] = row
        else:
            statuses["statuses"].append(row)
    au_path = ROOT / "resources/data/auras.json"
    au_text = au_path.read_text(encoding="utf-8")
    auras = json.loads(au_text)
    for aid, body in AURAS.items():
        auras["auras"][aid] = json.loads(json.dumps(body))
    print(f"{len(PERKS)} perks in the table ({changed} would change), "
          f"{len(STATUSES)} statuses, {len(AURAS)} auras")
    if write:
        wrote = [p.name for p, d, t in ((perks_path, perks, text), (st_path, statuses, st_text),
                                        (au_path, auras, au_text)) if _write(p, d, t)]
        print("wrote", ", ".join(wrote) or "nothing")


if __name__ == "__main__":
    main()
