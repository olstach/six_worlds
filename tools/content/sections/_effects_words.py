"""The Python port of the effect wording in scripts/ui/tooltip_text.gd,
shared by the sections that describe effects: statuses.py (a status's context
line) and spells.py (a spell's). A wording is changed in the tooltip first,
then here; tools/fixtures/status_wording.json and spell_wording.json are the
game's side of it, and tests compare them.
"""
import json
import re
from pathlib import Path

from ._common import clean

# ── The status context line ─────────────────────────────────────────────────
# A Python port of TooltipText.describe_* (scripts/ui/tooltip_text.gd), limited
# to what statuses.json uses, so CONTENT.md says what the tooltip says. A
# wording is changed in the tooltip first, then here. The flag words are not
# copied: they are read from TooltipText.FLAG_LABELS itself.
#
# The line reads as lower-case phrases between dots:
#   negative · turns 3 · −10 armor · cannot move
# Numbers that a spell may override read as their default ("5 fire damage").

_ROOT = Path(__file__).resolve().parents[3]
MINUS = "\u2212"      # a real minus sign, which reads better than a hyphen


def _flag_labels() -> dict:
    """The FLAG_LABELS dictionary of tooltip_text.gd, read as text."""
    path = _ROOT / "scripts/ui/tooltip_text.gd"
    if not path.is_file():      # a copy of tools/ (the sync's own tests) has no game
        return {}
    src = path.read_text(encoding="utf-8")
    block = src.split("const FLAG_LABELS: Dictionary = {", 1)[1].split("\n}", 1)[0]
    return dict(re.findall(r'^\t"([a-z_0-9]+)": "([^"]*)",?$', block, re.M))


def _damage_names() -> dict:
    path = _ROOT / "resources/data/damage_types.json"
    if not path.is_file():
        return {}
    types = json.loads(path.read_text(encoding="utf-8")).get("damage_types", {})
    return {k: str(v.get("name", k)).lower() for k, v in types.items()
            if isinstance(v, dict)}


def _aura_names() -> dict:
    path = _ROOT / "resources/data/auras.json"
    if not path.is_file():
        return {}
    auras = json.loads(path.read_text(encoding="utf-8")).get("auras", {})
    return {k: str(v.get("name", k)) for k, v in auras.items() if isinstance(v, dict)}


FLAG_LABELS = _flag_labels()


def _recent_rounds() -> int:
    """EffectVocab.RECENT_ROUNDS, read from the gd file (2 if it cannot be)."""
    path = _ROOT / "scripts/effects/effect_vocab.gd"
    if not path.is_file():
        return 2
    m = re.search(r"const RECENT_ROUNDS: int = (\d+)", path.read_text(encoding="utf-8"))
    return int(m.group(1)) if m else 2


RECENT_ROUNDS = _recent_rounds()


def _max_summon_count() -> int:
    """EffectVocab.MAX_SUMMON_COUNT, read from the gd file (5 if it cannot be)."""
    path = _ROOT / "scripts/effects/effect_vocab.gd"
    if not path.is_file():
        return 5
    m = re.search(r"const MAX_SUMMON_COUNT: int = (\d+)", path.read_text(encoding="utf-8"))
    return int(m.group(1)) if m else 5


MAX_SUMMON_COUNT = _max_summon_count()
AURA_NAMES = _aura_names()
DAMAGE_NAMES = _damage_names()

# Who `to: "source"` is, by what set the trigger off (SOURCE_WORDS in GDScript).
SOURCE_WORDS = {"struck": "the attacker", "attacked_in_melee": "the attacker",
                "incoming_attack": "the attacker", "incoming_spell": "the caster",
                "hit": "the unit it hit", "enemy_enters_reach": "the enemy that came close",
                "ally_threatened": "the threatening enemy", "damaged": "whoever hurt it",
                "enemy_damaged": "the enemy hurt", "dodged": "the attacker",
                "misses": "the unit it missed", "enemy_leaves_reach": "the enemy that left",
                "spell_lands": "the unit it landed on", "ally_downed": "the fallen ally"}
TRIGGER_WORDS = {"expire": "when it runs out", "turn_start": "at the start of its turn",
                 "turn_end": "at the end of its turn", "struck": "when struck",
                 "applied": "when it comes on",
                 "hit": "when it hits", "attacked_in_melee": "when attacked in melee",
                 "incoming_attack": "when attacked",
                 "incoming_spell": "when targeted by a spell",
                 "enemy_enters_reach": "when an enemy comes within reach",
                 "ally_threatened": "when an ally is threatened", "damaged": "when it takes damage",
                 "enemy_damaged": "when an enemy takes damage",
                 "dodged": "when a melee blow misses it",
                 "misses": "when its attack misses",
                 "enemy_leaves_reach": "when an enemy leaves its reach",
                 "spell_lands": "when its spell lands",
                 "casts": "when it casts a spell",
                 "ally_downed": "when an ally falls"}
PERIODIC_WORDS = {"turn_start": "at the start of each turn",
                  "turn_end": "at the end of each turn"}
WORLD_WORDS = {"food_use": "food eaten", "rest_recovery": "rest recovered",
               "travel_speed_pct": "% travel speed on the map",
               "shop_price_pct": "% off shop prices for the party",
               "restock_rate_pct": "% faster shop restocks",
               "mercenary_cost_pct": "% mercenary recruit cost",
               "investment_slots": "investments at once",
               "investment_return_pct": "% investment return",
               "daily_gold_pct": "% of the party's gold earned each day",
               "daily_gold_min": "gold a day at least",
               "wear_pct": "% weapon wear"}
STAT_WORDS = {"crit_chance": "crit chance", "max_hp": "max HP", "range": "ranged weapon range",
              "mana_cost_pct": "% mana cost", "spellpower_pct": "% spellpower",
              "cast_burn_pct": "% of a spell's mana cost burns its caster as fire",
              "summon_budget_pct": "% to the budget its summons are built from",
              "roll_bonus": "to every save", "healing_taken": "healing received",
              "damage_redirect_pct": "% of the damage it takes goes to its protector",
              "teleport_block": "% chance a teleport fails",
              "save_bonus": "% to every save",
              "status_turns_taken": "turns on the statuses put on it",
              "stamina_cost_pct": "% stamina cost",
              "cover_ignore_pct": "% of a target's cover ignored",
              "damage_soak": "damage taken off every hit",
              "spell_range": "tiles of spell range",
              "spell_area": "tiles of spell area",
              "spell_dc": "to its spells' save DC",
              "push_tiles": "tiles to every push",
              "spell_splash": "tiles its single-target spells spread to",
              "spell_splash_pct": "% strength where they spread",
}


def _applies_words(e: dict) -> str:
    """' (for White spells)': who a modify's `applies_to` narrows it to."""
    at = e.get("applies_to") or {}
    if "school" in at and "tag" in at:
        return f" (for {str(at['school']).capitalize()} {str(at['tag']).replace('_', ' ')} spells)"
    if "school" in at:
        return f" (for {str(at['school']).capitalize()} spells)"
    if "tag" in at:
        return f" (for {str(at['tag']).replace('_', ' ')} spells)"
    if "delivery" in at:
        return f" (for {at['delivery']} spells)"
    if "weapon_type" in at:
        return f" (for {str(at['weapon_type']).replace('_', ' ')} blows)"
    if at.get("attack"):
        return " (for weapon blows)"
    if "damage_type" in at:
        return f" (for {str(at['damage_type']).replace('_', ' ')} damage)"
    if "status" in at:
        return f" (for {str(at['status']).replace('_', ' ')})"
    if "polarity" in at:
        return " (for buffs)" if at["polarity"] == "positive" else " (for debuffs)"
    return ""
IMMUNITY = 100       # Resistance.DECLARED_IMMUNITY


_STATUS_WORDS: list = []


def _status_display_names() -> list:
    """Every status name as a line writes it ("Soul_Burning" -> "Soul Burning"),
    longest first, read from statuses.json. A line may begin with one."""
    if not _STATUS_WORDS:
        path = _ROOT / "resources/data/statuses.json"
        if path.is_file():
            data = json.loads(path.read_text(encoding="utf-8"))
            names = {str(e.get("name", "")).replace("_", " ")
                     for e in data.get("statuses", []) if isinstance(e, dict)}
            _STATUS_WORDS.extend(sorted((n for n in names if n), key=len, reverse=True))
        else:
            _STATUS_WORDS.append("")      # nothing to read: remember that
    return _STATUS_WORDS


def _lc(text: str) -> str:
    """Lower-case the first letter ("Cannot move" -> "cannot move"), but never
    inside a status name: "Fire Resistance (..)" stays as it is. A status name
    is told from a plain word that happens to match ("Burning damage it
    deals") by what follows it: a status is worded "Name (duration)".
    TooltipText.lowercase_first is the GDScript side; keep them the same."""
    for name in _status_display_names():
        if name and text.startswith(name) and (len(text) == len(name) or text[len(name):].startswith((" (", ",", ";"))):
            return text
    return text[:1].lower() + text[1:]


def _num(v) -> str:
    v = float(v)
    # Up to two places (x1.15 is not x1.1), no trailing zero.
    return str(int(round(v))) if abs(v - round(v)) < 1e-9 else f"{v:.2f}".rstrip("0")


def _kind(t) -> str:
    if isinstance(t, dict):
        return " and ".join(DAMAGE_NAMES.get(k, k) for k in t)
    return DAMAGE_NAMES.get(str(t), str(t))


def _amount(a) -> str:
    """A magnitude: a number, {min,max}, or the default of a borrowed one
    ({from: status.value, default?, add?}), as an abstract tooltip words it."""
    if isinstance(a, dict):
        if "min" in a and "max" in a and "from" not in a:
            return f"{_num(a['min'])} to {_num(a['max'])}"
        if "base" in a:
            return _num(a["base"])
        if "pct_of" in a:
            src = str(a["pct_of"])
            who = "the target's" if src.startswith("target.") else "its"
            key = src[len("caster."):] if src.startswith("caster.") else (
                src[len("target."):] if src.startswith("target.") else src)
            base = ""
            if key.startswith("sheet."):
                base = "base "
                key = key[len("sheet."):]
            v = a.get("value", 0)
            pct = _num(v) if isinstance(v, (int, float)) else "a share"
            text = f"{pct}% of {who} {base}{key.split('.')[-1].replace('_', ' ')}"
            if "min" in a:
                text += f" (at least {_num(a['min'])})"
            return text
        if a.get("from") in ("status.value", "status.stacks"):
            return _num(float(a.get("default", 0)) + float(a.get("add", 0)))
        if a.get("from") == "event.damage":
            return f"{int(a.get('pct', 100))}% of the damage"
        if a.get("from") == "trigger.damage_dealt":
            return f"{int(a.get('pct', 100))}% of the damage it dealt"
        if a.get("from") == "event.heal":
            return f"{int(a.get('pct', 100))}% of the healing"
        if a.get("from") == "event.mana_cost":
            return f"{int(a.get('pct', 100))}% of the spell's mana cost"
        if a.get("from") == "allies.hp_lost_pct":
            return "the allies' average share of HP lost"
        if a.get("from") == "armor.pieces":
            return f"{int(a.get('pct', 100))}% of the armour pieces worn" + \
                (f" (at most {_num(a['cap'])})" if "cap" in a else "")
        who, _, path = str(a.get("from", "")).partition(".")
        shown = path.split('.')[-1].replace('_', ' ').capitalize()
        if "or_from" in a:
            shown = "highest of " + ", ".join(
                [shown] + [str(o).split(".")[-1].replace("_", " ").capitalize() for o in a["or_from"]])
        text = f"{int(a.get('pct', 100))}% of the {who}'s {shown}"
        if "add" in a:
            text += " + " + _num(a["add"])
        if "cap" in a:
            text += f" (at most {_num(a['cap'])})"
        return text
    return _num(a) if isinstance(a, (int, float)) else str(a)


def _note(a) -> str:
    """Where a borrowed number comes from, as the abstract tooltip says it."""
    if not isinstance(a, dict) or a.get("from") != "status.value":
        return ""
    if "default" in a:
        return " (or the spell's value)"
    if "add" in a:
        return " (plus the spell's value)"
    return " (the spell's value)"


def _resist_name(key: str) -> str:
    return {"all": "all damage", "magic": "magic damage"}.get(key, DAMAGE_NAMES.get(key, key.replace("_", " ")).lower())


def _cleared_by(clauses: list, value: str) -> str:
    """What clears lasting damage: "full rest or White magic 5"."""
    clauses = clauses or [{"rest": "full"}, {"restore": value}]
    out = []
    for clause in clauses:
        for kind, want in clause.items():
            rule = want if isinstance(want, dict) else {}
            if kind == "rest":
                out.append(f"{want} rest")
            elif kind == "heal":
                school = str(rule.get("school", "")).removesuffix("_magic").capitalize()
                text = f"{school} magic" if school else "healing"
                if int(rule.get("min_level", 0)) > 0:
                    text += f" {int(rule['min_level'])}"
                out.append(text)
            elif kind == "restore":
                out.append("a restore")
            elif kind == "cleanse":
                out.append(f"a cleanse of {rule.get('category', 'its cause')}")
    return " or ".join(out)


# How an `if` condition reads under a hold (TooltipText.COND_WORDS / condition_words).
COND_WORDS = {
    "wielding_sword": "with a sword", "wielding_axe": "with an axe",
    "wielding_mace": "with a mace", "wielding_spear": "with a spear",
    "wielding_dagger": "with a dagger", "wielding_staff": "with a staff",
    "wielding_ranged": "with a ranged weapon", "unarmed": "unarmed",
    "not_flanked": "when not flanked", "did_not_move": "when it has not moved this turn",
    "moved_this_turn": "after moving this turn", "from_stealth": "from stealth",
    "below_half_hp": "below half HP", "above_half_hp": "above half HP",
    "wearing_heavy_armor": "in heavy armour", "unarmored_or_light": "unarmoured or in light armour",
    "unarmored": "unarmoured", "first_attack_combat": "on its first attack of the fight",
    "first_attack_turn": "on its first attack of a turn", "from_behind": "from behind",
    "from_flank": "from the flank", "target_bleeding": "against a bleeding foe",
    "target_debuffed": "against a debuffed foe", "target_moved": "against a foe that moved this turn",
    "first_hit_on_target": "on its first hit on each foe", "critical_blow": "on a critical hit",
    "chanting": "while chanting",
    "target_ranged": "against a foe with a ranged weapon",
    "reaction_blow": "on a reaction attack",
    "target_not_acted": "against a foe that has not acted yet",
    "on_high_ground": "on high ground",
    "wearing_full_set": "in a full set of armour (head, chest and legs)",
    "two_handed": "with a two-handed weapon",
    "against_area": "against area spells",
}


def condition_words(cond) -> str:
    if isinstance(cond, str):
        if cond in COND_WORDS:
            return COND_WORDS[cond]
        if cond.startswith("on_terrain_"):
            return "on " + cond[len("on_terrain_"):].replace("_", " ")
        return cond.replace("_", " ")
    if not isinstance(cond, dict) or not cond:
        return str(cond)
    key = next(iter(cond))
    arg = cond[key]
    if key == "units_near":
        return _units_near_words(arg)
    if key == "any_of":
        return " or ".join(condition_words(c) for c in arg)
    if key == "none_of":
        return "unless " + " or ".join(condition_words(c) for c in arg)
    if key == "against":
        return "against a foe " + ", ".join(condition_words(c) for c in arg)
    if key in ("target_has", "target_has_status"):
        return "carrying " + str(arg).replace("_", " ")
    if key in ("skill_at_least", "supply_at_least", "flag_at_least", "count_at_least"):
        parts = [f"{str(n).replace('_', ' ')} {_num(arg[n])}" for n in arg]
        return {"skill_at_least": "with ", "supply_at_least": "with stores of ",
                "flag_at_least": "once ", "count_at_least": "after "}[key] + ", ".join(parts) + \
            ("" if key != "count_at_least" else " times")
    if key == "has_unlock":
        return "with " + str(arg).replace("_", " ").replace(":", " ")
    if key == "target_lacks":
        return "not carrying " + str(arg).replace("_", " ")
    if key == "target_is":
        return "that is " + str(arg).replace("_", " ")
    if key == "target_status_count":
        if not arg.get("names"):
            least = int(arg.get("at_least", 1))
            return "carrying " + ("a status" if least == 1 else f"{least} statuses")
        return "carrying %d of %s" % (int(arg.get("at_least", 1)),
                                      "/".join(str(n).replace("_", " ") for n in arg.get("names", [])))
    if key == "target_hp_pct_at_most":
        return "at %d%% HP or less" % int(arg)
    if key == "target_hp_pct_above":
        return "above %d%% HP" % int(arg)
    if key == "target_within":
        return "within %d tile%s" % (int(arg), "" if int(arg) == 1 else "s")
    if key == "target_in_terrain":
        return "on " + str(arg).replace("_", " ")
    if key == "offhand_wielding":
        return "with a %s in the off hand" % arg
    if key == "blow_landed":
        return "when the blow lands" if arg else "when the blow misses"
    if key == "blow_killed":
        return "when the blow kills" if arg else "unless the blow kills"
    if key == "removed_any":
        return "if it took anything off" if arg else "if it took nothing off"
    if key == "target_is_self":
        return "on itself only" if arg else "not on itself"
    if key == "target_has_flag":
        return "if it " + _lc(FLAG_LABELS.get(str(arg), str(arg).replace("_", " ")))
    if key == "damage_at_least_pct_of_hp":
        return f"when the hit deals at least {int(arg)}% of the foe's max HP"
    if key == "hits_on_target_at_least":
        return f"after {int(arg)} hits on the same foe"
    if key == "spell_tag":
        return f"with a {str(arg).replace('_', ' ')} spell"
    if key == "summon_school":
        return f"for {str(arg).capitalize()} summons"
    if key == "examined":
        return "examined by its side" if arg else "not yet examined"
    if key == "round_at_most":
        return "in the first round" if int(arg) == 1 else f"in the first {int(arg)} rounds"
    return "%s %s" % (key.replace("_", " "), arg)


def _units_near_words(u: dict) -> str:
    r = int(u.get("range", 1))
    where = " beside it" if r == 1 else (" on the field" if r >= 99 else " within %d tiles" % r)
    side = str(u.get("side", "ally"))
    tag = (str(u["tag"]) + " ") if "tag" in u else ""
    one = tag + side
    many = tag + ("allies" if side == "ally" else "enemies")
    lo = int(u.get("at_least", -1))
    hi = int(u.get("at_most", -1))
    if hi == 0 and lo <= 0:
        return "with no %s%s" % (many, where)
    if lo >= 0 and hi >= 0 and lo == hi:
        return "with exactly %d %s%s" % (lo, one if lo == 1 else many, where)
    if lo >= 0 and hi >= 0:
        return "with %d to %d %s%s" % (lo, hi, many, where)
    if lo >= 0:
        return "with at least %d %s%s" % (lo, one if lo == 1 else many, where)
    return "with at most %d %s%s" % (hi, one if hi == 1 else many, where)


def _modify(e: dict) -> str:
    value, mode, amt = str(e.get("value", "")), str(e.get("mode", "")), e.get("amount", 0)
    # A hold for every summon its holder owns (loose ends): the change itself,
    # said of them.
    if value.startswith("summons."):
        inner = _modify({**e, "value": value[len("summons."):]})
        return f"your summons: {inner[:1].lower()}{inner[1:]}" if inner else ""
    # Emotional pressure (perks P3: what the perk texts called morale): a push
    # toward wisdom (fortify) or toward klesha (drain).
    if value.startswith("pressure.") and not isinstance(amt, dict):
        toward = mode == "fortify"
        return (f"{value[9:].capitalize()} pressure {'+' if toward else '−'}{int(amt)} "
                f"(toward {'wisdom' if toward else 'klesha'})")
    ns, _, name = value.partition(".")
    shown, note = _amount(amt), _note(amt)
    num = isinstance(amt, (int, float))
    if ns == "resource":
        pool = {"hp": "HP", "temp_hp": "temporary HP"}.get(name, name)
        # Borrowed from a unit: the pool first, "takes mana from the target
        # equal to 50% of the caster's Spellpower" (as tooltip_text.gd says it).
        borrowed = isinstance(amt, dict) and str(amt.get("from", "")).startswith(("caster.", "target."))
        if isinstance(amt, dict) and "pct_of" in amt:
            # "drains 3% of max stamina" (a share of the recipient's pool)
            shown = f"{_num(amt.get('value', 0))}% of max"
        if mode == "restore":
            return f"restores {pool} equal to {shown}{note}" if borrowed else f"restores {shown} {pool}{note}"
        if mode == "drain":
            return f"drains {pool} equal to {shown}{note}" if borrowed else f"drains {shown} {pool}{note}"
        if mode == "absorb":
            return (f"takes {pool} from the target equal to {shown}{note}" if borrowed
                    else f"takes {shown} {pool} from the target{note}")
    if num and abs(float(amt) - round(float(amt))) < 1e-9:
        n = int(round(float(amt))) * (-1 if mode == "drain" else 1)
        signed = ("+" if n >= 0 else MINUS) + str(abs(n))
    else:
        signed = (MINUS if mode == "drain" else "+") + shown
    if ns == "resist":
        what = _resist_name(name)
        if mode == "set" and num:
            return f"immune to {what}" if amt >= IMMUNITY else f"{what} resistance set to {int(amt)}%"
        if num and mode == "fortify" and amt >= IMMUNITY:
            return f"immune to {what}"
        return f"{what} resistance {signed}%{note}"
    if ns == "propagation":
        kind, _, field = name.partition(".")
        return f"{signed} {kind} {field}{_applies_words(e)}"
    if ns == "stat":
        word = STAT_WORDS.get(name, name.replace("_", " "))
        if mode in ("fortify", "drain"):
            if word.startswith("%"):
                return f"{signed}{word}{note}{_applies_words(e)}"
            return f"{signed} {word}{note}{_applies_words(e)}"
        if mode == "multiply":
            # physical_damage_taken x1.25: "takes 25% more physical damage".
            if num and name.endswith("_damage_taken"):
                pct = round((float(amt) - 1.0) * 100.0)
                return (f"takes {abs(pct)}% {'more' if pct >= 0 else 'less'} "
                        f"{name.removesuffix('_damage_taken')} damage")
            return (f"{word} halved" if num and amt == 0.5 else f"{word} x{shown}") + _applies_words(e)
        if mode == "set":
            return f"{word} set to {shown}"
    if ns == "world":
        word = WORLD_WORDS.get(name, name.replace("_", " "))
        if mode == "multiply":
            return f"{word} x{shown}"
        return f"{signed}{word}" if word.startswith("%") else f"{signed} {word}"
    if ns in ("skills", "attributes") and mode == "raise_to":
        group = name.replace(".", " ").replace("_", " ")
        return f"{group.capitalize()} {ns} at least {shown}"
    if ns in ("attribute", "skill"):
        label = name.replace("_", " ").capitalize()
        if mode == "raise_to":
            return f"{label} at least {shown}"
        if mode in ("fortify", "drain"):
            return f"{signed} {label}{note}"
        if mode == "damage":
            return f"{MINUS}{shown} {label} (until {_cleared_by(e.get('cleared_by') or [], value)})"
    return ""


def _status_op(e: dict, who: str) -> str:
    action = str(e.get("action", ""))
    if action != "apply":
        verbs = {"remove": "removes", "steal": "steals", "transfer": "transfers",
                 "convert": "converts"}
        names = (e.get("select") or {}).get("names") or []
        what = ", ".join(names).replace("_", " ") if names else "statuses"
        return f"{verbs.get(action, action)} {what}"
    d = e.get("duration", 1)
    if isinstance(d, (int, float)):
        turns = f"{int(d)} turn{'' if int(d) == 1 else 's'}"
    else:
        turns = {"combat": "the whole fight", "until_save": "until it saves",
                 "permanent": "permanently",
                 "until_destroyed": "until destroyed",
                 "next_spell": "for its next spell"}.get(d, "the spell's duration")
    name = "the spell's statuses" if e.get("status") == "event.statuses" \
        else str(e.get("status", "")).replace("_", " ")
    text = f"{name} ({turns})"
    if float(e.get("chance", 100)) < 100:
        text = f"{round(float(e['chance']))}% chance of {text}"
    if who:
        text += " on " + who
    for cond in e.get("if") or []:
        if isinstance(cond, dict) and "target_lacks" in cond:
            text += f", unless already {str(cond['target_lacks']).replace('_', ' ')}"
    return text


def _effect(e: dict, on: str = "", when: str = "") -> str:
    """One effect as a phrase (the Python side of _effect_sentence)."""
    op = e.get("op")
    # `attack` names its victim with `target`, every other op with `to`.
    other = e.get("target") if e.get("op") == "attack" else e.get("to")
    who = SOURCE_WORDS.get(on, "the other unit") if other == "source" else ""
    a = e.get("amount")
    text = ""
    scaled_already = False
    if op == "damage":
        kind = _kind(e.get("type", "physical"))
        if isinstance(a, dict) and a.get("from") == "event.damage":
            taken = on in ("struck", "attacked_in_melee", "incoming_attack", "incoming_spell")
            share = f"{int(a.get('pct', 100))}% of the damage {'taken' if taken else 'dealt'} as {kind} damage"
            text = ("reflects " + share) if taken else share
            if "min" in a:
                text += f" (at least {int(a['min'])})"
        elif isinstance(a, dict) and a.get("pct_of") == "target.max_hp" and isinstance(a.get("value"), dict):
            text = f"a share of max HP ({_amount(a['value'])}) as {kind} damage"
        elif isinstance(a, dict) and a.get("pct_of") == "target.max_hp":
            text = (f"it dies ({kind} damage)" if float(a.get("value", 0)) >= 100
                    else f"{int(a.get('value', 0))}% of max HP as {kind} damage")
        elif _is_zero(a) and str((e.get("scale") or {}).get("per", "")).startswith("status_stack:"):
            # All of it grows with the stacks (TooltipText does the same).
            sc = e["scale"]
            text = (f"{_scale_amount(sc.get('amount', 0))} as {kind} damage for each "
                    f"{str(sc['per']).removeprefix('status_stack:').replace('_', ' ')} stack on the target")
            scaled_already = True
        else:
            text = f"{_amount(a)} {kind} damage"
        if who:
            text += " to " + who
        if not isinstance(a, dict) or a.get("from") != "event.damage":
            text += _note(a)
    elif op == "heal":
        if a == "full":
            text = "heals to full HP"
        elif isinstance(a, dict) and a.get("from") == "trigger.damage_dealt":
            text = f"heals {int(a.get('pct', 100))}% of the damage it dealt"
        elif isinstance(a, dict) and a.get("from") == "event.damage":
            text = f"heals {int(a.get('pct', 100))}% of that damage"
        elif isinstance(a, dict) and "pct_of" in a:
            text = f"heals {int(a.get('value', 0))}% of max HP"
        else:
            text = f"heals {_amount(a)} HP"
        if who:
            text += " for " + who
        text += _note(a)
    elif op == "modify":
        text = _modify(e)
        if isinstance(e.get("if"), list) and e["if"]:
            text += " (" + ", ".join(condition_words(c) for c in e["if"]) + ")"
    elif op == "status":
        text = _status_op(e, who)
    elif op == "attack":
        if e.get("target") == "target":
            who = "the target"
        text = "makes a free attack against " + (who or "the other unit")
        if "power_pct" in e:
            text += f" at {int(e['power_pct'])}% power"
    elif op == "negate":
        text = "the attack misses"
    elif op == "reflect":
        text = "it is turned back on whoever sent it"
    elif op == "move":
        n = int(e.get("tiles", 1))
        mover = "moves itself" if e.get("to") == "caster" else "moves " + (who or "the target")
        text = f"{mover} {n} tile{'' if n == 1 else 's'} ({str(e.get('mode', '')).replace('_', ' ')})"
    elif op == "summon":
        n, what = int(e.get("count", 1)), str(e.get("as", "")).replace("_", " ")
        text = f"a {what} emerges" if n == 1 else f"{n} {what} emerge"
        if "max_owned" in e:
            text += f" (up to {int(e['max_owned'])} at once)"
        if e.get("acts_now"):
            text += ", acting at once"
    elif op == "kill":
        text = ("it is destroyed" if e.get("to") == "caster"
                else f"kills it outright (immune: {', '.join(e.get('immune', ['boss']))})")
    elif op == "zone":
        text = f"lays a {str(e.get('zone', '')).replace('_', ' ')} zone"
    elif op == "resurrect":
        text = "raises the fallen"
    elif op == "grant":
        text = grant_words(e)
    elif op == "travel":
        text = {"tile": "the party steps to a tile on the map", "refuge": "the party is pulled to the nearest refuge",
                "excursion": "the party slips into another plane for a while",
                "gate": "a gate opens onto another plane, for good",
                "sanctuary": "the party steps back to where it last healed"}.get(str(e.get("how", "")), "the party travels")
    elif op == "reveal":
        text = f"reveals {str(e.get('what', '')).replace('_', ' ')} on the map"
    elif op == "affect_mob":
        text = f"a creature on the map: {e.get('what', '')}"
    # Camp activities (loose ends Task 6), off the battlefield.
    elif op == "first_of":
        branches = []
        for b in e.get("of", []):
            if not isinstance(b, dict):
                continue
            does = [w for w in (_effect(i, on) for i in b.get("effects", []) if isinstance(i, dict)) if w]
            conds = b.get("if", [])
            when_b = "otherwise" if not conds else "if " + ", ".join(condition_words(c) for c in conds)
            branches.append(f"{when_b}: {'; '.join(does)}")
        text = "the first that applies of: " + " / ".join(branches)
    elif op == "calm":
        text = f"eases emotional pressure by {_amount(e.get('amount', 0))}"
    elif op == "purify_karma":
        text = f"purifies karma (tier {int(e.get('tier', 0))}, by {str(e.get('skill', '')).replace('_', ' ')})"
    elif op == "purge_trait":
        text = "may shed a trait (by " + " or ".join(
            str(b.get("skill", "")).replace("_", " ") for b in e.get("by", [])) + ")"
    elif op == "count":
        text = ""
    elif op == "repair":
        text = "repairs everything worn"
    elif op == "teach_spell":
        text = "teaches a spell to a companion"
    elif op == "improve_item":
        text = f"improves an equipped item by {int(e.get('pct', 10))}%"
    elif op == "cure":
        sk = str(e.get("skill", "")).replace("_", " ")
        text = f"heals wounds (by {sk})" if e.get("kind") == "wounds" else f"cures spiritual afflictions (by {sk})"
    elif op == "camp_event":
        text = "something may happen in the night"
    elif op == "forage":
        text = f"forages what the ground offers (by {str(e.get('skill', '')).replace('_', ' ')})"
    elif op == "pick_one":
        members = [_effect(m, on) for m in e.get("of", []) if isinstance(m, dict)]
        text = "one of " + ", ".join(members) + ", picked at random"
        target = {"caster": "itself", "allies_in_area": "each ally around it",
                  "enemies_in_area": "each enemy around it"}.get(str(e.get("to", "")))
        if target:
            text += " for " + target
    if not text:
        return ""
    if when:
        text += " " + when
    scale = {} if scaled_already else (e.get("scale") or {})
    step = _scale_amount(scale.get("amount", 0)) if scale else ""
    if scale.get("per") == "turn_active":
        text += f", {step} more for each turn it has lasted"
    elif str(scale.get("per", "")).startswith("status_stack:"):
        stack = str(scale["per"]).removeprefix("status_stack:").replace("_", " ")
        text += f", {step} more for each {stack} stack on the target"
    elif scale.get("per") in ("debuff_on_target", "buff_on_target"):
        each = "debuff" if scale["per"] == "debuff_on_target" else "buff"
        text += f", {step} more for each {each} on the target"
    elif scale.get("per"):
        text += f", more with {str(scale['per']).replace('_', ' ')}"
    if "chance" in e and op != "status" and float(e["chance"]) < 100:
        text += f" ({round(float(e['chance']))}% chance)"
    bonus = e.get("bonus_vs") or {}
    by_mult = {}
    for tag, mult in bonus.items():
        by_mult.setdefault(_num(mult), []).append(str(tag))
    for key, tags in by_mult.items():
        text += f" (x{key} against {', '.join(tags)})"
    for cond in e.get("if") or []:
        if isinstance(cond, dict) and "target_is" in cond:
            text += f" if it is a {str(cond['target_is']).replace('_', ' ')}"
        if isinstance(cond, dict) and "target_side" in cond:
            text += f" to {'allies' if cond['target_side'] == 'ally' else 'enemies'}"
        if isinstance(cond, dict):
            text += _hp_line_words(cond)
            if "target_had_recently" in cond:
                text += (f" if it has, or had in the last {RECENT_ROUNDS} turns, "
                         f"{str(cond['target_had_recently']).replace('_', ' ')}")
            if "target_in_terrain" in cond:
                text += f" if it stands in {cond['target_in_terrain']}"
            if "target_within" in cond:
                text += f" within {int(cond['target_within'])} tiles"
            if "caster_has_status" in cond:
                text += f" while it has {str(cond['caster_has_status']).replace('_', ' ')}"
            if "target_attacked_recently" in cond:
                text += (" if it attacked this turn or the last" if cond["target_attacked_recently"]
                         else " if it has not attacked this turn or the last")
    if "splash" in e:
        reach = int(e["splash"])
        text += f", and its own side within {reach} tile{'' if reach == 1 else 's'}"
    text += _save_words(e)
    return text


def _crit_fail_margin() -> int:
    """EffectVocab.CRIT_FAIL_MARGIN, read from the gd file (10 if it cannot be)."""
    path = _ROOT / "scripts/effects/effect_vocab.gd"
    if not path.is_file():
        return 10
    m = re.search(r"const CRIT_FAIL_MARGIN: int = (\d+)", path.read_text(encoding="utf-8"))
    return int(m.group(1)) if m else 10


CRIT_FAIL_MARGIN = _crit_fail_margin()


def _save_words(e: dict) -> str:
    """' unless it passes a Focus save (DC 10, +2 a stack)' (TooltipText._save_words)."""
    sv = e.get("save")
    if not isinstance(sv, dict):
        return ""
    what = f"{str(sv.get('stat', '')).capitalize()} save"
    dc = f"DC {int(sv['dc'])}" if "dc" in sv else str(sv.get("tier", "medium")).replace("_", " ")
    if "dc_per_stack" in sv:
        dc += f", +{int(sv['dc_per_stack'])} a stack"
    on = e.get("on_save", "fail")
    if on == "pass":
        return f" if it passes a {what} ({dc})"
    if on == "crit_fail":
        return f" if it fails a {what} ({dc}) by {CRIT_FAIL_MARGIN} or more"
    return f" unless it passes a {what} ({dc})"


def grant_words(e: dict) -> str:
    """TooltipText.grant_words (CONTENT.md shows flags and karma too, for Olaf)."""
    amount = e.get("amount", 0)
    spend = bool(e.get("spend"))
    shown = f"({amount})" if isinstance(amount, str) else _amount(amount)
    iid = str(e.get("id", "")).replace("_", " ")
    what = str(e.get("what", ""))
    if what == "xp":
        return f"+{shown} XP"
    if what == "gold":
        return f"costs {shown} gold" if spend else f"+{shown} gold"
    if what == "charm":
        return "a charm of " + ", ".join(str(sc).replace("_magic", "").replace("_", " ")
                                         for sc in e.get("schools", []))
    if what == "item":
        if "one_of" in e:
            return f"{_amount(e.get('count', 1))} of: " + ", ".join(
                str(i).replace("_", " ") for i in e["one_of"])
        if e.get("id") in ("item_random", "item_random_scaled"):
            return "a random item"
        if str(e.get("id", "")).startswith("spell_random"):
            return "a random spell"
        return f"an item: {iid.capitalize()}"
    if what == "spell":
        school = str(e.get("school", "")).replace("_magic", "").replace("_", " ")
        return "a random spell" + (f" of {school.capitalize()}" if school else "")
    if what == "supply":
        kind = str(e.get("kind", "food"))
        if "pct" in e:
            return f"costs {_num(e['pct'])}% of the {kind}"
        return f"costs {shown} {kind}" if spend else f"+{shown} {kind}"
    if what == "flag":
        return f"sets the flag {e.get('name', '')}"
    if what == "karma":
        k = int(e.get("amount", 0))
        return f"karma: {str(e.get('realm', '')).replace('_', ' ').capitalize()} {'+' if k >= 0 else MINUS}{abs(k)}"
    if what == "trait":
        return (f"loses the trait {iid.capitalize()}" if e.get("remove")
                else f"gains the trait {iid.capitalize()}")
    if what == "wound":
        return f"a wound: {iid.capitalize()}"
    if what == "sever":
        part = str(e.get("part", "")).replace("_", " ")
        return "loses " + (f"the {part}" if part else "a limb")
    if what == "skill":
        cap = f" (to {int(e['cap'])} at most)" if "cap" in e else ""
        return f"{int(e.get('amount', 1)):+d} {iid.capitalize()}{cap}"
    if what == "attribute":
        who = "a random attribute" if e.get("id") == "random" else iid.capitalize()
        return f"{int(amount):+d} {who}".replace("-", MINUS)
    if what == "resurrect":
        return "the fallen returns"
    if what == "quest":
        return f"a new quest: {(e.get('quest') or {}).get('name', '?')}"
    return ""


def _is_zero(a) -> bool:
    return isinstance(a, (int, float)) and not isinstance(a, bool) and abs(float(a)) < 1e-9


def _scale_amount(a) -> str:
    """How much one step of a `scale` adds: "2", or "10% of max HP"."""
    if isinstance(a, dict) and "pct_of" in a:
        what = str(a["pct_of"]).removeprefix("target.").replace("max_hp", "max HP").replace("_", " ")
        return f"{_num(a.get('value', 0))}% of {what}"
    if isinstance(a, (int, float)):
        return _num(a)
    return _amount(a)


def _hp_line_words(cond: dict) -> str:
    """' if it has 30 HP or less (+2 per spellpower)' for an HP-line condition."""
    for key in ("target_hp_at_most", "target_hp_above"):
        if key not in cond:
            continue
        line = cond[key]
        words = _num(line) if _is_number(line) else \
            f"{_num(line.get('base', 0))} (+{_num(line.get('per_spellpower', 0))} per spellpower)"
        return (f" if it has {words} HP or less" if key == "target_hp_at_most"
                else f" if it has more than {words} HP")
    return ""


# ── Spells ──────────────────────────────────────────────────────────────────
# The port of TooltipText.spell_body: who a spell aims at, its area, its
# effects and its save, one phrase each. Capitalised as the tooltip writes
# them; callers lower-case the first letter for the context line.

SPELL_TARGET_WORDS = {
    "single": {"enemy": "one enemy", "ally": "one ally", "self": "yourself",
               "ally_or_self": "one ally or yourself", "corpse": "a fallen ally",
               "all": "any one unit", "any": "any one unit", "": "one unit"},
    "aoe": {"enemy": "enemies in the area", "ally": "allies in the area",
            "all": "everyone in the area", "undead_enemy": "undead enemies in the area",
            "": "any tile"},
    "ground": {"": "a chosen tile"},
    "self": {"": "yourself"},
    "party": {"": "your whole party"},
    "global": {"enemy": "all enemies", "living_enemy": "all living enemies",
               "dead_ally": "all fallen allies", "others": "every other unit",
               "all": "every unit", "": "everyone"},
    "battlefield": {"others": "every other unit on the battlefield",
                    "": "the whole battlefield"},
    "corpse": {"": "a body on the field"},
    "multi_target": {"enemy": "2 to 5 strikes at enemies (more with spellpower)", "": "2 to 5 strikes (more with spellpower)"},
    "two_allies": {"": "an ally and yourself"},
    "special": {"": "special (see the description)"},
}
SELECT_TAG_WORDS = {
    "all_negative": "negative effects", "negative": "negative effects",
    "mental_negative": "mental negative effects", "magical": "magical effects",
    "positive": "positive effects", "any_positive": "positive effects",
    "any_negative": "negative effects", "any_mental": "mental effects",
}


def _a(word: str) -> str:
    """The article for `word`: "an inscribed circle", "a pillar"."""
    return "an" if word[:1].lower() in "aeiou" else "a"


def _ucfirst(text: str) -> str:
    return text[:1].upper() + text[1:]


def _is_number(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _aoe_words(aoe: dict) -> str:
    """AoEResolver.describe."""
    text = _shape_words(aoe)
    falloff = aoe.get("falloff") or []
    if falloff:
        text += ", damage by ring " + "/".join(str(int(v)) for v in falloff) + "%"
    return text


def _shape_words(aoe: dict) -> str:
    """AoEResolver._describe_shape."""
    shape = str(aoe.get("shape", aoe.get("type", "circle")))
    raw = aoe.get("size", aoe.get("base_size", aoe.get("radius", 2)))
    if not _is_number(raw):
        return (f"AoE ({shape}, the whole battlefield)" if str(raw) == "battlefield"
                else f"AoE ({shape})")
    size = int(raw)
    width = int(aoe.get("width", 1))
    if shape == "circle":
        return (f"Circle (radius {size}, caster-centered)" if aoe.get("origin", "target") == "caster"
                else f"Circle (radius {size})")
    if shape == "nova":
        return f"Nova ring (radius {size})"
    if shape == "around_caster":
        return f"Circle around caster (radius {size})"
    if shape == "line":
        return f"Line (length {size}, width {width})" if width > 1 else f"Line (length {size})"
    if shape == "arc":
        return f"Arc ({int(aoe.get('width', 3))} tiles wide, reach {size})"
    if shape in ("cone", "cone_forward"):
        return f"Cone (length {size})"
    if shape == "cross":
        return f"Cross + (arm length {size})"
    if shape == "band":
        return f"Band (thickness {size}, full row/column)"
    if shape == "vertical_line":
        return "Full column"
    if shape == "field_of_view":
        return "All visible tiles"
    if shape == "wall":
        return f"Wall ({size} tiles across)"
    return f"AoE ({shape}, size {size})"


def _target_words(target) -> str:
    if not isinstance(target, dict):
        return "?"
    kind, eligible = str(target.get("type", "")), str(target.get("eligible", ""))
    by_type = SPELL_TARGET_WORDS.get(kind, {})
    text = (by_type.get(eligible, by_type.get("", kind.replace("_", " "))) if by_type
            else kind.replace("_", " "))
    reach = target.get("range")
    if _is_number(reach):
        text += f" within {int(reach)} tile{'' if int(reach) == 1 else 's'}"
    holds = target.get("aim_holds")
    if holds == "obstacle":
        text += ", aimed at an obstacle"
    elif holds == "own_obstacle":
        text += ", aimed at an obstacle it put up"
    return text


def _select_words(select: dict) -> str:
    names = select.get("names") or []
    if names:
        return ", ".join(names).replace("_", " ")
    tag = str(select.get("tag", ""))
    what = SELECT_TAG_WORDS.get(tag, tag.replace("_", " ") + " effects")
    if "count" in select and int(select["count"]) == 1:
        return "one " + what.removesuffix("s")
    return "all " + what


def _status_action(e: dict) -> str:
    what = _select_words(e.get("select") or {})
    action = str(e.get("action", ""))
    if action == "remove":
        return "removes " + what
    if action == "steal":
        return "steals " + what
    if action == "transfer":
        return (f"moves {what} from {str(e.get('from', 'the target')).replace('_', ' ')}"
                f" onto {str(e.get('onto', 'the target')).replace('_', ' ')}")
    if action == "convert":
        kind = DAMAGE_NAMES.get(str(e.get("damage_type", "physical")), str(e.get("damage_type", "physical")))
        return (f"converts {what} into {_num(e.get('per_status', 0))} {kind} damage each "
                f"(within {int(e.get('radius', 1))} tiles)")
    if action == "share":
        lasting = ""
        if "max_duration" in e:
            most = int(e["max_duration"])
            lasting = f" (at most {most} turn{'' if most == 1 else 's'})"
        return f"shares the caster's {what.removeprefix('all ')}{lasting}"
    if action == "amplify":
        factor = int(e.get("factor", 2))
        return f"doubles {what}" if factor == 2 else f"multiplies {what} by {factor}"
    return action


def _move(e: dict) -> str:
    mode = str(e.get("mode", ""))
    tiles = int(e.get("tiles", 1))
    tile_text = f"{tiles} tile{'' if tiles == 1 else 's'}"
    if mode == "teleport":
        return "teleports the caster up to " + tile_text
    if mode == "scatter":
        return "scatters the target up to " + tile_text
    if mode == "swap":
        return "swaps places with the target"
    if mode == "behind":
        return "teleports behind the target"
    if mode == "adjacent":
        return "surfaces beside the target"
    if mode == "dash":
        return "runs up to " + tile_text + " to the target"
    if mode == "withdraw":
        return "falls back to its own side's back line"
    text = f"{'pulls' if mode == 'pull' else 'pushes'} the target {tile_text}"
    if e.get("direction") == "random":
        text += " in a random direction"
    if "variance" in e:
        text += f" (give or take {int(e['variance'])})"
    if "per_spellpower" in e:
        text += ", further with spellpower"
    if int(e.get("blocked_damage", 0)) > 0:
        text += f", and {int(e['blocked_damage'])} damage if it hits something"
    return text


def strike_words(e: dict) -> str:
    """TooltipText.strike_words: a technique's weapon blow."""
    power = float(e.get("power_pct", 100))
    if power <= 0:
        return "grabs at the target (a hit roll, no damage)"
    text = "strikes with its weapon"
    if power != 100:
        text += f" at {_num(power)}% damage"
    bits = []
    if "accuracy" in e:
        bits.append(f"+{_num(e['accuracy'])} to hit")
    hit = e.get("hit", "roll")
    if hit == "sure":
        bits.append("a sure hit (95%)")
    elif hit == "always":
        bits.append("no roll to hit")
    if "armor_ignore_pct" in e:
        bits.append(f"ignores {_num(e['armor_ignore_pct'])}% of armor")
    if "resist_ignore_pct" in e:
        bits.append(f"ignores {_num(e['resist_ignore_pct'])}% of resistance")
    push = e.get("push")
    if isinstance(push, dict):
        t = int(push.get("tiles", 1))
        p = f"pushes it {t} tile{'' if t == 1 else 's'} first"
        if "blocked_damage_bonus_pct" in push:
            p += f" (+{_num(push['blocked_damage_bonus_pct'])}% damage if it has nowhere to go)"
        bits.append(p)
    if bits:
        text += ", " + ", ".join(bits)
    return text


def spell_effect(e: dict) -> str:
    """One spell effect as a phrase, saves aside (TooltipText._spell_effect_text)."""
    op = e.get("op")
    amount = e.get("amount", 0)
    if op == "damage":
        text = _effect(e)
        if not e.get("plain"):
            text += " (plus spellpower)"
        if "drain" in e:
            text += f", and the caster regains {int(e['drain'])}% of it as HP"
    elif op == "heal":
        text = _effect(e)
        if _is_number(amount):
            text += " (plus half of spellpower)"
    elif op == "status":
        if e.get("action") == "apply":
            text = _effect(e if "duration" in e else {**e, "duration": "spellpower"})
        else:
            text = _status_action(e)
    elif op == "pick_one":
        members = [spell_effect(m) for m in e.get("of", []) if isinstance(m, dict)]
        text = "one of " + ", ".join(members) + ", picked at random"
    elif op == "move":
        text = _move(e)
    elif op == "summon":
        what = str(e.get("as", "")).replace("_", " ")
        c = e.get("count", 1)
        if isinstance(c, dict) and "min" in c:
            text = f"summons {what} x{int(c['min'])}-{int(c['max'])}"
        elif isinstance(c, dict):
            per = float(c.get("per_spellpower", 0))
            growth = (f"+1 per {round(1 / per)} spellpower" if 0 < per < 1
                      else f"+{_num(per)} per spellpower")
            text = f"summons {what} x{_num(c.get('base', 1))} ({growth}, at most {MAX_SUMMON_COUNT})"
        else:
            n = int(c)
            text = f"summons a {what}" if n == 1 else f"summons {what} x{n}"
        lasts = e.get("duration")
        if _is_number(lasts):
            text += f" for {int(lasts)} turns"
        elif lasts is not None:
            text += " for the spell's duration"
        if e.get("from") == "corpses_in_area":
            text = "every body in the area rises as a " + what
    elif op == "zone":
        name = str(e.get('zone', '')).replace('_', ' ')
        text = (f"opens {_a(name)} {name} gate between its tile and the aimed one" if e.get("gate")
                else f"lays {_a(name)} {name} zone")
        length = e.get("duration")
        if _is_number(length):
            text += f" for {int(length)} turn{'' if int(length) == 1 else 's'}"
        elif length is not None:
            text += " for the spell's duration"
        if e.get("sinks"):
            text += ", sinking to low ground"
    elif op == "kill":
        text = "kills it outright"
        if e.get("on_save") == "fail":
            text += f" (immune: {', '.join(e.get('immune', ['boss']))})"
    elif op == "resurrect":
        who = "every fallen ally" if e.get("scope") == "all_allies" else "the fallen ally"
        text = f"raises {who} with {int(e.get('hp_pct', 100))}% HP"
        if e.get("cleanse"):
            text += " and cleanses them"
    elif op == "modify" and isinstance(amount, dict) and "pct_of" in amount:
        verb = "restores" if e.get("mode") == "restore" else "takes"
        what = str(amount['pct_of']).split('.')[1].replace('_', ' ')
        text = f"{verb} {int(amount.get('value', 0))}% of the target's {what}"
    elif op == "terrain":
        if "obstacle" in e:
            name = str(e['obstacle']).replace('_', ' ')
            text = (f"raises a {name} on each tile of: {_aoe_words(e['aoe'])}" if "aoe" in e
                    else f"leaves {_a(name)} {name} where it struck")
            if "turns" in e:
                text += f" for {int(e['turns'])} turns"
            hp = e.get("hp")
            if isinstance(hp, dict):
                text += f" (HP {_amount(hp)}" + (f", at least {_num(hp['min'])}" if "min" in hp else "") + ")"
            elif hp is not None:
                text += f" ({_num(hp)} HP)"
        elif "topple" in e:
            text = "brings down the obstacle there"
        elif "break_obstacles" in e:
            text = f"breaks {int(e['break_obstacles'])} obstacles on the field"
        elif "place" in e:
            where = f"the area ({_aoe_words(e['aoe'])})" if "aoe" in e else "the area"
            text = f"fills {where} with {e['place']}"
            text += f" for {int(e['turns'])} turns" if "turns" in e else " for the spell's duration"
            if "value" in e:
                text += f", strength {_num(e['value'])}"
        else:
            text = "clears " + " and ".join(e.get("clear", [])) + " from the area"
            if e.get("clouds"):
                text += ", and disperses clouds"
    elif op == "corpse":
        text = "leaves no body to raise"
    elif op == "strike":
        text = strike_words(e)
    elif op == "imbue":
        text = "loads its next arrow with " + (str(e["spell"]).replace("_", " ") if "spell" in e
                                               else "the best single-target spell it knows")
        text += " (paid now)"
    elif op == "mark":
        text = "marks the target"
    elif op == "examine":
        text = "studies the target (you see its stats)"
    elif op == "recruit":
        text = "wins it over to the user's side"
    elif op == "steal_item":
        text = "takes one thing it carries (a consumable first)"
    elif op == "attune":
        text = "puts on a charm it carries" + (f" ({e['school']})" if "school" in e else "")
        also = [_lc(_effect(a)) for a in e.get("adds") or []]
        if also:
            text += ", with " + ", ".join(also) + " for that charm's school"
    elif op == "choose":
        options = []
        for option in e.get("of") or []:
            said = []
            for member in option.get("effects") or []:
                words = spell_effect(member)
                if not words:
                    continue
                if member.get("on_save") == "fail":
                    words += " (on a failed save)"
                elif member.get("on_save") == "pass":
                    words += " (on a passed save)"
                said.append(words)
            options.append(f"{option.get('label', '?')}: " + ", ".join(said))
        text = "one of, as its user picks — " + "; ".join(options)
    elif op == "action":
        n = int(e.get("amount", 1))
        text = f"gives {n} extra action{'' if n == 1 else 's'}"
        if e.get("beyond_max"):
            text += ", even past its most"
    else:
        text = _effect(e)
    if not text:
        return ""
    if "nearest" in e:
        side = {"allies_in_area": "allies", "enemies_in_area": "enemies"}.get(e.get("to", ""), "units")
        n = int(e["nearest"])
        text += f" to the nearest {side.removesuffix('ies') + 'y' if side == 'allies' else side.removesuffix('s')}" \
            if n == 1 else f" to the {n} nearest {side}"
    if e.get("to") == "touched":
        text += " to whatever it touches"
    for cond in e.get("if") or []:
        if isinstance(cond, dict) and "target_has_status" in cond:
            text += f" if the target has {str(cond['target_has_status']).replace('_', ' ')}"
        # A kill is worded here, not by _effect, so its HP line too.
        if isinstance(cond, dict) and op == "kill":
            text += _hp_line_words(cond)
            if "target_is" in cond:
                text += f" if it is a {str(cond['target_is']).replace('_', ' ')}"
        # A removal is worded here, not by _effect, so its side too.
        if isinstance(cond, dict) and "target_side" in cond \
                and op == "status" and e.get("action") != "apply":
            text += f" from {'allies' if cond['target_side'] == 'ally' else 'enemies'}"
        # What a technique's effect waits on (perks P2).
        # (A modify words its own `if`.)
        if isinstance(cond, dict) and op != "modify" and any(k in cond for k in (
                "blow_landed", "blow_killed", "removed_any", "target_is_self", "target_has_flag")):
            text += ", " + condition_words(cond)
        if isinstance(cond, dict) and "target_is" in cond and op in ("action", "strike", "mark"):
            text += f", if it is a {str(cond['target_is']).replace('_', ' ')}"
    return text


def spell_body(sp: dict) -> list:
    """What a spell does, one capitalised line each (TooltipText.spell_body):
    the target, the area, the effects that always land, then the save with
    what each side of it does. A save no effect answers to gets no line."""
    target_line = "Target: " + _target_words(sp.get("target", {}))
    kind = str((sp.get("delivery") or {}).get("kind", "instant"))
    if kind == "touch":
        target_line += " in melee reach"
    elif kind == "bolt":
        target_line += " (a bolt: the first unit or wall in its way stops it)"
    elif kind == "beam":
        target_line += " (a beam: it stops at the first wall)"
    out = [target_line]
    area = sp.get("area")
    if isinstance(area, dict) and area:
        out.append("Area: " + _aoe_words(area))
    fail, passed, mixed = [], [], []
    for e in sp.get("effects", []):
        if not isinstance(e, dict):
            continue
        text = spell_effect(e)
        if not text:
            continue
        side = e.get("on_save")
        if side == "fail":
            fail.append(text)
        elif side == "pass":
            passed.append(text)
        elif side == "mixed":
            mixed.append(text)
        else:
            out.append(_ucfirst(text))
    if fail or passed or mixed:
        save = sp.get("save") or {}
        rolls = int(save.get("rolls", 1))
        branches = []
        if fail:
            branches.append(("if every roll fails " if rolls > 1 else "on a fail ") + ", ".join(fail))
        if mixed:
            branches.append("if some fail " + ", ".join(mixed))
        if passed:
            branches.append(("if every roll passes " if rolls > 1 else "on a pass ") + ", ".join(passed))
        out.append(f"Save ({str(save.get('stat', '?')).capitalize()}, "
                   + (f"DC {int(save['dc'])}" if "dc" in save else str(save.get("tier", "medium")).replace("_", " "))
                   + (f", rolled {rolls} times" if rolls > 1 else "") + "): "
                   + "; ".join(branches))
    on_kill = sp.get("on_kill") or {}
    if "raise" in on_kill:
        out.append(f"If it kills: the body rises as a {str(on_kill['raise']).replace('_', ' ')} on your side")
    prop = (sp.get("delivery") or {}).get("propagation") or {}
    if "chain" in prop:
        c = prop["chain"]
        out.append(f"Chains to {_grows_words(c.get('count', 0))} more enemies within {int(c.get('range', 3))} "
                   f"tiles, {round(float(c.get('falloff', 0)) * 100)}% weaker each jump")
    if "cascade" in prop:
        cs = prop["cascade"]
        out.append(f"If it kills, it strikes on at the nearest enemy within {int(cs.get('range', 3))} tiles "
                   f"(up to {int(cs.get('max', 1))} times)")
    if "pierce" in prop:
        through = _grows_words(prop['pierce'].get('count', 0))
        out.append(f"Pierces {through} more unit{'' if through == '1' else 's'} on its line")
    if "bounce" in prop:
        b = prop["bounce"]
        out.append(f"Ricochets {_grows_words(b.get('count', 0))} times to the nearest unit within "
                   f"{int(b.get('range', 3))} tiles, friend or foe")
    if "split" in prop:
        sp_ = prop["split"]
        out.append(f"Splits into {_grows_words(sp_.get('count', 0))} shards on enemies within "
                   f"{int(sp_.get('spread', 1))} tiles, at {round(float(sp_.get('power', 0.5)) * 100)}% power")
    if "linger" in prop:
        lg = prop["linger"]
        out.append(f"Leaves a {str(lg.get('zone', '')).replace('_', ' ')} zone where it lands for "
                   f"{int(lg.get('turns', 3))} turns")
    if prop.get("return"):
        out.append("Comes back to you, striking everyone on the way")
    return out


def _grows_words(n) -> str:
    """A number that may grow with the cast: '3', or '2 (+1 per 40 spellpower)'."""
    if not isinstance(n, dict):
        return _num(n)
    per = float(n.get("per_spellpower", 0))
    growth = f"+1 per {round(1 / per)} spellpower" if 0 < per < 1 else f"+{_num(per)} per spellpower"
    return f"{_num(n.get('base', 0))} ({growth})"


def spell_parts(sp: dict) -> list:
    """spell_body with the first letter lower-cased: the list that
    tools/fixtures/spell_wording.json holds the game's side of."""
    return [_lc(line) for line in spell_body(sp)]
