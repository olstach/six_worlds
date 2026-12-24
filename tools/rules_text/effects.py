"""One effect -> one sentence (docs/rules-text-style.md sections 2-9).

    sentence(effect, scene, path) -> "The target takes {twice your spellpower|effects.0.amount} fire damage."

A `Scene` says whose text this is (Who: "you" or "it", whose numbers the
amounts read) and who an effect lands on when it names no `to` (the target
of a spell, the carrier of a status, the owner of a perk). `path` is where
the effect sits in its entry, for the tokens.

What the generator cannot word comes out as ⟨unworded: ...⟩, never dropped:
`--report` counts them and the check fails on them.
"""
import json
import os
import re

from . import amounts, tokens, words
from .amounts import UNWORDED, Who, is_number, number
from .words import IT, YOU
from vocab import vocab_int  # noqa: E402 (tools/ is on the path through words)

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MINUS = "−"


def _load(name: str, key: str):
    path = os.path.join(ROOT, "resources", "data", name)
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)[key]


_CACHE: dict = {}


def _names(kind: str) -> dict:
    """id -> display name for statuses, zones, auras, summons, damage types."""
    if kind not in _CACHE:
        if kind == "status":
            _CACHE[kind] = {s["name"]: s["name"] for s in _load("statuses.json", "statuses")}
        elif kind == "zone":
            _CACHE[kind] = {k: v.get("name", k) for k, v in _load("zones.json", "zones").items()}
        elif kind == "aura":
            _CACHE[kind] = {k: v.get("name", k) for k, v in _load("auras.json", "auras").items()}
        elif kind == "summon":
            _CACHE[kind] = {k: v.get("name", k.replace("_", " ")) for k, v in
                            _load("summon_templates.json", "templates").items()}
        elif kind == "damage":
            _CACHE[kind] = {k: str(v.get("name", k)).lower() for k, v in
                            _load("damage_types.json", "damage_types").items()}
    return _CACHE[kind]


def status_ids() -> set:
    return set(_names("status"))


def keyword(status_id: str) -> str:
    """A status as a keyword token: {Burning|status:Burning}. A technique's
    own status (technique:<id>.<key>) reads as its key: Guard."""
    name = str(status_id)
    if name.startswith("technique:"):
        shown = name.rsplit(".", 1)[-1]
    elif name.startswith("item:"):
        shown = name[len("item:"):]
    else:
        shown = name
    return tokens.token(shown.replace("_", " ").title() if shown != name else shown.replace("_", " "),
                        "status:" + name)


def term(words_: str, name: str) -> str:
    return tokens.token(words_, "term:" + name)


class Scene:
    """Whose text, and who an effect without `to` lands on.

    who:      amounts.Who (person, whose numbers)
    subject:  who a `to`-less effect lands on: 'the target', 'it', 'you'
    """

    def __init__(self, who: Who, subject: str, spell: bool = False):
        self.who = who
        self.subject = subject
        # A spell or technique: SpellPipeline adds the spell power to its
        # damage (with variance) and half of it to its heals.
        self.spell = spell

    def but(self, subject: str) -> "Scene":
        return Scene(self.who, subject, self.spell)

    def with_trigger(self, trigger: str) -> "Scene":
        if self.who.person == IT:
            return Scene(Who.status(trigger), "it")
        return Scene(Who.owner(trigger), "you")


# ── who ─────────────────────────────────────────────────────────────────────

_SUBJECT_OF = {"your": "you", "its": "it", "its source's": "its source",
               "the target's": "the target", "the other unit's": "the other unit"}


def recipient(e: dict, scene: Scene) -> str:
    """Who the effect lands on, as a sentence subject."""
    to = e.get("target") if e.get("op") == "attack" else e.get("to")
    if not to:
        return scene.subject
    if to == "caster":
        return _SUBJECT_OF.get(scene.who.caster, "you")
    if to == "source":
        return words.source(scene.who.trigger, scene.who.person)
    try:
        return words.selector(str(to), scene.who.person)
    except KeyError:
        return UNWORDED % ("to " + str(to))


def _verb(subject: str, you_form: str, other_form: str) -> str:
    return you_form if subject == "you" else other_form


def _cap(text: str) -> str:
    """Capitalize the first letter, past a leading token brace."""
    if text.startswith("{"):
        return "{" + text[1:2].upper() + text[2:]
    return text[:1].upper() + text[1:]


def _possessive(subject: str) -> str:
    return {"you": "your", "it": "its", "its source": "its source's"}.get(subject, subject + "'s")


# ── the sentence ────────────────────────────────────────────────────────────

def sentence(e: dict, scene: Scene, path: str) -> str:
    """The effect as one sentence (or a few, for pick_one / first_of)."""
    body = clause(e, scene, path)
    front = _front(e, scene)
    if front:
        body = front + ", " + body
    return tidy(_cap(body) + ".")


def tidy(text: str) -> str:
    """'1 tiles' -> '1 tile' and the like."""
    return re.sub(r"\b1 (tile|turn|round|stack|time|action|attack|spell|fight)s\b", r"1 \1", text)


def clause(e: dict, scene: Scene, path: str) -> str:
    """The effect without its leading conditions and full stop."""
    op = e.get("op")
    fn = _OPS.get(op)
    if fn is None:
        return UNWORDED % ("op " + str(op))
    text = fn(e, scene, path)
    text += _scale(e, scene, path)
    text += _tail_conditions(e, scene)
    if is_number(e.get("chance")) and float(e["chance"]) < 100 and op not in ("grant",):
        text = "%s%% chance: %s" % (number(e["chance"]), text)
    return text


def _amount(e: dict, scene: Scene, path: str, key: str = "amount") -> str:
    return amounts.amount(e.get(key, 0), scene.who, "%s.%s" % (path, key))


def _how_much(e: dict, scene: Scene, path: str, noun: str, key: str = "amount") -> str:
    """'5 fire damage' for a number, 'fire damage equal to twice your
    spellpower' for anything worked out (style guide 6)."""
    text = _amount(e, scene, path, key)
    if tokens.plain(text).replace(".", "", 1).isdigit():
        return "%s %s" % (text, noun)
    return "%s equal to %s" % (noun, text)


def _damage(e, scene, path):
    who = recipient(e, scene)
    kind = damage_kind(e.get("type", "physical"))
    a = e.get("amount")
    if isinstance(a, dict) and a.get("pct_of") == "target.max_hp" and is_number(a.get("value")) \
            and float(a["value"]) >= 100:
        return "%s %s" % (who, _verb(who, "die", "dies"))
    if scene.spell:
        much = _amount(e, scene, path)
        if not tokens.plain(much).replace(".", "", 1).isdigit():
            text = "%s %s %s damage equal to %s, plus your %s (%s)" % (
                who, _verb(who, "take", "takes"), kind, _amount(e, scene, path),
                term("spell power", "spell_power"), term("\u00b115%", "spell_variance"))
        else:
            text = "%s %s %s plus your %s %s damage (%s)" % (
                who, _verb(who, "take", "takes"), much, term("spell power", "spell_power"), kind,
                term("\u00b115%", "spell_variance"))
    else:
        text = "%s %s %s" % (who, _verb(who, "take", "takes"), _how_much(e, scene, path, kind + " damage"))
    for tag, mult in (e.get("bonus_vs") or {}).items():
        text += " (%s times as much against %s)" % (number(mult), str(tag).replace("_", " "))
    if "resist_ignore_pct" in e:
        text += ", ignoring %s%% of its resistance" % number(e["resist_ignore_pct"])
    if "splash" in e:
        text += ", and so does each unit on its side within %s tiles of it" % number(e["splash"])
    return text


def damage_kind(t) -> str:
    """'fire', 'physical and fire' (a compound), 'half fire, half black' (a split)."""
    names = _names("damage")
    if isinstance(t, dict):
        parts = []
        for k, share in t.items():
            pct = float(share) * 100
            lead = "half" if abs(pct - 50) < 1e-9 else "%s%%" % number(pct)
            parts.append("%s %s" % (lead, names.get(k, k)))
        return ", ".join(parts)
    t = str(t)
    if t in names:
        return names[t]
    return " and ".join(names.get(p, p) for p in t.split("_"))


def _heal(e, scene, path):
    who = recipient(e, scene)
    if e.get("amount") == "full":
        return "%s %s all %s HP" % (who, _verb(who, "regain", "regains"), _possessive(who))
    if scene.spell:
        return "%s %s %s, plus half your %s" % (who, _verb(who, "regain", "regains"),
                                                _how_much(e, scene, path, "HP"),
                                                term("spell power", "spell_power"))
    return "%s %s %s" % (who, _verb(who, "regain", "regains"), _how_much(e, scene, path, "HP"))


def _modify(e, scene, path):
    who = recipient(e, scene)
    value = str(e.get("value", ""))
    mode = str(e.get("mode", ""))
    amt = e.get("amount", 0)
    shown = _amount(e, scene, path)
    if value.startswith("summons."):
        inner = _modify({**e, "value": value[len("summons."):], "to": None},
                        Scene(scene.who, "they"), path)
        owner = "your" if who == "you" else _possessive(who)
        return inner.replace("they have", "%s summons have" % owner, 1) \
            .replace("they ", "%s summons " % owner, 1)
    ns, _, name = value.partition(".")
    have = _verb(who, "have", "has") if who != "they" else "have"
    signed = _signed(amt, mode, shown)
    if ns == "stat":
        try:
            noun = words.stat(name)
        except KeyError:
            return UNWORDED % ("stat " + name)
        if mode in ("fortify", "drain"):
            pct = "%" if name.endswith("_pct") or name in ("teleport_block", "save_bonus") else ""
            if not is_number(amt):
                more = "extra" if mode == "fortify" else "reduced"
                if pct:
                    return "%s %s %s %s equal to %s%%" % (who, have, more, noun, shown) + _applies(e)
                return "%s %s %s %s equal to %s" % (who, have, more, noun, shown) + _applies(e)
            return "%s %s %s%s %s" % (who, have, signed, pct, noun) + _applies(e)
        if mode == "multiply" and is_number(amt):
            pct = round((float(amt) - 1.0) * 100.0)
            sign = "+" if pct >= 0 else MINUS
            return "%s %s %s%d%% %s" % (who, have, sign, abs(pct), noun) + _applies(e)
        if mode == "set":
            return "%s %s set to %s" % (_cap_pos(who), noun, shown) + _applies(e)
    if ns == "resource":
        pool = {"hp": "HP", "temp_hp": "temporary HP"}.get(name, name)
        much = _how_much(e, scene, path, pool)
        if mode == "restore":
            return "%s %s %s" % (who, _verb(who, "regain", "regains"), much)
        if mode == "drain":
            return "%s %s %s" % (who, _verb(who, "lose", "loses"), much)
        if mode == "absorb":
            taker = _SUBJECT_OF.get(scene.who.caster, "you")
            return "%s %s %s from %s" % (taker, _verb(taker, "take", "takes"), much, who)
    if ns == "resist":
        what = _resist(name)
        if is_number(amt) and float(amt) >= 100 and mode in ("fortify", "set"):
            return "%s %s immune to %s" % (who, _verb(who, "are", "is"), what)
        if mode == "set":
            return "%s resistance to %s is set to %s%%" % (_cap_pos(who), what, shown)
        return "%s %s %s%% resistance to %s" % (who, have, signed, what)
    if ns in ("attribute", "skill", "affinity"):
        label = name.replace("_", " ").title().replace(" Magic", " magic")
        if ns == "skill":
            label += " skill"
        if ns == "affinity":
            label += " affinity"
        if mode in ("fortify", "drain"):
            return "%s %s %s %s" % (who, have, signed, label)
        if mode == "raise_to":
            return "%s %s counts as at least %s" % (_cap_pos(who), label, shown)
        if mode == "damage":
            until = " or ".join(str(c) for c in (e.get("cleared_by") or [])) or "it heals"
            return "%s %s %s%s %s until %s" % (who, have, MINUS, shown, label, until)
    if ns in ("skills", "attributes") and mode == "raise_to":
        group = name.replace(".", " ").replace("_", " ")
        return "%s %s %s count as at least %s" % (_cap_pos(who), group, ns, shown)
    if ns == "pressure":
        toward = "wisdom" if mode == "fortify" else "klesha"
        return "%s %s %s %s %s toward %s" % (
            who, _verb(who, "gain", "gains"), shown, name.capitalize(),
            term("pressure", "pressure"), toward)
    if ns == "world":
        label = words.vocab_dict("RulesText", "WORLD").get(name)
        if label is None:
            return UNWORDED % ("world " + name)
        if mode == "multiply" and is_number(amt):
            pct = round((float(amt) - 1.0) * 100.0)
            return "%s %d%% %s" % ("+" if pct >= 0 else MINUS, abs(pct), label.lstrip("% "))
        sep = "" if label.startswith("%") else " "
        return "%s %s %s%s%s" % (who, have, signed, sep, label)
    if ns == "propagation":
        kind, _, field = name.partition(".")
        return "%s %s %s to %s %s" % (who, have, signed, kind, field) + _applies(e)
    return UNWORDED % ("modify %s %s" % (value, mode))


def _cap_pos(who: str) -> str:
    return _possessive(who)


def _signed(amt, mode: str, shown: str) -> str:
    if is_number(amt):
        n = float(amt) * (-1 if mode == "drain" else 1)
        return ("+" if n >= 0 else MINUS) + number(abs(n))
    return (MINUS if mode == "drain" else "+") + shown


def _resist(name: str) -> str:
    if "|" in name:             # merged by containers._list: Feared|Charmed|Confused
        parts = [_resist(n) for n in name.split("|")]
        return ", ".join(parts[:-1]) + " and " + parts[-1]
    if name in status_ids():
        return keyword(name)
    dmg = _names("damage")
    if name in dmg:
        return dmg[name] + " damage"
    if name == "ranged":        # Resistance.DELIVERIES: how the hit arrived
        return "ranged attacks"
    return name.replace("_", " ")


def _applies(e: dict) -> str:
    at = e.get("applies_to") or {}
    if not at:
        return ""
    parts = []
    if "school" in at:
        parts.append("%s spells" % str(at["school"]).replace("_", " ").title().replace(" Magic", " magic"))
    if "tag" in at:
        parts.append("%s spells" % str(at["tag"]).replace("_", " "))
    if "status" in at:
        parts.append(keyword(at["status"]))
    if "damage_type" in at:
        parts.append("%s damage" % damage_kind(at["damage_type"]))
    if "category" in at:
        parts.append("%s statuses" % str(at["category"]).replace("_", " "))
    if at.get("attack"):
        parts.append("weapon attacks")
    if "polarity" in at:
        parts.append("%s statuses" % at["polarity"])
    if not parts:
        return " " + UNWORDED % ("applies_to %r" % at)
    return " (for %s)" % ", ".join(parts)


def _status(e, scene, path):
    who = recipient(e, scene)
    action = str(e.get("action", "apply"))
    if action != "apply":
        names = (e.get("select") or {}).get("names") or []
        what = ", ".join(keyword(n) for n in names) if names else _select(e.get("select") or {})
        verb = {"remove": "remove", "steal": "steal", "transfer": "transfer",
                "convert": "convert"}.get(action, action)
        if verb == "remove":
            return "%s %s from %s" % (verb, what, who)
        if verb == "steal":
            return "%s %s from %s" % (verb, what, who)
        sel = _select(e.get("select") or {})
        if action == "transfer":
            src = str(e.get("from", "")).replace("_", " ")
            onto = str(e.get("onto", "")).replace("_", " ")
            return "move %s from %s onto %s" % (sel.replace("its ", ""), src, onto)
        if action == "convert":
            per = e.get("per_status", 0)
            kind = damage_kind(e.get("damage_type", "physical"))
            radius = (" within %s tiles" % number(e["radius"])) if "radius" in e else ""
            return "remove %s from %s; for each one, each enemy%s takes %s %s damage" % (
                sel, who, radius, number(per), kind)
        if action == "share":
            cap = (", for at most %s turns" % number(e["max_duration"])) if "max_duration" in e else ""
            return "%s %s a copy of each of %s%s" % (who, _verb(who, "get", "gets"),
                                                    sel.replace("its ", "your " if _me(scene) == "you" else "its "), cap)
        if action == "amplify":
            return "the numbers of %s are multiplied by %s" % (sel, number(e.get("factor", 2)))
        return UNWORDED % ("status " + action)
    if e.get("status") == "event.statuses":
        name = "each status the spell put on"
        verb = _verb(who, "gain", "gains")
    else:
        name = keyword(e.get("status", ""))
        bare = str(e.get("status", ""))
        verb = _verb(who, "are", "is") if bare.endswith(("ed", "ing")) else _verb(who, "gain", "gains")
    text = "%s %s %s" % (who, verb, name)
    stacks = e.get("stacks")
    if is_number(stacks) and int(stacks) > 1:
        text += " (%d)" % int(stacks)
    text += " " + _duration(e.get("duration"), scene, path)
    if "value" in e:
        text += ", of strength %s" % _amount(e, scene, path, "value")
    return text


def _duration(d, scene: Scene, path: str) -> str:
    if d is None or d == "spellpower":
        return "for the " + term("spell duration", "spell_duration")
    if is_number(d):
        n = int(d)
        return "for %d turn%s" % (n, "" if n == 1 else "s")
    if d in ("combat", "permanent", "until_save", "until_destroyed"):
        # None of these runs out on its own (CombatManager.
        # _calculate_status_duration: 999); the status's own rule ends it.
        return words.duration(str(d))
    return UNWORDED % ("duration %r" % (d,))


def _select(sel: dict) -> str:
    tag = sel.get("tag") or sel.get("polarity")
    n = sel.get("count")
    what = words.vocab_dict("TooltipText", "SELECT_TAG_WORDS").get(str(tag), "statuses")
    if is_number(n):
        return "%d %s" % (int(n), what)
    return "every one of its " + what if sel.get("all") else "its " + what


def _move(e, scene, path):
    who = recipient(e, scene)
    mode = str(e.get("mode", "push"))
    n = e.get("tiles", 1)
    tiles = "%s tile%s" % (number(n), "" if n == 1 else "s") if is_number(n) else _amount(e, scene, path, "tiles") + " tiles"
    verbs = {
        "push": "%s %s pushed %s away" % (who, _verb(who, "are", "is"), tiles),
        "pull": "%s %s pulled %s closer" % (who, _verb(who, "are", "is"), tiles),
        "teleport": "%s %s teleported up to %s" % (who, _verb(who, "are", "is"), tiles),
        "dash": "%s %s up to %s toward %s, to the nearest tile within weapon reach" % (
            _me(scene), _verb(_me(scene), "dash", "dashes"), tiles, who),
        "withdraw": "%s %s to the first free tile of %s side's back line" % (
            who, _verb(who, "withdraw", "withdraws"), _possessive(who) if who in ("you", "it") else "its"),
        "swap": "%s and %s swap places" % (_SUBJECT_OF.get(scene.who.caster, "you"), who),
        "behind": "%s %s placed on the far side of the target" % (who, _verb(who, "are", "is")),
        "adjacent": "%s %s placed on a free tile beside the target" % (who, _verb(who, "are", "is")),
        "scatter": "%s %s scattered up to %s" % (who, _verb(who, "are", "is"), tiles),
        "escape": "%s %s teleported to a random free tile %s tiles from the nearest foe "
                  "(farther, if no tile is that far)" % (who, _verb(who, "are", "is"), number(e.get("clear", 3))),
    }
    return verbs.get(mode, UNWORDED % ("move " + mode))


def _summon(e, scene, path):
    me = _SUBJECT_OF.get(scene.who.caster, "you")
    what = _names("summon").get(str(e.get("as", "")), str(e.get("as", "")).replace("_", " "))
    n = e.get("count", 1)
    count = number(n) if is_number(n) else _amount(e, scene, path, "count")
    text = "%s %s %s %s" % (me, term(_verb(me, "summon", "summons"), "summon"), count, what)
    d = e.get("duration")
    if d is not None:
        text += " " + _rounds(d, scene, path)
    if "max_owned" in e:
        text += " (at most %s at once)" % number(e["max_owned"])
    if e.get("acts_now"):
        text += "; they act at once"
    return text


def _rounds(d, scene: Scene, path: str) -> str:
    """A zone or a summon's lifetime: rounds, kept within the vocab range."""
    mn = vocab_int("CombatManager", "ZONE_TURNS_MIN")
    mx = vocab_int("CombatManager", "ZONE_TURNS_MAX")
    if d == "spellpower":
        return "for rounds equal to your %s (%d–%d)" % (term("spell power", "spell_power"), mn, mx)
    if is_number(d):
        n = min(max(int(d), mn), mx)
        return "for %d rounds" % n
    return UNWORDED % ("rounds %r" % (d,))


def _zone(e, scene, path):
    me = _SUBJECT_OF.get(scene.who.caster, "you")
    name = _names("zone").get(str(e.get("zone", "")), str(e.get("zone", "")))
    d = e.get("duration", vocab_int("CombatManager", "ZONE_TURNS_DEFAULT"))
    return "%s %s %s %s %s" % (me, _verb(me, "create", "creates"), _a(name), name,
                               _rounds(d, scene, path))


def _a(word: str) -> str:
    return "an" if word[:1].lower() in "aeiou" else "a"


def _attack(e, scene, path):
    me = _SUBJECT_OF.get(scene.who.caster, "you")
    # `target` names the victim: "source" (the default) or "target".
    victim = str(e.get("target", "source"))
    who = words.source(scene.who.trigger, scene.who.person) if victim == "source" else "the target"
    text = "%s %s a free attack against %s" % (me, _verb(me, "make", "makes"), who)
    if "power_pct" in e:
        text += " at %s%% power" % number(e["power_pct"])
    return text


def _strike(e, scene, path):
    who = recipient(e, scene)
    me = _SUBJECT_OF.get(scene.who.caster, "you")
    text = "%s %s %s with %s weapon" % (me, _verb(me, "strike", "strikes"), who, _possessive(me))
    extras = []
    if "power_pct" in e:
        extras.append("at %s%% power" % number(e["power_pct"]))
    if "accuracy" in e:
        extras.append("with +%s accuracy" % number(e["accuracy"]))
    if e.get("hit") == "always":
        extras.append("and it always hits")
    elif "hit" in e:
        extras.append("(%s)" % str(e["hit"]).replace("_", " "))
    if "armor_ignore_pct" in e:
        extras.append("ignoring %s%% of its armor" % number(e["armor_ignore_pct"]))
    if "resist_ignore_pct" in e:
        extras.append("ignoring %s%% of its resistances" % number(e["resist_ignore_pct"]))
    if "push" in e:
        push = e["push"]
        if isinstance(push, dict):
            text_ = "after first pushing it %s tiles back" % number(push.get("tiles", 1))
            if "blocked_damage_bonus_pct" in push:
                text_ += " (%s%% more damage if it has nowhere to go)" % number(
                    push["blocked_damage_bonus_pct"])
            extras.append(text_)
        else:
            extras.append("after first pushing it %s tiles back" % number(push))
    return " ".join([text] + extras)


def _kill(e, scene, path):
    who = recipient(e, scene)
    immune = e.get("immune", ["boss"])
    kinds = " or ".join(_a_kind(i) for i in immune)
    return "%s %s, unless %s %s %s" % (who, _verb(who, "die", "dies"), who, _verb(who, "are", "is"), kinds)


def _pick_one(e, scene, path):
    parts = [clause(m, scene, "%s.of.%d" % (path, i)) for i, m in enumerate(e.get("of", []))
             if isinstance(m, dict)]
    return "one of these, at random: " + "; ".join(parts)


def _first_of(e, scene, path):
    out = []
    for i, b in enumerate(e.get("of", [])):
        does = "; ".join(clause(m, scene, "%s.of.%d.effects.%d" % (path, i, j))
                         for j, m in enumerate(b.get("effects", [])))
        conds = b.get("if") or []
        head = "otherwise" if not conds else "if " + ", ".join(condition(c, scene) for c in conds)
        out.append("%s, %s" % (head, does))
    return "the first of these that applies: " + "; ".join(out)


def _negate(e, scene, path):
    return "the attack misses"


def _reflect(e, scene, path):
    return "the spell is turned back on its caster"


def _me(scene: Scene) -> str:
    return _SUBJECT_OF.get(scene.who.caster, "you")


def _terrain(e, scene, path):
    me = _me(scene)
    rounds = " " + _rounds(e["turns"], scene, path) if "turns" in e else ""
    where = "in the area (%s)" % _aoe(e["aoe"]) if "aoe" in e else "on the target's tile"
    if "place" in e:
        what = str(e["place"]).replace("_", " ")
        strength = (" of strength %s" % _amount(e, scene, path, "value")) if "value" in e else ""
        return "%s %s %s%s %s%s" % (me, _verb(me, "spread", "spreads"), what, strength, where, rounds)
    if "obstacle" in e:
        what = str(e["obstacle"]).replace("_", " ")
        hp = (" with %s HP" % _amount(e, scene, path, "hp")) if "hp" in e else ""
        where = "on each tile of the area (%s)" % _aoe(e["aoe"]) if "aoe" in e else "on the target's tile"
        return "%s %s %s %s%s %s%s" % (me, _verb(me, "raise", "raises"), _a(what), what, hp, where, rounds)
    if "clear" in e:
        what = " and ".join(str(c).replace("_", " ") for c in e["clear"])
        extra = ", and every cloud" if e.get("clouds") else ""
        return "%s %s %s%s from the area" % (me, _verb(me, "clear", "clears"), what, extra)
    if "break_obstacles" in e:
        return "%s %s %s obstacles anywhere on the field" % (me, _verb(me, "shatter", "shatters"),
                                                             number(e["break_obstacles"]))
    if e.get("topple"):
        return "%s %s the obstacle at the target onto the units beside it" % (me, _verb(me, "topple", "topples"))
    return UNWORDED % "terrain"


def _aoe(aoe: dict) -> str:
    from content.sections import _effects_words as port
    return port._aoe_words(aoe)


def _resurrect(e, scene, path):
    who = recipient(e, scene)
    tier = str(e.get("tier", "revive")).replace("_", " ")
    hp = (" at %s%% of %s maximum HP" % (number(e["hp_pct"]), _possessive(who) if who in ("you", "it") else "its")) \
        if "hp_pct" in e else ""
    return "%s %s back to life (%s)%s" % (who, _verb(who, "come", "comes"), tier, hp)


def _raise(e, scene, path):
    who = recipient(e, scene)
    me = _me(scene)
    pct = number(e.get("hp_pct", 50))
    return "%s %s up on %s side, at %s%% of its maximum HP" % (
        who if who != "the target" else "the body", "gets", _possessive(me), pct)


def _corpse(e, scene, path):
    who = recipient(e, scene)
    return "%s %s no body to raise" % (who, _verb(who, "leave", "leaves"))


def _action(e, scene, path):
    who = recipient(e, scene)
    n = e.get("amount", 1)
    beyond = "" if e.get("beyond_max") else ", up to %s most" % _possessive(who)
    return "%s %s %s action%s%s" % (who, _verb(who, "regain", "regains"), number(n), "" if n == 1 else "s", beyond)


def _choose(e, scene, path):
    out = []
    for i, o in enumerate(e.get("of", [])):
        does = "; ".join(clause(m, scene, "%s.of.%d.effects.%d" % (path, i, j))
                         for j, m in enumerate(o.get("effects", [])))
        out.append("%s: %s" % (str(o.get("label", i)).replace("_", " "), does))
    default = e.get("default", 0)
    return "choose one (%s if you choose none): %s" % (
        str(e.get("of", [{}])[default].get("label", default)).replace("_", " "), "; ".join(out))


def _attune(e, scene, path):
    who = recipient(e, scene)
    adds = "; ".join(clause(m, scene, "%s.adds.%d" % (path, j)) for j, m in enumerate(e.get("adds", [])))
    return "%s %s on a charm %s %s; while it is worn, %s" % (
        who, _verb(who, "put", "puts"), who, _verb(who, "carry", "carries"), adds)


def _simple(you_text: str, other_text: str):
    def fn(e, scene, path):
        who = recipient(e, scene)
        return (you_text if who == "you" else other_text).replace("<who>", who).replace(
            "<me>", _me(scene)).replace("<my>", _possessive(_me(scene)))
    return fn


def _grant(e, scene, path):
    # In a fight only gold is granted (Golden Armor); the party's, not a foe's.
    if str(e.get("what", "")) == "gold" and not e.get("spend"):
        return "your party gains gold equal to %s (none when an enemy has it)" % _amount(e, scene, path, "amount")
    return UNWORDED % ("op grant " + str(e.get("what", "")))


_OPS = {
    "grant": _grant,
    "terrain": _terrain, "resurrect": _resurrect, "raise": _raise, "corpse": _corpse,
    "action": _action, "choose": _choose, "attune": _attune,
    "examine": _simple("you study yourself", "<me> study <who>, learning its numbers"),
    "chant": lambda e, s, p: "%s chanted mantras advance by %s" % (_possessive(recipient(e, s)), number(e.get("advance", 1))),
    "stealth": _simple("you enter stealth", "<who> enters stealth"),
    "recruit": _simple("you change sides", "<who> joins <my> side"),
    "mark": _simple("you are marked", "<me> mark <who>"),
    "unmark": _simple("your mark is removed", "<who> is no longer marked"),
    "steal_item": _simple("you steal an item", "<me> take one item <who> carries"),
    "imbue": _simple("your next ranged attack carries a single-target spell you know (the one named, or the best you can pay for), paid now",
                     "<my> next ranged attack carries a single-target spell (paid now)"),
    "damage": _damage, "heal": _heal, "modify": _modify, "status": _status,
    "move": _move, "summon": _summon, "zone": _zone, "attack": _attack,
    "strike": _strike, "kill": _kill, "pick_one": _pick_one, "first_of": _first_of,
    "negate": _negate, "reflect": _reflect,
}


# ── conditions, scale, saves ────────────────────────────────────────────────

def condition(c, scene: Scene) -> str:
    """One `if` entry as a clause: 'while you wield a sword', 'if the target
    is Burning' ..."""
    person = scene.who.person
    if isinstance(c, str):
        if c.startswith("on_terrain_"):
            ground = c[len("on_terrain_"):].replace("_", " ")
            return "while %s %s on %s" % (_SUBJECT_OF.get(scene.who.caster, "you"),
                                          _verb(_SUBJECT_OF.get(scene.who.caster, "you"), "stand", "stands"),
                                          ground)
        try:
            return words.condition(c, person)
        except KeyError:
            return UNWORDED % ("condition " + c)
    if not isinstance(c, dict) or len(c) != 1:
        return UNWORDED % ("condition %r" % (c,))
    key, arg = next(iter(c.items()))
    fn = _CONDS.get(key)
    if fn is None:
        return UNWORDED % ("condition " + key)
    return fn(arg, scene)


def _tgt(s: Scene) -> str:
    """Who `target_*` conditions read: 'the target', or 'it' in a status's
    own text (its carrier)."""
    return _SUBJECT_OF.get(s.who.target, "the target")


def _n(a, s: Scene) -> str:
    """A number in a condition: digits, or the words of a worked-out amount."""
    return number(a) if is_number(a) else amounts.words(a, s.who)


def _is(s: Scene) -> str:
    return _verb(_tgt(s), "are", "is")


_CONDS = {
    "target_has": lambda a, s: "if %s %s %s" % (_tgt(s), _verb(_tgt(s), "have", "has"), keyword(a))
    if isinstance(a, str) else "if %s %s %s" % (_tgt(s), _verb(_tgt(s), "have", "has"),
                                                 " or ".join(keyword(x) for x in a)),
    "target_has_status": lambda a, s: "if %s %s %s" % (_tgt(s), _verb(_tgt(s), "have", "has"), keyword(a)),
    "target_lacks": lambda a, s: "unless %s already %s %s" % (_tgt(s), _verb(_tgt(s), "have", "has"), keyword(a)),
    "target_is": lambda a, s: "if %s %s %s" % (_tgt(s), _is(s), _a_kind(a)),
    "target_side": lambda a, s: "if %s %s %s" % (_tgt(s), _is(s), "an ally" if a == "ally" else "an enemy"),
    "target_hp_at_most": lambda a, s: "if %s %s at most %s HP" % (_tgt(s), _verb(_tgt(s), "have", "has"), _n(a, s)),
    "target_hp_above": lambda a, s: "if %s %s more than %s HP" % (_tgt(s), _verb(_tgt(s), "have", "has"), _n(a, s)),
    "target_hp_pct_at_most": lambda a, s: "if %s %s at or below %s%% of %s maximum HP" % (
        _tgt(s), _is(s), _n(a, s), _possessive(_tgt(s)) if _tgt(s) != "the target" else "its"),
    "target_hp_pct_above": lambda a, s: "if %s %s above %s%% of %s maximum HP" % (
        _tgt(s), _is(s), _n(a, s), _possessive(_tgt(s)) if _tgt(s) != "the target" else "its"),
    "caster_has_status": lambda a, s: "while %s %s %s" % (
        _SUBJECT_OF.get(s.who.caster, "you"), _verb(_SUBJECT_OF.get(s.who.caster, "you"), "have", "has"),
        keyword(a)),
    "stacks_at_least": lambda a, s: "with at least %s stacks" % _n(a, s),
    "target_within": lambda a, s: "if the target is within %s tiles" % _n(a, s),
    "every_n_turns": lambda a, s: "every %s turns" % _n(a, s),
    "round_at_most": lambda a, s: "in the first %s rounds of the fight" % _n(a, s),
    "spell_school": lambda a, s: "if the spell is of the %s school" % _school(a),
    "spell_tag": lambda a, s: "if the spell is %s %s spell" % (_a(str(a)), str(a).replace("_", " ")),
    "spell_did": lambda a, s: "if the spell %s it" % {"damage": "damaged", "status": "put a status on",
                                                       "heal": "healed", "push": "pushed",
                                                       "cleanse": "cleansed"}.get(str(a), str(a)),
    "spell_damage_type": lambda a, s: "if the spell deals %s damage" % damage_kind(a),
    "spell_area": lambda a, s: "if it was an area spell" if a else "if it was not an area spell",
    "summon_school": lambda a, s: "if %s %s summoned by %s magic" % (_tgt(s), _is(s), _school(a)),
    "units_near": lambda a, s: _units_near(a, s),
    "any_of": lambda a, s: " or ".join(condition(c, s) for c in a),
    "none_of": lambda a, s: "except " + " or ".join(_bare(condition(c, s)) for c in a),
    "against": lambda a, s: " and ".join(
        "when " + _bare(condition(c, Scene(Who(s.who.person, s.who.caster, "the target's", s.who.trigger),
                                             s.subject, s.spell))) for c in a),
    "blow_landed": lambda a, s: "if the blow landed" if a else "if the blow missed",
    "blow_killed": lambda a, s: "if the blow killed its target" if a else "if the blow did not kill",
    "source_fell": lambda a, s: "if %s fell" % words.source(s.who.trigger, s.who.person),
    "source_has": lambda a, s: "if %s has %s" % (words.source(s.who.trigger, s.who.person), keyword(a)),
    "target_in_terrain": lambda a, s: "if %s %s in %s" % (_tgt(s), _verb(_tgt(s), "stand", "stands"),
                                                         str(a).replace("_", " ")),
    "offhand_wielding": lambda a, s: "while %s off hand holds %s" % (
        _possessive(_SUBJECT_OF.get(s.who.caster, "you")), _a_kind(a)),
    "examined": lambda a, s: "if %s %s been examined this fight" % (_tgt(s), _verb(_tgt(s), "have", "has"))
    if a else "if %s %s not been examined this fight" % (_tgt(s), _verb(_tgt(s), "have", "has")),
    "target_status_count": lambda a, s: "if %s %s at least %s %s" % (
        _tgt(s), _verb(_tgt(s), "have", "has"), _n(a.get("at_least", 1), s),
        "of " + ", ".join(keyword(x) for x in a["names"]) if a.get("names") else "statuses"),
    "target_has_flag": lambda a, s: "if %s: %s" % (_tgt(s), str(a).replace("_", " ")),
    "target_attacked_recently": lambda a, s: "if %s attacked this round or the last" % _tgt(s)
    if a else "if %s has not attacked this round or the last" % _tgt(s),
    "target_had_recently": lambda a, s: "if %s %s %s now or within the last %s rounds" % (
        _tgt(s), _verb(_tgt(s), "have", "has"), keyword(a), number(vocab_int("EffectVocab", "RECENT_ROUNDS"))),
    "stat_at_most": lambda a, s: "if %s %s at most %s" % (
        _tgt(s), _verb(_tgt(s), "have", "has"),
        ", ".join("%s %s" % (_n(v, s), k.replace("_", " ")) for k, v in a.items())),
    "has_resource": lambda a, s: "if %s %s at least %s" % (
        _tgt(s), _verb(_tgt(s), "have", "has"),
        ", ".join("%s %s" % (_n(v, s), "HP" if k == "hp" else k) for k, v in a.items())),
    "damage_at_least_pct_of_hp": lambda a, s: "if the damage is at least %s%% of %s maximum HP" % (
        _n(a, s), _possessive(_tgt(s)) if _tgt(s) != "the target" else "the target's"),
    "hits_on_target_at_least": lambda a, s: "once %s %s been hit at least %s times this fight" % (
        _tgt(s), _verb(_tgt(s), "have", "has"), _n(a, s)),
    "removed_any": lambda a, s: "if it removed anything" if a else "if it removed nothing",
    "target_summoned_by_caster": lambda a, s: "if %s %s one of %s summons" % (
        _tgt(s), _is(s), _possessive(_SUBJECT_OF.get(s.who.caster, "you"))),
    "target_is_self": lambda a, s: "if the target is %s" % _SUBJECT_OF.get(s.who.caster, "you")
    if a else "if the target is someone else",
}


def _bare(text: str) -> str:
    """A condition without its leading 'if' / 'while' (for 'except ...')."""
    for lead in ("if ", "while "):
        if text.startswith(lead):
            return text[len(lead):]
    return text


def _school(a) -> str:
    return str(a).replace("_magic", "").replace("_", " ").capitalize()


def _units_near(a: dict, s: Scene) -> str:
    side = {"ally": "allies", "any": "units"}.get(a.get("side"), "enemies")
    if a.get("tag"):
        side = "%s %s" % (str(a["tag"]).replace("_", " "), side)
    if a.get("status"):
        side += " with %s" % keyword(a["status"])
    # Counted around the one judged: the holder of a sheet hold ("you" / "it").
    judged = s.subject if s.subject in ("you", "it") else "it"
    where = "anywhere" if is_number(a.get("range")) and float(a["range"]) >= 99 else \
        "within %s tiles of %s" % (_n(a.get("range", 1), s), judged)
    if "at_most" in a:
        return "while at most %s %s stand %s" % (_n(a["at_most"], s), side, where)
    n = a.get("at_least", 1)
    return "while at least %s %s stand %s" % (_n(n, s), side, where)


def _a_kind(a) -> str:
    if isinstance(a, list):
        return " or ".join(_a_kind(x) for x in a)
    word = str(a).replace("_", " ")
    return "%s %s" % (_a(word), word)


def _front(e: dict, scene: Scene) -> str:
    """The `if` strings that read as a front clause ('While you wield a
    sword')."""
    out = [condition(c, scene) for c in (e.get("if") or []) if isinstance(c, str)]
    return ", ".join(out)


def _tail_conditions(e: dict, scene: Scene) -> str:
    out = [condition(c, scene) for c in (e.get("if") or []) if not isinstance(c, str)]
    return (" " + ", ".join(out)) if out else ""


def _scale(e: dict, scene: Scene, path: str) -> str:
    sc = e.get("scale")
    if not isinstance(sc, dict) or not sc.get("per"):
        return ""
    step = amounts.amount(sc.get("amount", 0), scene.who, path + ".scale.amount")
    per = str(sc["per"])
    if per == "spellpower":
        return ", plus %s per point of %s" % (step, term("spell power", "spell_power"))
    if per == "turn_active":
        return ", plus %s for each turn it has lasted" % step
    if per.startswith("status_stack:"):
        return ", plus %s for each stack of %s on the target" % (step, keyword(per[len("status_stack:"):]))
    if per in ("debuff_on_target", "buff_on_target"):
        kind = "negative" if per == "debuff_on_target" else "positive"
        return ", plus %s for each %s status on the target" % (step, kind)
    if per == "ally_in_area":
        return ", plus %s for each ally in the area" % step
    return " " + UNWORDED % ("scale per " + per)


def save_sentence(save: dict, scene: Scene, subject: str) -> str:
    """'Each enemy in the area must make a Finesse save (hard).'"""
    stat = str(save.get("stat", "")).capitalize()
    tier = str(save.get("tier", "medium")).replace("_", " ")
    return "%s must make a %s %s (%s)." % (_cap(subject), stat, term("save", "save"), tier)


ON_SAVE = {"fail": "On a fail", "pass": "On a pass",
           "crit_fail": "On a " + "{critical fail|term:critical_fail}"}
