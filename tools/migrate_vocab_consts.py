#!/usr/bin/env python3
"""Content editor phase 1, Task 3: turn every constant tools/build_vocab.py
copied into vocab.json into a static var that reads it. Kept for the record.

    const OPS: Array[String] = [ "damage", ... ]
becomes
    static var OPS: Array[String] = VocabData.list("EffectVocab", "OPS")

so the rest of the code keeps writing EffectVocab.OPS. The comments above each
declaration stay where they are; a trailing comment on the closing line stays
too.

    python3 tools/migrate_vocab_consts.py           # dry run
    python3 tools/migrate_vocab_consts.py --write
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_vocab  # noqa: E402

ROOT = build_vocab.ROOT


def migrate(path, owner, names):
    src = open(os.path.join(ROOT, path), encoding="utf-8").read()
    done = 0
    for name in names:
        m = re.search(r"^const (%s)\s*(?::\s*([^=\n]+?))?\s*=" % name, src, re.M)
        if not m:
            raise SystemExit(f"{path}: const {name} not found")
        typ = (m.group(2) or "").strip()
        getter = build_vocab.GETTERS[typ]
        start = m.start()
        i = m.end()
        while src[i] in " \t":
            i += 1
        if src[i] in "[{":
            body = build_vocab.literal_text(src, m.end())
            # literal_text drops comments inside the block, so find the true
            # end by matching brackets on the source itself.
            end = _block_end(src, i)
        else:
            line_end = src.find("\n", i)
            value_part = src[i:line_end]
            value = build_vocab.strip_comment(value_part).rstrip()
            end = i + len(value)
            body = value
        json.loads(re.sub(r",(\s*[\]}])", r"\1", body))   # was a literal
        decl = 'static var %s: %s = VocabData.%s("%s", "%s")' % (name, typ, getter, owner, name)
        notes = _kept_comments(src[i:end]) if src[i] in "[{" else []
        if notes:
            decl = "## In vocab.json; notes kept from the old literal:\n" + \
                "\n".join("##   " + n for n in notes) + "\n" + decl
        src = src[:start] + decl + src[end:]
        done += 1
    return src, done


def _kept_comments(block):
    """The comments inside a literal block, so they are not lost: an item's
    own comment as `item: comment`, a comment on a line of its own as is."""
    out = []
    for line in block.split("\n"):
        code = build_vocab.strip_comment(line)
        if code == line:
            continue
        comment = line[len(code):].lstrip("#").strip()
        if not comment:
            continue
        items = re.findall(r'"([^"]*)"', code)
        if not items:
            out.append(comment)
        elif ":" in code and code.strip().startswith('"') and re.match(r'\s*"[^"]*"\s*:', code):
            out.append(items[0] + ": " + comment)
        else:
            out.append(", ".join(items) + ": " + comment)
    return out


def _block_end(src, i):
    """Index just past the bracket that closes the one at src[i]."""
    depth = 0
    in_str = False
    escaped = False
    j = i
    while j < len(src):
        ch = src[j]
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
        elif ch == '"':
            in_str = True
        elif ch == "#":
            while src[j] != "\n":
                j += 1
            continue
        elif ch in "[{":
            depth += 1
        elif ch in "]}":
            depth -= 1
            if depth == 0:
                return j + 1
        j += 1
    raise ValueError("unbalanced")


def main():
    vocab, _skipped = build_vocab.build()
    total = 0
    for owner, (path, _names) in build_vocab.OWNERS.items():
        names = list(vocab[owner])
        src, done = migrate(path, owner, names)
        total += done
        print(f"{path}: {done}")
        if "--write" in sys.argv:
            with open(os.path.join(ROOT, path), "w", encoding="utf-8") as fh:
                fh.write(src)
    print("total", total)


if __name__ == "__main__":
    main()
