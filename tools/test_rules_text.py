#!/usr/bin/env python3
"""Tests of the rules-text generator (tools/rules_text, content editor phase 2)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rules_text import effects, tokens, words  # noqa: E402


class Tokens(unittest.TestCase):
    ENTRY = {"effects": [{"op": "damage", "amount": {"from": "caster.spellpower", "pct": 200}}],
             "duration": 3}

    def test_parse(self):
        text = "Deals {twice your spellpower|effects.0.amount} fire damage. It is {Burning|status:Burning}."
        found = tokens.parse(text)
        self.assertEqual([(t.words, t.kind, t.name) for t in found],
                         [("twice your spellpower", "path", "effects.0.amount"),
                          ("Burning", "status", "Burning")])

    def test_plain(self):
        self.assertEqual(tokens.plain("for {3|duration} turns, {stacks|term:stacks}"),
                         "for 3 turns, stacks")

    def test_resolve(self):
        self.assertEqual(tokens.resolve(self.ENTRY, "effects.0.amount.pct"), 200)
        self.assertEqual(tokens.resolve(self.ENTRY, "duration"), 3)
        for bad in ("effects.1", "effects.x", "nope", "duration.x"):
            with self.assertRaises(KeyError):
                tokens.resolve(self.ENTRY, bad)

    def test_problems(self):
        ok = "For {3|duration} turns it is {Burning|status:Burning}; {stacks|term:stacks}."
        self.assertEqual(tokens.problems(ok, self.ENTRY, {"Burning"}, {"stacks"}), [])
        bad = "{x|effects.4} {Frozen|status:Frozen} {y|term:nope} {broken"
        self.assertEqual(len(tokens.problems(bad, self.ENTRY, {"Burning"}, {"stacks"})), 4)

    def test_a_colon_in_words_is_not_a_kind(self):
        self.assertEqual(tokens.parse("{a|world:x}")[0].kind, "path")


class Wording(unittest.TestCase):
    def test_every_vocabulary_name_is_worded(self):
        for table, unworded, extra in words.coverage():
            self.assertEqual(unworded, [], f"{table}: no wording for {unworded}")
            self.assertEqual(extra, [], f"{table}: wording for names not in the vocabulary: {extra}")

    def test_both_persons(self):
        self.assertEqual(words.trigger("struck", words.YOU), "When you are struck")
        self.assertEqual(words.trigger("struck", words.IT), "When it is struck")
        self.assertEqual(words.selector("caster", words.YOU), "you")
        self.assertEqual(words.flag("rooted", words.IT), "It is rooted in place.")
        self.assertEqual(words.flag("rooted", words.YOU), "You are rooted in place.")
        self.assertEqual(words.flag("statuses_unresistable", words.YOU),
                         "The statuses you apply cannot be resisted.")

    def test_flag_templates_leave_no_marker(self):
        for name in words.vocab_list("EffectVocab", "FLAGS"):
            for person in (words.IT, words.YOU):
                self.assertNotIn("<", words.flag(name, person), name)

    def test_glossary_tokens_in_the_wording_resolve(self):
        terms = words.glossary()
        texts = []
        for table in ("TRIGGERS", "SOURCE", "STATS", "SELECTORS", "DURATIONS", "CONDITIONS", "FLAGS"):
            for v in words.vocab_dict("RulesText", table).values():
                texts.extend(v.values() if isinstance(v, dict) else [v])
        for text in texts:
            self.assertEqual(tokens.problems(text, {}, effects.status_ids(), terms), [], text)

    def test_glossary_is_american(self):
        for term, text in words.glossary().items():
            for british in ("armour", "colour", "behaviour", "defence", "flavour"):
                self.assertNotIn(british, text.lower(), term)


class Sentences(unittest.TestCase):
    """Drafts of real entries, each checked by hand against the style guide
    and the code path it describes (docs/rules-text-style.md)."""

    def draft(self, kind, eid):
        from rules_text import catalog, containers
        return tokens.plain(containers.describe(kind, catalog.entries(kind)[eid], eid))

    def test_status_periodic_stacking_spread(self):
        self.assertEqual(self.draft("status", "Burning"),
                         "At the start of its turn, it takes 5 fire damage. At the start of its "
                         "turn, it has a 15% chance to spread to each unit next to it. Ice damage "
                         "ends it. Each application is separate, with its own duration.")

    def test_status_flags_and_save(self):
        self.assertEqual(self.draft("status", "Held"),
                         "It cannot move. It cannot act. It loses concentration. At the start of "
                         "its turn, it makes a Strength save (DC 15); on a pass, the status ends. "
                         "It lasts until it passes the save.")

    def test_trigger_source_and_borrowed_amount(self):
        self.assertEqual(self.draft("status", "Fireshield"),
                         "When it is struck in melee, the attacker takes fire damage equal to 5 "
                         "plus the value its source set.")

    def test_spell_adds_spell_power_and_variance(self):
        self.assertIn("takes 150 plus your spell power burning debris damage (±15%)",
                      self.draft("spell", "meteor_shower"))

    def test_spell_save(self):
        self.assertEqual(self.draft("spell", "tangleroot"),
                         "Costs 15 mana. Target: one enemy. The target must make a Finesse save "
                         "(medium). On a fail, the target is Rooted for the spell duration.")

    def test_technique_gets_no_spell_power(self):
        text = self.draft("perk", "lunge")
        self.assertNotIn("spell power", text)
        self.assertIn("You dash up to 2 tiles toward the target", text)

    def test_resistances_merge(self):
        self.assertIn("+15% resistance to Feared, Charmed, Confused and Berserk",
                      self.draft("perk", "centered_stance"))

    def test_reaction_trigger_states_its_default_limit(self):
        from rules_text import containers
        t = {"on": "enemy_enters_reach", "effects": [{"op": "attack"}]}
        text = " ".join(containers.trigger_sentences(t, words.YOU, "triggers.0"))
        self.assertIn("At most 3 times per turn.", text)

    def test_zone_rounds_are_clamped_and_said(self):
        from rules_text import effects
        scene = effects.Scene(effects.Who.owner(), "the target")
        text = tokens.plain(effects.sentence({"op": "zone", "zone": "grave_soil", "duration": "spellpower"},
                                             scene, "effects.0"))
        self.assertIn("for rounds equal to your spell power (2–12)", text)
        text = tokens.plain(effects.sentence({"op": "zone", "zone": "grave_soil", "duration": 40},
                                             scene, "effects.0"))
        self.assertIn("for 12 rounds", text)

    def test_every_entry_checks_clean(self):
        # Unworded parts, tokens that do not resolve, stale descriptions:
        # the same check validate_data.py runs.
        from rules_text.check import Checker
        self.assertEqual(Checker().all_problems()[:10], [])

    def test_a_stale_description_fails(self):
        from rules_text import states
        from rules_text.check import Checker
        entry = {"name": "X", "description": "Hand-written.",
                 "while_active": [{"op": "modify", "value": "stat.armor", "mode": "fortify", "amount": 2}]}
        c = Checker()
        c.record = {}
        states.mark_written(c.record, "status", "X", entry)
        self.assertEqual(states.state("status", "X", entry, c.record), states.HAND)
        entry["while_active"][0]["amount"] = 3
        self.assertEqual(states.state("status", "X", entry, c.record), states.STALE)
        self.assertTrue(any("stale" in p for p in c.problems("status", "X", entry)))
        entry["flavor"] = "New flavor."      # writing fields do not make it stale
        states.mark_written(c.record, "status", "X", entry)
        entry["flavor"] = "Other flavor."
        self.assertEqual(states.state("status", "X", entry, c.record), states.HAND)

    def test_a_broken_token_in_a_description_fails(self):
        from rules_text.check import Checker
        entry = {"name": "X", "description": "Deals {5|effects.9.amount} damage."}
        self.assertTrue(any("description" in p for p in Checker().problems("status", "X", entry)))

if __name__ == "__main__":
    unittest.main()
