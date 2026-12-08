#!/usr/bin/env python3
"""Cross-reference validator for Six Worlds JSON data.

Checks that every id referenced by one data file actually exists in another:
events -> encounters / shops / items / spells / traits / skills / wounds / companions,
map configs -> events / encounters, shops -> items / spells, companions -> everything,
and code -> perk ids / status names.

Run from anywhere:  python3 tools/validate_data.py
Exit code 1 if any dangling reference is found, so it can gate a commit.
"""
import json
import glob
import os
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
        return json.load(fh)


# ── databases ────────────────────────────────────────────────────────────────
items = {k for k in load("resources/data/items.json")["items"] if not k.startswith("_")}
spells = {k for k in load("resources/data/spells.json")["spells"] if not k.startswith("_")}
statuses = {s["name"] for s in load("resources/data/statuses.json")["statuses"]}
shops = {k: v for k, v in load("resources/data/shops.json")["shops"].items() if not k.startswith("_")}
traits = {k for k in load("resources/data/traits.json") if not k.startswith("_")}
skills = {k for k in load("resources/data/skills.json")["skills"] if not k.startswith("_")}
races_data = load("resources/data/races.json")
races = {k for k in races_data["races"] if not k.startswith("_")}
backgrounds = {k for k in races_data["backgrounds"] if not k.startswith("_")}

try:
    ammo_raw = load("resources/data/ammo.json")
    ammo = {k for k in (ammo_raw.get("ammo_types") or ammo_raw) if not k.startswith("_")}
except Exception:
    ammo = set()

_comps = load("resources/data/companions.json")["companions"]
companions = {c["id"]: c for c in (_comps.values() if isinstance(_comps, dict) else _comps)}

archetypes, encounters = {}, {}
for path in glob.glob(os.path.join(ROOT, "resources/data/enemies/*_archetypes.json")):
    for k, v in json.load(open(path, encoding="utf-8"))["archetypes"].items():
        if not k.startswith("_"):
            archetypes[k] = (v, os.path.basename(path))
for path in glob.glob(os.path.join(ROOT, "resources/data/enemies/*_encounters.json")):
    for k, v in json.load(open(path, encoding="utf-8"))["encounters"].items():
        if not k.startswith("_"):
            encounters[k] = (v, os.path.basename(path))

# Fight difficulty tiers: the `difficulty` table in encounter_budgets.json is
# the only vocabulary EnemySystem understands. Anything else in data falls back
# to "normal" at runtime with a warning — so here it is an error instead.
budgets_data = load("resources/data/enemies/encounter_budgets.json")
FIGHT_DIFFICULTIES = {k for k in budgets_data.get("difficulty", {}) if not k.startswith("_")}
# The one ladder (scripts/combat/difficulty.gd WORDS): fights, rolls and saves.
_diff_src = open(os.path.join(ROOT, "scripts/combat/difficulty.gd"), encoding="utf-8").read()
_words_block = re.search(r"const WORDS: Array\[String\] = \[(.*?)\]", _diff_src, re.S)
LADDER_WORDS = re.findall(r'"(\w+)"', _words_block.group(1)) if _words_block else []
if not LADDER_WORDS:
    raise SystemExit("validate_data: could not read Difficulty.WORDS from difficulty.gd")

events = {}
for path in glob.glob(os.path.join(ROOT, "resources/data/events/*_events.json")):
    for k, v in json.load(open(path, encoding="utf-8"))["events"].items():
        if not k.startswith("_"):
            events[k] = (v, os.path.basename(path))

# Reward tokens resolved at runtime rather than looked up in items.json
RUNTIME_TOKENS = {
    "spell_random", "spell_random_white", "spell_random_black",
    "item_random", "item_random_scaled",
}
ATTRIBUTES = {"strength", "constitution", "finesse", "focus", "awareness", "charm", "luck"}
ELEMENTS = {"space", "air", "fire", "water", "earth"}
KARMA_REALMS = {"hell", "hungry_ghost", "animal", "human", "asura", "god"}

_event_src = open(os.path.join(ROOT, "scripts/autoload/event_manager.gd"), encoding="utf-8").read()




# Event triggers the overworld actually rolls for. An event with any other
# trigger is unreachable — nothing queries for it.
EVENT_TRIGGERS = {"camp", "trait", "relationship"}

# Relationship bands, read from the system rather than restated here.
_rel_src = open(os.path.join(ROOT, "scripts/autoload/relationship_system.gd"), encoding="utf-8").read()
RELATIONSHIP_BANDS = set(re.findall(r'"id":\s*"(\w+)"', _rel_src))

_wound_src = open(os.path.join(ROOT, "scripts/autoload/wound_system.gd"), encoding="utf-8").read()
_m = re.search(r"const WOUND_TYPES: Dictionary = \{(.*?)\n\}", _wound_src, re.S)
WOUND_TYPES = set(re.findall(r'^\t"([a-z_]+)":', _m.group(1), re.M)) if _m else set()

errors = []


def err(category, message):
    errors.append((category, message))


def item_ok(iid):
    if not isinstance(iid, str):
        return True
    return iid in items or iid in ammo or iid in RUNTIME_TOKENS


# ── events ───────────────────────────────────────────────────────────────────
OUTCOME_KEYS = {
    "type", "text", "effects", "cost", "enemy_group", "difficulty",
    "shop_id", "companion_id", "companion_pool", "free",
    "follow_up_event", "on_victory", "defeat_boss", "roll_result", "enabled_by",
}


def check_effects(effects, where):
    """effect_check.check_effects, imported when first needed (the module
    is imported further down, after the data it reads is loaded)."""
    from effect_check import check_effects as _ce
    return _ce(effects, where)


def check_outcome(outcome, ctx, depth=0):
    if not isinstance(outcome, dict) or depth > 5:
        return

    # Same rule as reward keys, one level up: an outcome key nothing reads is a
    # promise the event cannot keep. Three hell outcomes carried a `damage`
    # block this way and dealt none.
    for key in outcome:
        if key not in OUTCOME_KEYS:
            err("event->outcome_key",
                f"{ctx}: outcome key '{key}' is not read by event_manager "
                f"(what it does belongs in effects; fights use enemy_group)")

    otype = outcome.get("type", "text")

    if otype == "combat" and outcome.get("enemy_group", "") not in encounters:
        err("event->enemy_group", f"{ctx}: enemy_group '{outcome.get('enemy_group', '')}' unknown")
    if "difficulty" in outcome and outcome["difficulty"] not in FIGHT_DIFFICULTIES:
        err("event->difficulty",
            f"{ctx}: fight difficulty {outcome['difficulty']!r} is not one of "
            f"{sorted(FIGHT_DIFFICULTIES)} (encounter_budgets.json 'difficulty')")
    if otype == "shop" and outcome.get("shop_id", "") not in shops:
        err("event->shop", f"{ctx}: shop_id '{outcome.get('shop_id', '')}' unknown")
    if otype == "recruit_companion":
        cid = outcome.get("companion_id", "")
        if cid and cid != "random" and cid not in companions:
            err("event->companion", f"{ctx}: companion_id '{cid}' unknown")
        for pooled in outcome.get("companion_pool", []):
            if pooled not in companions:
                err("event->companion", f"{ctx}: pool companion '{pooled}' unknown")

    follow_up = outcome.get("follow_up_event", "")
    if follow_up and follow_up not in events:
        err("event->follow_up", f"{ctx}: follow_up_event '{follow_up}' unknown")

    on_victory = outcome.get("on_victory")
    if isinstance(on_victory, dict) and on_victory:
        check_outcome(on_victory, ctx + " on_victory", depth + 1)

    # Stage 5: what an outcome does is an effect list (rewards, karma, flags,
    # quests ... are `grant`s); validated as effects, then the ids its grants
    # name are checked against the data they point at.
    for msg in check_effects(outcome.get("effects", []), ctx):
        err("event->effects", msg)
    check_grant_ids(outcome.get("effects", []), ctx)


def check_grant_ids(effects, ctx):
    """The ids a list's grants name (items, wounds, skills, traits, quests)."""
    for e in effects if isinstance(effects, list) else []:
        if not isinstance(e, dict) or e.get("op") != "grant":
            continue
        what, gid = e.get("what"), e.get("id")
        if what == "item" and not item_ok(gid):
            err("event->item", f"{ctx}: grant item '{gid}' unknown")
        if what == "item":
            for pick in e.get("one_of", []) or []:
                if not item_ok(pick):
                    err("event->item", f"{ctx}: grant item one_of '{pick}' unknown")
        elif what == "wound" and gid not in WOUND_TYPES:
            err("event->wound", f"{ctx}: wound id '{gid}' unknown")
        elif what == "skill" and gid not in skills:
            err("event->skill", f"{ctx}: skill '{gid}' unknown")
        elif what == "trait" and gid not in traits:
            err("event->trait", f"{ctx}: trait '{gid}' unknown")
        elif what == "quest" and isinstance(e.get("quest"), dict):
            for qmsg in check_effects(e["quest"].get("effects", []), ctx + " quest"):
                err("event->effects", qmsg)


# Roll words are the ladder's (EventManager.DC_TIER_MODIFIERS = Difficulty.ROLL_DC).
ROLL_DIFFICULTIES = set(LADDER_WORDS)


def check_requirements(reqs, ctx):
    if not isinstance(reqs, dict):
        return
    roll = reqs.get("roll")
    if isinstance(roll, dict):
        # event_manager reads roll_req.difficulty directly; any other spelling
        # (dc_tier, dc, tier) crashes or silently misreads the check.
        if "difficulty" not in roll:
            err("event->roll_shape",
                f"{ctx}: roll requirement has no 'difficulty' key (found {sorted(roll)})")
        # A word must be a ladder word (Difficulty.WORDS); an unknown word
        # silently falls back to "medium". An integer is an absolute DC.
        _dw = roll.get("difficulty")
        if isinstance(_dw, str) and _dw not in ROLL_DIFFICULTIES:
            err("event->roll_difficulty",
                f"{ctx}: roll difficulty {_dw!r} is not one of "
                f"{sorted(ROLL_DIFFICULTIES)} (Difficulty.WORDS)")
        if "attribute" not in roll and "skill" not in roll:
            err("event->roll_shape",
                f"{ctx}: roll requirement names neither 'attribute' nor 'skill'")
        if roll.get("attribute") and roll["attribute"] not in ATTRIBUTES:
            err("event->roll_attr", f"{ctx}: roll attribute '{roll['attribute']}' unknown")
        if roll.get("skill") and roll["skill"] not in skills:
            err("event->roll_skill", f"{ctx}: roll skill '{roll['skill']}' unknown")
    for trait_key in ("trait", "not_trait"):
        tid = reqs.get(trait_key, "")
        if tid and tid not in traits:
            err("event->req_trait", f"{ctx}: {trait_key} '{tid}' unknown")
    for skill in reqs.get("skills", {}):
        if skill not in skills:
            err("event->req_skill", f"{ctx}: requirement skill '{skill}' unknown")
    for attr in reqs.get("attributes", {}):
        if attr not in ATTRIBUTES:
            err("event->req_attr", f"{ctx}: requirement attribute '{attr}' invalid")
    for key in ("trait", "not_trait"):
        tid = reqs.get(key, "")
        if tid and tid not in traits:
            err("event->req_trait", f"{ctx}: {key} '{tid}' unknown")
    roll = reqs.get("roll", {})
    if roll:
        attr, skill = roll.get("attribute", ""), roll.get("skill", "")
        if attr and attr not in ATTRIBUTES:
            err("event->roll", f"{ctx}: roll attribute '{attr}' invalid")
        if skill and skill not in skills:
            err("event->roll", f"{ctx}: roll skill '{skill}' unknown")
        if not attr and not skill:
            err("event->roll", f"{ctx}: roll has neither attribute nor skill")


CHOICE_KEYS = {
    "id", "text", "type", "requirements", "outcome", "outcome_success",
    "outcome_failure", "cost", "prerequisite", "once", "hidden_until",
    "flavor", "note", "comment",
}

for eid, (event, src) in events.items():
    # Trigger-gated events must name something that exists, or they can never fire.
    trigger = event.get("trigger", "")
    if trigger and trigger not in EVENT_TRIGGERS:
        err("event->trigger", f"{src}:{eid}: unknown trigger '{trigger}'")
    if trigger == "trait":
        req = event.get("requires_trait", "")
        if not req:
            err("event->trigger", f"{src}:{eid}: trait event has no 'requires_trait'")
        elif req not in traits:
            err("event->trigger", f"{src}:{eid}: requires_trait '{req}' unknown")
    if trigger == "relationship":
        band = event.get("requires_band", "")
        if not band:
            err("event->trigger", f"{src}:{eid}: relationship event has no 'requires_band'")
        elif band not in RELATIONSHIP_BANDS:
            err("event->trigger",
                f"{src}:{eid}: requires_band '{band}' is not a band "
                f"(known: {', '.join(sorted(RELATIONSHIP_BANDS))})")

    for choice in event.get("choices", []):
        ctx = f"{src}:{eid}:{choice.get('id', choice.get('text', '?')[:20])}"
        # A choice key nothing reads is silently dropped — a roll branch written
        # as "success" instead of "outcome_success" simply never resolves.
        for key in choice:
            if key not in CHOICE_KEYS:
                err("event->choice_key",
                    f"{ctx}: choice key '{key}' is not read by event_manager "
                    f"(roll branches are 'outcome_success'/'outcome_failure')")
        check_requirements(choice.get("requirements", {}), ctx)
        for key in ("outcome", "outcome_success", "outcome_failure"):
            if key in choice:
                check_outcome(choice[key], f"{ctx}:{key}")

# ── perks -> traits ──────────────────────────────────────────────────────────
_perks_raw = load("resources/data/perks.json")
for _group in ("skill_perks", "cross_perks"):
    for _pid, _perk in _perks_raw.get(_group, {}).items():
        for _tid in _perk.get("grants_traits", []):
            if _tid not in traits:
                err("perk->trait", f"perks.json:{_pid}: grants_traits '{_tid}' unknown")

# ── shops ────────────────────────────────────────────────────────────────────
for sid, shop in shops.items():
    for iid in shop.get("items", {}):
        if not item_ok(iid):
            err("shop->item", f"shops.json:{sid}: item '{iid}' unknown")
    for entry in shop.get("spells", []):
        spid = entry if isinstance(entry, str) else entry.get("id", "")
        if spid and spid not in spells:
            err("shop->spell", f"shops.json:{sid}: spell '{spid}' unknown")
    for entry in shop.get("training", {}).get("skills", []):
        skill = entry if isinstance(entry, str) else entry.get("id", entry.get("skill", ""))
        if skill and skill not in skills:
            err("shop->training", f"shops.json:{sid}: training skill '{skill}' unknown")
    for cid in shop.get("available_companions", []):
        if cid not in companions:
            err("shop->companion", f"shops.json:{sid}: companion '{cid}' unknown")

# ── encounters -> archetypes ─────────────────────────────────────────────────
for eid, (enc, src) in encounters.items():
    entries = list(enc.get("enemies", []))
    for group in enc.get("groups", []):
        entries.extend(group.get("enemies", []))
    for entry in entries:
        aid = entry if isinstance(entry, str) else entry.get("archetype", "")
        if aid and aid not in archetypes:
            err("encounter->archetype", f"{src}:{eid}: archetype '{aid}' unknown")

# ── archetypes -> spells ─────────────────────────────────────────────────────
for aid, (arch, src) in archetypes.items():
    for key in ("spells", "guaranteed_spells"):
        for entry in arch.get(key, []):
            spid = entry if isinstance(entry, str) else entry.get("id", "")
            if spid and spid not in spells:
                err("archetype->spell", f"{src}:{aid}: {key} '{spid}' unknown")
    for iid in arch.get("guaranteed_drops", []):
        if not item_ok(iid):
            err("archetype->item", f"{src}:{aid}: guaranteed_drop '{iid}' unknown")
    # A grenadier/alchemist/tinkerer archetype: what it buys first, and how
    # much of its kit it sets aside for that (EnemySystem._generate_skill_consumables).
    for iid in arch.get("consumables", []):
        if not item_ok(iid):
            err("archetype->item", f"{src}:{aid}: consumable '{iid}' unknown")
    if "consumable_share" in arch:
        share = arch["consumable_share"]
        if not isinstance(share, (int, float)) or not 0 <= share <= 1:
            err("archetype->value", f"{src}:{aid}: consumable_share {share!r} is not 0.0-1.0")

# ── enemy AI templates ───────────────────────────────────────────────────────
# ai_templates.json: "default" is the schema. Every other template and every
# archetype's "ai" override may only use keys "default" has (catches typos
# that would otherwise silently do nothing), and the values must make sense.
_ai_path = "resources/data/enemies/ai_templates.json"
ai_templates = {k: v for k, v in json.load(open(os.path.join(ROOT, _ai_path), encoding="utf-8"))
                .get("templates", {}).items() if not k.startswith("_")}
AI_ACTIONS = {"heal_self", "heal_ally", "restore_mana", "heal_spell", "active_skill",
              "buff_spell", "spell", "bomb", "oil"}
AI_FRACTIONS = {"use_chance", "heal_self_below", "heal_ally_below", "mana_self_below",
                "heal_below"}
AI_COUNTS = {"max_per_turn", "bomb_min_targets", "keep_distance"}
AI_ENUMS = {"bomb_prefer": {"most_targets", "casters", "wounded"},
            "oil_when": {"in_range", "always", "never"},
            "buff_who": {"front", "self"},
            "prefer": {"nearest", "weakest", "wounded", "casters"},
            "style": {"advance", "hang_back"}}


def check_ai_block(block, schema, where):
    """Keys must exist in `schema` (the default template); values must be sane."""
    for key, value in block.items():
        if key.startswith("_"):
            continue
        if key not in schema:
            err("ai->key", f"{where}: '{key}' is not a knob ai_templates.json default has")
            continue
        if isinstance(schema[key], dict):
            if not isinstance(value, dict):
                err("ai->value", f"{where}: '{key}' must be a section ({{...}})")
            else:
                check_ai_block(value, schema[key], f"{where}.{key}")
        elif key == "priority":
            if not isinstance(value, list) or any(a not in AI_ACTIONS for a in value):
                err("ai->value", f"{where}: priority {value!r} — actions are {sorted(AI_ACTIONS)}")
            elif len(set(value)) != len(value):
                err("ai->value", f"{where}: priority lists an action twice")
        elif key in AI_FRACTIONS:
            if isinstance(value, bool) or not isinstance(value, (int, float)) or not 0 <= value <= 1:
                err("ai->value", f"{where}: {key} {value!r} is not 0.0-1.0")
        elif key in AI_COUNTS:
            if isinstance(value, bool) or not isinstance(value, int) or value < 1:
                err("ai->value", f"{where}: {key} {value!r} is not a whole number >= 1")
        elif key in AI_ENUMS:
            if value not in AI_ENUMS[key]:
                err("ai->value", f"{where}: {key} {value!r} — one of {sorted(AI_ENUMS[key])}")
        elif type(value) is not type(schema[key]):
            err("ai->value", f"{where}: {key} {value!r} should be {type(schema[key]).__name__}")


if "default" not in ai_templates:
    err("ai->template", f"{_ai_path}: no 'default' template")
else:
    _ai_schema = ai_templates["default"]
    for tid, tmpl in ai_templates.items():
        check_ai_block(tmpl, _ai_schema, f"ai_templates.json:{tid}")
    for aid, (arch, src) in archetypes.items():
        tid = arch.get("ai_template", "default")
        if tid not in ai_templates:
            err("archetype->ai_template", f"{src}:{aid}: ai_template '{tid}' unknown")
        if "ai" in arch:
            if not isinstance(arch["ai"], dict):
                err("ai->value", f"{src}:{aid}: 'ai' must be a section ({{...}})")
            else:
                check_ai_block(arch["ai"], _ai_schema, f"{src}:{aid}.ai")

# ── companions ───────────────────────────────────────────────────────────────
for cid, comp in companions.items():
    if comp.get("birth") and comp["birth"] not in races:
        err("companion->birth", f"companions.json:{cid}: birth '{comp['birth']}' unknown")
    if comp.get("background") and comp["background"] not in backgrounds:
        err("companion->background", f"companions.json:{cid}: background '{comp['background']}' unknown")
    for iid in list(comp.get("starting_equipment", {}).values()) + comp.get("fixed_items", []):
        if not item_ok(iid):
            err("companion->item", f"companions.json:{cid}: item '{iid}' unknown")
    known = comp.get("fixed_starter", {}).get("known_spells", [])
    for spid in comp.get("fixed_spells", []) + known:
        if spid not in spells:
            err("companion->spell", f"companions.json:{cid}: spell '{spid}' unknown")
    for tid in comp.get("traits", []) + comp.get("quirks", []):
        if tid not in traits:
            err("companion->trait", f"companions.json:{cid}: trait '{tid}' unknown")
    build = list(comp.get("build_weights", {})) + list(comp.get("fixed_starter", {}).get("skills", {}))
    for skill in build:
        if skill not in skills:
            err("companion->skill", f"companions.json:{cid}: skill '{skill}' unknown")

# ── quests: every step flag must be settable by some event ───────────────────
# A quest whose flag nothing sets can be accepted from the board and then sits
# in the journal forever, which is how all three hell quests originally shipped.
flag_setters = {}
for eid, (event, src) in events.items():
    for choice in event.get("choices", []):
        for key in ("outcome", "outcome_success", "outcome_failure"):
            outcome = choice.get(key)
            if not isinstance(outcome, dict):
                continue
            # Stage 5: a flag is set by a `grant flag` effect.
            lists = [outcome.get("effects", [])]
            victory = outcome.get("on_victory")
            if isinstance(victory, dict):
                lists.append(victory.get("effects", []))
            for fx in lists:
                for e in fx:
                    if isinstance(e, dict) and e.get("op") == "grant" and e.get("what") == "flag":
                        flag_setters.setdefault(e.get("name"), []).append(f"{eid}:{choice.get('id', '?')}")

quests = load("resources/data/quests.json")["quests"]
for qid, quest in quests.items():
    if qid.startswith("_"):
        continue
    for step in quest.get("steps", []):
        flag = step.get("done_when", {}).get("flag", "")
        if flag and flag not in flag_setters:
            err("quest->flag", f"quests.json:{qid}: step flag '{flag}' is never set by any event")

# Choices hidden behind a prerequisite flag nothing sets can never be shown
for eid, (event, src) in events.items():
    for choice in event.get("choices", []):
        prereq = choice.get("prerequisite", {})
        flag = prereq.get("flag", "")
        if flag and flag not in flag_setters:
            err("event->prerequisite",
                f"{src}:{eid}:{choice.get('id', '?')}: prerequisite flag '{flag}' is never set")


# ── races and backgrounds ────────────────────────────────────────────────────
for group in ("races", "backgrounds"):
    for key, entry in races_data[group].items():
        if key.startswith("_") or not isinstance(entry, dict):
            continue
        for skill in entry.get("starting_skills", {}):
            if skill not in skills:
                err(f"{group[:-1]}->skill", f"races.json:{key}: starting skill '{skill}' unknown")
        for tid in entry.get("starting_traits", []):
            if tid not in traits:
                err(f"{group[:-1]}->trait", f"races.json:{key}: starting trait '{tid}' unknown")
        equip = entry.get("starting_equipment", {})
        for field in ("base_weapon", "weapon_upgrade", "secondary_weapon"):
            iid = equip.get(field, "")
            if iid and not item_ok(iid):
                err(f"{group[:-1]}->item", f"races.json:{key}: {field} '{iid}' unknown")
        for iid in equip.get("items", []):
            if not item_ok(iid):
                err(f"{group[:-1]}->item", f"races.json:{key}: starting item '{iid}' unknown")
        for birth in entry.get("available_races", []):
            if birth not in races:
                err("background->birth", f"races.json:{key}: available_race '{birth}' unknown")


# ── map configs ──────────────────────────────────────────────────────────────
# NOTE: object_pools[zone] is a DICT keyed by "events"/"pickups"/"spell_schools",
# not a list. Treating it as a list silently skips every reference.
for path in sorted(glob.glob(os.path.join(ROOT, "resources/data/map_configs/*.json"))):
    cfg = json.load(open(path, encoding="utf-8"))
    base = os.path.basename(path)
    for zone, pools in cfg.get("object_pools", {}).items():
        if not isinstance(pools, dict):
            err("map->schema", f"{base}:{zone}: object_pools entry should be a dict")
            continue
        for obj in pools.get("events", []):
            if not isinstance(obj, dict):
                continue
            eid = obj.get("event_id", "")
            if eid and eid not in events:
                err("map->event", f"{base}:{zone}: event_id '{eid}' unknown")
        for obj in pools.get("pickups", []):
            if not isinstance(obj, dict):
                continue
            for reward in obj.get("rewards", []):
                if not isinstance(reward, dict):
                    continue
                value = reward.get("value")
                if reward.get("type") == "item" and isinstance(value, str) and not item_ok(value):
                    err("map->item", f"{base}:{zone}: pickup item '{value}' unknown")
                if reward.get("type") in ("item_random",) and isinstance(value, list):
                    for iid in value:
                        if not item_ok(iid):
                            err("map->item", f"{base}:{zone}: pickup item '{iid}' unknown")
    for landmark in cfg.get("fixed_landmarks", []):
        eid = landmark.get("event_id") or (landmark.get("data") or {}).get("event_id", "")
        if eid and eid not in events:
            err("map->event", f"{base}:landmark: event_id '{eid}' unknown")
    for zone, mobs in cfg.get("mob_pools", {}).items():
        for mob in (mobs if isinstance(mobs, list) else []):
            if not isinstance(mob, dict):
                continue
            group = mob.get("enemy_group", "")
            if group and group not in encounters:
                err("map->enemy_group", f"{base}:{zone}: enemy_group '{group}' unknown")
            if "difficulty" in mob and mob["difficulty"] not in FIGHT_DIFFICULTIES:
                err("map->difficulty",
                    f"{base}:{zone}: mob '{mob.get('name', group)}' difficulty "
                    f"{mob['difficulty']!r} is not one of {sorted(FIGHT_DIFFICULTIES)}")

# ── fight difficulty table ───────────────────────────────────────────────────
# Exactly the ladder's six words (Difficulty.WORDS), each a positive
# xp_multiplier, "medium" the identity (a fight without a word gets it), and
# the tiers and aliases gone (normalization loose ends, Task 2).
_diff_table = budgets_data.get("difficulty", {})
if FIGHT_DIFFICULTIES != set(LADDER_WORDS):
    err("budgets->difficulty", f"the difficulty table is {sorted(FIGHT_DIFFICULTIES)}, "
        f"not the ladder {LADDER_WORDS}")
if _diff_table.get("medium") != {"xp_multiplier": 1.0}:
    err("budgets->difficulty", f"'medium' must be exactly {{'xp_multiplier': 1.0}}, found {_diff_table.get('medium')!r}")
for _dk in sorted(FIGHT_DIFFICULTIES):
    _dv = _diff_table[_dk]
    if not isinstance(_dv, dict):
        err("budgets->difficulty", f"'{_dk}' should be a dict of knobs")
        continue
    for _knob in _dv:
        if _knob != "xp_multiplier" and not _knob.startswith("_"):
            err("budgets->difficulty", f"'{_dk}': knob '{_knob}' is not read by EnemySystem")
    _mult = _dv.get("xp_multiplier")
    if not isinstance(_mult, (int, float)) or _mult <= 0:
        err("budgets->difficulty", f"'{_dk}': xp_multiplier must be a positive number, found {_mult!r}")
for _gone in ("tier_multipliers", "difficulty_aliases"):
    if _gone in budgets_data:
        err("budgets->difficulty", f"'{_gone}' is read by nothing since the ladder")
for _ef in glob.glob(os.path.join(ROOT, "resources/data/enemies/*_encounters.json")) \
        + glob.glob(os.path.join(ROOT, "resources/data/enemies/*_archetypes.json")):
    _ed = json.load(open(_ef, encoding="utf-8"))
    for _eid, _ev in _ed.get("encounters", _ed.get("archetypes", _ed)).items():
        if isinstance(_ev, dict) and ("tier" in _ev or any("tier" in g for g in _ev.get("groups", []) if isinstance(g, dict))):
            err("budgets->difficulty", f"{os.path.basename(_ef)} '{_eid}': 'tier' is read by nothing "
                "since the ladder (a slot's `share` weighs it)")

# ── code -> data ─────────────────────────────────────────────────────────────
perks_data = load("resources/data/perks.json")
perk_ids = set(perks_data.get("skill_perks", {})) | set(perks_data.get("cross_perks", {}))
for gd_path in glob.glob(os.path.join(ROOT, "scripts/**/*.gd"), recursive=True):
    src = open(gd_path, encoding="utf-8").read()
    rel = os.path.relpath(gd_path, ROOT)
    for match in re.finditer(r'(?:has_perk|_unit_has_perk|party_has_perk)\([^,)]*,?\s*"([a-z_0-9]+)"', src):
        if match.group(1) not in perk_ids:
            err("code->perk", f"{rel}: perk '{match.group(1)}' not in perks.json")
    for match in re.finditer(r'_apply_status_effect\([^,]+,\s*"([A-Za-z_]+)"', src):
        if match.group(1) not in statuses:
            err("code->status", f"{rel}: status '{match.group(1)}' not in statuses.json")

# ── data -> code ─────────────────────────────────────────────────────────────
# The checks above ask "does the id this code names exist in the data?". This
# section asks the reverse, which is where every silent failure in this project
# has actually lived: "does anything read the value this data declares?"
#
# A stat key, status behaviour string or shape name that no code reads is not a
# missing feature — it is a feature that looks present in the data, reviews as
# present, and does nothing. mental_resistance_pct, healing_pct, damage_pct,
# damage_reduction_pct and save_bonus were all in that state simultaneously.
#
# Values already known to be unread live in tools/vocabulary_baseline.json with
# a reason attached, so this check fails only on NEW drift. Shrink the baseline
# by wiring a consumer; never by adding a line without a reason.

_gd_source = "\n".join(
    open(p, encoding="utf-8").read()
    for p in glob.glob(os.path.join(ROOT, "scripts/**/*.gd"), recursive=True)
)
_baseline = load("tools/vocabulary_baseline.json")


def _read_by_code(value):
    """True when the literal appears anywhere in scripts/.

    Deliberately crude. It cannot see a name assembled at runtime, so a false
    "unread" is possible — that is what the baseline is for. What it does catch
    reliably is the common case: data declares a key and no source file ever
    mentions it.
    """
    if f'"{value}"' in _gd_source:
        return True
    return False


def check_vocabulary(label, values, patterns=None):
    """patterns: %s-format strings, any one of which counts as a real read.

    base_bonuses needs them. Its keys share a namespace with derived stat names,
    so a bare literal search finds "mental_resistance_pct" in combat_stats.gd
    and calls the skill table read — while update_derived_stats never looks at
    it. Naming the access forms asks the real question.

    There are three legitimate ways to read one: the per-level dict directly
    (`bonus.get`/`bonus.has`/`bonus[...]`), or, for a `party_` key, through
    PartyBonuses, which resolves the best member across the party rather than
    reading one character's table.
    """
    accepted = set(_baseline.get(label, {}).get("values", []))
    for value in sorted(values | accepted):
        if patterns:
            found = any((p % value) in _gd_source for p in patterns)
        else:
            found = _read_by_code(value)
        if value in accepted:
            # The baseline may only shrink. An entry that has gained a reader,
            # or whose value no longer appears in the data at all, is a stale
            # line — and a stale line would silently excuse the value if its
            # reader were later removed again. Fail so it gets deleted.
            if found:
                err("data->code", f"{label} '{value}' is listed in "
                    "vocabulary_baseline.json but code now reads it — "
                    "remove it from the baseline")
            elif value not in values:
                err("data->code", f"{label} '{value}' is listed in "
                    "vocabulary_baseline.json but no data declares it any "
                    "more — remove it from the baseline")
            continue
        if not found:
            err("data->code", f"{label} '{value}' is declared in data but no code reads it")


# Stat keys paid out by the per-level skill tables.
_stat_keys = set()
for _skill, _tbl in perks_data.get("base_bonuses", {}).items():
    if _skill.startswith("_"):
        continue  # "_comment" section dividers are strings, not tables
    _stat_specs = _tbl.get("stats", {})
    if not isinstance(_stat_specs, dict):
        err("perks", f"base_bonuses.{_skill}.stats must be a {{stat: spec}} object")
        continue
    if "per_level" in _tbl:
        err("perks", f"base_bonuses.{_skill} still has a per_level table — "
            "run tools/migrate_skill_curves.py")
    for _stat, _spec in _stat_specs.items():
        _stat_keys.add(_stat)
        _where = f"base_bonuses.{_skill}.{_stat}"
        _num = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool)
        if not isinstance(_spec, dict):
            err("perks", f"{_where} must be an object")
            continue
        if _spec.get("curve") not in ("climb", "steady"):
            err("perks", f"{_where}.curve must be 'climb' or 'steady'")
        if not _num(_spec.get("at_10")):
            err("perks", f"{_where}.at_10 must be a number")
        if _spec.get("curve") == "climb" and not _num(_spec.get("at_5")):
            err("perks", f"{_where}.at_5 must be a number for a climb curve")
        if "integer" in _spec and not isinstance(_spec["integer"], bool):
            err("perks", f"{_where}.integer must be true or false")
        for _opt in ("base", "limit"):
            if _opt in _spec and not _num(_spec[_opt]):
                err("perks", f"{_where}.{_opt} must be a number")
# `bonus` is the per-level dict inside update_derived_stats; PartyBonuses is
# the path for `party_` keys, which are resolved across the party instead.
check_vocabulary("base_bonuses stat", _stat_keys, [
    'bonus.get("%s"',
    'bonus.has("%s"',
    'bonus["%s"]',
    'PartyBonuses.best("%s"',
    'for_character(member, "%s"',
])

# Behaviour on status definitions: `flags` (yes/no rules). Everything else a
# status does is effects (while_active, periodic, triggers), which
# check_status() below validates against EffectVocab; the old `effects` word
# list is gone (stage 2b Task 6).
_status_flags = set()
_status_names = set()
for _s in load("resources/data/statuses.json")["statuses"]:
    _status_flags.update(str(f) for f in _s.get("flags", [])
                         if not str(f).startswith("immune:"))
    if _s.get("name"):
        _status_names.add(str(_s["name"]))
# A perk's flags (its perk:<id> fight status, perk normalization P1) too.
_pf = load("resources/data/perks.json")
for _sec in ("skill_perks", "cross_perks"):
    for _pk in _pf.get(_sec, {}).values():
        if isinstance(_pk, dict):
            _status_flags.update(str(f) for f in _pk.get("flags", []) if not str(f).startswith("immune:"))
            # A technique's own statuses (perks P2).
            for _ts in ((_pk.get("technique") or {}).get("statuses") or {}).values():
                _status_flags.update(str(f) for f in _ts.get("flags", []) if not str(f).startswith("immune:"))
# A talisman perk's worn flags (talisman_tables.json perks -> worn) too.
for _pk in load("resources/data/talisman_tables.json").get("perks", []):
    _status_flags.update(str(f) for f in (_pk.get("worn") or {}).get("flags", [])
                         if not str(f).startswith("immune:"))
# An item's inline status and its worn flags carry flags too (stage 4).
for _it in load("resources/data/items.json")["items"].values():
    if isinstance(_it, dict):
        _status_flags.update(str(f) for f in (_it.get("status") or {}).get("flags", [])
                             if not str(f).startswith("immune:"))
        _status_flags.update(str(f) for f in _it.get("flags", []) if not str(f).startswith("immune:"))

# A flag is read where the code asks StatusRules for it: has_flag(unit, "x"),
# has_any_flag(unit, ["x", "y"]), def_has_flag(def, "x"), entry_with_flag(...).
# The flag's literal must appear on such a call. effect_vocab.gd (the list
# itself) and tooltip_text.gd (labels) do not count: a flag only a tooltip
# mentions is a promise nothing keeps. FLAGS and the data must also agree.
_flag_call = re.compile(
    r"\b(?:has_flag|has_any_flag|def_has_flag|def_has_any_flag|worn_has_flag|"
    r"entry_with_flag|entries_with_flag)\(([^\n]*)")
_flag_readers = set()
for _p in glob.glob(os.path.join(ROOT, "scripts/**/*.gd"), recursive=True):
    if os.path.basename(_p) in ("effect_vocab.gd", "tooltip_text.gd"):
        continue
    for _m in _flag_call.finditer(open(_p, encoding="utf-8").read()):
        _flag_readers.update(re.findall(r'"([^"]+)"', _m.group(1)))
# A `target_has_flag` condition in the data asks for the flag at runtime
# (EffectResolver reads it through StatusRules.has_flag): The Laughter Turns
# finds the demoralized that way (perks P2).
def _conditions_flags(node):
    if isinstance(node, dict):
        if "target_has_flag" in node:
            yield str(node["target_has_flag"])
        for _v in node.values():
            yield from _conditions_flags(_v)
    elif isinstance(node, list):
        for _v in node:
            yield from _conditions_flags(_v)
for _datafile in ("perks.json", "statuses.json", "items.json", "spells.json"):
    _flag_readers.update(_conditions_flags(load("resources/data/" + _datafile)))
_vocab_flags = set(re.findall(r'"([a-z_0-9]+)"', re.search(
    r"const FLAGS\b[^=]*=\s*\[(.*?)\]", open(os.path.join(
        ROOT, "scripts/effects/effect_vocab.gd"), encoding="utf-8").read(), re.S).group(1)))
for _f in sorted(_vocab_flags):
    if _f not in _flag_readers:
        err("data->code", f"status flag '{_f}' is in EffectVocab.FLAGS but no code "
            f"asks has_flag(..., \"{_f}\")")
    if _f not in _status_flags:
        err("data->code", f"status flag '{_f}' is in EffectVocab.FLAGS but no status carries it")
for _f in sorted(_status_flags - _vocab_flags):
    err("data->code", f"status flag '{_f}' is used in statuses.json but is not in EffectVocab.FLAGS")

# ── Perk special requirements ────────────────────────────────────────────────
#
# PerkSystem._check_special_requirement understands exactly two shapes and
# returns false for anything else, so a misspelt or unsupported requirement
# makes the perk silently impossible to take. Mirror its parser here.
_SPECIAL_CATEGORIES = {"weapon_skills", "weapon_skill", "different_weapon_skills",
                       "elemental_magics", "elemental_magic",
                       "magic_school", "magic_schools"}
_ELEMENTS = {"space", "air", "fire", "water", "earth"}
for _group in ("skill_perks", "cross_perks"):
    for _pid, _perk in perks_data.get(_group, {}).items():
        if _pid.startswith("_") or not isinstance(_perk, dict):
            continue
        _req = _perk.get("special_requirement")
        if not _req:
            continue
        _m_aff = re.fullmatch(r"([a-z]+)_affinity_(\d+)", _req)
        _m_any = re.fullmatch(r"any_(?:\d+_)?([a-z_]+)_at_(\d+)", _req)
        if _m_aff and _m_aff.group(1) in _ELEMENTS:
            continue
        if _m_any and _m_any.group(1) in _SPECIAL_CATEGORIES:
            continue
        err("data->code", f"perk '{_pid}' has special_requirement '{_req}', "
            "which PerkSystem._check_special_requirement does not understand — "
            "the perk could never be taken")


# ── Spells ──────────────────────────────────────────────────────────────────
#
# Since stage 3a Task 4 a spell is `cost`, `target`, `area`, `save` and
# `effects` (spec 4.3). check_spell() below, the mirror of
# EffectVocab.validate_spell, checks every one of them: an unreadable damage
# amount, an unknown save stat, a status that does not exist, an old block
# (`damage`, `save_type`, `statuses_removed` ...) nothing reads any more. The
# checks that used to sit here, one per old block, went with the blocks.
_spells_all = load("resources/data/spells.json")["spells"]
_spells = {k: v for k, v in _spells_all.items()
           if not k.startswith("_") and isinstance(v, dict)}

_ss_src = open(os.path.join(ROOT, "scripts/combat/save_system.gd"), encoding="utf-8").read()
_m = re.search(r"const ATTRIBUTES[^=]*=\s*\[(.*?)\]", _ss_src, re.S)
_save_attrs = set(re.findall(r'"([^"]+)"', _m.group(1))) if _m else set()


def _gd_list(src, name):
    m = re.search(r"const %s[^=]*=\s*\[(.*?)\]" % name, src, re.S)
    return set(re.findall(r'"([^"]+)"', m.group(1))) if m else set()


# ── Effect vocabulary ────────────────────────────────────────────────────────
#
# The shared effect language (scripts/effects/effect_vocab.gd). The Python
# validator lives in tools/effect_check.py, which reads every list from that
# GDScript file; importing it here makes check_effect / check_effects available
# to the data checks of later stages. Nothing calls them on a data file yet.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from effect_check import check_effect, check_effects, check_status  # noqa: E402,F401

# Status shape (stage 2b): every status, which must have a polarity. The keys
# stage 2b removed (effects, damage_per_turn, retaliation, reaction,
# save_type, the *_on_expire keys ...) fail here as unknown fields.
for _st in load("resources/data/statuses.json")["statuses"]:
    if "polarity" not in _st:
        err("status-shape", f"status '{_st.get('name', '?')}' has no polarity")
    for _m in check_status(_st, f"status '{_st.get('name', '?')}'"):
        err("status-shape", _m)


# Spell shape (stage 3a): check_spell() mirrors EffectVocab.validate_spell and
# runs on every spell. Since Task 4 every spell is in the migrated shape, so an
# old block left anywhere fails here.
from effect_check import check_spell  # noqa: E402
for _sid, _sp in load("resources/data/spells.json")["spells"].items():
    if isinstance(_sp, dict):
        for _m in check_spell(_sp, f"spell '{_sid}'"):
            err("spell-shape", _m)

# Stage 4: ammo's `triggers` (what a loaded arrow does on a hit), checked as a
# status's are; `special_effect` is retired.
for _aid, _am in load("resources/data/ammo.json")["ammo"].items():
    if not isinstance(_am, dict):
        continue
    if "special_effect" in _am:
        err("item-shape", f"ammo '{_aid}': 'special_effect' is retired (use triggers)")
    if "triggers" in _am:
        for _m in check_status({"name": "ammo", "triggers": _am["triggers"]}, f"ammo '{_aid}'"):
            err("item-shape", _m)

# Stage 4: traits are effects (sheet modifies, pressure. allowed).
from effect_check import check_trait  # noqa: E402
for _tid, _t in load("resources/data/traits.json").items():
    if not _tid.startswith("_") and isinstance(_t, dict):
        for _m in check_trait(_t, f"trait '{_tid}'"):
            err("trait-shape", _m)

# Stage 4: upgrades are effects (sheet), while_active / triggers (fight), unlocks.
from effect_check import check_upgrade  # noqa: E402
for _uid, _up in load("resources/data/upgrades.json")["upgrades"].items():
    if isinstance(_up, dict):
        for _m in check_upgrade(_up, f"upgrade '{_uid}'"):
            err("upgrade-shape", _m)

# Perks P1: a perk is an effect container (EffectVocab.validate_perk).
from effect_check import check_perk  # noqa: E402
_perks_file = load("resources/data/perks.json")
for _section in ("skill_perks", "cross_perks"):
    for _pid, _p in _perks_file.get(_section, {}).items():
        if not _pid.startswith("_") and isinstance(_p, dict):
            for _m in check_perk(_p, f"perk '{_pid}'"):
                err("perk-shape", _m)

# Perks P1: no perk is checked by id in a script. What a perk does is its data
# (effects, while_active, triggers, flags, aura, unlocks); a perk id quoted in
# code means a hard-coded branch has crept back. The allow-list is words that
# are ALSO something else in scripts, not perk checks: camp activity ids
# (forage, scout_ahead, guided_practice, reinforce, inspiring_sermon), a blow
# propagation kind (cleave), an enemy role (skirmisher), an item quality
# (masterwork). Ownership questions (requirements, the perk screen) go through
# PerkSystem with ids from data, never literals.
PERK_ID_SAME_WORDS = {"forage", "scout_ahead", "guided_practice", "reinforce", "inspiring_sermon",
                      "cleave", "skirmisher", "masterwork"}
_perk_ids_all = set(_perks_file.get("skill_perks", {})) | set(_perks_file.get("cross_perks", {}))
for _gd in glob.glob(os.path.join(ROOT, "scripts/**/*.gd"), recursive=True):
    with open(_gd, encoding="utf-8") as _fh:
        for _no, _line in enumerate(_fh, 1):
            for _word in re.findall(r'"([a-z_]+)"', _line.split("#", 1)[0]):
                if _word in _perk_ids_all and _word not in PERK_ID_SAME_WORDS:
                    err("perk-in-code", f"{os.path.relpath(_gd, ROOT)}:{_no} names perk '{_word}' "
                        "— a perk's behaviour belongs in its data (perk normalization P1)")

# Stage 4: every item in the item vocabulary (EffectVocab.validate_item).
from effect_check import check_item  # noqa: E402
for _iid, _it in load("resources/data/items.json")["items"].items():
    if isinstance(_it, dict):
        for _m in check_item(_it, f"item '{_iid}'"):
            err("item-shape", _m)

# A spell's on_kill is an object: {"gold": {...}} and/or {"raise": template}.
_summon_templates_3b = json.load(open(os.path.join(ROOT, "resources/data/summon_templates.json"),
                                      encoding="utf-8"))["templates"]
for _sid, _sp in _spells.items():
    _ok = _sp.get("on_kill")
    if _ok is not None and not isinstance(_ok, dict):
        err("data->code", f"spell '{_sid}' has a non-object `on_kill`")
    elif _ok is not None:
        for _k in _ok:
            if _k not in ("gold", "raise"):
                err("data->code", f"spell '{_sid}' on_kill has '{_k}', which _grant_kill_reward does not pay")
        if "raise" in _ok and str(_ok["raise"]) not in _summon_templates_3b:
            err("data->code", f"spell '{_sid}' on_kill raises '{_ok['raise']}', not in summon_templates.json")


# ── Translocation ───────────────────────────────────────────────────────────
_mm_src3 = open(os.path.join(ROOT, "scripts/autoload/map_manager.gd"), encoding="utf-8").read()
# Stage 5: a spell's map side is its `world_effects` (travel, reveal,
# affect_mob, grant); the vocabulary checks them, and these check what only
# the data and MapManager can say.
_mm_src2 = open(os.path.join(ROOT, "scripts/autoload/map_manager.gd"), encoding="utf-8").read()
_m = re.search(r"const MOB_EFFECTS[^=]*=\s*\[(.*?)\]", _mm_src2, re.S)
_mob_effects = set(re.findall(r'"(\w+)"', _m.group(1))) if _m else set()
_m = re.search(r"const REVEAL_GROUPS[^=]*=\s*\{(.*?)\n\}", _mm_src2, re.S)
_groups = set(re.findall(r'"(\w+)":\s*\[', _m.group(1))) if _m else set()
if not _mob_effects or not _groups:
    err("data->code", "could not read MapManager.MOB_EFFECTS / REVEAL_GROUPS — map ops unchecked")
for _sid, _sp in _spells.items():
    for _i, _we in enumerate(_sp.get("world_effects", []) or []):
        if not isinstance(_we, dict):
            continue
        _op = _we.get("op")
        if _op in ("travel", "reveal", "affect_mob") and "out_of_combat" not in _sp.get("tags", []):
            err("data->code", f"spell '{_sid}' has a map op ({_op}) but is not tagged "
                "out_of_combat, so it can never reach the map")
        if _op == "travel" and _we.get("how") == "tile" \
                and (_sp.get("target", {}).get("map") or {}).get("aim") != "tile":
            err("data->code", f"spell '{_sid}' travels to a tile but its target has no "
                "map aim 'tile', so nothing would ever aim it")
        if _op == "affect_mob" and _mob_effects and _we.get("what") not in _mob_effects:
            err("data->code", f"spell '{_sid}' uses mob effect '{_we.get('what')}', "
                "which is not in MapManager.MOB_EFFECTS — nothing would happen")
        if _op == "reveal":
            if _we.get("what") not in (_groups | {"terrain", "mobs", "all"}):
                err("data->code", f"spell '{_sid}' reveals '{_we.get('what')}', which "
                    "MapManager.reveal() does not recognise")
            if not _we.get("radius") and not _we.get("nearest"):
                err("data->code", f"spell '{_sid}' has a reveal with neither a radius "
                    "nor a `nearest` count, so it reaches nowhere")


# ── One status per effect ───────────────────────────────────────────────────
# Olaf, 2026-12-09: two statuses that do the same (tools/list_duplicate_statuses.py)
# are one status under one name.
from list_duplicate_statuses import mechanics as _status_acts
_by_acts = {}
for _st in load("resources/data/statuses.json")["statuses"]:
    _m = _status_acts(_st)
    if _m:
        _by_acts.setdefault(_m, []).append(_st.get("name"))
for _names in _by_acts.values():
    if len(_names) > 1:
        err("status-duplicate", f"statuses {', '.join(_names)} do the same thing; keep one "
            "(tools/list_duplicate_statuses.py)")


# ── P3: every perk works or waits on a named system ────────────────────────
# A perk with no mechanics is in tools/fixtures/p3_triage.json: `build` while
# its task is open, or `system` with a line in TODO §14 (perk normalization
# P3, docs/superpowers/plans/2026-12-09-perk-normalization-p3.md).
PERK_MECHANICS = {"effects", "while_active", "triggers", "flags", "aura", "unlocks",
                  "technique", "status"}
_triage_path = os.path.join(ROOT, "tools/fixtures/p3_triage.json")
_triage = json.load(open(_triage_path, encoding="utf-8")) if os.path.exists(_triage_path) else {}
_open_tasks = set(_triage.get("open_tasks", []))
_triaged = _triage.get("perks", {})
_todo = open(os.path.join(ROOT, "TODO.md"), encoding="utf-8").read()
_m14 = re.search(r"^## 14\..*?(?=^## )", _todo, re.S | re.M)
_todo14 = _m14.group(0) if _m14 else ""
_perk_file = load("resources/data/perks.json")
for _sec in ("skill_perks", "cross_perks"):
    for _pid, _perk in _perk_file.get(_sec, {}).items():
        if _pid.startswith("_") or not isinstance(_perk, dict):
            continue
        _built = bool(set(_perk) & PERK_MECHANICS)
        _t = _triaged.get(_pid)
        if _built:
            if _t and _t.get("class") == "system":
                err("perk-p3", f"perk '{_pid}' works but p3_triage lists it as waiting on '{_t.get('system')}'")
            continue
        if not _t:
            err("perk-p3", f"perk '{_pid}' has no mechanics and is not in p3_triage.json")
        elif _t.get("class") == "build" and _t.get("task") not in _open_tasks:
            err("perk-p3", f"perk '{_pid}' was to be built in P3 task {_t.get('task')}, which is closed")
        elif _t.get("class") == "system" and f"`{_t.get('system')}`" not in _todo14:
            err("perk-p3", f"perk '{_pid}' waits on system '{_t.get('system')}', which TODO §14 does not list")


# ── Camp activities ─────────────────────────────────────────────────────────
# resources/data/camp_activities.json (normalization loose ends, Task 6): each
# row is the camp menu's entry plus an effect list run off the battlefield.
CAMP_ROW_KEYS = {"id", "name", "description", "effect_desc", "message", "min_tier", "costs",
                 "cost_cut", "requires", "effects", "skill_req", "skill_req_any",
                 "skill_req_any_weapon", "unlock_req", "stub", "notes", "category"}
_camp = load("resources/data/camp_activities.json")
_camp_ids = set()
for _i, _row in enumerate(_camp.get("activities", [])):
    _cid = _row.get("id", f"#{_i}")
    _where = f"camp activity '{_cid}'"
    if _cid in _camp_ids:
        err("camp", f"{_where} is listed twice")
    _camp_ids.add(_cid)
    for _k in _row:
        if _k not in CAMP_ROW_KEYS:
            err("camp", f"{_where} has '{_k}', which CampSystem does not read")
    for _k in ("name", "effects"):
        if _k not in _row:
            err("camp", f"{_where} has no '{_k}'")
    for _kind in (_row.get("costs") or {}):
        if _kind not in ("food", "herbs", "reagents", "scrap"):
            err("camp", f"{_where} costs '{_kind}', not a supply")
    for _sk in list((_row.get("skill_req") or {}).keys()) + [
            k for d in (_row.get("skill_req_any") or []) for k in d]:
        if _sk not in skills:
            err("camp", f"{_where} asks for skill '{_sk}', which skills.json lacks")
    if "cost_cut" in _row:
        from effect_check import _validate_borrow as _vb
        _cc = []
        _vb(_row["cost_cut"], "cost_cut", _where, _cc)
        for _m in _cc:
            err("camp", _m)
    if "requires" in _row:
        from effect_check import _validate_conditions as _vc
        _rq = []
        _vc(_row["requires"], _where + " requires", _rq)
        for _m in _rq:
            err("camp", _m)
    for _m in check_effects(_row.get("effects", []), _where):
        err("camp", _m)

    def _grants_in(lst):
        for _e in lst if isinstance(lst, list) else []:
            if isinstance(_e, dict):
                yield _e
                for _b in _e.get("of", []) or []:
                    if isinstance(_b, dict):
                        yield from _grants_in(_b.get("effects", []))
    # A stub waits on something that is not there yet (its notes say what).
    if not _row.get("stub", False):
        check_grant_ids(list(_grants_in(_row.get("effects", []))), _where)


# ── The terrain vocabulary ──────────────────────────────────────────────────
#
# One list, shared by the overworld map and the battle grid. `id` is the
# contract with MapManager.Terrain and with every saved map, so it is the ids
# rather than the names that must stay put.
_terrain_data = load("resources/data/terrain.json")["terrain"]
_terrain_rows = {k: v for k, v in _terrain_data.items() if not k.startswith("_")}
_ground_src = open(os.path.join(ROOT, "scripts/combat/ground.gd"), encoding="utf-8").read()
_tile_types = _gd_list(_ground_src, "TILE_TYPES")
_hazards = _gd_list(_ground_src, "HAZARDS")
_obstacle_kinds = _gd_list(_ground_src, "OBSTACLES")

_seen_ids = {}
for _key, _row in _terrain_rows.items():
    _tid = _row.get("id")
    if not isinstance(_tid, int):
        err("data->code", f"terrain '{_key}' has no integer id")
        continue
    if _tid in _seen_ids:
        err("data->code", f"terrain '{_key}' and '{_seen_ids[_tid]}' share id {_tid} — "
            "saved maps store the id, so a collision silently rewrites ground")
    _seen_ids[_tid] = _key

    _battle = _row.get("battle")
    if not isinstance(_battle, dict):
        err("data->code", f"terrain '{_key}' has no `battle` block, so a block of "
            "it would generate featureless ground")
        continue
    if _battle.get("tile", "floor") not in _tile_types:
        err("data->code", f"terrain '{_key}' defaults its tiles to "
            f"'{_battle.get('tile')}', which is not a CombatGrid tile type")
    for _obs in _battle.get("obstacles", {}):
        if _obs not in _obstacle_kinds:
            err("data->code", f"terrain '{_key}' scatters '{_obs}', which is not "
                "a CombatGrid obstacle type")
    _haz = _battle.get("hazard")
    if isinstance(_haz, dict) and _haz.get("effect", "none") not in _hazards:
        err("data->code", f"terrain '{_key}' carries hazard "
            f"'{_haz.get('effect')}', which is not a CombatGrid terrain effect")

_expected = set(range(len(_terrain_rows)))
if set(_seen_ids) != _expected:
    err("data->code", "terrain ids are not contiguous from 0: got %s"
        % sorted(_seen_ids))


# ── Divination reveals ──────────────────────────────────────────────────────
# ── Movement abilities ──────────────────────────────────────────────────────
#
# An ability name terrain never asks about grants nothing. TERRAIN_ABILITIES
# names the three that open impassable ground, and sure footing is spelled
# `sure_footed` or `surefoot_<terrain>`.
# Terrain names and the abilities that open them now come from the shared
# vocabulary rather than from a regex over map_manager.gd — which broke the
# moment those const tables moved into data, exactly as it should have.
_passage = {v["ability"] for v in _terrain_rows.values() if v.get("ability")}
_valid_abilities = _passage | {"sure_footed"} | {"surefoot_%s" % k for k in _terrain_rows}

def _check_abilities(label, name, decl):
    if decl is None:
        return
    names = [decl] if isinstance(decl, str) else [str(x) for x in decl]
    for _a in names:
        if _a not in _valid_abilities:
            err("data->code", f"{label} '{name}' grants movement ability "
                f"'{_a}', which no terrain asks about — it would do nothing")

for _st in load("resources/data/statuses.json")["statuses"]:
    _check_abilities("status", _st.get("name"), _st.get("grants_movement_ability"))
_perks_for_abilities = load("resources/data/perks.json")
for _section in ("skill_perks", "cross_perks"):
    for _pid, _pk in _perks_for_abilities.get(_section, {}).items():
        if isinstance(_pk, dict):
            # (Perks P1: "movement:<ability>" unlocks, as upgrades may too.)
            _check_abilities("perk", _pid, [u[len("movement:"):] for u in _pk.get("unlocks", [])
                                            if str(u).startswith("movement:")])


# ── Expiry summons ──────────────────────────────────────────────────────────
_summon_templates = load("resources/data/summon_templates.json")["templates"]

# A summon template is an archetype (loose ends, Task 3): a spending plan
# EnemySystem.build_summon reads. The old hand-scaled numbers are gone.
_SUMMON_KEYS = {"name", "summoned", "attribute_weights", "skill_priorities", "guaranteed_spells",
                "guaranteed_perks", "equipment_template", "resistances", "tags", "actions",
                "ai_template", "innate", "auras", "movement_mode", "mover", "fixed_hp", "species"}
for _sid, _tpl in _summon_templates.items():
    if _sid.startswith("_") or not isinstance(_tpl, dict):
        continue
    for _k in _tpl:
        if not _k.startswith("_") and _k not in _SUMMON_KEYS:
            err("summon->shape", f"summon template '{_sid}': '{_k}' is not read (keys: {sorted(_SUMMON_KEYS)})")
    for _k in ("name", "attribute_weights"):
        if _k not in _tpl:
            err("summon->shape", f"summon template '{_sid}' has no '{_k}'")
    if _tpl.get("ai_template", "default") not in ai_templates:
        err("summon->shape", f"summon template '{_sid}': ai_template '{_tpl.get('ai_template')}' is not in ai_templates.json")

# (A status that hatches something when it runs out says so with an `expire`
# trigger's `summon` effect, which check_status() checks against the templates.)


# (Retaliation is a status's `struck` trigger now, and a status's resistances
# are `resist.` holds in `while_active`: check_status() checks both.)


# ── The damage-type vocabulary ──────────────────────────────────────────────
#
# Every `damage_type` in the data and every key in a `resistances` block has to
# be a name damage_types.json knows, because a resistance key that does not
# match a damage type reads as zero resistance and nothing complains. That is
# how five spells came to deal `ice` while all fourteen resistance entries in
# the game said `cold`, and how six summons resisted `holy`, which nothing has
# ever dealt.
_dt_data = load("resources/data/damage_types.json")
_damage_types = {k for k in _dt_data["damage_types"] if not k.startswith("_")}
_other_res = {k for k in _dt_data.get("other_resistances", {}) if not k.startswith("_")}

# The class is the authority on which categories exist; read it rather than
# restating the list here.
_dt_src = open(os.path.join(ROOT, "scripts/combat/damage_type.gd"), encoding="utf-8").read()
_dt_categories = _gd_list(_dt_src, "CATEGORIES")
# Group keys a status may write in grants_resistance / grants_vulnerability —
# `all`, `magic`. Read from the class, like the categories.
_dt_scopes = _gd_list(_dt_src, "RESISTANCE_SCOPES")
if not _dt_scopes:
    err("data->code", "could not read DamageType.RESISTANCE_SCOPES — status "
        "resistance scopes unchecked")

for _name in sorted(_damage_types):
    _d = _dt_data["damage_types"][_name]
    _cat = _d.get("category", "")
    if _cat not in _dt_categories:
        err("data->code", f"damage type '{_name}' is category '{_cat}', which is "
            "not in DamageType.CATEGORIES")
    for _c in _d.get("components", []):
        if _c not in _damage_types:
            err("data->code", f"compound damage type '{_name}' is made of "
                f"'{_c}', which is not a damage type")
    for _c in _d.get("choices", []):
        if _c not in _damage_types:
            err("data->code", f"damage type '{_name}' may roll '{_c}', which is "
                "not a damage type")
    if _cat == "compound" and not _d.get("components"):
        err("data->code", f"damage type '{_name}' is a compound with no "
            "components, so it would resolve to itself and be resisted by nothing")
    _sub = _d.get("subtype_of", "")
    if _sub and _sub not in _damage_types:
        err("data->code", f"damage type '{_name}' falls back to '{_sub}', which "
            "is not a damage type")


# Keys that name a damage type, whatever file they are in. `damage_element` is
# a perk's combat_data (Drowning Pressure); `attack_damage_type` a summon's;
# `retaliation_damage` an old spell `special` flag.
_DT_KEYS = ("damage_type", "bonus_damage_type", "element_damage_type",
            "damage_element", "attack_damage_type", "retaliation_damage")
# `element` is the awkward one. In items.json, skills.json and the equipment
# tables it names a SKILL element (earth, air, water — not damage types), but
# in these files it is what a retaliation, a zone payload or an ammo burst
# DEALS. Storm_Lord and Lightning_Form retaliated with `"element": "air"` for
# months after air stopped being a damage type, and the tornado and vajra
# mandala zones dealt `air` and `water`: all unresisted, all invisible to this
# check, because it only looked at `damage_type`.
_ELEMENT_IS_DAMAGE_IN = ("statuses.json", "zones.json", "auras.json",
                         "ammo.json", "spells.json", "summon_templates.json")


def _walk_damage_types(node, where):
    """Every damage_type field and resistance key under `node`."""
    if isinstance(node, dict):
        for k, v in node.items():
            if (k in _DT_KEYS or (k == "element" and where in _ELEMENT_IS_DAMAGE_IN)) \
                    and isinstance(v, str) and v not in ("", "none"):
                # A `resistance` effect reuses the `damage_type` field to name
                # what is resisted, and some of those are afflictions rather
                # than damage — Stone Body resists bleeding, which is a thing
                # that happens to you, not a thing that hits you.
                _affliction_ok = node.get("type") in ("resistance", "vulnerability")
                if v not in _damage_types and not (_affliction_ok and v in _other_res):
                    err("data->code", f"{where}: damage type '{v}' is not in "
                        "damage_types.json, so no resistance can match it")
            elif k.endswith("_resistance") and isinstance(v, (int, float)):
                # The other shape a resistance takes: ItemSystem turns a
                # `<type>_resistance` passive into resistances[<type>], so an
                # armour trait reading `water_resistance: 15` silently grants
                # resistance to a type nothing deals. Two traits and four
                # talisman stats were in that state after the reshape, and the
                # `resistances` check above could not see them.
                _base = k[:-len("_resistance")]
                # `elemental_resistance` and `pierce_all_resistance` are
                # scopes rather than types: all elements, and all resistance.
                if _base not in _damage_types and _base not in _other_res \
                        and _base not in ("debuff", "magic", "mental", "status",
                                          "all", "elemental", "pierce_all"):
                    err("data->code", f"{where}: '{k}' grants resistance to "
                        f"'{_base}', which is not a damage type anything deals")
            elif k in ("resistances", "grants_resistance", "grants_vulnerability") \
                    and isinstance(v, dict):
                # A status may also name a scope (`all`, `magic`); a
                # unit's own `resistances` block may not, because nothing
                # there would read it.
                _scopes_ok = k != "resistances"
                for key in v:
                    if key not in _damage_types and key not in _other_res \
                            and not (_scopes_ok and key in _dt_scopes):
                        err("data->code", f"{where}: resistance to '{key}', which "
                            "is not a damage type anything deals")
            else:
                _walk_damage_types(v, where)
    elif isinstance(node, list):
        for v in node:
            _walk_damage_types(v, where)


for _f in ("spells.json", "statuses.json", "zones.json", "auras.json",
           "summon_templates.json", "items.json", "traits.json", "races.json",
           "perks.json", "ammo.json", "equipment_tables.json",
           "talisman_tables.json"):
    _walk_damage_types(load("resources/data/" + _f), _f)
for _f in sorted(glob.glob(os.path.join(ROOT, "resources/data/enemies/*.json"))):
    _walk_damage_types(load(os.path.relpath(_f, ROOT)), os.path.basename(_f))

# And the literals in code: apply_damage(unit, n, "<type>") has to name one too.
for _gd in glob.glob(os.path.join(ROOT, "scripts/**/*.gd"), recursive=True):
    _src = open(_gd, encoding="utf-8").read()
    _rel = os.path.relpath(_gd, ROOT)
    # [^,\n] so the match cannot run across lines and pick up a literal from
    # a comment several lines below an apply_damage() mentioned in prose.
    for _m in re.finditer(r'apply_damage\([^,\n]+,[^,\n]+,\s*"([a-z_]+)"', _src):
        if _m.group(1) not in _damage_types:
            err("code->data", f"{_rel}: apply_damage deals '{_m.group(1)}', which "
                "is not in damage_types.json")
    # And the lookup table that feeds apply_damage a VARIABLE, which the
    # regex above cannot see: the talisman brands ("air_brand": ["air", 0.10]).
    # Storm, Frost and Stone brands dealt air, water and earth — no resistance
    # in the game matched them — until 2026-10-15. (The status weapon enchants
    # that had the same table are `hit` triggers now, whose damage `type`
    # check_status() checks.)
    for _m in re.finditer(r'"[a-z_]*brand[a-z_]*":\s*\["([a-z_]+)"', _src):
        if _m.group(1) not in _damage_types:
            err("code->data", f"{_rel}: a talisman brand deals '{_m.group(1)}', "
                "which is not in damage_types.json")


# ── Reaction stances ────────────────────────────────────────────────────────
# A stance is a status trigger now (attacked_in_melee, enemy_enters_reach,
# ally_threatened), and reaction.gd is gone: check_status() refuses a trigger
# nothing fires and an effect nothing performs.


# ── Zones ───────────────────────────────────────────────────────────────────
#
# A zone's effect lists are the shared effect language (stage 2b, Task 8), so
# check_zone() — the mirror of EffectVocab.validate_zone — catches a trigger
# nothing fires, an op nothing performs, a status or summon that does not exist
# and a read-time modify that could never work.
from effect_check import check_aura, check_zone  # noqa: E402
_zones = load("resources/data/zones.json")["zones"]
_zone_ids = {k for k in _zones if not k.startswith("_")}
for _zid in sorted(_zone_ids):
    for _m in check_zone(_zones[_zid], f"zone '{_zid}'"):
        err("data->code", _m)

# Every zone must be reachable. A spell places one with a `zone` effect (the
# effect's existence is check_spell's), whose footprint is the spell's `area`.
_named_zones = set()
for _sid, _sp in _spells.items():
    for _e in _sp.get("effects", []):
        if not isinstance(_e, dict) or _e.get("op") != "zone":
            continue
        _named_zones.add(str(_e.get("zone", "")))
        if not _sp.get("area") and not _e.get("aoe") and not _e.get("gate"):
            err("data->code", f"spell '{_sid}' places a zone but has no `area`, "
                "so the zone would fall back to a circle of 2 it never asked for")
# Perks place zones too, through a `create_terrain` active skill.
_perks_for_zones = load("resources/data/perks.json")
for _section in ("skill_perks", "cross_perks"):
    for _pid, _pk in _perks_for_zones.get(_section, {}).items():
        if not isinstance(_pk, dict):
            continue
        _cd = _pk.get("combat_data", {})
        # (and a technique, through a `zone` effect)
        _tz = [str(_e["zone"]) for _e in (_pk.get("technique") or {}).get("effects", [])
               if isinstance(_e, dict) and _e.get("op") == "zone" and _e.get("zone")]
        for _z in ([_cd["zone"]] if _cd.get("zone") else []) + _tz \
                + [str(_o.get("zone", "")) for _o in _cd.get("places", []) if _o.get("zone")]:
            _named_zones.add(str(_z))
            if _z not in _zone_ids:
                err("data->code", f"perk '{_pid}' places unknown zone '{_z}'")

for _zid in sorted(_zone_ids - _named_zones):
    err("data->code", f"zone '{_zid}' is defined and nothing — spell or perk — "
        "places it")


# ── Auras ────────────────────────────────────────────────────────────────────
#
# Four kinds of source may declare an aura, and all four name it the same way.
# Two things can go wrong and neither shows up at runtime: a source names an
# aura that does not exist (it is collected, warned about once, and dropped), or
# a definition uses an effect nothing performs. Both are the write-with-no-reader
# bug in a new costume.
_auras = load("resources/data/auras.json")["auras"]
_aura_ids = {k for k in _auras if not k.startswith("_")}

# What an aura does is the shared effect language now, checked by
# check_aura() — the mirror of EffectVocab.validate_aura.
for _aid in sorted(_aura_ids):
    for _m in check_aura(_auras[_aid], f"aura '{_aid}'"):
        err("data->code", _m)

# ── item types and item status names ────────────────────────────────────────
# ItemSystem only treats an item as equippable / consumable / stackable through
# its entry in item_types; a type with no entry quietly behaves as nothing
# (herbs and medicine could not be used at all). Status names are case-sensitive:
# on_crit_status "pinned" matched no status and silently did nothing.
# `statuses_removed` is checked too: the potion `cleanse` effect removes by name.
_items_file = load("resources/data/items.json")
_item_types = {k for k in _items_file.get("item_types", {}) if not k.startswith("_")}
_ITEM_STATUS_KEYS = ("on_crit_status", "on_hit_status", "on_kill_status",
                     "applies_status", "status")


def _item_status_names(node):
    """Yield (key, name) for every status an item's effect block names."""
    if isinstance(node, dict):
        for k, v in node.items():
            if k in _ITEM_STATUS_KEYS and isinstance(v, str) and v:
                yield k, v
            elif k in ("statuses", "statuses_removed") and isinstance(v, list):
                for e in v:
                    n = e.get("name") if isinstance(e, dict) else e
                    if isinstance(n, str):
                        yield k, n
            else:
                yield from _item_status_names(v)
    elif isinstance(node, list):
        for v in node:
            yield from _item_status_names(v)


for _iid, _it in _items_file["items"].items():
    if _iid.startswith("_") or not isinstance(_it, dict):
        continue
    if _it.get("type") not in _item_types:
        err("item->type", f"item '{_iid}' has type {_it.get('type')!r}, which is not "
            "in items.json item_types")
    for _key, _nm in _item_status_names(_it):
        if _nm not in statuses and not _nm.startswith("item:"):   # an item's own inline status
            err("item->status", f"item '{_iid}': {_key} names status {_nm!r}, "
                "which is not in statuses.json (names are case-sensitive)")

# Every source that names an aura must name one that exists.
for _iid, _it in load("resources/data/items.json")["items"].items():
    _a = _it.get("aura", "")
    if _a and _a not in _aura_ids:
        err("data->code", f"item '{_iid}' declares unknown aura '{_a}'")
def _declared_auras(defn):
    """`aura` may name one aura or list several."""
    _a = defn.get("aura", "")
    if isinstance(_a, str):
        return [_a] if _a else []
    return [str(x) for x in _a] if isinstance(_a, list) else []

for _st in load("resources/data/statuses.json")["statuses"]:
    for _a in _declared_auras(_st):
        if _a not in _aura_ids:
            err("data->code", f"status '{_st.get('name')}' declares unknown aura '{_a}'")
_perks_file = load("resources/data/perks.json")
for _section in ("skill_perks", "cross_perks"):
    for _pid, _pk in _perks_file.get(_section, {}).items():
        if not isinstance(_pk, dict):
            continue
        for _a in _declared_auras(_pk):
            if _a not in _aura_ids:
                err("data->code", f"perk '{_pid}' declares unknown aura '{_a}'")

# And every declared aura must have at least one source naming it, or it is
# content that exists only in the definitions file.
_named = set()
for _it in load("resources/data/items.json")["items"].values():
    if _it.get("aura"):
        _named.add(_it["aura"])
for _st in load("resources/data/statuses.json")["statuses"]:
    _named.update(_declared_auras(_st))
for _section in ("skill_perks", "cross_perks"):
    for _pk in _perks_file.get(_section, {}).values():
        if isinstance(_pk, dict):
            _named.update(_declared_auras(_pk))
_named |= set(re.findall(r'intrinsic_auras\.append\("([^"]+)"\)', _gd_source))
for _tpl in load("resources/data/summon_templates.json")["templates"].values():
    for _a in _tpl.get("auras", []):
        _named.add(str(_a))
for _aid in sorted(_aura_ids - _named):
    err("data->code", f"aura '{_aid}' is defined but no item, status, perk or "
        "unit declares it — it can never fire")


# AoE shape names, across spells and techniques (perks P2). An unknown shape
# falls back to a circle inside AoEResolver with only a push_warning, which
# turns a sweep into a burst without anything going red.
_shapes = set()
for _sp in load("resources/data/spells.json")["spells"].values():
    if isinstance(_sp, dict) and isinstance(_sp.get("area"), dict):
        _shapes.add(str(_sp["area"].get("shape", "circle")))
for _section in ("skill_perks", "cross_perks"):
    for _pk in perks_data.get(_section, {}).values():
        if not isinstance(_pk, dict):
            continue
        _aoe = (_pk.get("technique") or {}).get("area")
        if isinstance(_aoe, dict):
            _shapes.add(str(_aoe.get("shape", "circle")))
check_vocabulary("aoe shape", _shapes)

_cs_src = open(os.path.join(ROOT, "scripts/combat/combat_stats.gd"), encoding="utf-8").read()
# (Perks P1: a perk's conditions are `if` words in its effect lists, checked by
# check_perk like any container's; the typed `conditions` lists are gone.)

# ── Perk effect rules (moved here from wire_*_perks.py, 2026-10-16) ─────────
# Those two scripts authored perks.json once and checked what they wrote; their
# work now lives in the data and CONTENT.md, so the checks live here instead,
# against every perk rather than only the ones the scripts listed. Vocabularies
# are read from the code that consumes them, never restated.
_ss_src = open(os.path.join(ROOT, "scripts/combat/save_system.gd"), encoding="utf-8").read()
_save_attrs = _gd_list(_ss_src, "ATTRIBUTES")
_save_tiers = set(LADDER_WORDS)   # SaveSystem.TIERS = Difficulty.SAVE_SHIFT
_live_stats = _gd_list(_cs_src, "MODIFIABLE") | _gd_list(_cs_src, "DATA_KEYWORDS")
_derived_stats = _gd_list(_cs_src, "DERIVED")
_resist_types = {k for k, v in load("resources/data/damage_types.json").get("damage_types", {}).items()
                 if isinstance(v, dict)} | set(load("resources/data/damage_types.json").get("other_resistances", {}))
if not (_save_attrs and _save_tiers and _live_stats and _derived_stats):
    err("data->code", "could not read a perk-rule vocabulary from code — perk rules unchecked")
else:
    for _section in ("skill_perks", "cross_perks"):
        for _pid, _pk in perks_data.get(_section, {}).items():
            if not isinstance(_pk, dict):
                continue
            # Active (perks P2): a technique, checked by check_perk with the
            # rest of the perk. The old combat_data is read by nothing.
            if "combat_data" in _pk:
                err("data->code", f"perk '{_pid}': combat_data is read by nothing since perks P2 "
                    "(an active perk is a technique)")
            # Passive: a perk's effects, holds and triggers are checked by
            # check_perk (effect_check), as every effect container is.

# ── Creatures' innate statuses (stage 5) ────────────────────────────────────
# A creature's unique features are statuses its sheet names in `innate`
# (CombatManager.apply_innate). The old formats are refused: nothing reads them.
_status_names_5 = {s.get("name") for s in load("resources/data/statuses.json")["statuses"]}
_creature_sources_5 = [("summon template", load("resources/data/summon_templates.json")["templates"])]
for _af in sorted(os.listdir(os.path.join(ROOT, "resources/data/enemies"))):
    if _af.endswith("_archetypes.json"):
        _ad = load("resources/data/enemies/" + _af)
        _creature_sources_5.append(("archetype", _ad.get("archetypes", _ad)))
for _kind5, _table5 in _creature_sources_5:
    for _cid5, _c5 in _table5.items():
        if not isinstance(_c5, dict):
            continue
        for _name5 in _c5.get("innate", []):
            if _name5 not in _status_names_5:
                err("data->data", f"{_kind5} '{_cid5}': innate '{_name5}' is not a status")
        for _old5 in ("special", "on_hit", "on_turn_start_heal_allies", "statuses"):
            if _old5 in _c5:
                err("data->code", f"{_kind5} '{_cid5}': '{_old5}' is read by nothing since stage 5 "
                    "(a feature is an innate status)")
        if _c5.get("ai_behavior") == "pack_bonus":
            err("data->code", f"{_kind5} '{_cid5}': ai_behavior pack_bonus is the Pack_Hunter innate status now")

# ── Terrain hazards (stage 5): each an effect list ───────────────────────────
_hazard_keys_5 = {"turn_start_inside", "water", "benign", "blocks_sight"}
for _hk5, _hd5 in load("resources/data/terrain.json").get("hazards", {}).items():
    for _k5 in _hd5:
        if _k5 not in _hazard_keys_5:
            err("data->code", f"terrain hazard '{_hk5}': unknown field '{_k5}'")
    for _m5 in check_effects(_hd5.get("turn_start_inside", []), f"terrain hazard '{_hk5}'"):
        err("data->rule", _m5)

# ── report ───────────────────────────────────────────────────────────────────
print(f"TOTAL ISSUES: {len(errors)}")
for category, count in Counter(c for c, _ in errors).most_common():
    print(f"  {category}: {count}")
if errors:
    print()
    for category, message in errors:
        print(f"[{category}] {message}")
sys.exit(1 if errors else 0)
