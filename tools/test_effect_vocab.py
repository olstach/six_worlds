# tools/test_effect_vocab.py
# The Python mirror of scripts/effects/effect_vocab.gd. The nine valid and nine
# invalid effects are the same ones tools/verify_effects.gd checks in GDScript,
# so the two validators are held to one standard.
import json, os, sys, unittest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from effect_check import check_item, check_effect, check_effects, check_status, check_aura, check_zone, check_spell, SAVE_TIERS, VOCAB_SAVE_TIERS, SAVE_STATS, SAVE_ATTRIBUTES, AREA_SHAPES, OPS_PY, MODES_PY, FLAGS as FLAGS_PY

VALID = [
    {"op": "damage", "amount": 20, "type": "fire"},
    {"op": "damage", "amount": 30, "type": {"fire": 0.5, "black": 0.5}},
    {"op": "heal", "amount": "full"},
    {"op": "modify", "value": "attribute.strength", "mode": "fortify", "amount": 3},
    {"op": "modify", "value": "resource.mana", "mode": "absorb",
     "amount": {"base": 10, "per_spellpower": 0.5}},
    {"op": "modify", "value": "stat.movement", "mode": "set", "amount": 0},
    {"op": "modify", "value": "attribute.focus", "mode": "damage", "amount": 2,
     "cleared_by": [{"rest": "full"}, {"heal": {"school": "white", "min_level": 5}}]},
    {"op": "status", "action": "apply", "status": "Burning", "chance": 50},
    {"op": "kill", "save": {"stat": "constitution", "tier": "hard"}, "on_save": "fail"},
]

INVALID = {
    "unknown op": {"op": "explode"},
    "unknown namespace": {"op": "modify", "value": "mood.happy", "mode": "fortify", "amount": 1},
    "unknown attribute": {"op": "modify", "value": "attribute.wisdom", "mode": "fortify", "amount": 1},
    "mode not allowed for namespace": {"op": "modify", "value": "resource.hp", "mode": "fortify", "amount": 5},
    "unknown status": {"op": "status", "action": "apply", "status": "Not_A_Status"},
    "unknown shared field": {"op": "heal", "amount": 5, "chanse": 50},
    "unknown condition": {"op": "heal", "amount": 5, "if": ["on_a_tuesday"]},
    "unknown cleared_by kind": {"op": "modify", "value": "attribute.focus", "mode": "damage",
                                "amount": 1, "cleared_by": [{"prayer": True}]},
    "damage-type split not summing to 1": {"op": "damage", "amount": 10, "type": {"fire": 0.5, "black": 0.4}},
}


class EffectVocabTests(unittest.TestCase):
    def test_accepts_valid(self):
        for e in VALID:
            self.assertEqual(check_effect(e, "t"), [], e)

    def test_rejects_invalid(self):
        for label, e in INVALID.items():
            self.assertNotEqual(check_effect(e, "t"), [], label)

    def test_reads_lists_from_gdscript(self):
        self.assertIn("modify", OPS_PY)
        self.assertIn("fortify", MODES_PY)

    def test_list_labels_each_effect(self):
        errs = check_effects([VALID[0], {"op": "explode"}, 5], "spell")
        self.assertEqual(len(errs), 2)
        self.assertTrue(errs[0].startswith("spell[1]:"))
        self.assertTrue(errs[1].startswith("spell[2]:"))

    # ── Status shape (Stage 2b, Task 2) ─────────────────────────────────────
    def test_status_valid_minimal(self):
        self.assertEqual(check_status(STATUS_MINIMAL, "t"), [])

    def test_status_cleanse_clear(self):
        self.assertEqual(check_effect({"op": "modify", "value": "attribute.focus",
            "mode": "damage", "amount": 1,
            "cleared_by": [{"cleanse": {"category": "curse"}}]}, "t"), [])

    def test_status_rejects(self):
        def bad(**over):
            d = json.loads(json.dumps(STATUS_MINIMAL))
            d.update(over)
            return d
        cases = {
            "unknown field": bad(flavour="x"),
            "unknown category": bad(categories=["spooky"]),
            "elemental.plasma": bad(categories=["elemental.plasma"]),
            "while_active restore": bad(while_active=[{"op": "modify",
                "value": "attribute.focus", "mode": "restore", "amount": 1}]),
            "unknown flag": bad(flags=["flying"]),
            "unknown trigger": bad(triggers=[{"on": "tuesday", "effects": []}]),
            "stacking strongest": bad(stacking={"mode": "strongest"}),
        }
        for label, d in cases.items():
            self.assertNotEqual(check_status(d, "t"), [], label)

    def test_dispel_categories(self):
        # Stage 3a Task 7: how a status leaves is a category, not a key.
        d = dict(STATUS_MINIMAL, categories=["magical", "cleansable", "breaks_on_damage"])
        self.assertEqual(check_status(d, "t"), [])

    def test_status_accepts_elemental_and_immune_flag(self):
        d = dict(STATUS_MINIMAL, categories=["elemental.fire"], flags=["immune:poison"])
        self.assertEqual(check_status(d, "t"), [])

    # ── The status container (Stage 2b, Task 3) ─────────────────────────────
    def test_status_accepts_task3_triggers(self):
        for on in ["expire", "turn_start", "turn_end"]:
            d = dict(STATUS_MINIMAL, triggers=[{"on": on, "effects": [
                {"op": "damage", "amount": 5, "type": "fire"}]}])
            self.assertEqual(check_status(d, "t"), [], on)

    def test_status_periodic_when(self):
        for when in ["turn_start", "turn_end"]:
            d = dict(STATUS_MINIMAL, periodic={"when": when, "effects": [
                {"op": "damage", "amount": 5, "type": "fire"}]})
            self.assertEqual(check_status(d, "t"), [], when)
        d = dict(STATUS_MINIMAL, periodic={"when": "tuesday", "effects": []})
        self.assertNotEqual(check_status(d, "t"), [])

    def test_scale_per_turn_active(self):
        self.assertEqual(check_effect({"op": "damage", "amount": 5, "type": "fire",
            "scale": {"per": "turn_active", "amount": 2}}, "t"), [])

    # ── Statuses migrated: numbers (Stage 2b, Task 4) ───────────────────────
    def test_status_stacking_independent(self):
        d = dict(STATUS_MINIMAL, stacking={"mode": "independent"})
        self.assertEqual(check_status(d, "t"), [])
        d = dict(STATUS_MINIMAL, stacking={"mode": "pile"})
        self.assertNotEqual(check_status(d, "t"), [])

    def test_resist_groups_all_and_magic(self):
        for name in ["all", "magic", "all_elemental", "physical"]:
            self.assertEqual(check_effect({"op": "modify", "value": "resist." + name,
                "mode": "fortify", "amount": 25}, "t"), [], name)
        self.assertNotEqual(check_effect({"op": "modify", "value": "resist.everything",
            "mode": "fortify", "amount": 25}, "t"), [])

    def test_flags_read_from_gdscript(self):
        # Task 5: FLAGS is the list of yes/no rules statuses.json uses.
        for f in ["cannot_move", "breaks_concentration", "grants_stealth"]:
            self.assertIn(f, FLAGS_PY)
        self.assertNotIn("immobilized", FLAGS_PY)   # merged into cannot_move
        d = dict(STATUS_MINIMAL, flags=["cannot_move", "breaks_concentration", "immune:Charmed"])
        self.assertEqual(check_status(d, "t"), [])

    def test_retired_legacy_status_keys_rejected(self):
        for key in ["type", "category", "duration_type", "default_duration",
                    "stackable", "grants_resistance", "grants_vulnerability",
                    "bonus_amount", "penalty_amount",
                    "dispellable", "dispel_methods"]:
            d = dict(STATUS_MINIMAL, **{key: 1})
            self.assertNotEqual(check_status(d, "t"), [], key)

    # ── Behaviour as triggers, periodic effects, intercepts (Task 6) ───────
    def test_borrowed_value_magnitude(self):
        for src in ["status.value", "status.stacks", "caster.skill.leadership",
                    "target.attribute.focus", "source.stat.dodge", "event.damage"]:
            e = {"op": "damage", "type": "fire",
                 "amount": {"from": src, "pct": 50, "default": 5}}
            self.assertEqual(check_effect(e, "t"), [], src)
        for bad in [{"from": "caster.skill.knitting"}, {"from": "moon.phase"},
                    {"from": "status.value", "pct": "half"},
                    {"from": "event.damage", "round": "sideways"},
                    {"from": "status.value", "bonus": 1}]:
            self.assertNotEqual(check_effect({"op": "heal", "amount": bad}, "t"), [], bad)

    def test_task6_triggers_and_limit(self):
        for on in ["struck", "hit", "enemy_enters_reach", "ally_threatened"]:
            t = {"on": on, "limit": {"per": "turn", "count": 1},
                 "effects": [{"op": "damage", "to": "source", "amount": 5, "type": "fire"}]}
            if on != "hit":
                t["reach"] = "weapon" if on == "struck" else 2
            d = dict(STATUS_MINIMAL, triggers=[t])
            self.assertEqual(check_status(d, "t"), [], on)
        d = dict(STATUS_MINIMAL, triggers=[{"on": "hit", "reach": 1, "effects": []}])
        self.assertNotEqual(check_status(d, "t"), [])
        d = dict(STATUS_MINIMAL, triggers=[{"on": "struck", "limit": {"per": "round"}, "effects": []}])
        self.assertNotEqual(check_status(d, "t"), [])

    def test_intercept_ops_only_in_intercepting_triggers(self):
        d = dict(STATUS_MINIMAL, triggers=[{"on": "attacked_in_melee", "effects": [
            {"op": "negate"}, {"op": "attack", "target": "source", "power_pct": 130}]}])
        self.assertEqual(check_status(d, "t"), [])
        d = dict(STATUS_MINIMAL, triggers=[{"on": "struck", "effects": [{"op": "negate"}]}])
        self.assertNotEqual(check_status(d, "t"), [])
        self.assertNotEqual(check_effect({"op": "negate"}, "spell"), [])

    def test_status_save_and_spread(self):
        d = dict(STATUS_MINIMAL, save={"stat": "constitution", "dc": 15, "when": "turn_start"},
                 spread={"to": "adjacent", "chance": 15, "when": "turn_start"})
        self.assertEqual(check_status(d, "t"), [])
        d = dict(STATUS_MINIMAL, spread={"to": "everyone", "chance": "low"})
        self.assertNotEqual(check_status(d, "t"), [])

    def test_task6_legacy_keys_rejected(self):
        for key in ["effects", "damage_per_turn", "heal_per_turn", "retaliation",
                    "reaction", "save_type", "summon_on_expire",
                    "damage_increase_per_turn"]:
            d = dict(STATUS_MINIMAL, **{key: 1})
            self.assertNotEqual(check_status(d, "t"), [], key)

    # ── Auras and zones as effects (Task 8) ─────────────────────────────────
    def test_new_stats_and_affliction_resists(self):
        for v in ["stat.max_hp", "stat.mana_cost_pct", "resist.bleed", "resist.disease"]:
            self.assertEqual(check_effect({"op": "modify", "value": v, "mode": "fortify",
                                           "amount": 10}, "t"), [], v)
        for v in ["stat.magic_damage_taken", "stat.physical_damage_taken"]:
            self.assertEqual(check_effect({"op": "modify", "value": v, "mode": "multiply",
                                           "amount": 0.75}, "t"), [], v)
        for v in ["stat.max_hp", "stat.mana_cost_pct"]:
            self.assertNotEqual(check_effect({"op": "modify", "value": v, "mode": "multiply",
                                              "amount": 2}, "t"), [], v)

    def test_fixed_dc_save_and_summon_from(self):
        ok = {"op": "status", "action": "apply", "status": "Confused",
              "save": {"stat": "focus", "dc": 14, "dc_drop_per_pass": 2}}
        self.assertEqual(check_effect(ok, "t"), [])
        for bad in [{"stat": "focus", "dc": 14, "tier": "hard"},
                    {"stat": "focus", "tier": "hard", "dc_drop_per_pass": 2},
                    {"stat": "focus", "dc": "high"}, {"stat": "focus", "dc": 3, "bonus": 1}]:
            self.assertNotEqual(check_effect(dict(ok, save=bad), "t"), [], bad)
        self.assertEqual(check_effect({"op": "summon", "as": "Zombie", "level": 3, "from": "corpse"}, "t"), [])
        self.assertNotEqual(check_effect({"op": "summon", "as": "Zombie", "level": 3, "from": "grave"}, "t"), [])

    def test_aura_shape(self):
        ok = {"name": "A", "radius": 1, "affects": "allies", "while_inside": [
            {"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 3},
            {"op": "modify", "value": "stat.armor", "mode": "fortify",
             "amount": {"pct_of": "target.armor", "value": 10}},
            {"op": "heal", "amount": {"from": "status.value", "default": 5}}]}
        self.assertEqual(check_aura(ok, "a"), [])
        bad = {
            "to": [{"op": "heal", "amount": 3, "to": "caster"}],
            "chance on modify": [{"op": "modify", "value": "stat.dodge", "mode": "fortify",
                                  "amount": 3, "chance": 50}],
            "set": [{"op": "modify", "value": "stat.dodge", "mode": "set", "amount": 3}],
            "attribute": [{"op": "modify", "value": "attribute.focus", "mode": "fortify", "amount": 3}],
            "getter borrow": [{"op": "modify", "value": "stat.dodge", "mode": "fortify",
                               "amount": {"from": "target.stat.dodge"}}],
            "move": [{"op": "move", "mode": "push"}],
            "empty": [],
        }
        for label, effects in bad.items():
            self.assertNotEqual(check_aura(dict(ok, while_inside=effects), "a"), [], label)
        self.assertNotEqual(check_aura(dict(ok, payloads=[]), "a"), [])

    def test_zone_shape(self):
        ok = {"name": "Z", "affects": "enemies",
              "turn_start_inside": [{"op": "damage", "amount": 7, "type": "piercing"}],
              "on_enter": [{"op": "status", "action": "apply", "status": "Slowed", "duration": 2,
                            "to": "all_in_area"}],
              "on_death_inside": [{"op": "summon", "as": "Zombie", "level": 3, "from": "corpse"}]}
        self.assertEqual(check_zone(ok, "z"), [])
        bad = {
            "lasting modify on enter": {"on_enter": [{"op": "modify", "value": "stat.dodge",
                                                      "mode": "fortify", "amount": 3}]},
            "summon with to": {"on_death_inside": [{"op": "summon", "as": "Zombie", "level": 3,
                                                    "from": "corpse", "to": "enemies_in_area"}]},
            "corpse outside death": {"on_enter": [{"op": "summon", "as": "Zombie", "level": 3, "from": "corpse"}]},
            "old payload": {"on_enter": [{"kind": "damage", "amount": 3, "element": "fire"}]},
            "bad to": {"on_enter": [{"op": "damage", "amount": 3, "type": "fire", "to": "party"}]},
            "unknown trigger": {"on_exit": []},
        }
        for label, extra in bad.items():
            d = {"name": "Z", "affects": "all"}
            d.update(extra)
            self.assertNotEqual(check_zone(d, "z"), [], label)
        self.assertNotEqual(check_zone({"name": "Z", "affects": "all"}, "z"), [])

    def test_live_auras_and_zones_validate(self):
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        auras = json.load(open(os.path.join(root, "resources/data/auras.json")))["auras"]
        zones = json.load(open(os.path.join(root, "resources/data/zones.json")))["zones"]
        for k, v in auras.items():
            if not k.startswith("_"):
                self.assertEqual(check_aura(v, k), [], k)
        for k, v in zones.items():
            if not k.startswith("_"):
                self.assertEqual(check_zone(v, k), [], k)

    # ── Group targets, affinity and pressure (Task 9) ───────────────────────
    def _mod(self, value, mode="fortify", amount=2):
        return check_effect({"op": "modify", "value": value, "mode": mode, "amount": amount}, "t")

    def test_group_targets(self):
        for v in ["skills.element.fire", "skills.element.space", "skills.magic",
                  "skills.combat", "skills.general", "attributes.all"]:
            for mode in ("fortify", "drain", "damage"):
                self.assertEqual(self._mod(v, mode), [], (v, mode))
        for v in ["skills.element.plasma", "skills.element", "skills.element.fire.x",
                  "skills.wizardry", "attributes.some", "attributes.strength",
                  "attributes.all.x"]:
            self.assertNotEqual(self._mod(v), [], v)
        for mode in ("set", "multiply", "absorb"):
            self.assertNotEqual(self._mod("skills.magic", mode), [], mode)

    def test_affinity_value(self):
        for el in ["earth", "fire", "water", "air", "space"]:
            for mode in ("fortify", "drain", "set", "multiply"):
                self.assertEqual(self._mod("affinity." + el, mode), [], (el, mode))
        self.assertNotEqual(self._mod("affinity.plasma"), [])
        self.assertNotEqual(self._mod("affinity.fire", "damage"), [])

    def test_pressure_value(self):
        for mode in ("fortify", "drain"):
            self.assertEqual(self._mod("pressure.fire", mode, 5), [], mode)
        self.assertNotEqual(self._mod("pressure.plasma"), [])
        for mode in ("set", "multiply", "damage", "restore"):
            self.assertNotEqual(self._mod("pressure.fire", mode), [], mode)

    def test_groups_and_pressure_cannot_be_borrowed(self):
        for src in ["skills.magic", "attributes.all", "pressure.fire"]:
            e = {"op": "heal", "amount": {"pct_of": src, "value": 50}}
            self.assertNotEqual(check_effect(e, "t"), [], src)

    # ── Building states, comedown, upkeep (Stage 2b, Task 10) ───────────────
    def test_building_state_and_upkeep(self):
        good = dict(STATUS_MINIMAL, stacking={"mode": "stack", "max": 5, "grow": {
            "on": "casts", "by": 1, "if": [{"spell_school": "Fire"}]}},
            upkeep={"mana": 10, "per": "turn"},
            triggers=[{"on": "casts", "if": [{"spell_school": "fire"}], "effects": []}])
        self.assertEqual(check_status(good, "t"), [])
        for label, patch in {
            "grow on refresh": {"stacking": {"mode": "refresh", "grow": {"on": "casts", "by": 1}}},
            "grow on expire": {"stacking": {"mode": "stack", "grow": {"on": "expire", "by": 1}}},
            "grow by zero": {"stacking": {"mode": "stack", "grow": {"on": "casts", "by": 0}}},
            "unknown school": {"stacking": {"mode": "stack", "grow": {"on": "casts", "by": 1,
                "if": [{"spell_school": "plasma"}]}}},
            "upkeep no cost": {"upkeep": {"per": "turn"}},
            "upkeep luck": {"upkeep": {"luck": 1, "per": "turn"}},
            "upkeep per week": {"upkeep": {"mana": 1, "per": "week"}},
            "upkeep zero": {"upkeep": {"mana": 0, "per": "turn"}},
        }.items():
            self.assertNotEqual(check_status(dict(STATUS_MINIMAL, **patch), "t"), [], label)


    # ── Final-review fixes (stage 2b) ───────────────────────────────────────
    def _wa(self, *effects):
        return check_status(dict(STATUS_MINIMAL, while_active=list(effects)), "t")

    def test_while_active_refuses_what_cannot_be_released(self):
        dodge = {"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 2}
        self.assertEqual(self._wa(dodge), [])
        self.assertEqual(self._wa(dict(dodge, to="target")), [])
        for label, e in {
            "to party": dict(dodge, to="party"),
            "to caster": dict(dodge, to="caster"),
            "resource drain": {"op": "modify", "value": "resource.mana", "mode": "drain", "amount": 5},
            "pressure fortify": {"op": "modify", "value": "pressure.fire", "mode": "fortify", "amount": 5},
            "non-modify op": {"op": "damage", "amount": 5, "type": "fire"},
        }.items():
            self.assertNotEqual(self._wa(e), [], label)

    def test_while_active_refuses_overlapping_values(self):
        def m(value, mode="fortify", amount=2):
            return {"op": "modify", "value": value, "mode": mode, "amount": amount}
        for label, pair in {
            "fortify and multiply on one stat": (m("stat.damage", amount=5),
                                                 m("stat.damage", "multiply", 1.2)),
            "attributes.all and one attribute": (m("attributes.all"), m("attribute.strength", amount=3)),
            "skills.magic and the fire skills": (m("skills.magic"), m("skills.element.fire")),
        }.items():
            self.assertNotEqual(self._wa(*pair), [], label)
        # Different values, and a persistent `damage` (not a hold), are fine.
        self.assertEqual(self._wa(m("stat.damage"), m("stat.dodge")), [])
        self.assertEqual(self._wa(m("skills.magic"), m("skills.general")), [])
        self.assertEqual(self._wa(m("attribute.focus", "damage"), m("attribute.focus")), [])

    def test_multiply_only_stats(self):
        for v in ["stat.magic_damage_taken", "stat.physical_damage_taken"]:
            self.assertEqual(check_effect({"op": "modify", "value": v, "mode": "multiply",
                                           "amount": 1.2}, "t"), [], v)
            for mode in ("fortify", "drain", "set"):
                self.assertNotEqual(check_effect({"op": "modify", "value": v, "mode": mode,
                                                  "amount": 0.2}, "t"), [], (v, mode))

    def test_zone_refuses_max_hp(self):
        z = {"name": "Z", "affects": "allies", "while_inside": [
            {"op": "modify", "value": "stat.max_hp", "mode": "fortify", "amount": 10}]}
        self.assertNotEqual(check_zone(z, "z"), [])

    def test_affinity_cannot_borrow_itself(self):
        base = {"op": "modify", "value": "affinity.fire", "mode": "fortify"}
        for amount in [{"from": "caster.affinity.fire"}, {"from": "target.affinity.fire", "pct": 50},
                       {"pct_of": "affinity.fire", "value": 50}]:
            self.assertNotEqual(check_effect(dict(base, amount=amount), "t"), [], amount)
        self.assertEqual(check_effect(dict(base, amount={"from": "caster.affinity.water"}), "t"), [])

    # ── Spells (Stage 3a, Task 2) ───────────────────────────────────────────
    def test_spell_valid(self):
        self.assertEqual(check_spell(SPELL_OK, "s"), [])

    def test_spell_save_nothing_reads_is_fine(self):
        # 23 spells carry a save no effect uses today; 3a keeps that.
        sp = dict(SPELL_OK, save={"stat": "constitution", "tier": "hard"},
                  effects=[{"op": "damage", "amount": 10, "type": "fire"}])
        self.assertEqual(check_spell(sp, "s"), [])

    def test_spell_two_branches_share_one_save(self):
        sp = dict(SPELL_OK, save={"stat": "constitution", "tier": "hard"}, effects=[
            {"op": "kill", "on_save": "fail"},
            {"op": "damage", "amount": 5, "type": "black", "on_save": "pass"}])
        self.assertEqual(check_spell(sp, "s"), [])

    def test_spell_tolerates_world_fields_refuses_legacy(self):
        # Stage 3a Task 4: the old blocks are migrated and nothing reads them,
        # so a spell still carrying one fails; the overworld fields stay.
        # Stage 5: the overworld fields moved into world_effects; one left is refused.
        self.assertTrue(check_spell(dict(SPELL_OK, translocate={"x": 1}), "s"))
        self.assertEqual(check_spell(dict(SPELL_OK, world_effects=[{"op": "reveal", "what": "mobs", "radius": 4}],
                                          target=dict(SPELL_OK["target"], map={"aim": "mob", "range": 6})), "s"), [])
        for legacy in ({"mana_cost": 40}, {"damage": 10}, {"aoe": {"type": "circle"}},
                       {"statuses_caused": ["Burning"]}, {"on_failed_save": {}},
                       {"special": {"stun_chance": True}}):   # 3b: special is gone
            self.assertNotEqual(check_spell(dict(SPELL_OK, **legacy), "s"), [], legacy)

    def test_item_container(self):
        # Stage 4 Task 2: a consumable is targeting + effects; a lasting item
        # effect is a status, inline or named; worn effects are a status's.
        potion = {"name": "Potion", "type": "potion", "slot": "inventory", "rarity": "common",
                  "weight": 1, "value": 1, "description": "",
                  "targeting": "self", "effects": [{"op": "heal", "amount": 30}]}
        self.assertEqual(check_item(potion, "i"), [])
        self.assertNotEqual(check_item(dict(potion, targeting="sky"), "i"), [])
        oil = dict(potion, type="oil", targeting="self",
                   effects=[{"op": "status", "action": "apply", "status": "item:o"}],
                   status={"polarity": "positive", "scope": "combat",
                           "duration": {"kind": "attacks", "base": 3}})
        self.assertEqual(check_item(oil, "i"), [])
        ring = {"name": "Ring", "type": "ring", "slot": "ring1", "rarity": "common",
                "weight": 1, "value": 1, "description": "",
                "while_equipped": [{"op": "modify", "value": "resist.fire", "mode": "fortify", "amount": 15}],
                "flags": ["immune:Bleeding"],
                "triggers": [{"on": "hit", "chance": 20, "effects": [
                    {"op": "status", "action": "apply", "status": "Poisoned", "to": "source"}]}]}
        self.assertEqual(check_item(ring, "i"), [])
        bad = dict(ring, while_equipped=[{"op": "modify", "value": "attribute.strength",
                                          "mode": "damage", "amount": 1}])
        self.assertNotEqual(check_item(bad, "i"), [])
        self.assertNotEqual(check_item(dict(ring, flags=["glowing"]), "i"), [])
        self.assertNotEqual(check_item(dict(ring, sparkle=1), "i"), [])

    def test_mantra_frame_stage4(self):
        from effect_check import check_aura
        aura = {"name": "A", "radius": 99, "affects": "enemies", "line_of_sight": True,
                "scales_with_stacks": True, "while_inside": [{"op": "heal", "amount": 3}]}
        self.assertEqual(check_aura(aura, "a"), [])
        st = {"name": "M", "polarity": "positive", "categories": ["mantra"], "scope": "combat",
              "duration": {"kind": "permanent"},
              "stacking": {"mode": "stack", "max": 5, "grow": {"on": "turn_start", "by": 1}},
              "triggers": [{"on": "turn_start", "if": [{"stacks_at_least": 5}],
                            "limit": {"per": "combat", "count": 1}, "radius": 3,
                            "effects": [{"op": "heal", "amount": 5, "to": "allies_in_area"}]}]}
        self.assertEqual(check_status(st, "m"), [])
        st["triggers"][0]["if"] = [{"stacks_at_least": 0}]
        self.assertNotEqual(check_status(st, "m"), [])

    def test_mantra_vocabulary_stage4(self):
        from effect_check import check_aura
        st = {"name": "M", "polarity": "positive", "scope": "combat", "duration": {"kind": "permanent"},
              "flags": ["commands_the_dead"],
              "triggers": [{"on": "applied", "radius": 99, "line_of_sight": True, "effects": [
                  {"op": "status", "action": "apply", "status": "Burning", "duration": 2,
                   "to": "enemies_in_area", "save": {"stat": "constitution", "dc": 10, "dc_per_stack": 2}},
                  {"op": "heal", "amount": 5, "to": "weakest_ally"},
                  {"op": "heal", "amount": 5, "to": "allies_in_area",
                   "if": [{"target_summoned_by_caster": True}]},
                  {"op": "summon", "as": "spirit_guardian", "level": 3, "max_owned": 4, "to": "caster"}]}]}
        self.assertEqual(check_status(st, "m"), [])
        aura = {"name": "A", "radius": 4, "affects": "own_summons",
                "while_inside": [{"op": "heal", "amount": 3, "if": [{"target_is": "black"}]}]}
        self.assertEqual(check_aura(aura, "a"), [])
        st["triggers"][0]["effects"][2]["if"] = [{"target_summoned_by_caster": "yes"}]
        self.assertNotEqual(check_status(st, "m"), [])

    def test_trait_stage4(self):
        from effect_check import check_trait, check_upgrade
        ok = {"name": "T", "effects": [
            {"op": "modify", "value": "attribute.strength", "mode": "fortify", "amount": 1},
            {"op": "modify", "value": "pressure.air", "mode": "fortify", "amount": -5}]}
        self.assertEqual(check_trait(ok, "t"), [])
        self.assertNotEqual(check_trait({"stat_modifiers": {"strength": 1}}, "t"), [])
        # pressure is a trait's alone: an upgrade has no gain/loss moment to move it
        self.assertNotEqual(check_upgrade({"effects": ok["effects"][1:]}, "u"), [])

    def test_upgrade_stage4(self):
        from effect_check import check_upgrade
        ok = {"name": "U", "description": "d", "category": "combat", "rarity": "rare",
              "effects": [{"op": "modify", "value": "stat.max_hp", "mode": "multiply", "amount": 1.1},
                          {"op": "modify", "value": "resist.magic", "mode": "fortify", "amount": 10}],
              "triggers": [{"on": "damaged", "limit": {"per": "combat", "count": 1},
                            "effects": [{"op": "heal", "amount": 5}]}],
              "unlocks": ["manual_deployment"]}
        self.assertEqual(check_upgrade(ok, "u"), [])
        for bad in [{"effects": [{"op": "heal", "amount": 5}]},
                    {"effects": [{"op": "modify", "value": "stat.nonsense", "mode": "fortify", "amount": 1}]},
                    {"unlocks": ["flying"]}, {"perk": "x"}]:
            self.assertNotEqual(check_upgrade(bad, "u"), [], bad)

    def test_perk_container_p1(self):
        # Perks P1 Task 2: a perk is an effect container (sheet effects, a
        # fight side as perk:<id>, unlocks), as an upgrade is.
        from effect_check import check_perk
        ok = {"name": "P", "skill": "swords", "required_level": 1, "requires_perks": [],
              "description": "d", "flavor": "f", "is_mantra": False,
              "effects": [{"op": "modify", "value": "attribute.finesse", "mode": "fortify", "amount": 2}],
              "while_active": [{"op": "modify", "value": "stat.dodge", "mode": "fortify",
                                "amount": 5, "if": ["wielding_sword"]}],
              "triggers": [{"on": "hit", "limit": {"per": "combat", "count": 1},
                            "effects": [{"op": "status", "action": "apply", "status": "Slowed",
                                         "duration": 2, "to": "source"}]}],
              "flags": ["see_through_smoke"], "aura": "immune_system",
              "unlocks": ["manual_deployment"]}
        self.assertEqual(check_perk(ok, "p"), [])
        for bad in [{"bogus": 1},
                    {"while_active": [{"op": "heal", "amount": 5}]},
                    {"effects": [{"op": "heal", "amount": 5}]},
                    {"flags": ["no_such_flag"]},
                    {"unlocks": ["flying"]}]:
            self.assertNotEqual(check_perk(bad, "p"), [], bad)

    def test_technique_p2(self):
        # Perks P2 Task 2: an active perk's technique is a spell-shaped
        # container with its own cost, uses and action.
        from effect_check import check_perk
        ok = {"name": "P", "technique": {"cost": {"stamina": 3, "hp": 2},
              "target": {"type": "single", "eligible": "enemy", "range": 1},
              "effects": [{"op": "damage", "amount": 7, "type": "true"}],
              "uses": {"cooldown": 2}, "action": "free", "requires_weapon": True}}
        self.assertEqual(check_perk(ok, "p"), [])
        for bad in [{"technique": {"cost": {"gold": 1}}}, {"technique": {"uses": {"daily": 1}}},
                    {"technique": {"action": "sprint"}}, {"technique": {"effects": [{"op": "nope"}]}},
                    {"technique": {"requires_weapon": "yes"}}, {"technique": {"bogus": 1}}]:
            self.assertNotEqual(check_perk(bad, "p"), [], bad)

    def test_technique_vocabulary_p2_task3(self):
        # Perks P2 Task 3: what the buff and debuff techniques needed.
        from effect_check import check_perk
        ok = [{"op": "strike"}, {"op": "strike", "power_pct": 150}, {"op": "mark"},
              {"op": "action", "amount": 1, "beyond_max": True, "to": "allies_in_area", "nearest": 4,
               "if": [{"target_is_self": False}, {"target_is": "summon"}]},
              {"op": "status", "action": "share", "select": {"tag": "any_positive"},
               "max_duration": 2, "from": "caster"},
              {"op": "status", "action": "amplify", "select": {"tag": "any_positive"}, "factor": 2},
              {"op": "status", "action": "remove", "select": {"tag": "any_mental"}},
              {"op": "status", "action": "apply", "status": "Cursed", "duration": 2,
               "if": [{"removed_any": True}, {"blow_landed": True}]},
              {"op": "status", "action": "apply", "status": "Confused", "duration": 2,
               "if": [{"target_has_flag": "counts_as_demoralized"}]},
              {"op": "heal", "amount": {"pct_of": "target.max_hp", "value": 7, "round": "down", "min": 2}},
              {"op": "modify", "value": "stat.cast_burn_pct", "mode": "fortify", "amount": 25}]
        for e in ok:
            self.assertEqual(check_effect(e, "t"), [], e)
        bad = [{"op": "strike", "power_pct": "lots"},
               {"op": "status", "action": "steal", "select": {"tag": "any_positive"}, "max_duration": 2},
               {"op": "status", "action": "remove", "select": {"tag": "any"}, "from": "caster"},
               {"op": "status", "action": "apply", "status": "Cursed", "duration": 2,
                "if": [{"target_has_flag": "not_a_flag"}]},
               {"op": "heal", "amount": {"pct_of": "target.max_hp", "value": 7, "min": "two"}}]
        for e in bad:
            self.assertNotEqual(check_effect(e, "t"), [], e)
        # A technique's own statuses are status definitions.
        perk = {"name": "P", "technique": {"target": {"type": "single", "eligible": "self"},
                "statuses": {"buff": {"polarity": "positive", "scope": "combat",
                                      "duration": {"kind": "casts", "base": 1},
                                      "while_active": [{"op": "modify", "value": "stat.spellpower_pct",
                                                        "mode": "fortify", "amount": 100}]}},
                "effects": [{"op": "status", "action": "apply", "status": "technique:p.buff",
                             "duration": 1, "to": "caster"}]}}
        self.assertEqual(check_perk(perk, "p"), [])
        perk["technique"]["statuses"]["buff"]["polarity"] = "sideways"
        self.assertNotEqual(check_perk(perk, "p"), [])

    def test_technique_vocabulary_p2_task4(self):
        # Perks P2 Task 4: what the attack techniques needed.
        from effect_check import check_perk
        ok = [{"op": "strike", "power_pct": 0}, {"op": "strike", "accuracy": 20, "hit": "sure",
               "armor_ignore_pct": 50, "resist_ignore_pct": 50,
               "push": {"tiles": 1, "blocked_damage_bonus_pct": 25}},
              {"op": "strike", "hit": "always"}, {"op": "imbue"}, {"op": "imbue", "spell": "firebolt"},
              {"op": "move", "mode": "dash", "tiles": 2},
              {"op": "modify", "value": "resource.stamina", "mode": "restore", "amount": 4,
               "to": "caster", "if": [{"blow_killed": True}]}]
        for e in ok:
            self.assertEqual(check_effect(e, "t"), [], e)
        bad = [{"op": "strike", "hit": "maybe"}, {"op": "strike", "push": {"tiles": "far"}},
               {"op": "strike", "push": {"tiles": 1, "spin": 2}}, {"op": "strike", "accuracy": "lots"},
               {"op": "imbue", "spell": 3}, {"op": "move", "mode": "sprint", "tiles": 2}]
        for e in bad:
            self.assertNotEqual(check_effect(e, "t"), [], e)
        perk = {"name": "P", "technique": {"target": {"type": "aoe", "eligible": "enemy", "range": 2},
                "area": {"shape": "line", "size": 2, "origin": "caster", "falloff": [100, 60]},
                "requires": ["wielding_ranged"], "effects": [{"op": "strike", "hit": "always"}]}}
        self.assertEqual(check_perk(perk, "p"), [])
        perk["technique"]["requires"] = ["wielding_a_banana"]
        self.assertNotEqual(check_perk(perk, "p"), [])

    def test_technique_vocabulary_p2_task5(self):
        # Perks P2 Task 5: what the ground and movement techniques needed.
        from effect_check import check_perk
        ok = [{"op": "terrain", "obstacle": "pillar", "turns": 4,
               "hp": {"from": "caster.stat.spellpower", "pct": 150, "min": 10},
               "aoe": {"shape": "wall", "size": 3, "origin": "target"}},
              {"op": "terrain", "obstacle": "barricade", "hp": 20},
              {"op": "terrain", "topple": True},
              {"op": "terrain", "place": "blessed", "turns": 6, "value": 5,
               "aoe": {"shape": "circle", "size": 1}},
              {"op": "move", "mode": "withdraw", "to": "caster"},
              {"op": "summon", "as": "False_Image", "level": 3, "count": {"min": 1, "max": 3}}]
        for e in ok:
            self.assertEqual(check_effect(e, "t"), [], e)
        bad = [{"op": "terrain", "topple": False}, {"op": "terrain", "place": "smoke", "hp": 5},
               {"op": "terrain", "obstacle": "rock", "value": 2},
               {"op": "terrain", "obstacle": "rock", "hp": 0},
               {"op": "terrain", "obstacle": "rock", "topple": True},
               {"op": "terrain", "place": "ice", "aoe": {"shape": "blob"}},
               {"op": "summon", "as": "False_Image", "level": 3, "count": {"min": 1}}]
        for e in bad:
            self.assertNotEqual(check_effect(e, "t"), [], e)
        perk = {"name": "P", "technique": {"target": {"type": "aoe", "range": 6, "aim_holds": "own_obstacle"},
                "save": {"stat": "constitution", "dc": 13},
                "effects": [{"op": "terrain", "topple": True}]}}
        self.assertEqual(check_perk(perk, "p"), [])
        perk["technique"]["target"]["aim_holds"] = "a_tree"
        self.assertNotEqual(check_perk(perk, "p"), [])
        perk["technique"]["target"]["aim_holds"] = "obstacle"
        perk["technique"]["save"] = {"stat": "constitution", "dc": 13, "tier": "hard"}
        self.assertNotEqual(check_perk(perk, "p"), [])

    def test_summons_namespace(self):
        # Loose ends Task 4: a summoner's hold for all its summons.
        from effect_check import check_effect
        ok = {"op": "modify", "value": "summons.stat.max_hp", "mode": "fortify", "amount": 10}
        self.assertEqual(check_effect(ok, "x"), [])
        self.assertEqual(check_effect({"op": "modify", "value": "summons.attribute.strength",
                                       "mode": "fortify", "amount": 2}, "x"), [])
        self.assertTrue(check_effect({"op": "modify", "value": "summons.summons.stat.max_hp",
                                      "mode": "multiply", "amount": 1.1}, "x"))
        self.assertTrue(check_effect({"op": "modify", "value": "summons.resource.hp",
                                      "mode": "restore", "amount": 5}, "x"))
        self.assertTrue(check_effect({"op": "modify", "value": "summons.attribute.strength",
                                      "mode": "damage", "amount": 2}, "x"))
        from content.sections._effects_words import _modify
        self.assertEqual(_modify(ok), "your summons: +10 max HP")

    def test_summon_level(self):
        # Loose ends Task 3: a summon outside a spell names its own level 1-9.
        from effect_check import check_effect, SPELL_NO_SAVE
        self.assertTrue(check_effect({"op": "summon", "as": "Zombie"}, "x"))
        self.assertEqual(check_effect({"op": "summon", "as": "Zombie", "level": 3}, "x"), [])
        self.assertTrue(check_effect({"op": "summon", "as": "Zombie", "level": 10}, "x"))
        self.assertEqual(check_effect({"op": "summon", "as": "Zombie"}, "x", False, SPELL_NO_SAVE), [])
        self.assertEqual(check_effect({"op": "summon", "as": "Zombie", "budget_pct": 50}, "x", False, SPELL_NO_SAVE), [])
        self.assertTrue(check_effect({"op": "summon", "as": "Zombie", "budget_pct": 0}, "x", False, SPELL_NO_SAVE))

    def test_difficulty_words(self):
        # Loose ends Task 2: one ladder; a save tier is a ladder word.
        from effect_check import SAVE_TIERS
        self.assertEqual(sorted(SAVE_TIERS), sorted(["trivial", "easy", "medium", "hard", "very_hard", "impossible"]))
        self.assertNotIn("normal", SAVE_TIERS)

    def test_technique_vocabulary_p2_task6(self):
        # Perks P2 Task 6: the odd ones and the item actions.
        from effect_check import check_perk, check_item
        ok = [{"op": "examine"}, {"op": "recruit"}, {"op": "steal_item"},
              {"op": "attune", "adds": [{"op": "modify", "value": "stat.status_turns", "mode": "fortify", "amount": 1}]},
              {"op": "choose", "default": 1, "of": [{"label": "a", "effects": [{"op": "examine"}]},
                                                    {"label": "b", "effects": [{"op": "recruit"}]}]},
              {"op": "modify", "value": "resource.mana", "mode": "drain", "amount": 5, "overflow_to": "hp"}]
        for e in ok:
            self.assertEqual(check_effect(e, "t"), [], e)
        bad = [{"op": "choose", "of": []}, {"op": "choose", "default": 3, "of": [{"label": "a", "effects": []}]},
               {"op": "choose", "of": [{"label": "a", "effects": [], "icon": "x"}]},
               {"op": "attune", "adds": [{"op": "examine"}]},
               {"op": "modify", "value": "stat.armor", "mode": "drain", "amount": 5, "overflow_to": "hp"},
               {"op": "modify", "value": "resource.mana", "mode": "drain", "amount": 5, "overflow_to": "gold"}]
        for e in bad:
            self.assertNotEqual(check_effect(e, "t"), [], e)
        perk = {"name": "P", "technique": {"target": {"type": "single", "eligible": "enemy", "range": 4},
                "save": {"stat": "charm", "dc": 13, "rolls": 2},
                "effects": [{"op": "recruit", "on_save": "fail"},
                            {"op": "choose", "of": [{"label": "a", "effects": [
                                {"op": "status", "action": "apply", "status": "Pacified", "duration": 3,
                                 "on_save": "mixed"}]}]}]}}
        self.assertEqual(check_perk(perk, "p"), [])
        perk["technique"]["save"]["rolls"] = 0
        self.assertNotEqual(check_perk(perk, "p"), [])
        item = {"name": "K", "type": "focus", "technique": {"target": {"type": "single", "eligible": "self"},
                "effects": [{"op": "examine"}]}}
        self.assertEqual(check_item(item, "i"), [])
        item["technique"]["uses"] = {"forever": True}
        self.assertNotEqual(check_item(item, "i"), [])

    def test_worn_vocabulary_stage4(self):
        # Stage 4 Task 6: what worn equipment needed, every piece universal.
        ok = [{"op": "modify", "value": "resist.Bleeding", "mode": "fortify", "amount": 50},
              {"op": "modify", "value": "resist.debuffs", "mode": "fortify", "amount": 15},
              {"op": "modify", "value": "stat.lifesteal_pct", "mode": "fortify", "amount": 15},
              {"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 15,
               "if": [{"target_hp_pct_at_most": 25}]},
              {"op": "heal", "amount": {"pct_of": "target.max_hp", "value": 7, "round": "up"}},
              {"op": "raise", "hp_pct": 50}]
        for e in ok:
            self.assertEqual(check_effect(e, "t"), [], e)
        bad = [{"op": "modify", "value": "resist.Glowing", "mode": "fortify", "amount": 5},
               {"op": "heal", "amount": {"pct_of": "target.max_hp", "value": 7, "round": "sideways"}},
               {"op": "raise", "hp_pct": 0}]
        for e in bad:
            self.assertNotEqual(check_effect(e, "t"), [], e)
        st = {"name": "S", "polarity": "positive", "scope": "combat", "duration": {"kind": "permanent"},
              "triggers": [{"on": "kills", "effects": [{"op": "raise", "to": "source"}]},
                           {"on": "crit", "effects": [{"op": "damage", "amount": 1, "type": "true", "to": "source"}]}]}
        self.assertEqual(check_status(st, "s"), [])

    def test_delivery_and_propagation_3c(self):
        # Stage 3c: delivery kinds, every propagation, and their value paths.
        bolt = dict(SPELL_OK, target={"type": "single", "eligible": "enemy"},
                    delivery={"kind": "bolt", "propagation": {
                        "pierce": {"count": 1}, "bounce": {"count": 1, "range": 3},
                        "split": {"count": 2, "spread": 1, "power": 0.5},
                        "linger": {"zone": "poison_cloud", "turns": 2}, "return": True,
                        "chain": {"count": {"base": 2, "per_spellpower": 0.025}, "range": 3, "falloff": 0.15},
                        "cascade": {"on": "kill", "max": 2, "range": 4}}})
        self.assertEqual(check_spell(bolt, "s"), [])
        for bad in ({"kind": "laser"}, {"propagation": {"warp": {}}},
                    {"propagation": {"return": "yes"}}, {"propagation": {"linger": {"zone": "nowhere"}}},
                    {"propagation": {"pierce": {"count": "lots"}}}):
            self.assertNotEqual(check_spell(dict(SPELL_OK, delivery=bad), "s"), [], bad)
        # A beam needs a line area; a bolt a single target.
        self.assertNotEqual(check_spell(dict(SPELL_OK, delivery={"kind": "beam"}), "s"), [])
        self.assertNotEqual(check_spell(dict(SPELL_OK, target={"type": "aoe"}, delivery={"kind": "bolt"}), "s"), [])
        # A hold on a propagation number, narrowed by applies_to.
        ok = {"op": "modify", "value": "propagation.chain.count", "mode": "fortify", "amount": 1,
              "applies_to": {"school": "air"}}
        self.assertEqual(check_effect(ok, "t"), [])
        for bad in (dict(ok, value="propagation.chain.colour"), dict(ok, value="propagation.warp.count"),
                    dict(ok, applies_to={"weather": "rain"}),
                    {"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 1,
                     "applies_to": {"school": "air"}}):
            self.assertNotEqual(check_effect(bad, "t"), [], bad)

    def test_terrain_and_corpse_ops(self):
        # Stage 3b: the two ops the spells' `special` keys became.
        ok = [{"op": "terrain", "place": "smoke"},
              {"op": "terrain", "clear": ["smoke", "poison"], "clouds": True},
              {"op": "corpse", "action": "destroy"},
              {"op": "damage", "amount": 10, "type": "black", "drain": 100}]
        for e in ok:
            self.assertEqual(check_spell(dict(SPELL_OK, effects=[e]), "s"), [], e)
        bad = [{"op": "terrain"}, {"op": "terrain", "place": "lava"},
               {"op": "terrain", "place": "smoke", "clear": ["smoke"]},
               {"op": "corpse", "action": "eat"},
               {"op": "damage", "amount": 10, "type": "black", "drain": 0}]
        for e in bad:
            self.assertNotEqual(check_spell(dict(SPELL_OK, effects=[e]), "s"), [], e)

    # ── Stage 3a, Task 4: what the migrated spells needed ───────────────────
    def test_pick_one(self):
        burn = {"op": "status", "action": "apply", "status": "Burning"}
        slow = {"op": "status", "action": "apply", "status": "Slowed"}
        sp = dict(SPELL_OK, save={"stat": "finesse"},
                  effects=[{"op": "pick_one", "on_save": "fail", "of": [burn, slow]}])
        self.assertEqual(check_spell(sp, "s"), [])
        for bad in ([], "x", [dict(burn, on_save="fail")], [dict(burn, to="caster")],
                    [{"op": "zone", "zone": "mud"}], [{"op": "explode"}],
                    [{"op": "pick_one", "of": [burn]}]):
            self.assertNotEqual(check_effect({"op": "pick_one", "of": bad}, "t"), [], bad)

    def test_plain_damage(self):
        dmg = {"op": "damage", "amount": {"pct_of": "target.max_hp", "value": 25},
               "type": "poison", "plain": True}
        self.assertEqual(check_effect(dmg, "t"), [])
        self.assertNotEqual(check_effect(dict(dmg, plain="yes"), "t"), [])

    def test_status_op_fields(self):
        sel = {"tag": "all_negative"}
        ok = [{"op": "status", "action": "transfer", "select": sel, "from": "target",
               "onto": "nearest_enemy"},
              {"op": "status", "action": "steal", "select": {"tag": "positive"}},
              {"op": "status", "action": "convert", "select": sel, "into": "damage",
               "per_status": 12, "damage_type": "white", "radius": 2}]
        for e in ok:
            self.assertEqual(check_effect(e, "t"), [], e)
        bad = [{"op": "status", "action": "transfer", "select": sel},             # no onto
               {"op": "status", "action": "transfer", "select": sel, "onto": "moon"},
               {"op": "status", "action": "remove", "select": sel, "onto": "caster"},
               {"op": "status", "action": "convert", "select": sel, "into": "gold",
                "per_status": 1},
               {"op": "status", "action": "convert", "select": sel, "into": "damage"},
               {"op": "status", "action": "remove", "select": sel, "per_status": 3},
               {"op": "status", "action": "convert", "select": sel, "into": "damage",
                "per_status": 1, "damage_type": "cheese"}]
        for e in bad:
            self.assertNotEqual(check_effect(e, "t"), [], e)

    def test_move_per_spellpower_and_resurrect_cleanse(self):
        self.assertEqual(check_effect({"op": "move", "mode": "push", "tiles": 1,
                                       "per_spellpower": 0.08}, "t"), [])
        self.assertNotEqual(check_effect({"op": "move", "mode": "push",
                                          "per_spellpower": "lots"}, "t"), [])
        self.assertEqual(check_effect({"op": "resurrect", "tier": "revive", "cleanse": True}, "t"), [])
        self.assertNotEqual(check_effect({"op": "resurrect", "tier": "revive", "cleanse": 1}, "t"), [])

    def test_spell_rejects(self):
        def bad(**over):
            d = json.loads(json.dumps(SPELL_OK))
            d.update(over)
            return d
        cases = {
            "unknown field": bad(flavour="x"),
            "on_save without save": bad(effects=[{"op": "kill", "on_save": "fail"}]),
            "effect with its own save": bad(save={"stat": "constitution", "tier": "hard"},
                effects=[{"op": "kill", "save": {"stat": "constitution", "tier": "hard"}}]),
            "bad area shape": bad(area={"shape": "blob", "size": 2}),
            "bad area size": bad(area={"shape": "circle", "size": "huge"}),
            "bad area origin": bad(area={"shape": "circle", "size": 2, "origin": "moon"}),
            "bad save tier": bad(save={"stat": "constitution", "tier": "legendary"}),
            "bad save stat": bad(save={"stat": "wisdom", "tier": "hard"}),
            "cost not a number": bad(cost={"mana": "lots"}),
            "bad target type": bad(target={"type": "nearby"}),
            "bad eligible": bad(target={"type": "single", "eligible": "cats"}),
            "bad range": bad(target={"type": "single", "range": "far"}),
            "bad duration": bad(duration="forever"),
            "bad effect": bad(effects=[{"op": "explode"}]),
        }
        for label, d in cases.items():
            self.assertNotEqual(check_spell(d, "s"), [], label)

    def test_spell_area_battlefield_and_durations(self):
        for dur in (3, "spellpower", "until_save", "permanent", "until_destroyed", "combat"):
            self.assertEqual(check_spell(dict(SPELL_OK, duration=dur), "s"), [], dur)
        self.assertEqual(check_spell(dict(SPELL_OK, area={"shape": "band", "size": "battlefield"}), "s"), [])

    # ── Stage 3a, Task 3: spell context conditions and dc_stat ──────────────
    def test_side_and_status_conditions(self):
        heal = {"op": "heal", "amount": 5}
        for cond in ({"target_side": "ally"}, {"target_side": "enemy"},
                     {"target_has_status": "Slowed"}):
            self.assertEqual(check_effect(dict(heal, **{"if": [cond]}), "t"), [], cond)
        for cond in ({"target_side": "neutral"}, {"target_has_status": "Not_A_Status"},
                     {"target_has_status": "negative"}):
            self.assertNotEqual(check_effect(dict(heal, **{"if": [cond]}), "t"), [], cond)

    def test_dc_stat(self):
        self.assertEqual(check_spell(dict(SPELL_OK, save={"stat": "focus", "tier": "hard",
                                                          "dc_stat": "charm"}), "s"), [])
        self.assertNotEqual(check_spell(dict(SPELL_OK, save={"stat": "focus",
                                                             "dc_stat": "wisdom"}), "s"), [])
        tier = {"op": "kill", "save": {"stat": "constitution", "tier": "hard", "dc_stat": "strength"}}
        self.assertEqual(check_effect(tier, "t"), [])
        fixed = {"op": "kill", "save": {"stat": "constitution", "dc": 14, "dc_stat": "strength"}}
        self.assertNotEqual(check_effect(fixed, "t"), [])
        bad = {"op": "kill", "save": {"stat": "constitution", "tier": "hard", "dc_stat": "wisdom"}}
        self.assertNotEqual(check_effect(bad, "t"), [])

    def test_spell_damage_amount_is_bare_base(self):
        dmg = {"op": "damage", "amount": {"base": 10, "per_spellpower": 0.5}, "type": "fire"}
        self.assertNotEqual(check_spell(dict(SPELL_OK, effects=[dmg]), "s"), [])
        # Outside a spell (a status, a zone) per_spellpower is fine.
        self.assertEqual(check_effect(dmg, "t"), [])
        # A plain number is the bare base.
        self.assertEqual(check_spell(dict(SPELL_OK, effects=[{"op": "damage", "amount": 10, "type": "fire"}]), "s"), [])

    def test_vocab_lists_match_the_engine(self):
        # The vocabulary restates SaveSystem's tiers and attributes: keep them one.
        self.assertEqual(sorted(VOCAB_SAVE_TIERS), sorted(SAVE_TIERS))
        self.assertEqual(sorted(SAVE_STATS), sorted(SAVE_ATTRIBUTES))
        # Every AoEResolver match arm is an approved shape, and nothing else.
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        src = open(os.path.join(root, "scripts/autoload/aoe_resolver.gd")).read()
        body = src.split("match shape:", 1)[1].split("_:\n", 1)[0]
        import re
        arms = set(re.findall(r'"([a-z_]+)"', "".join(l for l in body.split("\n") if re.match(r"\t\t\"", l))))
        self.assertEqual(arms, set(AREA_SHAPES))

    def test_zone_area_and_duration(self):
        base = {"name": "Z", "affects": "all",
                "on_enter": [{"op": "damage", "amount": 3, "type": "fire"}]}
        self.assertEqual(check_zone(dict(base, area={"shape": "circle", "size": 1}, duration=3), "z"), [])
        self.assertNotEqual(check_zone(dict(base, area={"shape": "blob", "size": 1}), "z"), [])
        self.assertNotEqual(check_zone(dict(base, duration="forever"), "z"), [])

    def test_live_statuses_validate(self):
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        for st in json.load(open(os.path.join(root, "resources/data/statuses.json")))["statuses"]:
            self.assertEqual(check_status(st, st["name"]), [], st["name"])


class LeftoverVocabulary(unittest.TestCase):
    """Stage 4 leftovers: the universal pieces the mantra descriptions needed."""

    def test_splash_is_whole_tiles(self):
        ok = {"op": "damage", "amount": 5, "type": "fire", "splash": 1}
        self.assertEqual(check_effect(ok, "x"), [])
        for bad in (0, 1.5, "1", True):
            self.assertTrue(check_effect(dict(ok, splash=bad), "x"), bad)

    def test_on_save_crit_fail(self):
        e = {"op": "status", "action": "apply", "status": "Dominated", "duration": 2,
             "save": {"stat": "focus", "dc": 10}, "on_save": "crit_fail"}
        self.assertEqual(check_effect(e, "x"), [])
        self.assertTrue(check_effect(dict(e, on_save="critical"), "x"))

    def test_new_conditions(self):
        base = {"op": "heal", "amount": 5}
        for cond in ({"target_within": 2}, {"caster_has_status": "Burning"},
                     {"target_attacked_recently": True}):
            self.assertEqual(check_effect(dict(base, **{"if": [cond]}), "x"), [], cond)
        for cond in ({"target_within": -1}, {"caster_has_status": "Nope"},
                     {"target_attacked_recently": "yes"}):
            self.assertTrue(check_effect(dict(base, **{"if": [cond]}), "x"), cond)

    def test_borrowed_measures(self):
        heal = {"op": "heal", "amount": {"from": "trigger.damage_dealt", "pct": 50}}
        self.assertEqual(check_effect(heal, "x"), [])
        share = {"op": "damage", "type": "fire",
                 "amount": {"pct_of": "target.max_hp", "value": {"from": "allies.hp_lost_pct"}}}
        self.assertEqual(check_effect(share, "x"), [])
        self.assertTrue(check_effect(dict(share, amount={"pct_of": "target.max_hp", "value": "x"}), "x"))

    def test_scale_amount_may_be_a_magnitude(self):
        e = {"op": "damage", "amount": 0, "type": "fire",
             "scale": {"per": "status_stack:Burning", "amount": {"pct_of": "target.max_hp", "value": 10}}}
        self.assertEqual(check_effect(e, "x"), [])
        e["scale"]["amount"] = {"pct_of": "target.nope", "value": 10}
        self.assertTrue(check_effect(e, "x"))

    def test_status_value_and_summon_acts_now(self):
        st = {"op": "status", "action": "apply", "status": "Burning", "duration": 2,
              "value": {"from": "caster.stat.spellpower", "pct": 50}}
        self.assertEqual(check_effect(st, "x"), [])
        self.assertEqual(check_effect({"op": "summon", "as": "rudra", "level": 3, "acts_now": True}, "x"), [])

    def test_raise_to_and_new_stats(self):
        hold = dict(STATUS_MINIMAL, while_active=[
            {"op": "modify", "value": "skills.magic", "mode": "raise_to", "amount": 5},
            {"op": "modify", "value": "stat.roll_bonus", "mode": "fortify", "amount": 2},
            {"op": "modify", "value": "stat.healing_taken", "mode": "multiply", "amount": 3}])
        self.assertEqual(check_status(hold, "x"), [])
        bad = dict(STATUS_MINIMAL, while_active=[
            {"op": "modify", "value": "stat.healing_taken", "mode": "fortify", "amount": 3}])
        self.assertTrue(check_status(bad, "x"))

    def test_enemy_damaged_trigger_and_flags(self):
        st = dict(STATUS_MINIMAL, flags=["no_critical_fail", "buffs_suppressed"], triggers=[
            {"on": "enemy_damaged", "reach": 3,
             "effects": [{"op": "heal", "amount": {"from": "event.damage", "pct": 50}, "to": "caster"}]}])
        self.assertEqual(check_status(st, "x"), [])

    def test_nearest_ally_aura(self):
        a = {"name": "Ward", "radius": 99, "affects": "nearest_ally",
             "while_inside": [{"op": "modify", "value": "stat.armor", "mode": "fortify", "amount": 3}]}
        self.assertEqual(check_aura(a, "x"), [])


class Stage5Creatures(unittest.TestCase):
    def test_innate_is_never_magical(self):
        st = dict(STATUS_MINIMAL, categories=["innate"])
        self.assertEqual(check_status(st, "x"), [])
        self.assertTrue(check_status(dict(st, categories=["innate", "magical"]), "x"))

    def test_every_n_turns_and_kin_count(self):
        e = {"op": "heal", "amount": 5, "if": [{"every_n_turns": 2}]}
        self.assertEqual(check_effect(e, "x"), [])
        self.assertTrue(check_effect(dict(e, **{"if": [{"every_n_turns": 0}]}), "x"))
        a = {"name": "Pack", "radius": 0, "affects": "self", "while_inside": [
            {"op": "modify", "value": "stat.dodge", "mode": "fortify",
             "amount": {"from": "kin_count", "pct": 300, "add": -3, "min": 0, "cap": 12}}]}
        self.assertEqual(check_aura(a, "x"), [])


class Stage5Blows(unittest.TestCase):
    def test_blow_propagation(self):
        e = {"op": "modify", "value": "propagation.cleave.count", "mode": "fortify", "amount": 1,
             "applies_to": {"weapon_type": "axe"}}
        self.assertEqual(check_effect(e, "x"), [])
        self.assertTrue(check_effect(dict(e, value="propagation.cascade.max"), "x"))
        self.assertTrue(check_effect(dict(e, applies_to={"attack": True, "school": "fire"}), "x"))


class Stage5Grants(unittest.TestCase):
    def test_every_what(self):
        ok = [{"what": "xp", "amount": 5}, {"what": "gold", "amount": "moderate"},
              {"what": "gold", "amount": 10, "spend": True}, {"what": "item", "id": "health_potion"},
              {"what": "spell", "school": "white_magic"}, {"what": "supply", "kind": "food", "pct": 20, "spend": True},
              {"what": "flag", "name": "x", "value": True}, {"what": "karma", "realm": "hell", "amount": 2},
              {"what": "trait", "id": "devout", "remove": True}, {"what": "wound", "id": "deep_cut"},
              {"what": "sever"}, {"what": "skill", "id": "ritual", "amount": 1, "cap": 8},
              {"what": "attribute", "id": "random", "amount": -1}, {"what": "resurrect", "hp_pct": 50},
              {"what": "quest", "quest": {"id": "q"}}]
        for g in ok:
            self.assertEqual(check_effect(dict(g, op="grant"), "x"), [], g)

    def test_refusals(self):
        bad = [{"what": "loot"}, {"what": "xp"}, {"what": "xp", "amount": "lots"},
               {"what": "gold", "amount": "heaps"}, {"what": "supply", "kind": "gems", "amount": 1},
               {"what": "karma", "realm": "nowhere", "amount": 1}, {"what": "trait", "id": "x", "cap": 2},
               {"what": "quest", "quest": "q"}]
        for g in bad:
            self.assertTrue(check_effect(dict(g, op="grant"), "x"), g)


SPELL_OK = {"name": "Bolt", "schools": ["Air", "Sorcery"], "level": 3, "theme": "storm",
            "tags": [], "description": "x",
            "cost": {"mana": 40},
            "target": {"type": "single", "eligible": "enemy", "range": 4},
            "area": {"shape": "circle", "size": 2, "origin": "target"},
            "duration": "spellpower",
            "effects": [{"op": "damage", "amount": 20, "type": "lightning"},
                        {"op": "status", "action": "apply", "status": "Burning", "chance": 25}]}

STATUS_MINIMAL = {"name": "Held", "icon": "x", "polarity": "negative",
                  "categories": ["control"], "scope": "combat",
                  "duration": {"kind": "turns", "base": 1}, "stacking": {"mode": "refresh"}}

if __name__ == "__main__":
    unittest.main()
