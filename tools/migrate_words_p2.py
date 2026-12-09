#!/usr/bin/env python3
"""Move TooltipText's wording dictionaries into resources/data/vocab.json
(content editor phase 2, Task 1). Kept for the record, like build_vocab.py.

The words a tooltip uses for flags, triggers, stats, conditions ... were
`const` dictionaries in scripts/ui/tooltip_text.gd, and the CONTENT.md port
(tools/content/sections/_effects_words.py) kept its own copies or read the
.gd file as text. After this they live in vocab.json under "TooltipText", the
class reads them through VocabData, and every Python tool through vocab.py.

    python3 tools/migrate_words_p2.py --vocab   # step 1: the group + verify pairs
    (run verify_vocab -- --write-snapshot while the consts are still in place)
    python3 tools/migrate_words_p2.py --consts  # step 2: the consts become static vars
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_vocab  # noqa: E402
import migrate_vocab_consts  # noqa: E402

ROOT = build_vocab.ROOT
OWNER = "TooltipText"
PATH = "scripts/ui/tooltip_text.gd"
NAMES = ["FLAG_LABELS", "POLARITY_WORDS", "TRIGGER_WORDS", "SOURCE_WORDS",
         "PERIODIC_WORDS", "STAT_WORDS", "WORLD_WORDS", "COND_WORDS",
         "SPELL_TARGET_WORDS", "SELECT_TAG_WORDS"]


def add_group():
    found = build_vocab.consts(PATH)
    vocab = json.load(open(build_vocab.OUT, encoding="utf-8"))
    vocab[OWNER] = {n: found[n][1] for n in NAMES}
    with open(build_vocab.OUT, "w", encoding="utf-8") as fh:
        json.dump(vocab, fh, indent="\t", ensure_ascii=False)
        fh.write("\n")
    # The verify pairs: the generated block gains one line per dictionary.
    src = open(build_vocab.VERIFY, encoding="utf-8").read()
    lines = "".join('\tp["%s.%s"] = [%s.%s, VocabData.dict("%s", "%s")]\n'
                    % (OWNER, n, OWNER, n, OWNER, n) for n in NAMES)
    marker = "\treturn p\n" + build_vocab.END
    assert src.count(marker) == 1
    src = src.replace(marker, lines + marker)
    with open(build_vocab.VERIFY, "w", encoding="utf-8") as fh:
        fh.write(src)
    print("vocab.json: TooltipText (%d); verify_vocab pairs added" % len(NAMES))


def convert():
    src, done = migrate_vocab_consts.migrate(PATH, OWNER, NAMES)
    with open(os.path.join(ROOT, PATH), "w", encoding="utf-8") as fh:
        fh.write(src)
    print("%s: %d consts converted" % (PATH, done))


if __name__ == "__main__":
    if "--vocab" in sys.argv:
        add_group()
    elif "--consts" in sys.argv:
        convert()
    else:
        print(__doc__)
