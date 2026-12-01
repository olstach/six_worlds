# tools/test_content_sections_rules.py -- Task 5c: skills, perks, spells, statuses
import json, os, re, shutil, sys, tempfile, unittest
from pathlib import Path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from content import jsonio, mdformat, sync
import content.sections as sections_pkg
from content.model import Doc
from content.sections import skills, perks, spells, statuses
from content.sections._effects_words import spell_body, spell_parts
from test_content_sections import walk   # reuse the shared helpers
ROOT = Path(__file__).resolve().parent.parent
MODULES = [skills, perks, spells, statuses]


def real(d):
    return [k for k in d if not k.startswith("_")]


class RulesRoundTrip(unittest.TestCase):
    def check_entry(self, ds, entry, parsed):
        """Like the shared check_entry, but a writing field whose JSON key is
        absent must read as "" (it renders as (empty))."""
        for f in entry.fields:
            if f.kind == "context":
                continue
            got = parsed.fields[f.name]
            if f.kind == "list":
                self.assertEqual(mdformat.split_list(got), f.value, (entry.key, f.name))
                continue
            self.assertEqual(got, f.value, (entry.key, f.name))
            node = ds.get_at(f.path[:-1])          # the parent must exist
            key = f.path[-1]
            present = key in node if isinstance(node, dict) else key < len(node)
            self.assertEqual(node[key] if present else "", f.value, (entry.key, f.name))
        self.assertEqual(len(parsed.children), len(entry.children), entry.key)
        for ce, cp in zip(entry.children, parsed.children):
            self.check_entry(ds, ce, cp)

    def test_every_module_round_trips_over_real_data(self):
        ds = jsonio.DataSet.load(ROOT)
        for mod in MODULES:
            with self.subTest(section=mod.TITLE):
                group = mod.build(ds)
                doc = Doc(sections=[group])
                text = mdformat.render(doc)
                parsed = mdformat.parse(text)
                self.assertEqual(parsed.stray, [], mod.TITLE)
                keys = [e.key for e in walk(group)]
                self.assertEqual(len(keys), len(set(keys)), "duplicate entry keys")
                for e in walk(group):
                    self.assertNotIn("`", e.title, e.key)
                    self.assertNotIn("`", e.context, e.key)
                    self.assertNotIn("\n", e.context, e.key)
                index = mdformat.location_index(doc)
                self.assertEqual(set(index), set(parsed.entries))
                for loc, entry in index.items():
                    self.assertEqual(parsed.entries[loc].title, entry.title, loc)
                    self.check_entry(ds, entry, parsed.entries[loc])
                self.assertEqual(mdformat.render(Doc(sections=[mod.build(ds)])), text)

    def test_skills_cover_every_skill(self):
        ds = jsonio.DataSet.load(ROOT)
        data = ds.get(skills.FILE)
        n = sum(1 for e in walk(skills.build(ds)) if not e.key.startswith("skills:element:"))
        self.assertEqual(n, len(real(data["skills"])))
        n_el = sum(1 for e in walk(skills.build(ds)) if e.key.startswith("skills:element:"))
        self.assertEqual(n_el, len(real(data["elements"])))

    def test_perks_cover_every_perk(self):
        ds = jsonio.DataSet.load(ROOT)
        data = ds.get(perks.FILE)
        es = list(walk(perks.build(ds)))
        self.assertEqual(sum(e.key.startswith("perks:skill_perks:") for e in es),
                         len(real(data["skill_perks"])))
        self.assertEqual(sum(e.key.startswith("perks:cross_perks:") for e in es),
                         len(real(data["cross_perks"])))

    def test_spells_cover_every_spell(self):
        ds = jsonio.DataSet.load(ROOT)
        es = [e for e in walk(spells.build(ds)) if e.ident != "notes"]
        self.assertEqual(len(es), len(real(ds.get(spells.FILE)["spells"])))

    def test_school_notes_become_fields(self):
        ds = jsonio.DataSet.load(ROOT)
        notes = [e for e in walk(spells.build(ds)) if e.ident == "notes"]
        want = sum(1 for v in ds.get(spells.FILE)["school_notes"].values()
                   for x in v.values() if isinstance(x, str))
        self.assertEqual(sum(len(e.fields) for e in notes), want)

    def test_status_category_titles_are_readable(self):
        self.assertEqual(statuses.category_title("cc"), "Crowd control")
        self.assertEqual(statuses.category_title("dot"), "Damage over time")
        self.assertEqual(statuses.category_title("hot"), "Healing over time")
        self.assertEqual(statuses.category_title("dot_cc"),
                         "Damage over time and crowd control")
        self.assertEqual(statuses.category_title("debuff_dot"),
                         "Debuff and damage over time")
        self.assertEqual(statuses.category_title("buff"), "Buff")
        ds = jsonio.DataSet.load(ROOT)
        self.assertEqual(statuses.category_title("elemental.fire"), "Elemental fire")
        heads = {g.ident: g.title for g in statuses.build(ds).groups}
        self.assertEqual(heads["control"], "Control")      # the id stays the ident
        self.assertEqual(heads["positive"], "Positive")    # no category: polarity

    def test_status_group_skips_magical(self):
        self.assertEqual(statuses.group_of({"categories": ["magical", "control"]}), "control")
        self.assertEqual(statuses.group_of({"categories": ["magical"],
                                            "polarity": "negative"}), "negative")
        self.assertEqual(statuses.group_of({"polarity": "positive"}), "positive")

    def test_status_context_line_is_worded_from_the_fields(self):
        """Task 7: the line is built from the new fields, as the tooltip words
        them (a stat buff, a control with flags, damage over time, a
        retaliation and two statuses named for a number)."""
        rows = {s["name"]: s for s in
                jsonio.DataSet.load(ROOT).get(statuses.FILE)["statuses"]}
        ctx = {n: statuses._context(rows[n]) for n in
               ["Hasted", "Stunned", "Burning", "Lightning_Form",
                "Finesse_Up", "Fire_Resistance", "Armor_Debuff"]}
        self.assertEqual(ctx["Hasted"],
                         "positive \u00b7 spellpower \u00b7 +5 initiative \u00b7 +2 movement")
        self.assertEqual(ctx["Armor_Debuff"],
                         "negative \u00b7 spellpower \u00b7 \u221220 armor")
        for want in ["negative \u00b7 turns 1", "cannot act", "skips next turn",
                     "save constitution"]:
            self.assertIn(want, ctx["Stunned"])
        self.assertIn("5 fire damage (or the spell's value) at the start of each turn",
                      ctx["Burning"])
        self.assertIn("when struck in melee: 10 lightning damage"
                      " to the attacker (plus the spell's value), 30% chance of Stunned (1 turn) on the attacker",
                      ctx["Lightning_Form"])
        self.assertIn("immune to lightning", ctx["Lightning_Form"])
        self.assertIn("+2 Finesse", ctx["Finesse_Up"])
        self.assertIn("fire resistance +25%", ctx["Fire_Resistance"])

    def test_every_status_has_a_context_line_and_every_flag_words(self):
        rows = jsonio.DataSet.load(ROOT).get(statuses.FILE)["statuses"]
        for s in rows:
            has_fields = any(s.get(k) for k in
                             ("while_active", "periodic", "flags", "triggers", "save", "spread", "aura"))
            stub = "Unbuilt" in str(s.get("notes", ""))
            if not has_fields and (s.get("description") or stub):
                continue
            # More than polarity and duration: something was worded.
            line = statuses._context(s)
            base = 1 + (1 if (s.get("duration") or {}).get("kind") else 0)
            self.assertGreater(len(line.split(" \u00b7 ")), base,
                               (s["name"], line))
        vocab = (ROOT / "scripts/effects/effect_vocab.gd").read_text(encoding="utf-8")
        block = vocab.split("const FLAGS: Array[String] = [", 1)[1].split("]", 1)[0]
        for flag in re.findall(r'"([a-z_0-9]+)"', block):
            self.assertIn(flag, statuses.FLAG_LABELS, flag)

    def test_python_wording_matches_the_game_for_every_status(self):
        """The CONTENT.md context line (statuses.py) and the tooltip
        (tooltip_text.gd) are two ports of one wording. verify_tooltips writes
        the game's lines to tools/fixtures/status_wording.json; they must equal
        statuses.effect_parts for EVERY status. After a wording change,
        regenerate the fixture with:
          godot --headless --path . tools/verify_tooltips.tscn -- --write-wording
        """
        fixture = json.loads((ROOT / "tools/fixtures/status_wording.json")
                             .read_text(encoding="utf-8"))
        rows = jsonio.DataSet.load(ROOT).get(statuses.FILE)["statuses"]
        self.assertEqual(sorted(fixture), sorted(s["name"] for s in rows))
        for s in rows:
            self.assertEqual(statuses.effect_parts(s), fixture[s["name"]], s["name"])

    def test_python_spell_wording_matches_the_game_for_every_spell(self):
        """The spell context line (_effects_words.spell_parts) and the spell
        tooltip (TooltipText.spell_body) are two ports of one wording.
        tools/fixtures/spell_wording.json is the game's side; regenerate it
        after a wording change with
          godot --headless --path . tools/verify_tooltips.tscn -- --write-wording
        """
        fixture = json.loads((ROOT / "tools/fixtures/spell_wording.json")
                             .read_text(encoding="utf-8"))
        rows = jsonio.DataSet.load(ROOT).get(spells.FILE)["spells"]
        real_rows = {k: v for k, v in rows.items()
                     if not k.startswith("_") and isinstance(v, dict)}
        self.assertEqual(sorted(fixture), sorted(real_rows))
        for sid, sp in real_rows.items():
            self.assertEqual(spell_parts(sp), fixture[sid], sid)

    def test_python_perk_wording_matches_the_game(self):
        """A perk's data line (perks.perk_parts) and its tooltip lines
        (TooltipText.perk_lines) are two ports of one wording;
        tools/fixtures/perk_wording.json is the game's side (perks whose data
        does something), regenerated with
          godot --headless --path . tools/verify_tooltips.tscn -- --write-wording
        """
        from content.sections import perks
        fixture = json.loads((ROOT / "tools/fixtures/perk_wording.json")
                             .read_text(encoding="utf-8"))
        data = jsonio.DataSet.load(ROOT).get(perks.FILE)
        rows = {}
        for section in ("skill_perks", "cross_perks"):
            for pid, p in data[section].items():
                if not pid.startswith("_") and isinstance(p, dict):
                    rows[pid] = perks.perk_parts(p)
        probe = fixture.pop("_probe")
        self.assertEqual(perks.perk_parts(probe["def"]), probe["lines"])
        self.assertEqual(sorted(fixture), sorted(k for k, v in rows.items() if v))
        for pid, lines in fixture.items():
            self.assertEqual(rows[pid], lines, pid)

    def test_a_line_that_starts_with_a_status_name_keeps_its_capitals(self):
        """Lower-casing the first letter must not reach inside a status name
        ("soul Burning"), only a plain word ("Cannot move")."""
        from content.sections._effects_words import _lc
        self.assertEqual(_lc("Fire Resistance (the spell's duration)"),
                         "Fire Resistance (the spell's duration)")
        self.assertEqual(_lc("Soul Burning (3 turns)"), "Soul Burning (3 turns)")
        self.assertEqual(_lc("Cannot move"), "cannot move")
        rows = jsonio.DataSet.load(ROOT).get(spells.FILE)["spells"]
        for sid in ("cooling_mist", "soul_burn"):
            for line in spell_parts(rows[sid]):
                self.assertFalse(line[:1].islower() and line.split(" ")[0] in ("fire", "soul"),
                                 (sid, line))

    def test_damage_that_gets_spellpower_says_so_whatever_its_amount(self):
        """SpellPipeline adds spellpower to every damage that is not `plain`,
        a percentage or `from:` amount included."""
        rows = jsonio.DataSet.load(ROOT).get(spells.FILE)["spells"]
        for sid in ("liberate", "implosion"):
            self.assertTrue(any("plus spellpower" in l for l in spell_body(rows[sid])),
                            (sid, spell_body(rows[sid])))

    def test_a_save_nothing_rolls_is_not_claimed(self):
        """Since 3b Berserk's status rides on its save and the words say so;
        a save no effect answers to is still not claimed."""
        rows = jsonio.DataSet.load(ROOT).get(spells.FILE)["spells"]
        body = " ".join(spell_body(rows["berserk"]))
        self.assertIn("Save (Focus, normal): on a fail Berserk", body)
        unrolled = {"target": {"type": "single", "eligible": "enemy"}, "save": {"stat": "focus"},
                    "effects": [{"op": "status", "action": "apply", "status": "Berserk"}]}
        body = " ".join(spell_body(unrolled))
        self.assertNotIn("Save", body)
        self.assertNotIn("on a fail", body)
        deathfog = " ".join(spell_body(rows["deathfog"]))
        self.assertIn("Save (Constitution, normal): on a fail kills it outright", deathfog)

    def test_every_spell_says_what_it_does(self):
        rows = jsonio.DataSet.load(ROOT).get(spells.FILE)["spells"]
        for sid, sp in rows.items():
            if sid.startswith("_") or not isinstance(sp, dict):
                continue
            body = spell_body(sp)
            if sp.get("effects"):
                self.assertGreater(len(body), 1, sid)
            self.assertFalse(any("?" in line for line in body), (sid, body))

    def test_statuses_cover_every_status(self):
        ds = jsonio.DataSet.load(ROOT)
        es = list(walk(statuses.build(ds)))
        self.assertEqual(len(es), len(ds.get(statuses.FILE)["statuses"]))
        # a status address uses its list index
        e = es[0]
        self.assertEqual(e.title_path[1:3], ("statuses", int(e.key.split(":")[1])))

    def test_absent_status_description_can_be_filled_in(self):
        ds = jsonio.DataSet.load(ROOT)
        rows = ds.get(statuses.FILE)["statuses"]
        idx = next(i for i, s in enumerate(rows) if "description" not in s)
        name = rows[idx]["name"]
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp)
        shutil.copytree(ROOT / "resources/data", tmp / "resources/data")
        (tmp / "tools").mkdir()
        saved = sections_pkg.SECTIONS
        sections_pkg.SECTIONS = [statuses]
        try:
            self.assertEqual(sync.run(tmp, write=True).exit_code, 0)
            doc = tmp / "CONTENT.md"
            lines = doc.read_text(encoding="utf-8").split("\n")
            at = next(i for i, l in enumerate(lines) if l.startswith(f"- **{name}** `"))
            self.assertIn("(empty)", lines[at + 1])
            lines[at + 1] = lines[at + 1].replace("(empty)", "A filled-in gap.")
            doc.write_text("\n".join(lines), encoding="utf-8")
            sync.run(tmp, write=True)
        finally:
            sections_pkg.SECTIONS = saved
        out = json.loads((tmp / statuses.FILE).read_text(encoding="utf-8"))
        self.assertEqual(out["statuses"][idx]["description"], "A filled-in gap.")


if __name__ == "__main__":
    unittest.main()
