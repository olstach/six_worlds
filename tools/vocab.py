"""The vocabulary of the game's data language, read from
resources/data/vocab.json (content editor phase 1; the Python side of
scripts/effects/vocab_data.gd).

The file is grouped by the GDScript class that uses each list, so a name here
and a name in the code are the same word:

    from vocab import vocab_list
    OPS = vocab_list("EffectVocab", "OPS")

A missing owner or name raises KeyError naming both, never an empty list, so a
typo cannot quietly turn a check off.
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATH = os.path.join(ROOT, "resources", "data", "vocab.json")

_data = None


def _load():
    global _data
    if _data is None:
        with open(PATH, encoding="utf-8") as fh:
            _data = json.load(fh)
    return _data


def has_vocab():
    """False in a copy of tools/ without the game (content_sync's own tests)."""
    return os.path.isfile(PATH)


def vocab_value(owner, name):
    group = _load().get(owner)
    if not isinstance(group, dict) or name not in group:
        raise KeyError(f"vocab.json has no {owner}.{name}")
    return group[name]


def vocab_list(owner, name):
    value = vocab_value(owner, name)
    if not isinstance(value, list):
        raise KeyError(f"vocab.json {owner}.{name} is not a list")
    return [str(v) for v in value]


def vocab_dict(owner, name):
    value = vocab_value(owner, name)
    if not isinstance(value, dict):
        raise KeyError(f"vocab.json {owner}.{name} is not a dictionary")
    return value


def vocab_int(owner, name):
    return int(vocab_value(owner, name))


def vocab_text(owner, name):
    return str(vocab_value(owner, name))


def vocab_all():
    return _load()


def fill_flag_numbers(flag, text):
    """A flag's words with its numbers put in: "[chance]% chance its hits stun"
    reads "25% chance its hits stun". The numbers are StatusRules.FLAG_NUMBERS,
    the same table the game's code reads, so the words cannot drift from the
    rule (StatusRules.fill_flag_numbers is the GDScript twin)."""
    numbers = (_load().get("StatusRules", {}).get("FLAG_NUMBERS", {}) or {}).get(str(flag), {})
    for key, n in numbers.items():
        shown = int(n) if float(n).is_integer() else n
        text = text.replace("[%s]" % key, str(shown))
    return text
