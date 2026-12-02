"""Statuses, grouped by category. The file holds a LIST, so addresses use the
index; the ident is the status name (unique today). Description is writing;
polarity, duration and what it does are context, worded from the new fields
(the Python port of TooltipText.describe_*). Grouped by group_of().

Only 39 statuses have a description key today; the rest show (empty) and the
key is created when someone fills it in."""
from ..model import Entry, Field, Group
from ._common import clean

TITLE = "Statuses"
FILE = "resources/data/statuses.json"


# The effect wording (the Python port of TooltipText.describe_*) lives in
# _effects_words.py, shared with spells.py. Its names are imported here so this
# module's own names (FLAG_LABELS, _effect ...) stay what they were.
from ._effects_words import (  # noqa: E402,F401
    AURA_NAMES, DAMAGE_NAMES, FLAG_LABELS, MINUS, PERIODIC_WORDS, TRIGGER_WORDS,
    _effect, _lc)


def describe_flags(flags) -> list:
    out = []
    for f in flags or []:
        f = str(f)
        text = ("Immune to " + f[len("immune:"):].replace("_", " ") if f.startswith("immune:")
                else FLAG_LABELS.get(f, f.replace("_", " ").capitalize()))
        if text not in out:
            out.append(text)
    return out


def describe_triggers(triggers) -> list:
    out = []
    for t in triggers or []:
        on = str(t.get("on", ""))
        parts = [x for x in (_effect(e, on) for e in t.get("effects", [])) if x]
        if t.get("consume"):
            parts.append("then it ends" if parts else "it ends")
        if not parts:
            continue
        when = TRIGGER_WORDS.get(on, on.replace("_", " "))
        reach = t.get("reach")
        if on == "struck" and isinstance(reach, int) and reach == 1:
            when = "when struck in melee"
        bits = []
        if "chance" in t:
            bits.append(f"{round(float(t['chance']))}% chance")
        if reach is not None and not (on == "struck" and reach == 1):
            bits.append("within weapon reach" if reach == "weapon"
                        else f"within {int(reach)} tile{'' if int(reach) == 1 else 's'}")
        if "radius" in t:
            bits.append(f"{'around that unit' if t.get('around') == 'source' else 'around it'}, "
                        f"within {int(t['radius'])} tiles")
        for cond in t.get("if", []) or []:
            if isinstance(cond, dict) and "stacks_at_least" in cond:
                bits.append(f"at {int(cond['stacks_at_least'])} stacks")
            if isinstance(cond, dict) and "every_n_turns" in cond:
                n = int(cond["every_n_turns"])
                bits.append("every turn" if n == 1 else f"every {n} turns")
        lim = t.get("limit") or {}
        if lim:
            n = int(lim.get("count", 1))
            per = "fight" if lim.get("per") == "combat" else "turn"
            text = ("once" if n == 1 else f"up to {n} times") + f" a {per}"
            if lim.get("once_per_source"):
                text += ", once per attacker"
            bits.append(text)
        out.append(when + (f" ({', '.join(bits)})" if bits else "") + ": " + ", ".join(parts))
    return out


def effect_parts(s: dict) -> list:
    """What a status holds, ticks, answers and switches on, one lower-case
    phrase each, in the order the tooltip words them (while_active, periodic,
    triggers, flags). tools/fixtures/status_wording.json is the GDScript
    side of exactly this list, and a test compares them."""
    parts = [_effect(e) for e in s.get("while_active") or []]
    per = s.get("periodic") or {}
    when = PERIODIC_WORDS.get(per.get("when", "turn_start"), PERIODIC_WORDS["turn_start"])
    parts += [_effect(e, "", when) for e in per.get("effects", [])]
    parts += describe_triggers(s.get("triggers"))
    parts += describe_flags(s.get("flags"))
    return [_lc(p) for p in parts if p]


def _context(s: dict) -> str:
    """negative · turns 3 · −10 armor · cannot move: polarity, duration, then
    what it holds, ticks, answers and switches on, one phrase each."""
    parts = [str(s.get("polarity", ""))]
    dur = s.get("duration") or {}
    if isinstance(dur, dict) and dur.get("kind"):
        n = dur.get("base")
        parts.append(f"{dur['kind']} {n}" if n is not None else str(dur["kind"]))
    parts += effect_parts(s)
    # An aura is worded by the tooltip from auras.json; here it is just named.
    auras = s.get("aura") or []
    for aura_id in ([auras] if isinstance(auras, str) else auras):
        parts.append("aura: " + AURA_NAMES.get(aura_id, str(aura_id).replace("_", " ")))
    if s.get("save"):
        parts.append("save " + str(s["save"].get("stat", "")))
    if s.get("spread"):
        parts.append(f"spreads {round(float(s['spread'].get('chance', 0)))}% a turn")
    return clean(" · ".join(_lc(p) for p in parts if p))


def group_of(s: dict) -> str:
    """The heading a status sits under: its first category, else its polarity.
    `magical` is skipped — it says what a dispel may take, not what the status
    is, and nearly every status has it."""
    for c in s.get("categories", []) or []:
        if c != "magical":
            return str(c)
    return str(s.get("polarity", "other"))


# Readable words for the short category ids. A category made of several
# parts ("dot_cc") is read part by part and joined with "and".
CATEGORY_WORDS = {"cc": "crowd control", "dot": "damage over time",
                  "hot": "healing over time"}
# A category with a dot ("elemental.fire") reads as its two words.


def category_title(cat: str) -> str:
    """'cc' -> 'Crowd control', 'dot_cc' -> 'Damage over time and crowd
    control', 'buff' -> 'Buff'. The id itself stays on the heading as its
    `ident`, so this title is only for reading (renaming it moves nothing)."""
    parts = [CATEGORY_WORDS.get(p, p) for p in str(cat).replace(".", " ").split("_") if p]
    text = " and ".join(parts) if parts else str(cat)
    return text[:1].upper() + text[1:]


def build(ds) -> Group:
    rows = ds.get(FILE).get("statuses", [])
    by_cat: dict = {}
    seen: set = set()
    for i, s in enumerate(rows):
        if not isinstance(s, dict):
            continue
        ident = clean(s.get("name", "")) or f"#{i}"
        if ident in seen:          # keep idents unique among siblings
            ident = f"{ident}#{i}"
        seen.add(ident)
        by_cat.setdefault(group_of(s), []).append((i, ident, s))
    top = Group(TITLE, 1)
    for cat, items in by_cat.items():
        g = Group(category_title(cat), 2, cat)
        for i, ident, s in items:
            # Always emit the field: an absent key shows as (empty) and the
            # sync creates the key when the owner writes text there.
            fields = [Field("desc", s.get("description", ""), "text",
                            (FILE, "statuses", i, "description"))]
            g.entries.append(Entry(
                key=f"statuses:{i}", title=s.get("name", ident), ident=ident,
                title_path=(FILE, "statuses", i, "name"),
                context=_context(s), fields=fields))
        top.groups.append(g)
    return top
