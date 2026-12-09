#!/usr/bin/env python3
"""Build resources/data/vocab.json from the GDScript constants (content editor
phase 1, Task 1). Kept for the record, like the migrate_*.py scripts: once the
constants are gone from the .gd files this script has nothing left to read.

The vocabulary used to live as `const` literals in GDScript, and the Python
tools read them back with regexes. This script copies every such literal into
vocab.json, grouped by the class that owns it, so both languages can read one
file:

    {"EffectVocab": {"OPS": ["damage", ...], ...}, "Zone": {"TRIGGERS": [...]}}

What it copies:
  * every top-level `const` of effect_vocab.gd whose value is a literal
    (strings, numbers, booleans, lists, dictionaries of those);
  * the named constants of other classes that the Python tools read
    (OTHER_OWNERS below).

A constant whose value is not a literal (it names another constant, or is an
expression) is skipped and reported; it stays in GDScript.

    python3 tools/build_vocab.py            # dry run: report what it would write
    python3 tools/build_vocab.py --write    # write vocab.json
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "resources", "data", "vocab.json")

# Constants that are code, not vocabulary: file paths and the spell-context
# enum (used in `match` patterns, which need a real const).
EXCLUDE = {"EffectVocab": {"ENEMY_DATA_DIR", "RACES_PATH", "NOT_SPELL", "SPELL_NO_SAVE",
                           "SPELL_SAVE"}}

# GDScript type -> the VocabData lookup that returns it.
GETTERS = {"Array[String]": "list", "Dictionary": "dict", "int": "integer",
           "float": "number", "String": "text"}

VERIFY = os.path.join(ROOT, "tools", "verify_vocab.gd")
BEGIN = "\t# BEGIN GENERATED (tools/build_vocab.py)\n"
END = "\t# END GENERATED\n"

# owner name -> (file, names to copy). None = every literal const in the file.
OWNERS = {
    "EffectVocab": ("scripts/effects/effect_vocab.gd", None),
    "Difficulty": ("scripts/combat/difficulty.gd", None),
    "CombatStats": ("scripts/combat/combat_stats.gd",
                    ["PERK_CONDITIONS", "TERRAIN_CONDITION_PREFIX", "DERIVED",
                     "MODIFIABLE", "DATA_KEYWORDS"]),
    "SaveSystem": ("scripts/combat/save_system.gd", ["ATTRIBUTES"]),
    "StatusOps": ("scripts/combat/status_ops.gd", ["OPS", "TAGS"]),
    "Repositioning": ("scripts/combat/repositioning.gd", ["MODES"]),
    "Resurrection": ("scripts/combat/resurrection.gd", ["TIERS", "SCOPES"]),
    "PerkSystem": ("scripts/autoload/perk_system.gd", ["MAGIC_SCHOOLS"]),
    "Resistance": ("scripts/combat/resistance.gd", ["AFFLICTIONS"]),
    "AuraSystem": ("scripts/combat/aura_system.gd", ["AFFECTS"]),
    "Zone": ("scripts/combat/zone.gd", ["TRIGGERS", "AFFECTS", "DRIFTS", "PAIR_ROLES"]),
    "EffectResolver": ("scripts/effects/effect_resolver.gd", ["POSITION_OPS"]),
    "MapManager": ("scripts/autoload/map_manager.gd", ["MOB_EFFECTS", "REVEAL_GROUPS"]),
    "Ground": ("scripts/combat/ground.gd", ["TILE_TYPES", "HAZARDS", "OBSTACLES"]),
    "DamageType": ("scripts/combat/damage_type.gd", ["CATEGORIES", "RESISTANCE_SCOPES"]),
}


def strip_comment(line):
    """The line without a trailing `# ...` comment (a '#' inside a string stays)."""
    in_str = False
    escaped = False
    for i, ch in enumerate(line):
        if escaped:
            escaped = False
        elif ch == "\\" and in_str:
            escaped = True
        elif ch == '"':
            in_str = not in_str
        elif ch == "#" and not in_str:
            return line[:i]
    return line


def literal_text(src, start):
    """From src[start] (just after '='), the text of the value: a bracketed
    block matched to its end, or the rest of the line."""
    i = start
    while i < len(src) and src[i] in " \t":
        i += 1
    if i < len(src) and src[i] in "[{":
        depth = 0
        in_str = False
        escaped = False
        j = i
        out = []
        while j < len(src):
            ch = src[j]
            if in_str:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == '"':
                    in_str = False
            else:
                if ch == '"':
                    in_str = True
                elif ch == "#":          # comment to end of line
                    while j < len(src) and src[j] != "\n":
                        j += 1
                    continue
                elif ch in "[{":
                    depth += 1
                elif ch in "]}":
                    depth -= 1
                    if depth == 0:
                        out.append(ch)
                        return "".join(out)
            out.append(ch)
            j += 1
        raise ValueError("unbalanced brackets")
    end = src.find("\n", i)
    return strip_comment(src[i:end if end >= 0 else len(src)]).strip()


def to_json_value(text):
    """A GDScript literal as a Python value, or raise ValueError."""
    t = re.sub(r",(\s*[\]}])", r"\1", text)      # trailing commas
    return json.loads(t)


def consts(path):
    """{name: (type_text, value or None)} for every top-level const."""
    src = open(os.path.join(ROOT, path), encoding="utf-8").read()
    found = {}
    for m in re.finditer(r"^const (\w+)\s*(?::\s*([^=\n]+?))?\s*=", src, re.M):
        name, typ = m.group(1), (m.group(2) or "").strip()
        try:
            text = literal_text(src, m.end())
            value = to_json_value(text)
        except (ValueError, json.JSONDecodeError):
            value = None
        found[name] = (typ, value)
    return found


def build():
    vocab = {}
    skipped = []
    for owner, (path, names) in OWNERS.items():
        found = consts(path)
        wanted = names if names is not None else list(found)
        group = {}
        for name in wanted:
            if name in EXCLUDE.get(owner, ()):
                continue
            if name not in found:
                raise SystemExit(f"build_vocab: {path} has no const {name}")
            typ, value = found[name]
            if value is None:
                skipped.append(f"{owner}.{name} ({path}): not a literal, stays in GDScript")
                continue
            group[name] = value
            types[(owner, name)] = typ
        vocab[owner] = group
    return vocab, skipped


types = {}   # (owner, name) -> GDScript type text, filled by build()


def access(owner):
    """How GDScript reaches the owner: a class_name, or an autoload."""
    return owner   # every owner is a class_name or an autoload of that name


def generated_block(vocab):
    """The body of verify_vocab.gd's _pairs(): for each constant, the value as
    the class gives it and as VocabData gives it."""
    lines = [BEGIN, "\tvar p: Dictionary = {}\n"]
    for owner, group in vocab.items():
        for name in group:
            getter = GETTERS[types[(owner, name)]]
            lines.append('\tp["%s.%s"] = [%s.%s, VocabData.%s("%s", "%s")]\n'
                         % (owner, name, access(owner), name, getter, owner, name))
    lines.append("\treturn p\n")
    lines.append(END)
    return "".join(lines)


def write_verify(vocab):
    src = open(VERIFY, encoding="utf-8").read()
    a = src.index(BEGIN)
    b = src.index(END) + len(END)
    with open(VERIFY, "w", encoding="utf-8") as fh:
        fh.write(src[:a] + generated_block(vocab) + src[b:])


def whole_floats(path_names):
    """Literals written as a whole-valued float (`2.0`): Godot's JSON parser
    returns every number as a float and VocabData turns whole ones back into
    ints, so these would change type. Reported so each can be handled."""
    out = []
    for owner, (path, names) in OWNERS.items():
        src = open(os.path.join(ROOT, path), encoding="utf-8").read()
        for m in re.finditer(r"^const (\w+)\s*(?::\s*([^=\n]+?))?\s*=", src, re.M):
            if names is not None and m.group(1) not in names:
                continue
            try:
                text = literal_text(src, m.end())
            except ValueError:
                continue
            no_strings = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
            if re.search(r"(?<![\w.])-?\d+\.0+(?![\d])", no_strings):
                out.append(f"{owner}.{m.group(1)}")
    return out


def main():
    vocab, skipped = build()
    count = sum(len(g) for g in vocab.values())
    for line in skipped:
        print("skip:", line)
    floats = whole_floats(OWNERS)
    for name in floats:
        print("whole-valued float literal:", name)
    print(f"{count} constants in {len(vocab)} owners")
    if "--write" in sys.argv:
        with open(OUT, "w", encoding="utf-8") as fh:
            json.dump(vocab, fh, indent="\t", ensure_ascii=False)
            fh.write("\n")
        print("wrote", os.path.relpath(OUT, ROOT))
        write_verify(vocab)
        print("wrote", os.path.relpath(VERIFY, ROOT))


if __name__ == "__main__":
    main()
