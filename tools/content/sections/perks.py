"""Perks: skill -> "Level N" -> perk, then a final "Cross-skill" group split by
category. Name, description and flavor are writing; the requirements and the
mantra flag are context. base_bonuses is plain numbers, so it is skipped."""
import json

from ..model import Entry, Field, Group
from ._common import clean
from ._effects_words import AURA_NAMES, _effect, _lc, condition_words, spell_parts
from .statuses import describe_flags, describe_triggers

TITLE = "Perks"
FILE = "resources/data/perks.json"
SKILLS_FILE = "resources/data/skills.json"


def _attrs(d) -> str:
    if isinstance(d, dict):
        return ", ".join(f"{k} {v}" for k, v in d.items())
    return str(d)


def perk_parts(p: dict) -> list:
    """What a perk's data does, one lower-case phrase each, in the order the
    tooltip words them (TooltipText.perk_lines): sheet modifies, fight holds,
    triggers, flags, aura. tools/fixtures/perk_wording.json is the GDScript
    side of exactly this list, and a test compares them."""
    eff = p.get("effects") or []
    if any(isinstance(e, dict) and "type" in e for e in eff):
        eff = []   # the old typed list, until P1 Task 3 migrates it
    parts = [_effect(e) for e in eff]
    parts += [_effect(e) for e in p.get("while_active") or []]
    parts += describe_triggers(p.get("triggers"))
    parts += describe_flags(p.get("flags"))
    parts = [_lc(x) for x in parts if x]
    auras = p.get("aura") or []
    for aura_id in ([auras] if isinstance(auras, str) else auras):
        parts.append("aura: " + AURA_NAMES.get(aura_id, str(aura_id).replace("_", " ")))
    t = p.get("technique") or {}
    if t:
        parts += spell_parts(technique_as_spell(t))
        parts.append(technique_use_words(t))
    return parts


def technique_as_spell(t: dict) -> dict:
    """TooltipText.technique_as_spell: target (reach 1 unless it says), area,
    save, effects, delivery."""
    spell = {k: t[k] for k in ("target", "area", "save", "effects", "delivery") if k in t}
    target = dict(spell.get("target") or {"type": "single", "eligible": "self"})
    # A reach only where it is aimed: not at the user, the party or an area
    # round the user.
    if "range" not in target and target.get("type", "single") in ("single", "ground") \
            and target.get("eligible") != "self":
        target["range"] = 1
    spell["target"] = target
    # No spellpower reaches a technique: its damage reads as plain damage. Its
    # own statuses ("technique:<id>.<key>") read as what they do.
    spell["effects"] = _words_ready(spell.get("effects", []), t.get("statuses") or {})
    return spell


def _words_ready(effects_in, own):
    """TooltipText._technique_words_ready."""
    effects = []
    for e in effects_in:
        copy = json.loads(json.dumps(e))
        if copy.get("op") == "damage":
            copy["plain"] = True
        if copy.get("op") == "choose":
            for option in copy.get("of") or []:
                option["effects"] = _words_ready(option.get("effects") or [], own)
        named = str(copy.get("status", ""))
        if copy.get("op") == "status" and named.startswith("technique:"):
            key = named.split(".")[-1]
            if key in own:
                copy["status"] = inline_status_label(own[key])
                if (own[key].get("duration") or {}).get("kind") == "casts":
                    copy["duration"] = "next_spell"
        effects.append(copy)
    return effects


def inline_status_label(d: dict) -> str:
    """TooltipText.inline_status_label: an inline status as what it does."""
    parts = [_effect(e) for e in d.get("while_active") or []]
    parts += describe_flags(d.get("flags"))
    parts = [_lc(x) for x in parts if x]
    return ", ".join(parts) if parts else "its own status"


def technique_use_words(t: dict) -> str:
    """TooltipText.technique_use_words."""
    bits = []
    cost = t.get("cost") or {}
    paid = ["%d %s" % (int(cost[k]), "HP" if k == "hp" else k)
            for k in ("stamina", "mana", "hp") if int(cost.get(k, 0)) > 0]
    bits.append("costs " + " and ".join(paid) if paid else "costs nothing")
    uses = t.get("uses") or {}
    if uses.get("once_per_combat"):
        bits.append("once a fight")
    elif uses.get("once_per_turn"):
        bits.append("once a turn")
    elif int(uses.get("cooldown", 0)) > 0:
        c = int(uses["cooldown"])
        bits.append("cooldown %d turn%s" % (c, "" if c == 1 else "s"))
    if t.get("action") == "free":
        bits.append("a free action")
    elif t.get("action") == "ends_turn":
        bits.append("ends the turn")
    if t.get("requires_weapon"):
        bits.append("needs its weapon in hand")
    for cond in t.get("requires") or []:
        bits.append("only " + condition_words(cond))
    return ", ".join(bits)


def _context(p: dict, cross: bool) -> str:
    parts = []
    if cross:
        req = p.get("requirements")
        if isinstance(req, dict) and req:
            parts.append("needs " + _attrs(req))
        if p.get("special_requirement"):
            parts.append(f"also: {p['special_requirement']}")
    if p.get("requires_perks"):
        parts.append("after " + ", ".join(map(str, p["requires_perks"])))
    if p.get("required_attributes"):
        parts.append("needs " + _attrs(p["required_attributes"]))
    if p.get("is_mantra"):
        parts.append("mantra")
    parts += perk_parts(p)
    return clean(" · ".join(parts))


def _entry(pid: str, p: dict, section: str, cross: bool) -> Entry:
    return Entry(
        key=f"perks:{section}:{pid}", title=p.get("name", pid), ident=pid,
        title_path=(FILE, section, pid, "name"), context=_context(p, cross),
        fields=[Field("desc", p.get("description", ""), "text",
                      (FILE, section, pid, "description")),
                Field("flavour", p.get("flavor", ""), "text",
                      (FILE, section, pid, "flavor"))])


def build(ds) -> Group:
    data = ds.get(FILE)
    skill_names = {k: v.get("name", k)
                   for k, v in ds.get(SKILLS_FILE).get("skills", {}).items()
                   if isinstance(v, dict)}
    # skill id -> level -> [(id, perk)]. Some perks carry no skill at all
    # (they are gated on attributes instead); they go in a "No skill" group.
    by_skill: dict = {}
    for pid, p in data.get("skill_perks", {}).items():
        if pid.startswith("_") or not isinstance(p, dict):
            continue
        by_skill.setdefault(p.get("skill", "") or "none", {}).setdefault(
            p.get("required_level", 0), []).append((pid, p))
    top = Group(TITLE, 1)
    for sid, levels in by_skill.items():
        g = Group(skill_names.get(sid, "No skill" if sid == "none" else sid), 2, sid)
        for lvl in sorted(levels):
            lg = Group(f"Level {lvl}", 3, str(lvl))
            lg.entries = [_entry(pid, p, "skill_perks", False) for pid, p in levels[lvl]]
            g.groups.append(lg)
        top.groups.append(g)
    by_cat: dict = {}
    for pid, p in data.get("cross_perks", {}).items():
        if pid.startswith("_") or not isinstance(p, dict):
            continue
        by_cat.setdefault(p.get("category", "other"), []).append((pid, p))
    cross = Group("Cross-skill", 2, "cross")
    for cat, items in by_cat.items():
        cg = Group(cat.replace("_", " ").capitalize(), 3, cat)
        cg.entries = [_entry(pid, p, "cross_perks", True) for pid, p in items]
        cross.groups.append(cg)
    top.groups.append(cross)
    return top
