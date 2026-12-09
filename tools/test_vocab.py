"""tools/vocab.py reads every constant tools/build_vocab.py moved into
resources/data/vocab.json, and the file holds nothing the build did not put
there (content editor phase 1, Task 1).

    python3 tools/test_vocab.py
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import vocab  # noqa: E402
import build_vocab  # noqa: E402

TOOLS = os.path.dirname(os.path.abspath(__file__))

# Python files that still open a named .gd file, and why. Every other value a
# tool needs comes from vocab.json. A new entry here needs a reason.
GD_READERS_ALLOWED = {
    # Content tables still written in GDScript; they move to data files of
    # their own (TODO), not into the vocabulary.
    ("effect_check.py", "scripts/autoload/game_state.gd"),          # WORLDS
    ("validate_data.py", "scripts/autoload/relationship_system.gd"),  # bands
    ("validate_data.py", "scripts/autoload/wound_system.gd"),       # WOUND_TYPES
    # Wording: moves into vocab.json with the generator (phase 2).
    ("_effects_words.py", "scripts/ui/tooltip_text.gd"),            # FLAG_LABELS
    # A scan of code (the match arms), not a value read.
    ("test_effect_vocab.py", "scripts/autoload/aoe_resolver.gd"),
}
# Scripts kept for the record: they ran once against code that is gone.
HISTORICAL = ("build_vocab.py", "migrate_", "rename_statuses.py", "test_vocab.py")


class VocabFile(unittest.TestCase):
    def test_every_owner_has_names(self):
        data = vocab.vocab_all()
        self.assertGreater(len(data), 10)
        for owner, group in data.items():
            self.assertIsInstance(group, dict, owner)
            self.assertTrue(group, f"{owner} is empty")

    def test_lookups(self):
        self.assertIn("damage", vocab.vocab_list("EffectVocab", "OPS"))
        self.assertIn("damage", vocab.vocab_dict("EffectVocab", "OP_FIELDS"))
        self.assertEqual(vocab.vocab_text("EffectVocab", "SUMMONS_PREFIX"), "summons.")
        self.assertIsInstance(vocab.vocab_int("EffectVocab", "DEFAULT_TRIGGER_LIMIT"), int)

    def test_missing_name_raises(self):
        with self.assertRaises(KeyError):
            vocab.vocab_list("EffectVocab", "NO_SUCH_LIST")
        with self.assertRaises(KeyError):
            vocab.vocab_list("NoSuchOwner", "OPS")

    def test_no_whole_valued_floats(self):
        # Godot reads every JSON number as a float and VocabData turns whole
        # ones into ints; a 2.0 meant as a float would change type.
        def walk(v, where):
            if isinstance(v, float):
                self.assertNotEqual(v, int(v), f"{where}: whole-valued float {v}")
            elif isinstance(v, list):
                for i, x in enumerate(v):
                    walk(x, f"{where}[{i}]")
            elif isinstance(v, dict):
                for k, x in v.items():
                    walk(x, f"{where}.{k}")
        walk(vocab.vocab_all(), "vocab")


class NoValueReadsFromGDScript(unittest.TestCase):
    def test_only_allowed_gd_reads(self):
        import re
        found = set()
        for dirpath, _dirs, files in os.walk(TOOLS):
            for name in files:
                if not name.endswith(".py") or name.startswith(HISTORICAL):
                    continue
                src = open(os.path.join(dirpath, name), encoding="utf-8").read()
                for path in re.findall(r'"(scripts/[\w/]+\.gd)"', src):
                    found.add((name, path))
        self.assertEqual(found - GD_READERS_ALLOWED, set(),
                         "a tool reads a value from GDScript: put it in vocab.json")


class FileMatchesCode(unittest.TestCase):
    """While the GDScript literals still exist (until phase 1 Task 3 removes
    them), vocab.json must equal them."""

    def test_vocab_equals_gd_literals(self):
        built, _skipped = build_vocab.build()
        self.assertEqual(built, vocab.vocab_all())


if __name__ == "__main__":
    unittest.main()
