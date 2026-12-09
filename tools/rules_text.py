#!/usr/bin/env python3
"""The rules-text generator's command line (content editor phase 2).

    python3 tools/rules_text.py --report perk           every perk: today's description beside the draft
    python3 tools/rules_text.py --entry perk:parry      one entry, plain and with its tokens
    python3 tools/rules_text.py --unworded              what the generator cannot word yet, counted
    python3 tools/rules_text.py --states                description states by kind

Kinds: status aura zone spell perk trait upgrade item. Writes nothing:
drafts are read here (and in the editor, phase 3); phase 4's review queue
writes them into the data.
"""
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rules_text import catalog, containers, states, tokens  # noqa: E402

UNWORDED = re.compile("⟨unworded: ([^⟩]*)⟩")


def draft(kind: str, eid: str, entry: dict) -> str:
    """The draft, or the crash written as an unworded part."""
    try:
        return containers.describe(kind, entry, eid)
    except Exception as err:  # noqa: BLE001 — reported, never hidden
        return "⟨unworded: crash %s:%s %r⟩" % (kind, eid, err)


def unworded() -> collections.Counter:
    c = collections.Counter()
    for kind in catalog.KINDS:
        for eid, e in catalog.entries(kind).items():
            for m in UNWORDED.findall(draft(kind, eid, e)):
                c[" ".join(m.split(" ")[:2])] += 1
    return c


def main(argv):
    if "--entry" in argv:
        kind, _, eid = argv[argv.index("--entry") + 1].partition(":")
        e = catalog.entries(kind)[eid]
        text = draft(kind, eid, e)
        print(tokens.plain(text) + "\n\n" + text)
        return 0
    if "--report" in argv:
        kind = argv[argv.index("--report") + 1]
        for eid, e in catalog.entries(kind).items():
            print("## %s" % eid)
            if e.get("description"):
                print("  now:   " + str(e["description"]))
            print("  draft: " + tokens.plain(draft(kind, eid, e)))
        return 0
    if "--unworded" in argv:
        c = unworded()
        for k, n in c.most_common():
            print(n, k)
        total = sum(len(catalog.entries(k)) for k in catalog.KINDS)
        print("%d entries, %d unworded parts" % (total, sum(c.values())))
        return 0
    if "--states" in argv:
        record = states.load_record()
        for kind in catalog.KINDS:
            c = collections.Counter(states.state(kind, eid, e, record)
                                    for eid, e in catalog.entries(kind).items())
            print("%-8s %s" % (kind, ", ".join("%s %d" % kv for kv in sorted(c.items()))))
        return 0
    print(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
