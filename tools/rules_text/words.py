"""The wording the generator uses, read from resources/data/vocab.json.

Two groups there:
  RulesText  the generator's own words: triggers, who `to: source` is, stats,
             selectors, durations, conditions, flags (a flag is a template:
             <It> <is> rooted -> It is rooted / You are rooted). A trigger or selector has an "it" form (a
             status's text, read on its carrier) and a "you" form (a perk,
             item, spell ...), docs/rules-text-style.md section 3.
  Glossary   TERMS: each term a description may lean on, with the sentence
             its hover shows (spec 5.6).
TooltipText's own short labels (FLAG_LABELS, STAT_WORDS ...) are its
tooltip lines; phase 7 retires them in favor of these.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from vocab import fill_flag_numbers, vocab_dict, vocab_list  # noqa: E402

IT, YOU = "it", "you"


def _rules(name: str) -> dict:
    return vocab_dict("RulesText", name)


def trigger(name: str, person: str) -> str:
    """'When you are struck' / 'When it is struck'."""
    return _rules("TRIGGERS")[name][person]


def source(trigger_name: str, person: str) -> str:
    """Who `to: "source"` is in a trigger: 'the attacker' ... In a status's
    own text with no trigger, its source (who applied it)."""
    if not trigger_name:
        return "its source" if person == IT else "the other unit"
    return _rules("SOURCE").get(trigger_name, "the other unit")


def stat(name: str) -> str:
    return _rules("STATS")[name]


def selector(name: str, person: str) -> str:
    return _rules("SELECTORS")[name][person]


def duration(kind: str, n=None) -> str:
    return _rules("DURATIONS")[kind].replace("<n>", str(n))


def condition(name: str, person: str) -> str:
    """'while you wield a sword' / 'while it wields a sword' (a passive
    condition: CombatStats.PERK_CONDITIONS)."""
    return _rules("CONDITIONS")[name][person]


# A person-neutral template: <It> <is> rooted / <Its> hits may stun.
_PERSON = {
    IT: {"<It>": "It", "<it>": "it", "<Its>": "Its", "<its>": "its", "<s>": "s", "<es>": "es",
         "<ies>": "ies", "<is>": "is", "<has>": "has", "<itself>": "itself"},
    YOU: {"<It>": "You", "<it>": "you", "<Its>": "Your", "<its>": "your", "<s>": "", "<es>": "",
          "<ies>": "y", "<is>": "are", "<has>": "have", "<itself>": "yourself"},
}


def personal(template: str, person: str) -> str:
    for marker, word in _PERSON[person].items():
        template = template.replace(marker, word)
    return template


def flag(name: str, person: str) -> str:
    """A flag as a sentence: 'It cannot move.' / 'You cannot move.'"""
    return personal(fill_flag_numbers(name, _rules("FLAGS")[name]), person)


def glossary() -> dict:
    return vocab_dict("Glossary", "TERMS")


# What each wording table must cover: (RulesText table, the vocabulary names).
def coverage() -> list:
    """(table, unworded names, worded names that are not vocabulary), per table."""
    durations = (set(vocab_list("EffectVocab", "DURATION_KINDS"))
                 | set(vocab_list("EffectVocab", "DURATION_WORDS"))) - {"turns"}
    wanted = {
        "TRIGGERS": set(vocab_list("EffectVocab", "STATUS_TRIGGERS")),
        "STATS": set(vocab_list("EffectVocab", "STATS")) | set(vocab_list("CombatStats", "DERIVED")),
        "WORLD": set(vocab_list("EffectVocab", "WORLD_VALUES")),
        "SELECTORS": set(vocab_list("EffectVocab", "SELECTORS")),
        "DURATIONS": durations,
        "CONDITIONS": set(vocab_list("CombatStats", "PERK_CONDITIONS")),
    }
    out = []
    for table, names in wanted.items():
        have = set(_rules(table))
        out.append((table, sorted(names - have), sorted(have - names)))
    flags = set(vocab_list("EffectVocab", "FLAGS"))
    have = set(_rules("FLAGS"))
    out.append(("FLAGS", sorted(flags - have), sorted(have - flags)))
    # SOURCE names triggers that have another unit.
    out.append(("SOURCE", [], sorted(set(_rules("SOURCE")) - wanted["TRIGGERS"])))
    return out
