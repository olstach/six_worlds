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


if __name__ == "__main__":
    unittest.main()
