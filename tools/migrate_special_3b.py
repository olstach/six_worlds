#!/usr/bin/env python3
"""Stage 3b: retire every spell's `special` block (spec 10.6, "After 3b
`special` is gone and the validator rejects it").

Each of the 247 keys left in `special` goes one of four ways, decided per
spell in the table below:

  drop     stale. The spell's status, damage type or zone already does what
           the key says (Precision's `accuracy_bonus`: Precision's status
           gives +10 accuracy), or a compound damage type already is the
           split (`damage_split` on a `fire_black` spell).
  note     flavour, or a description of a summon's behaviour that belongs to
           its template. Kept in the spell's `notes`, which the game never
           reads.
  unbuilt  a real mechanic nothing builds yet. Kept in `notes` with the word
           "Unbuilt", and listed in TODO.md. Chains, moving projectiles and
           status spread are stage 3c (delivery and propagation).
  built    made real here, in the effect language, by the `edit` function
           of that spell. The numbers new to the game are placeholders,
           listed in docs/plans/SPELL_REVIEW_2026-11.md section 7.

Dry run by default; --write applies. Re-running after --write does nothing,
because no spell has a `special` any more.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPELLS = ROOT / "resources/data/spells.json"


# ── Helpers for the `edit` functions ─────────────────────────────────────────

def first(spell, op, **match):
    """The first effect with this op whose fields match."""
    for e in spell["effects"]:
        if e.get("op") == op and all(e.get(k) == v for k, v in match.items()):
            return e
    raise KeyError(f"{spell['name']}: no {op} {match}")


def status_effect(spell, name):
    return first(spell, "status", action="apply", status=name)


def chance(name, pct):
    """The status `name` lands `pct`% of the time instead of always."""
    def edit(spell):
        status_effect(spell, name)["chance"] = pct
    return edit


def bonus_vs(tags):
    def edit(spell):
        first(spell, "damage")["bonus_vs"] = dict(tags)
    return edit


def both(*edits):
    def edit(spell):
        for e in edits:
            e(spell)
    return edit


def side_split(spell):
    """A global spell that hurts its enemies and heals its allies. It
    declared no `eligible`, so it read as "enemy": the heal landed on the
    enemies and the allies got nothing."""
    spell["target"]["eligible"] = "all"
    for e in spell["effects"]:
        if e.get("op") == "damage":
            e["if"] = [{"target_side": "enemy"}]
        elif e.get("op") == "heal" or (e.get("op") == "status" and e.get("action") == "remove"):
            e["if"] = [{"target_side": "ally"}]


def restore_stamina(pct):
    def edit(spell):
        spell["effects"].append({"op": "modify", "value": "resource.stamina", "mode": "restore",
                                 "amount": {"pct_of": "target.max_stamina", "value": pct}})
    return edit


# ── The table ────────────────────────────────────────────────────────────────
# spell key -> {"drop": [keys], "note": {key: text}, "unbuilt": {key: text},
#               "built": [keys], "edit": function}
# Every key of the spell's `special` must appear in exactly one of the lists,
# or the script stops: nothing is lost by accident.

FREEZE = "Frozen"
STUN = "Stunned"

TABLE = {
    "mudra_of_touching_the_earth": {
        "built": ["damages_all_enemies", "heals_all_allies"], "edit": side_split,
        "unbuilt": {"destroys_random_obstacles": "it should also break a few obstacles on the field"}},
    "insect_swarm": {"drop": ["disrupts_concentration", "triggers_focus_save"]},
    "bone_spike": {"built": ["bonus_damage_vs_living"], "edit": bonus_vs({"living": 1.3}),
                   "note": {"erupts_from_ground": "the spike erupts from the ground"}},
    "blighted_ground": {"drop": ["poisons"],
                        "unbuilt": {"debuffs_all_stats": "it should also lower every stat of whoever stands in it"}},
    "spore_explosion": {
        "built": ["effect_on_living"],
        "edit": lambda s: s["effects"].append({"op": "status", "action": "apply", "status": "Infected",
                                               "if": [{"target_is": "living"}]}),
        "unbuilt": {"effect_on_corpse": "a corpse in the blast should rise as a Fungal Zombie"}},
    "mud": {"drop": ["slows_movement"]},
    "dampening_aura": {"unbuilt": {"extinguishes_burning": "the aura should put out Burning on allies inside it"}},
    "sheets_of_ice": {"built": ["summon_count"],
                      "edit": lambda s: first(s, "summon").__setitem__("count", 3),
                      "drop": ["summon_hp"]},
    "ice_totem": {"note": {"attacks_with": "the totem attacks with Ice Bolt", "freeze_chance": "and can freeze"}},
    "ghost_shoal": {"drop": ["status_duration_range", "status_scales_with"]},
    "flash_freeze": {"drop": ["freeze_chance"]},
    "ice_bolt": {"built": ["freeze_chance"], "edit": chance(FREEZE, 25)},
    "hail_storm": {"built": ["freeze_chance"], "edit": chance(FREEZE, 25)},
    "blizzard": {"built": ["freeze_chance"], "edit": chance(FREEZE, 30)},
    "cone_of_frost": {"built": ["freeze_chance"], "edit": chance(FREEZE, 30)},
    "ice_age": {"built": ["freeze_chance"], "edit": chance(FREEZE, 50)},
    "poison_skin": {"drop": ["poisons_melee_attackers"]},
    "festering_wound": {"drop": ["damage_increases_each_turn"]},
    "miasma": {"drop": ["cloud_effect"],
               "unbuilt": {"heavy_sinks_to_low_ground": "the heavy cloud should sink to low ground"}},
    "wilting_curse": {"drop": ["immune"],
                      "unbuilt": {"damage_multiplier_water_creatures": "x2 against water creatures, once creatures carry a water tag"}},
    "plague_waters": {"unbuilt": {"spreads_to_adjacent_enemies_each_turn": "the disease should spread to adjacent enemies each turn (3c: propagation)"}},
    "vajra_strike": {"note": {"visual": "visual: a vajra falls like a meteor"}},
    "vajra_binding": {"note": {"visual": "visual: vajra chains"}},
    "vajra_rain": {"note": {"visual": "visual: a rain of vajras"}},
    "fan_the_flames": {"drop": ["effect"]},
    "magnetizing_aura": {"drop": ["triggers_on", "effect"]},
    "smoke_form": {"drop": ["evasion_bonus", "can_move_through_enemies"]},
    "dominate": {"unbuilt": {"on_success": "a dominated enemy should join the party for good"}},
    "ember": {"unbuilt": {"requires": "it should only work on a target that was Burning in the last 2 turns"}},
    "smoke_cloud": {"built": ["blocks_line_of_sight"],
                    "edit": lambda s: s["effects"].append({"op": "terrain", "place": "smoke"})},
    "spontaneous_combustion": {"drop": ["requires_status", "removes_status", "damage_scales_with"]},
    "choking_smoke": {"unbuilt": {"enhanced_in_smoke": "it should be stronger on a target standing in smoke"}},
    "searing_orb": {"unbuilt": {"persistent_projectile": "the orb should travel slowly across the field (3c: delivery)",
                                "moves_slowly": "", "damages_each_turn": "burning what it passes each turn"}},
    "sunbeam": {"drop": ["damage_split"]},
    "sunrise": {"built": ["damages_all_enemies", "heals_all_allies"], "edit": side_split},
    "cursed_flame": {"drop": ["damage_split"]},
    "witch_fire": {"unbuilt": {"spreads_to_debuffed_targets": "the fire should spread to debuffed and cursed enemies (3c: propagation)",
                               "spreads_to_cursed_targets": ""}},
    "soul_burn": {"built": ["damage_scales_with_debuffs_on_target"],
                  "edit": lambda s: first(s, "damage").__setitem__("scale", {"per": "debuff_on_target", "amount": 10})},
    "balefire": {"drop": ["damage_split", "corpse_destroyed"], "built": ["prevents_resurrection"],
                 "edit": lambda s: s["effects"].append({"op": "corpse", "action": "destroy"})},
    "hellfire": {"drop": ["damage_split", "blinding_effect"]},
    "electrify_weapon": {"drop": ["adds_air_damage", "stun_chance"]},
    "precision": {"drop": ["range_bonus", "accuracy_bonus", "critical_bonus"]},
    "fly": {"drop": ["immune_to_melee"]},
    "storm_lord": {"drop": ["lightning_aura_damages_attackers", "grants_flight", "immune_to_ranged"]},
    "shocking_grasp": {"built": ["stun_chance", "melee_range"],
                       "edit": both(chance(STUN, 35), lambda s: s["target"].__setitem__("range", "melee"))},
    "blessed_shot": {"drop": ["next_ranged_guaranteed_hit", "damage_boost", "critical_boost"]},
    "thunderclap": {"built": ["stun_chance"], "edit": chance(STUN, 25)},
    "lightning": {"built": ["stun_chance"], "edit": chance(STUN, 25), "drop": ["high_damage"]},
    "ball_lightning": {"built": ["stun_chance"], "edit": chance(STUN, 25),
                       "unbuilt": {"persistent_projectile": "the ball should roll across the field, hurting what it passes and exploding (radius 2) on an obstacle or when it ends (3c: delivery)",
                                   "damages_as_it_passes": "", "explodes_on_obstacle_or_duration_end": "",
                                   "explosion_aoe": ""}},
    "chain_lightning": {"built": ["stun_chance"], "edit": chance(STUN, 25),
                        "unbuilt": {"chains_to_nearby_enemies": "it should jump to nearby enemies, a number set by spellpower, 15% weaker each jump (3c: propagation)",
                                    "chain_count": "", "damage_reduction_per_chain": ""}},
    "lightning_form": {"drop": ["grants_flight", "lightning_aura_damages_and_stuns"]},
    "thunderstorm": {"built": ["stun_chance"], "edit": chance(STUN, 25), "drop": ["high_damage"]},
    "phase_wind": {"drop": ["allies_in_area_gain_phasing"],
                   "note": {"physical_negation_25_percent": "once meant to negate 25% of physical hits; the status gives +15 dodge"}},
    "gentle_breeze": {"built": ["restores_stamina"], "edit": restore_stamina(100)},
    "clear_air": {"built": ["removes_cloud_effects"],
                  "edit": lambda s: s["effects"].append({"op": "terrain", "clear": ["smoke", "poison"], "clouds": True})},
    "stinking_cloud": {"drop": ["cloud_effect", "stuns_in_area"]},
    "steal_air": {"built": ["drains_stamina"],
                  "edit": lambda s: s["effects"].append({"op": "modify", "value": "resource.stamina",
                                                         "mode": "absorb", "amount": 20})},
    "poisonous_cloud": {"drop": ["cloud_effect", "damages_and_poisons_in_area"]},
    "deathfog": {"drop": ["cloud_effect"]},
    "chameleon": {"drop": ["sneak_bonus"]},
    "decoy": {"built": ["creates_illusion", "draws_attacks", "hp_scales_with_spellpower"],
              "edit": lambda s: s["effects"].append({"op": "summon", "as": "Decoy"})},
    "magic_shield": {"drop": ["spell_damage_reduction"]},
    "blur": {"drop": ["dodge_bonus", "attacks_have_miss_chance"]},
    "mirror_image": {"unbuilt": {"creates_illusory_copies": "the copies should be units of their own, a number set by spellpower, each taking a hit",
                                 "copies_absorb_attacks": "", "copy_count": ""}},
    "magic_mirror": {"drop": ["spell_reflect_chance"],
                     "note": {"reflect_chance_calculation": "once meant: reflect chance from caster's spellpower against the enemy's; the status reflects 50%"}},
    "mantric_armor": {"drop": ["hp_shield", "elemental_resistance", "must_destroy_before_damage"]},
    "false_terrain": {"unbuilt": {"disguises_terrain": "it should disguise terrain, hide traps and raise fake walls (needs an illusion layer on the grid)",
                                  "can_hide_traps": "", "can_create_fake_walls": ""}},
    "dimensional_anchor": {"drop": ["prevents_fleeing"]},
    "trickster_mask": {"note": {"low_hp": "low HP, high dodge, blinks around, casts control and mental spells",
                                "high_dodge": "", "blinks_around": "", "casts_cc_and_mental_spells": ""}},
    "puppet": {"note": {"casts_white_and_black_spells": "casts White and Black spells; a creepy circus feel",
                        "creepy_circus_vibe": ""}},
    "nailing_dagger": {"note": {"phurba_spirit": "a phurba spirit that pins enemies", "pins_enemies": ""}},
    "eldritch_spawn": {"note": {"tentacles_and_eyes": "tentacles and eyes, from the outer night", "from_outer_night": ""}},
    "mass_of_masks": {"note": {"multiple_trickster_masks": "several Trickster Masks"}},
    "troupe_of_puppets": {"note": {"multiple_puppets": "several Puppets; a creepy circus feel", "creepy_circus_vibe": ""}},
    "dagger_swarm": {"note": {"multiple_daggers": "many daggers that attack enemies", "attack_enemies": ""}},
    "eldritch_guardian": {"note": {"powerful_outer_being": "a powerful being from outside, Rahula-like", "rahula_like": ""}},
    "magic_missile": {"drop": ["guaranteed_hit", "reliable_damage"]},
    "nail_the_shadow": {"drop": ["pins_shadow", "damage_if_move"]},
    "mana_flare": {"built": ["drains_mana", "damage_based_on_mana_drained"],
                   "edit": lambda s: s["effects"].extend([
                       {"op": "damage", "type": "space", "plain": True,
                        "amount": {"from": "target.resource.mana", "pct": 50, "round": "down", "cap": 40}},
                       {"op": "modify", "value": "resource.mana", "mode": "absorb",
                        "amount": {"from": "target.resource.mana", "pct": 50, "round": "down", "cap": 40}}])},
    "stake_the_threshold": {"unbuilt": {"place_dagger_barrier": "the daggers should stay as a barrier that hurts and slows enemies who cross it (a zone, as Vine Trap)",
                                        "enemies_crossing_damaged_and_slowed": ""}},
    "phasing": {"drop": ["physical_damage_negation_chance"]},
    "phantasm": {"drop": ["illusion_of_fear"]},
    "banishing_stake": {"built": ["bonus_damage_to_spirits_demons", "instantly_destroys_summons"],
                        "edit": both(bonus_vs({"incorporeal": 1.5, "devil": 1.5, "demon": 1.5}),
                                     lambda s: s["effects"].append({"op": "kill", "if": [{"target_is": "summon"}]}))},
    "wrathful_binding": {"drop": ["continuous_damage", "prevents_teleport_flee"],
                         "note": {"dagger_orbits_target": "visual: a dagger orbits the target"}},
    "spellstrike": {"built": ["strips_magical_defenses", "removes_buffs", "damage_per_buff_removed"],
                    "edit": both(lambda s: first(s, "damage").__setitem__("scale", {"per": "buff_on_target", "amount": 10}),
                                 lambda s: s["effects"].append({"op": "status", "action": "remove",
                                                                "select": {"tag": "positive"}}))},
    "shimmer": {"drop": ["minor_dodge_bonus"],
                "unbuilt": {"attackers_briefly_dazzled": "attackers should be briefly dazzled"}},
    "sanctuary": {"drop": ["cannot_be_targeted", "cannot_target_enemies", "breaks_on_offensive_action"]},
    "void_stare": {"drop": ["fear_chance"]},
    "mamo": {"note": {"casts_black_and_space_spells": "casts Black, Space and poison spells; associated with disease",
                      "casts_poison_spells": "", "associated_with_disease": ""}},
    "encourage": {"drop": ["initiative_bonus"]},
    "pacify": {"drop": ["chance_to_disengage"]},
    "bless": {"drop": ["attack_bonus", "defense_bonus"]},
    "regeneration": {"drop": ["heal_per_turn"]},
    "mirth": {"drop": ["initiative_bonus", "speed_bonus", "damage_bonus"]},
    "song_of_peace": {"drop": ["stronger_pacify", "affects_all_enemies"]},
    "divine_inspiration": {"drop": ["considerable_bonus"],
                           "note": {"buffs_two_highest_stats": "once meant to raise the target's two highest stats; the status gives damage and spellpower"}},
    "divine_champion": {"drop": ["buffs_all_stats", "considerable_bonus"]},
    "guiding_light": {"note": {"provides_vision": "a light that lets the party see"}},
    "kinnara": {"note": {"man_bird_hybrid": "a bird-bodied celestial musician: fast, defensive, supports allies",
                         "fast": "", "defensive_fighter": "", "support_abilities": ""}},
    "godling": {"note": {"flying": "a flying, luminous humanoid white mage that does not fight and dissolves into light",
                         "support_white_mage": "", "does_not_fight": "", "luminous_humanoid": "",
                         "dissipates_into_light": ""}},
    "symbol_of_healing": {"note": {"static": "a fixed symbol with a healing aura", "healing_aura": ""}},
    "host_of_kinnaras": {"note": {"multiple_kinnaras": "several Kinnaras: healing, ranged and melee",
                                  "healing": "", "ranged": "", "melee": ""}},
    "avenger": {"note": {"powerful_fighter": "a powerful fighter dealing White damage", "white_damage": ""}},
    "smite": {"built": ["bonus_damage_vs_undead_demons"],
              "edit": bonus_vs({"undead": 1.5, "devil": 1.5, "demon": 1.5})},
    "turn_undead": {"drop": ["fears_strong_undead"],
                    "note": {"respects_undead_allies": "undead allies are spared (it targets undead enemies)"},
                    "unbuilt": {"destroys_weak_undead": "weak undead should be destroyed outright"}},
    "holy_light": {"built": ["bonus_damage_vs_undead_demons"],
                   "edit": bonus_vs({"undead": 1.5, "devil": 1.5, "demon": 1.5})},
    "divine_wrath": {"built": ["devastating_vs_undead_demons"],
                     "edit": bonus_vs({"undead": 2.0, "devil": 2.0, "demon": 2.0})},
    "ancestral_guidance": {"drop": ["awareness_bonus", "focus_bonus"]},
    "ancestral_spirit": {"note": {"honored_dead": "one of the honoured dead, fighting in support", "support_fighter": ""}},
    "death_rites": {"built": ["lays_corpse_to_rest", "prevents_raising_as_undead", "buffs_nearby_allies"],
                    "edit": lambda s: (status_effect(s, "Ancestors_Blessing").__setitem__("to", "party"),
                                       s["effects"].insert(0, {"op": "corpse", "action": "destroy"}))},
    "lifelink": {"drop": ["heal_50_percent_of_damage_dealt"]},
    "funeral_pyre": {"drop": ["corpse_disappears", "white_fire_explosion"],
                     "built": ["prevents_resurrection", "damages_all_enemies_in_aoe", "bonus_damage_vs_undead"],
                     "edit": lambda s: (first(s, "damage").update({"to": "enemies_in_area", "bonus_vs": {"undead": 1.5}}),
                                        s["effects"].insert(0, {"op": "corpse", "action": "destroy"}))},
    "ancestral_vengeance": {"drop": ["triggers_when_ally_dies", "attack_damage_buff"]},
    "ancestral_guardian": {"note": {"powerful_ancestor": "a powerful, protective ancestor", "protective": ""}},
    "karmic_bond": {"drop": ["links_two_allies", "share_healing_received", "both_get_75_percent"]},
    "honored_dead": {"note": {"host_of_ancestors": "a host of ancestors, the spirits strengthened", "buffed_spirits": ""}},
    "eternal_vow": {"drop": ["when_target_dies", "return_next_turn", "return_with_20_percent_hp"]},
    "blood_hunger": {"drop": ["lifesteal_on_attacks"]},
    "shadow_cloak": {"drop": ["dodge_bonus"], "built": ["stealth_bonus"]},   # Shadow_Cloaked: enters_stealth
    "pervasive_rot": {"drop": ["debuff_all_attributes"]},
    "imp": {"note": {"flying": "flying, hard to hit, weak and annoying", "high_dodge": "", "low_damage": "", "annoying": ""}},
    "vampire_bats": {"note": {"swarm": "a swarm that drinks blood", "lifesteal": ""}},
    "vetala": {"note": {"casts_black_magic": "casts Black, Fire and random-element spells; its attack drinks life",
                        "casts_fire_magic": "", "casts_random_element": "", "vampiric_attack": ""}},
    "mara": {"note": {"casts_black_magic": "casts Black and Space spells: mental manipulation, illusions, and calls weaker black creatures",
                      "casts_space_magic": "", "mental_manipulation": "", "illusions": "",
                      "summons_weaker_black_creatures": ""}},
    "undead_yogi": {"note": {"casts_black_magic": "a lich-like vengeful spirit casting Black and elemental spells",
                             "casts_variety_of_elemental_spells": "", "powerful_vengeful_spirit": "", "lich_like": ""}},
    "daughter_of_mara": {"note": {"charms": "charms, dominates, debuffs the mind, casts illusions",
                                  "dominates": "", "mental_debuffs": "", "illusions": ""}},
    "imp_collector": {"note": {"constantly_spawns_imps": "it keeps spawning Imps"}},
    "death_bolt": {"unbuilt": {"if_kills_raise_as_zombie": "a target it kills should rise as a Zombie on the caster's side"}},
    "behind_you": {"note": {"assassin_setup": "sets up an assassination"}},
    "life_drain": {"built": ["heal_for_damage_dealt"],
                   "edit": lambda s: first(s, "damage").__setitem__("drain", 100)},
    "exploit_weakness": {"built": ["bonus_damage_per_debuff_on_target"],
                         "edit": lambda s: first(s, "damage").__setitem__("scale", {"per": "debuff_on_target", "amount": 15})},
    "death_shock": {"unbuilt": {"if_kills_chain_to_next_target": "if it kills, it should strike the next enemy for the same damage (3c: propagation)",
                                "same_damage_to_next": ""}},
    "black_lightning": {"drop": ["blinds", "less_damage_than_normal_lightning"],
                        "note": {"like_lightning_but_black": "lightning, but Black"}},
    "crystal_light": {"built": ["dispels_all_battlefield"],
                      "edit": lambda s: (s["target"].__setitem__("eligible", "all"),
                                         s["effects"].extend([
                                             {"op": "status", "action": "remove", "select": {"names": [
                                                 "Invisible", "Blurred", "Shadow_Cloaked", "Smoke_Form", "Chameleon",
                                                 "Shimmering", "Phasing", "Mirror_Images"]}},
                                             {"op": "status", "action": "apply", "status": "Revealed", "duration": 1}]))},
    "fragrant_sauna": {"built": ["restore_stamina_full"], "edit": restore_stamina(100)},
    "cloud_gate": {"built": ["teleport_target"], "drop": ["affects_party"],
                   "edit": lambda s: s.__setitem__("translocate", {"how": "sanctuary"})},
    "vision_of_reality": {"built": ["heals_all_allies", "cleanses_all_allies", "applies_rainbow_orb_to_all_enemies"],
                          "edit": "rainbow"},
    "rainbow_cloak": {"note": {"elemental_resistance_all_pct": "once meant: 50% elemental resistance and a 10% chance to reflect 50% of damage; the status gives +15 dodge and +15% magic resistance",
                               "reflect_chance_pct": "", "reflect_damage_pct": ""}},
    "blazing_and_dripping": {"built": ["fire_resist_pct", "water_resist_pct"],
                             "edit": lambda s: s["effects"].append({"op": "status", "action": "apply",
                                                                    "status": "Blazing_and_Dripping",
                                                                    "duration": "spellpower"})},
    "divine_eye": {"built": ["see_through_stealth", "range_bonus_pct"],
                   "edit": lambda s: s["effects"].append({"op": "status", "action": "apply",
                                                          "status": "True_Sight", "duration": "combat"})},
    "bitter_word": {"drop": ["silence_chance"]},
    "mark_for_death": {"drop": ["next_hit_damage_bonus_pct", "consumed_on_hit", "note"]},
    "healers_touch": {"built": ["restore_stamina_percent"], "drop": ["note"], "edit": restore_stamina(20)},
    "burrow": {"unbuilt": {"melee_attack_on_emerge": "it should make a free melee attack when it surfaces"}},
}


def rainbow_edit(spell, spells):
    """Vision of Reality: heals and cleanses the allies, and every enemy is
    struck as by a Rainbow Orb. It targeted everyone and did all three to
    everyone, enemies healed and cleansed with the rest."""
    spell["target"]["eligible"] = "all"
    for e in spell["effects"]:
        e["if"] = [{"target_side": "ally"}]
    for e in spells["rainbow_orb"]["effects"]:
        copy = json.loads(json.dumps(e))
        copy["if"] = copy.get("if", []) + [{"target_side": "enemy"}]
        spell["effects"].append(copy)


def note_text(spell_key, entry):
    parts = []
    for key, text in entry.get("note", {}).items():
        if text:
            parts.append(text)
    flavour = "; ".join(parts)
    unbuilt = [t for t in entry.get("unbuilt", {}).values() if t]
    out = []
    if flavour:
        out.append(flavour[0].upper() + flavour[1:] + ".")
    for t in unbuilt:
        out.append("Unbuilt: " + t + ".")
    return " ".join(out)


def main(write):
    data = json.loads(SPELLS.read_text(encoding="utf-8"))
    spells = data["spells"] if "spells" in data else data
    problems = []
    changed = 0
    for key, spell in spells.items():
        if key.startswith("_") or not isinstance(spell, dict) or "special" not in spell:
            continue
        entry = TABLE.get(key)
        if entry is None:
            problems.append(f"{key}: not in the table")
            continue
        listed = set(entry.get("drop", [])) | set(entry.get("built", [])) \
            | set(entry.get("note", {})) | set(entry.get("unbuilt", {}))
        special = set(spell["special"])
        if listed != special:
            problems.append(f"{key}: table {sorted(listed)} != special {sorted(special)}")
            continue
        edit = entry.get("edit")
        if edit == "rainbow":
            rainbow_edit(spell, spells)
        elif edit is not None:
            edit(spell)
        text = note_text(key, entry)
        if text:
            old = spell.get("notes", "")
            spell["notes"] = (old + " " + text).strip() if old else text
        del spell["special"]
        changed += 1
    for p in problems:
        print("PROBLEM", p)
    print(f"{changed} spells lose their special block"
          + ("" if write else " (dry run; --write applies)"))
    if problems:
        sys.exit(1)
    if write:
        SPELLS.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main("--write" in sys.argv)
