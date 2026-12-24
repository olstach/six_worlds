"""A container -> its description (spec 5.2, docs/rules-text-style.md).

    describe("status", entry) -> "At the start of its turn, it takes {5|periodic...} fire damage. ..."

One function per kind. Each states what its code path does, defaults
included: a reaction trigger's limit, a zone's 2-12 rounds, a status that
does not stack. Sentences come in the order the game resolves them.
"""
from . import effects, words
from .amounts import UNWORDED, Who, is_number, number
from .effects import Scene, keyword, sentence, term
from .words import IT, YOU
from vocab import vocab_dict, vocab_int, vocab_list


def _cap(text: str) -> str:
    return effects._cap(text)


def _list(effs, scene: Scene, path: str) -> list:
    """One sentence per effect; a run of resistance changes that differ only
    in what they resist reads as one ('+15% resistance to Feared, Charmed
    and Confused')."""
    out = []
    items = [(i, e) for i, e in enumerate(effs or []) if isinstance(e, dict)]
    k = 0
    while k < len(items):
        i, e = items[k]
        run = [e]
        if e.get("op") == "modify" and str(e.get("value", "")).startswith("resist."):
            rest = {x: y for x, y in e.items() if x != "value"}
            while k + len(run) < len(items):
                nxt = items[k + len(run)][1]
                if nxt.get("op") == "modify" and str(nxt.get("value", "")).startswith("resist.") \
                        and {x: y for x, y in nxt.items() if x != "value"} == rest:
                    run.append(nxt)
                else:
                    break
        if len(run) > 1:
            merged = dict(e)
            merged["value"] = "resist." + "|".join(str(r["value"])[len("resist."):] for r in run)
            out.append(sentence(merged, scene, "%s.%d" % (path, i)))
        else:
            out.append(sentence(e, scene, "%s.%d" % (path, i)))
        k += len(run)
    return out


# ── triggers ────────────────────────────────────────────────────────────────

def trigger_sentences(t: dict, person: str, path: str) -> list:
    """A trigger's effects, each opening with its 'When ...' clause."""
    on = str(t.get("on", ""))
    try:
        when = words.trigger(on, person)
    except KeyError:
        when = UNWORDED % ("trigger " + on)
    reach = t.get("reach")
    if reach == 1 and on in ("struck", "attacked_in_melee"):
        when += " in melee"
    elif reach == "weapon":
        when += " within its weapon's reach" if person == IT else " within your weapon's reach"
    elif is_number(reach):
        when += " by a unit within %s tiles" % number(reach)
    scene = Scene(Who.status(on) if person == IT else Who.owner(on), "it" if person == IT else "you")
    conds = [effects.condition(c, scene) for c in (t.get("if") or [])]
    if conds:
        when += ", " + ", ".join(conds)
    limit = _limit(t)
    out = []
    body = [effects.clause(e, scene, "%s.effects.%d" % (path, i)) for i, e in
            enumerate(t.get("effects") or []) if isinstance(e, dict)]
    if not body:
        return []
    chance = t.get("chance")
    lead = when + ", "
    if is_number(chance) and float(chance) < 100:
        lead += "with a %s%% chance, " % number(chance)
    out.append(_cap(lead + "; ".join(body)) + "." + limit)
    if t.get("consume"):
        out.append("Then it ends." if person == IT else "Then the effect ends.")
    return out


def _limit(t: dict) -> str:
    lim = t.get("limit")
    if isinstance(lim, dict):
        n = int(lim.get("count", 1))
        per = "turn" if lim.get("per", "turn") == "turn" else "fight"
        text = " Once per %s." % per if n == 1 else " At most %d times per %s." % (n, per)
        if lim.get("once_per_source"):
            text += " Once for each unit."
        return text
    if t.get("on") in vocab_list("EffectVocab", "REACTION_TRIGGERS"):
        return " At most %d times per turn." % vocab_int("EffectVocab", "DEFAULT_TRIGGER_LIMIT")
    return ""


# ── statuses ────────────────────────────────────────────────────────────────

def flag_sentence(name: str, person: str) -> str:
    if name.startswith("immune:"):
        what = name[len("immune:"):]
        who = "It is" if person == IT else "You are"
        if what in ("negative", "positive"):
            return "%s immune to %s statuses." % (who, what)
        return "%s immune to %s." % (who, keyword(what))
    try:
        return words.flag(name, person)
    except KeyError:
        return UNWORDED % ("flag " + name) + "."


def status(entry: dict, pre: str = "") -> str:
    """A status's text. `pre`: where the status sits in its entry (an item's
    inline `status.`), for the tokens."""
    out = []
    scene = Scene(Who.status(), "it")
    out += [flag_sentence(f, IT) for f in entry.get("flags") or []]
    out += _list(entry.get("while_active"), scene, pre + "while_active")
    per = entry.get("periodic")
    if isinstance(per, dict):
        when = words.trigger(str(per.get("when", "turn_start")), IT)
        for i, e in enumerate(per.get("effects") or []):
            out.append(_cap(when + ", " + effects.clause(e, scene, pre + "periodic.effects.%d" % i)) + ".")
    for i, t in enumerate(entry.get("triggers") or []):
        out += trigger_sentences(t, IT, pre + "triggers.%d" % i)
    out += _status_save(entry)
    out += _spread(entry)
    if isinstance(entry.get("aura"), str):
        out.append(aura_carried(entry["aura"], IT))
    out += _upkeep(entry)
    out += _cured(entry)
    out += _status_duration(entry)
    out += _stacking(entry)
    return " ".join(out)


def _status_save(entry: dict) -> list:
    sv = entry.get("save")
    if not isinstance(sv, dict):
        return []
    when = words.trigger(str(sv.get("when", "turn_start")), IT)
    stat = str(sv.get("stat", "")).capitalize()
    hard = "DC %s" % number(sv["dc"]) if "dc" in sv else str(sv.get("tier", "medium")).replace("_", " ")
    return ["%s, it makes a %s %s (%s); on a pass, the status ends." % (when, stat, term("save", "save"), hard)]


def _spread(entry: dict) -> list:
    sp = entry.get("spread")
    if not isinstance(sp, dict):
        return []
    when = words.trigger(str(sp.get("when", "turn_start")), IT)
    to = {"adjacent": "each unit next to it"}.get(str(sp.get("to", "")), str(sp.get("to", "")))
    chance = sp.get("chance", 100)
    return ["%s, it has a %s%% chance to spread to %s." % (when, number(chance), to)]


def _upkeep(entry: dict) -> list:
    up = entry.get("upkeep")
    if not isinstance(up, dict):
        return []
    costs = ["%s %s" % (number(up[r]), "HP" if r == "hp" else r) for r in ("mana", "stamina", "hp") if r in up]
    return ["%s: %s at the start of each of its turns." % (_cap(term("upkeep", "upkeep")), " and ".join(costs))]


def _cured(entry: dict) -> list:
    out = []
    for c in entry.get("cured_by") or []:
        if isinstance(c, dict) and "damage" in c:
            out.append("%s damage ends it." % _cap(effects._names("damage").get(str(c["damage"]), str(c["damage"]))))
        elif isinstance(c, dict) and "status" in c:
            out.append("%s ends it." % keyword(c["status"]))
        else:
            out.append(UNWORDED % ("cured_by %r" % (c,)) + ".")
    return out


def _status_duration(entry: dict) -> list:
    d = entry.get("duration") or {}
    kind = d.get("kind")
    n = d.get("base", 1)
    if kind == "until_save":
        return ["It lasts until it passes the save."]
    if kind == "permanent":
        return ["It lasts until the end of the fight."] if entry.get("scope") == "combat" \
            else ["It lasts until something removes it."]
    if kind == "until_destroyed":
        return ["It lasts until it is destroyed."]
    if kind in ("attacks", "combats", "casts"):
        return ["It lasts %s." % words.duration(kind, number(n))]
    return []


def _stacking(entry: dict) -> list:
    st = entry.get("stacking")
    if not isinstance(st, dict):
        return []
    mode = st.get("mode")
    out = []
    if mode == "refresh":
        out.append("Does not %s; a new application keeps the longer duration." % term("stack", "stacks"))
    elif mode == "independent":
        out.append("Each application is separate, with its own duration.")
    if "max" in st:
        out.append("At most %s stacks." % number(st["max"]))
    g = st.get("grow")
    if isinstance(g, dict):
        try:
            when = words.trigger(str(g.get("on", "")), IT)
        except KeyError:
            when = UNWORDED % ("trigger " + str(g.get("on")))
        out.append("%s, it gains %s stack%s." % (when, number(g.get("by", 1)), "" if g.get("by", 1) == 1 else "s"))
    return out


# ── auras and zones ─────────────────────────────────────────────────────────

def _aura_def(aura_id: str) -> dict:
    return effects._load("auras.json", "auras").get(aura_id, {})


def aura_carried(aura_id: str, person: str) -> str:
    """A status or perk naming an aura: what the aura does, said here."""
    a = _aura_def(aura_id)
    if not a:
        return UNWORDED % ("aura " + aura_id) + "."
    return aura(a, person, "aura:%s." % aura_id)


def aura(entry: dict, person: str = IT, pre: str = "") -> str:
    radius = number(entry.get("radius", 1))
    me = "it" if person == IT else "you"
    affects = str(entry.get("affects", "allies"))
    who = {"allies": "each ally", "enemies": "each enemy", "all": "each unit"}.get(affects, "each unit")
    where = "%s within %s tiles of %s" % (who, radius, me)
    if entry.get("self_included") and affects in ("allies", "all"):
        where += " (%s included)" % ("itself" if person == IT else "you")
    scene = Scene(Who(person, "its" if person == IT else "your", "its"), where)
    return " ".join(_list(entry.get("while_inside"), scene, pre + "while_inside"))


def zone(entry: dict) -> str:
    """A zone: what holds inside it, then each of its moments. Its own
    lifetime (rounds, 2-12) is said by whatever lays it."""
    affects = str(entry.get("affects", "all"))
    each = {"allies": "each of your allies", "enemies": "each enemy"}.get(affects, "each unit")
    one = {"allies": "one of your allies", "enemies": "an enemy"}.get(affects, "a unit")
    scene = Scene(Who(YOU, "your", "its"), each + " inside it")
    out = _list(entry.get("while_inside"), scene, "while_inside")
    moments = (("on_enter", "When %s enters it" % one),
               ("turn_start_inside", "When %s starts its turn inside it" % one),
               ("turn_end_inside", "When %s ends its turn inside it" % one),
               ("on_death_inside", "When %s dies inside it" % one))
    for key, when in moments:
        sc = Scene(Who(YOU, "your", "its"), "that unit")
        for i, e in enumerate(entry.get(key) or []):
            out.append(_cap("%s, %s" % (when, effects.clause(e, sc, "%s.%d" % (key, i)))) + ".")
    return " ".join(out)


# ── spells and techniques ───────────────────────────────────────────────────

# Who a spell's effects land on, by target type and eligible (style guide 3).
_SPELL_SUBJECT = {
    "single": {"self": "you", "": "the target"},
    "aoe": {"enemy": "each enemy in the area", "ally": "each ally in the area",
            "undead_enemy": "each undead enemy in the area", "": "each unit in the area"},
    "ground": {"": "each unit in the area"},
    "self": {"": "you"},
    "party": {"": "each member of your party"},
    "global": {"enemy": "each enemy", "living_enemy": "each living enemy",
               "dead_ally": "each fallen ally", "others": "each other unit", "": "each unit"},
    "battlefield": {"others": "each other unit", "": "each unit"},
    "corpse": {"": "the body"},
    "multi_target": {"": "each target"},
    "two_allies": {"": "the target and you"},
}


def spell_subject(sp: dict) -> str:
    t = sp.get("target") or {}
    by = _SPELL_SUBJECT.get(str(t.get("type", "single")), {"": "the target"})
    return by.get(str(t.get("eligible", "")), by[""])


def spell(entry: dict, technique: bool = False, pre: str = "") -> str:
    """A spell; with `technique`, an active perk's body (no spell power is
    added to a technique's damage or heals: SpellPipeline is for spells)."""
    from content.sections import _effects_words as port
    out = []
    cost = entry.get("cost") or {}
    if cost and not technique:
        parts = ["%s %s" % (number(v), "HP" if k == "hp" else k) for k, v in cost.items() if is_number(v)]
        if parts:
            out.append("Costs %s." % " and ".join(parts))
    t = entry.get("target") or {}
    if t:
        out.append("Target: %s." % port._target_words(t))
    # `requires`: what the caster must be to cast it (Get Out: a foe adjacent).
    req = [effects.condition(c, Scene(Who.owner(), "you", spell=not technique))
           for c in entry.get("requires") or [] if not technique]
    if req:
        out.append("Only %s." % " and ".join(req))
    area = entry.get("area")
    if isinstance(area, dict) and area:
        aoe = port._aoe_words(area)
        out.append("Area: %s." % (aoe[:1].lower() + aoe[1:]))
    subject = spell_subject(entry)
    scene = Scene(Who.owner(), subject, spell=not technique)
    plain, by_side = [], {}
    for i, e in enumerate(entry.get("effects") or []):
        if not isinstance(e, dict):
            continue
        side = e.get("on_save")
        if side:
            by_side.setdefault(side, []).append(effects.clause(e, scene, pre + "effects.%d" % i))
        else:
            plain.append(sentence(e, scene, pre + "effects.%d" % i))
    out += plain
    sv = entry.get("save")
    if isinstance(sv, dict) and by_side:
        rolls = int(sv.get("rolls", 1))
        line = effects.save_sentence(sv, scene, subject)
        if rolls > 1:
            line = line[:-1] + ", rolled %d times." % rolls
        out.append(line)
        heads = {"fail": "On a fail" if rolls == 1 else "If every roll fails",
                 "pass": "On a pass" if rolls == 1 else "If every roll passes",
                 "mixed": "If some rolls fail",
                 "crit_fail": "On a " + term("critical fail", "critical_fail")}
        for side in ("fail", "crit_fail", "mixed", "pass"):
            if side in by_side:
                out.append("%s, %s." % (heads[side], "; ".join(by_side[side])))
    elif by_side:
        out.append(UNWORDED % "on_save without a save" + ".")
    out += _propagation_sentences(entry)
    return " ".join(out)


def _propagation_sentences(entry: dict) -> list:
    """What a spell's delivery does after its first target (spec 10.9):
    "It chains to 2 more enemies within 3 tiles, 15% weaker each jump." A
    number left out is EffectVocab.PROPAGATION_DEFAULTS, as in the game."""
    from . import amounts
    prop = (entry.get("delivery") or {}).get("propagation") or {}
    defaults = vocab_dict("EffectVocab", "PROPAGATION_DEFAULTS")
    out = []
    for kind, spec in prop.items():
        spec = dict(defaults.get(kind, {}), **(spec if isinstance(spec, dict) else {}))
        def n(key):
            return amounts.words(spec.get(key, 0), Who.owner())
        def pct(key):
            return number(float(spec.get(key, 0)) * 100)
        if kind == "chain":
            line = "It chains to %s more enemies within %s tiles of the last" % (n("count"), n("range"))
            if float(spec.get("falloff", 0) or 0) > 0:
                line += ", %s%% weaker each jump" % pct("falloff")
        elif kind == "pierce":
            line = "It passes through %s enemies to the next in line" % n("count")
        elif kind == "bounce":
            line = "It bounces to %s more targets within %s tiles" % (n("count"), n("range"))
        elif kind == "split":
            line = "It splits into %s more, each at %s%% power" % (n("count"), pct("power"))
        elif kind == "cleave":
            line = "It also strikes %s enemies beside the target, at %s%% power" % (n("count"), pct("power"))
        elif kind == "cascade":
            line = "When it %s its target, it is cast again on an enemy within %s tiles" % (
                "kills" if spec.get("on") == "kill" else "hits", n("range"))
            if float(spec.get("max", 0) or 0) > 0:
                line += ", %s times at most" % n("max")
        elif kind == "linger":
            line = "It leaves %s behind for %s rounds" % (str(spec.get("zone", "a zone")).replace("_", " "), n("turns"))
        elif kind == "return":
            line = "It returns to you, striking again on the way"
        else:
            line = UNWORDED % ("propagation " + kind)
        out.append(line + ".")
    return out


# ── what a character has: perks, traits, upgrades, items ───────────────────

_UNLOCK_WORDS = {
    "manual_deployment": "You place your party yourself before a fight.",
    "camp:scout_ahead": "In camp, you can scout ahead.",
    "camp:guided_practice": "In camp, you can lead guided practice.",
    "camp:reinforce": "In camp, you can reinforce gear.",
    "camp:inspiring_sermon": "In camp, you can give an inspiring sermon.",
    "camp:brew_coatings": "In camp, you can brew weapon coatings.",
    "camp:surgery_all": "In camp, you can operate on the whole party.",
    "camp:safe_campsite": "In camp, you can choose a safe campsite.",
    "shop:investment": "You can invest in shops.",
    "examine:resistances": "Examining an enemy also shows its resistances.",
    "rest:well_rested": "A full rest leaves your party well rested.",
}


def _unlock(u: str) -> str:
    if u in _UNLOCK_WORDS:
        return _UNLOCK_WORDS[u]
    if u.startswith("movement:"):
        return "On the map, you can %s." % u[len("movement:"):].replace("_", " ")
    return UNWORDED % ("unlock " + u) + "."


def _owner_parts(entry: dict, path: str = "") -> list:
    """What a perk, trait, upgrade or item gives its owner (the 'you' text)."""
    pre = path + "." if path else ""
    scene = Scene(Who.owner(), "you")
    out = []
    out += [flag_sentence(f, YOU) for f in entry.get("flags") or []]
    out += _list(entry.get("effects"), scene, pre + "effects")
    combat = _list(entry.get("while_active"), scene, pre + "while_active") + \
        _list(entry.get("while_equipped"), scene, pre + "while_equipped")
    out += combat
    per = entry.get("periodic")
    if isinstance(per, dict):
        when = words.trigger(str(per.get("when", "turn_start")), YOU)
        for i, e in enumerate(per.get("effects") or []):
            out.append(_cap(when + ", " + effects.clause(e, scene, pre + "periodic.effects.%d" % i)) + ".")
    for i, t in enumerate(entry.get("triggers") or []):
        out += trigger_sentences(t, YOU, pre + "triggers.%d" % i)
    if isinstance(entry.get("aura"), str):
        out.append(aura_carried(entry["aura"], YOU))
    for st in entry.get("grants_statuses") or []:
        out.append("While you wear it, you have %s." % keyword(st))
    out += [_unlock(str(u)) for u in entry.get("unlocks") or []]
    return out


def technique(t: dict, owner_id: str, path: str = "technique") -> list:
    """An active perk or an item's technique: how it is used, then what it does."""
    out = []
    head = {"free": "A free action.", "ends_turn": "Ends your turn."}.get(str(t.get("action", "standard")), "")
    if head:
        out.append(head)
    cost = t.get("cost") or {}
    parts = ["%s %s" % (number(v), "HP" if k == "hp" else k) for k, v in cost.items() if is_number(v)]
    if parts:
        out.append("Costs %s." % " and ".join(parts))
    uses = t.get("uses")
    if isinstance(uses, dict) and len(uses) == 1 and next(iter(uses.values())) is True:
        uses = next(iter(uses))
    if uses == "once_per_combat":
        out.append("Once per fight.")
    elif uses == "once_per_turn":
        out.append("Once per turn.")
    elif isinstance(uses, dict) and "cooldown" in uses:
        out.append("Then not again for %s turns." % number(uses["cooldown"]))
    elif uses:
        out.append(UNWORDED % ("uses %r" % (uses,)) + ".")
    if t.get("requires_weapon"):
        out.append("Needs a weapon in hand.")
    body = spell(t, technique=True, pre=path + ".")
    out.append(body)
    for key, st in (t.get("statuses") or {}).items():
        name = "technique:%s.%s" % (owner_id, key)
        out.append("%s: %s" % (keyword(name), status(st, "%s.statuses.%s." % (path, key))))
    return out


def perk(entry: dict, pid: str = "") -> str:
    out = []
    if isinstance(entry.get("technique"), dict):
        out += technique(entry["technique"], pid)
    out += _owner_parts(entry)
    if isinstance(entry.get("status"), str):
        out.append("Chanting it puts %s on you." % keyword(entry["status"]))
    return " ".join(x for x in out if x)


def trait(entry: dict, tid: str = "") -> str:
    return " ".join(_owner_parts(entry))


def upgrade(entry: dict, uid: str = "") -> str:
    return " ".join(_owner_parts(entry))


_ITEM_STATS = {"damage": "damage", "accuracy": "accuracy", "armor": "armor", "dodge": "dodge",
               "spellpower": "spellpower", "crit_chance": "critical hit chance",
               "armor_pierce": "armor pierce", "range": "range", "initiative": "initiative",
               "movement": "movement", "max_mana": "maximum mana", "max_hp": "maximum HP",
               "max_stamina": "maximum stamina", "magic_resistance_pct": "% magic resistance",
               "ammo": "ammunition", "parry_effectiveness": "parry effectiveness",
               "weight_limit": "carrying capacity", "strength": "Strength",
               "constitution": "Constitution", "finesse": "Finesse", "focus": "Focus",
               "awareness": "Awareness", "charm": "Charm", "luck": "Luck"}


def item(entry: dict, iid: str = "") -> str:
    out = []
    stats = entry.get("stats") or {}
    for k, v in stats.items():
        if not is_number(v):
            continue
        if k in _ITEM_STATS:
            word = _ITEM_STATS[k]
            sep = "" if word.startswith("%") else " "
            sign = "+" if v >= 0 else "\u2212"
            out.append("%s%s%s%s." % (sign, number(abs(v)), sep, word))
        else:
            out.append(UNWORDED % ("item stat " + k) + ".")
    targeting = entry.get("targeting")
    if targeting and entry.get("effects"):
        aim = {"self": "you", "ally": "the target", "enemy": "the target"}.get(str(targeting), "the target")
        scene = Scene(Who.owner(), aim)
        out.append("Use: " + " ".join(_list(entry.get("effects"), scene, "effects")))
        rest = dict(entry)
        rest.pop("effects")
    else:
        rest = entry
    out += _owner_parts(rest)
    if isinstance(entry.get("status"), dict):
        out.append(status(entry["status"], "status."))
    if isinstance(entry.get("technique"), dict):
        out += technique(entry["technique"], iid)
    return " ".join(x for x in out if x)


KINDS = {"status": status, "aura": aura, "zone": zone, "spell": spell, "perk": perk,
         "trait": trait, "upgrade": upgrade, "item": item}


def describe(kind: str, entry: dict, eid: str = "") -> str:
    fn = KINDS.get(kind)
    if fn is None:
        return UNWORDED % ("kind " + kind)
    if kind in ("perk", "trait", "upgrade", "item"):
        return fn(entry, eid)
    return fn(entry)
