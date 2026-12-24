"""How much: an effect's amount as words (docs/rules-text-style.md section 6).

A number reads as digits. Anything that grows (a borrowed amount, a share of
a pool, a roll) reads as what it equals, wrapped as a token so the game can
show the number it will use (spec 5.4-5.5):

    {"from": "caster.stat.spellpower", "pct": 200}
        -> {twice your spellpower|effects.0.amount}

The words follow EffectResolver.magnitude and .borrow step for step: the
source (`or_from`: the highest of several), `per` (whole steps, `chance_rest`
a chance of one more), `pct`, `default` (when the source is 0), `add`,
`round`, `min`, `cap`. Rounding down is the glossary's default and is not
said; rounding up is.
"""
from . import tokens
from .words import IT, YOU

UNWORDED = "⟨unworded: %s⟩"     # ⟨unworded: ...⟩, never silent


class Who:
    """Whose numbers an amount reads, in the words of the text it sits in.

    caster: the unit the effect's `caster.` paths read ("your", "its",
    "its source's"); target: the unit `target.` paths read ("the target's",
    "its"); trigger: the trigger the effect answers ('' if none), for
    event.* and `to: source`.
    """

    def __init__(self, person: str, caster: str, target: str, trigger: str = ""):
        self.person = person
        self.caster = caster
        self.target = target
        self.trigger = trigger

    @classmethod
    def owner(cls, trigger: str = "") -> "Who":
        """A perk, item, trait, spell or technique: 'you'."""
        return cls(YOU, "your", "the target's", trigger)

    @classmethod
    def status(cls, trigger: str = "") -> "Who":
        """A status's own text. In a trigger the carrier acts (it is the
        effects' caster); otherwise its source does and `target.` is the
        carrier (EffectVocab: STATUS_TRIGGERS)."""
        if trigger and trigger not in ("expire", "turn_start", "turn_end", "applied"):
            return cls(IT, "its", "the other unit's", trigger)
        return cls(IT, "its source's", "its", trigger)


def number(n) -> str:
    """Digits; a whole float as an int, a fraction to at most 2 places."""
    if isinstance(n, bool):
        return str(n).lower()
    f = float(n)
    if abs(f - round(f)) < 1e-9:
        return str(int(round(f)))
    return ("%.2f" % f).rstrip("0").rstrip(".")


def is_number(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


_SKILL_WORDS = {"magic": "magic"}


def _title(name: str) -> str:
    return name.replace("_", " ").title().replace(" Magic", " magic")


def source(path: str, who: Who) -> str:
    """'your spellpower', "the target's maximum HP", 'the damage taken' ...
    for a `from` / `pct_of` path; '' when it has no wording."""
    unit, _, rest = path.partition(".")
    if unit == "resource":          # the recipient's own pool
        return "its %s" % _RESOURCE.get(rest, rest)
    if unit == "source":            # the trigger's other unit
        noun = _SHEET.get(rest.partition(".")[2] or rest)
        return "%s %s" % ("the other unit's", noun) if noun else ""
    if unit in ("caster", "target"):
        pos = who.caster if unit == "caster" else who.target
        ns, _, name = rest.partition(".")
        if not name:            # caster.accuracy, target.max_hp
            ns, name = "sheet", ns
        if ns == "stat" or ns == "sheet" or ns == "derived":
            noun = _SHEET.get(name)
            return "%s %s" % (pos, noun) if noun else ""
        if ns == "skill":
            return "%s %s skill" % (pos, _title(name))
        if ns == "attribute":
            return "%s %s" % (pos, _title(name))
        if ns == "affinity":
            return "%s %s affinity" % (pos, _title(name))
        if ns == "resource":
            return "%s %s" % (pos, _RESOURCE.get(name, name))
        return ""
    if path == "event.damage":
        taken = who.trigger in ("struck", "attacked_in_melee", "incoming_attack",
                                "incoming_spell", "damaged")
        return "the damage taken" if taken else "the damage dealt"
    if path == "trigger.damage_dealt":
        return "the damage dealt"
    return {
        "status.value": "the value its source set",
        "status.stacks": "its stacks",
        "event.heal": "the HP healed",
        "event.resisted": "the damage its resistance stopped",
        "event.mana_cost": "the spell's mana cost",
        "allies.count": "the number of its living allies",
        "allies.hp_lost_pct": "the share of HP its allies have lost",
        "kin_count": "the number of your kin on the field",
        "tile.value": "the hazard's strength",
        "armor.pieces": "the pieces of armor worn",
    }.get(path, "")


# Sheet values an amount can read (CombatStats.DERIVED and the pools).
_SHEET = {
    "spellpower": "spellpower", "damage": "damage", "armor": "armor", "dodge": "dodge",
    "accuracy": "accuracy", "initiative": "initiative", "movement": "movement",
    "max_hp": "maximum HP", "max_mana": "maximum mana", "max_stamina": "maximum stamina",
    "crit_chance": "critical hit chance", "crafting_yield_pct": "crafting yield",
}
_RESOURCE = {"hp": "HP", "mana": "mana", "stamina": "stamina", "temp_hp": "temporary HP"}


def _times(pct: float, of: str) -> str:
    """200 -> 'twice X', 50 -> 'half X', 300 -> '3 times X', 25 -> '25% of X'."""
    if abs(pct - 100) < 1e-9:
        return of
    if abs(pct - 200) < 1e-9:
        return "twice " + of
    if abs(pct - 50) < 1e-9:
        return "half " + of
    if pct > 100 and abs(pct / 100 - round(pct / 100)) < 1e-9:
        return "%d times %s" % (round(pct / 100), of)
    return "%s%% of %s" % (number(pct), of)


def _limits(spec: dict) -> str:
    out = []
    if spec.get("round") == "up":
        out.append("rounded up")
    if "min" in spec and not ("max" in spec):
        out.append("at least " + number(spec["min"]))
    if "cap" in spec:
        out.append("at most " + number(spec["cap"]))
    return (" (" + ", ".join(out) + ")") if out else ""


def words(spec, who: Who) -> str:
    """The amount as words, without the token. A plain number is digits."""
    if is_number(spec):
        return number(spec)
    if spec == "full":
        return "full"
    if not isinstance(spec, dict):
        return UNWORDED % ("amount %r" % (spec,))
    if "base" in spec:
        per = float(spec.get("per_spellpower", 0))
        if per <= 0:
            return number(spec["base"])
        step = 1 / per
        if abs(step - 1.0) < 1e-9:      # one for one: "100 plus your spell power"
            return "%s plus your spellpower" % number(spec["base"])
        if per > 1.0 and float(spec["base"]) == 0:   # "5 per spellpower"
            return "%s per spellpower" % number(per)
        if per > 1.0:                   # more than one a point: "plus 2.5 per spellpower"
            return "%s, plus %s per spellpower" % (number(spec["base"]), number(per))
        return "%s, plus 1 per %s spellpower" % (number(spec["base"]), number(step))
    if "min" in spec and "max" in spec:
        return "%s–%s (rolled)" % (number(spec["min"]), number(spec["max"]))
    if "pct_of" in spec:
        of = source(str(spec["pct_of"]), who)
        if not of:
            return UNWORDED % ("pct_of " + str(spec["pct_of"]))
        v = spec.get("value", 0)
        if isinstance(v, dict):
            inner = words(v, who)
            return "%s%% of %s" % (inner, of) + _limits(spec)
        return "%s%% of %s" % (number(v), of) + _limits(spec)
    if "from" in spec:
        return _borrow(spec, who)
    return UNWORDED % ("amount %r" % (spec,))


def _borrow(spec: dict, who: Who) -> str:
    of = source(str(spec["from"]), who)
    if not of:
        return UNWORDED % ("from " + str(spec["from"]))
    others = [source(str(o), who) for o in spec.get("or_from", [])]
    if others:
        if not all(others):
            return UNWORDED % ("or_from %r" % spec.get("or_from"))
        of = _either(of, others)
    # A status's stored value with a default: the default is the number the
    # editor shows; the game shows the stored one (style guide 11).
    if spec["from"] == "status.value" and "default" in spec and "pct" not in spec \
            and "add" not in spec:
        return number(spec["default"])
    text = of
    if "per" in spec:
        text = "1 per %s points of %s" % (number(spec["per"]), of)
        if spec.get("chance_rest"):
            text += ", and a chance of 1 more for what is left over"
    if isinstance(spec.get("pct"), dict):
        # A borrowed share (Golden Armor: its value is the gold rate).
        text = "%s, as a percentage, of %s" % (_borrow(spec["pct"], who), text)
    elif "pct" in spec:
        text = _times(float(spec["pct"]), text)
    if "default" in spec:
        text += " (%s if that is 0)" % number(spec["default"])
    add = float(spec.get("add", 0))
    if add > 0:
        text = "%s plus %s" % (number(add), text)
    elif add < 0:
        text = "%s minus %s" % (text, number(-add))
    return text + _limits(spec)


def _either(first: str, others: list) -> str:
    """'your Smithing skill or your Thievery skill, whichever is higher'."""
    return "%s or %s, whichever is higher" % (first, " or ".join(others))


def amount(spec, who: Who, path: str) -> str:
    """The amount as text: digits for a fixed number, a token for anything
    the game works out (`path` is where the spec sits in the entry)."""
    text = words(spec, who)
    if is_number(spec) or text.startswith("⟨"):
        return text
    return tokens.token(text, path)
