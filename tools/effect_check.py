"""Python mirror of scripts/effects/effect_vocab.gd (class EffectVocab).

validate_data.py runs all its checks at import time, so the effect validator
lives here where tests and other tools can import it safely; validate_data.py
imports it too.

The lists live in resources/data/vocab.json, which this module and EffectVocab
both read (never restated here), and every name lookup that GDScript does
through an autoload is done from the same JSON file. The RULES (the validate_*
functions) are mirrored: if you change a rule in effect_vocab.gd, change it here
in the same commit.

    check_effect(effect, where)   -> list[str]  (empty means valid)
    check_effects(effects, where) -> list[str]
"""
import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
        return fh.read()


def _json(rel):
    return json.loads(_read(rel))


# The lists live in resources/data/vocab.json, grouped by the GDScript class
# that uses each one; tools/vocab.py reads it (content editor phase 1).
import sys as _sys  # noqa: E402
_sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vocab import vocab_dict, vocab_list, vocab_text  # noqa: E402


# ── The approved lists, from vocab.json ─────────────────────────────────────
OPS_PY = vocab_list("EffectVocab", "OPS")
TERRAIN_NAMES = vocab_list("EffectVocab", "TERRAIN_NAMES")
CORPSE_ACTIONS = vocab_list("EffectVocab", "CORPSE_ACTIONS")
OBSTACLE_NAMES = vocab_list("EffectVocab", "OBSTACLE_NAMES")
MODES_PY = vocab_list("EffectVocab", "MODES")
MODES_BY_NAMESPACE = vocab_dict("EffectVocab", "MODES_BY_NAMESPACE")
NAMESPACES = vocab_list("EffectVocab", "NAMESPACES")
SUMMONS_NAMESPACES = vocab_list("EffectVocab", "SUMMONS_NAMESPACES")
SUMMONS_MODES = vocab_list("EffectVocab", "SUMMONS_MODES")
SUMMONS_PREFIX = vocab_text("EffectVocab", "SUMMONS_PREFIX")
ATTRIBUTES = vocab_list("EffectVocab", "ATTRIBUTES")
SKILL_GROUP_CATEGORIES = vocab_list("EffectVocab", "SKILL_GROUP_CATEGORIES")
UNREADABLE_NAMESPACES = vocab_list("EffectVocab", "UNREADABLE_NAMESPACES")
RESOURCES = vocab_list("EffectVocab", "RESOURCES")
STATS = vocab_list("EffectVocab", "STATS")
RESIST_GROUPS = vocab_list("EffectVocab", "RESIST_GROUPS")
SELECTORS = vocab_list("EffectVocab", "SELECTORS")
SHARED_FIELDS = vocab_list("EffectVocab", "SHARED_FIELDS")
ON_SAVE = vocab_list("EffectVocab", "ON_SAVE")
WORLD_VALUES = vocab_list("EffectVocab", "WORLD_VALUES")
GRANT_FIELDS = vocab_dict("EffectVocab", "GRANT_FIELDS")
GRANT_REQUIRED = vocab_dict("EffectVocab", "GRANT_REQUIRED")
GRANT_TOKENS = vocab_list("EffectVocab", "GRANT_TOKENS")
SUPPLY_KINDS = vocab_list("EffectVocab", "SUPPLY_KINDS")
CURE_KINDS = vocab_list("EffectVocab", "CURE_KINDS")
REVEAL_SHAPES = vocab_list("EffectVocab", "REVEAL_SHAPES")
WORLD_IDS = list(json.load(open(os.path.join(ROOT, "resources/data/worlds.json"), encoding="utf-8"))["worlds"])
SCALE_PER = vocab_list("EffectVocab", "SCALE_PER")
SCALE_STATUS_STACK_PREFIX = vocab_text("EffectVocab", "SCALE_STATUS_STACK_PREFIX")
CONDITION_KEYS = vocab_list("EffectVocab", "CONDITION_KEYS")
WEAPON_KINDS = vocab_list("EffectVocab", "WEAPON_KINDS")
SPELL_DID = vocab_list("EffectVocab", "SPELL_DID")
TARGET_SIDES = vocab_list("EffectVocab", "TARGET_SIDES")
SPELL_SCHOOLS = vocab_list("EffectVocab", "SPELL_SCHOOLS")
UPKEEP_RESOURCES = vocab_list("EffectVocab", "UPKEEP_RESOURCES")
UPKEEP_PER = vocab_list("EffectVocab", "UPKEEP_PER")
CLEARED_BY = vocab_list("EffectVocab", "CLEARED_BY")
REST_KINDS = vocab_list("EffectVocab", "REST_KINDS")
POLARITIES = vocab_list("EffectVocab", "POLARITIES")
STATUS_CATEGORIES = vocab_list("EffectVocab", "STATUS_CATEGORIES")
ELEMENTAL_CATEGORY_PREFIX = vocab_text("EffectVocab", "ELEMENTAL_CATEGORY_PREFIX")
ELEMENTS = vocab_list("EffectVocab", "ELEMENTS")
SCOPES = vocab_list("EffectVocab", "SCOPES")
DURATION_KINDS = vocab_list("EffectVocab", "DURATION_KINDS")
STACKING_MODES = vocab_list("EffectVocab", "STACKING_MODES")
LASTING_MODES = vocab_list("EffectVocab", "LASTING_MODES")
INSTANT_NAMESPACES = vocab_list("EffectVocab", "INSTANT_NAMESPACES")
HOLD_MODES = vocab_list("EffectVocab", "HOLD_MODES")
FLAGS = vocab_list("EffectVocab", "FLAGS")
IMMUNE_FLAG_PREFIX = vocab_text("EffectVocab", "IMMUNE_FLAG_PREFIX")
STATUS_TRIGGERS = vocab_list("EffectVocab", "STATUS_TRIGGERS")
PERIODIC_WHEN = vocab_list("EffectVocab", "PERIODIC_WHEN")
STATUS_FIELDS = vocab_list("EffectVocab", "STATUS_FIELDS")
ITEM_BASE_FIELDS = vocab_list("EffectVocab", "ITEM_BASE_FIELDS")
ITEM_FIELDS = vocab_list("EffectVocab", "ITEM_FIELDS")
ITEM_PENDING_FIELDS = vocab_list("EffectVocab", "ITEM_PENDING_FIELDS")
LEGACY_ITEM_FIELDS = vocab_list("EffectVocab", "LEGACY_ITEM_FIELDS")
ITEM_TARGETINGS = vocab_list("EffectVocab", "ITEM_TARGETINGS")
ANONYMOUS_STATUS_PREFIXES = vocab_list("EffectVocab", "ANONYMOUS_STATUS_PREFIXES")
LEGACY_STATUS_FIELDS = vocab_list("EffectVocab", "LEGACY_STATUS_FIELDS")
OP_FIELDS = vocab_dict("EffectVocab", "OP_FIELDS")
INTERCEPT_OPS = vocab_list("EffectVocab", "INTERCEPT_OPS")
ATTACK_TARGETS = vocab_list("EffectVocab", "ATTACK_TARGETS")
SUMMON_OWNERS = vocab_list("EffectVocab", "SUMMON_OWNERS")
BORROW_SOURCES = vocab_list("EffectVocab", "BORROW_SOURCES")
BORROW_UNIT_PREFIXES = vocab_list("EffectVocab", "BORROW_UNIT_PREFIXES")
BORROW_FIELDS = vocab_list("EffectVocab", "BORROW_FIELDS")
ROUNDINGS = vocab_list("EffectVocab", "ROUNDINGS")
INTERCEPT_TRIGGERS = vocab_list("EffectVocab", "INTERCEPT_TRIGGERS")
REACTION_TRIGGERS = vocab_list("EffectVocab", "REACTION_TRIGGERS")
REACH_TRIGGERS = vocab_list("EffectVocab", "REACH_TRIGGERS")
TRIGGER_FIELDS = vocab_list("EffectVocab", "TRIGGER_FIELDS")
CURED_BY_KINDS = vocab_list("EffectVocab", "CURED_BY_KINDS")
LIMIT_PER = vocab_list("EffectVocab", "LIMIT_PER")
SAVE_WHEN = vocab_list("EffectVocab", "SAVE_WHEN")
SPREAD_TO = vocab_list("EffectVocab", "SPREAD_TO")
SPREAD_WHEN = vocab_list("EffectVocab", "SPREAD_WHEN")
BUILT_IN_CREATURE_TAGS = vocab_list("EffectVocab", "BUILT_IN_CREATURE_TAGS")
FLAT_ONLY_STATS = vocab_list("EffectVocab", "FLAT_ONLY_STATS")
MULTIPLY_ONLY_STATS = vocab_list("EffectVocab", "MULTIPLY_ONLY_STATS")
SUMMON_FROM = vocab_list("EffectVocab", "SUMMON_FROM")
SAVE_FIELDS = vocab_list("EffectVocab", "SAVE_FIELDS")
AURA_FIELDS = vocab_list("EffectVocab", "AURA_FIELDS")
EMITTER_CONDITIONS = vocab_list("EffectVocab", "EMITTER_CONDITIONS")
ZONE_FIELDS = vocab_list("EffectVocab", "ZONE_FIELDS")
SPELL_FIELDS = vocab_list("EffectVocab", "SPELL_FIELDS")
TRAVEL_HOW = vocab_list("EffectVocab", "TRAVEL_HOW")
REVEAL_WHAT = vocab_list("EffectVocab", "REVEAL_WHAT")
AFFECT_MOB_WHAT = vocab_list("EffectVocab", "AFFECT_MOB_WHAT")
MAP_AIMS = vocab_list("EffectVocab", "MAP_AIMS")
LEGACY_SPELL_FIELDS = vocab_list("EffectVocab", "LEGACY_SPELL_FIELDS")
COST_FIELDS = vocab_list("EffectVocab", "COST_FIELDS")
TARGET_FIELDS = vocab_list("EffectVocab", "TARGET_FIELDS")
TARGET_TYPES = vocab_list("EffectVocab", "TARGET_TYPES")
TARGET_AIM_HOLDS = vocab_list("EffectVocab", "TARGET_AIM_HOLDS")
TARGET_ELIGIBLE = vocab_list("EffectVocab", "TARGET_ELIGIBLE")
TARGET_RANGE_WORDS = vocab_list("EffectVocab", "TARGET_RANGE_WORDS")
AREA_SHAPES = vocab_list("EffectVocab", "AREA_SHAPES")
AREA_FIELDS = vocab_list("EffectVocab", "AREA_FIELDS")
STRIKE_HITS = vocab_list("EffectVocab", "STRIKE_HITS")
AREA_ORIGINS = vocab_list("EffectVocab", "AREA_ORIGINS")
AREA_SIZE_WORDS = vocab_list("EffectVocab", "AREA_SIZE_WORDS")
# The one difficulty ladder (scripts/combat/difficulty.gd): save tiers are its words.
DIFFICULTY_WORDS = vocab_list("Difficulty", "WORDS")
VOCAB_SAVE_TIERS = DIFFICULTY_WORDS   # EffectVocab.SAVE_TIERS = Difficulty.WORDS
SAVE_STATS = vocab_list("EffectVocab", "SAVE_STATS")
SPELL_SAVE_FIELDS = vocab_list("EffectVocab", "SPELL_SAVE_FIELDS")
DURATION_WORDS = vocab_list("EffectVocab", "DURATION_WORDS")
READ_TIME_NAMESPACES = vocab_list("EffectVocab", "READ_TIME_NAMESPACES")
READ_TIME_MODES = vocab_list("EffectVocab", "READ_TIME_MODES")
PER_TURN_OPS = vocab_list("EffectVocab", "PER_TURN_OPS")
ZONE_SELECTORS = vocab_list("EffectVocab", "ZONE_SELECTORS")
READ_TIME_BORROWS = vocab_list("EffectVocab", "READ_TIME_BORROWS")
STATUS_ROLES = vocab_list("EffectVocab", "STATUS_ROLES")
STATUS_INTO = vocab_list("EffectVocab", "STATUS_INTO")
STATUS_TRANSFER_FIELDS = vocab_list("EffectVocab", "STATUS_TRANSFER_FIELDS")
STATUS_CONVERT_FIELDS = vocab_list("EffectVocab", "STATUS_CONVERT_FIELDS")
PICK_ONE_MEMBER_REFUSED = vocab_list("EffectVocab", "PICK_ONE_MEMBER_REFUSED")

# Lists EffectVocab borrows from other classes.
CONDITIONS = vocab_list("CombatStats", "PERK_CONDITIONS")          # CombatStats.PERK_CONDITIONS
TERRAIN_CONDITION_PREFIX = vocab_text("CombatStats", "TERRAIN_CONDITION_PREFIX")
DERIVED = vocab_list("CombatStats", "DERIVED")                     # CombatStats.DERIVED
SAVE_ATTRIBUTES = vocab_list("SaveSystem", "ATTRIBUTES")        # SaveSystem.ATTRIBUTES
SAVE_TIERS = DIFFICULTY_WORDS                               # SaveSystem.TIERS = Difficulty.SAVE_SHIFT
STATUS_OPS = vocab_list("StatusOps", "OPS")
STATUS_TAGS = vocab_list("StatusOps", "TAGS")
REPOSITION_MODES = vocab_list("Repositioning", "MODES")
RESURRECT_TIERS = vocab_list("Resurrection", "TIERS")
RESURRECT_SCOPES = vocab_list("Resurrection", "SCOPES")
MAGIC_SCHOOLS = vocab_list("PerkSystem", "MAGIC_SCHOOLS")
AFFLICTIONS = vocab_list("Resistance", "AFFLICTIONS")   # Resistance.AFFLICTIONS
DELIVERIES = vocab_list("Resistance", "DELIVERIES")     # Resistance.DELIVERIES
AURA_AFFECTS = vocab_list("AuraSystem", "AFFECTS")    # AuraSystem.AFFECTS
ZONE_TRIGGERS = vocab_list("Zone", "TRIGGERS")                                # Zone.TRIGGERS
ZONE_AFFECTS = vocab_list("Zone", "AFFECTS")
ZONE_DRIFTS = vocab_list("Zone", "DRIFTS")
ZONE_PAIR_ROLES = vocab_list("Zone", "PAIR_ROLES")
POSITION_OPS = vocab_list("EffectResolver", "POSITION_OPS")


# ── Name lookups GDScript does through autoloads, here done from the JSON ───
def _live(d):
    """Keys of a JSON object without the `_comment*` documentation keys."""
    return [k for k in d if not k.startswith("_")]


_SKILLS = {k: v for k, v in _json("resources/data/skills.json").get("skills", {}).items()
           if not k.startswith("_")}
SKILL_IDS = sorted(_SKILLS)   # PerkSystem.get_all_skill_ids


def expand_value(value):
    """ValuePaths.expand: the values a group path stands for, else the path itself."""
    parts = value.split(".")
    if parts[0] == "attributes" and len(parts) == 2:
        return ["attribute." + a for a in ATTRIBUTES]
    if parts[0] == "skills" and len(parts) == 3 and parts[1] == "element":
        return ["skill." + k for k in SKILL_IDS if _SKILLS[k].get("element") == parts[2]]
    if parts[0] == "skills" and len(parts) == 2:
        return ["skill." + k for k in SKILL_IDS if _SKILLS[k].get("category") == parts[1]]
    return [value]
STATUS_NAMES = [s["name"] for s in _json("resources/data/statuses.json")["statuses"]]
SUMMON_TEMPLATES = list(_json("resources/data/summon_templates.json").get("templates", {}))
ZONES = _live(_json("resources/data/zones.json").get("zones", {}))
DAMAGE_TYPES = _live(_json("resources/data/damage_types.json").get("damage_types", {}))
TERRAIN_KEYS = [k for k, v in _json("resources/data/terrain.json").get("terrain", {}).items()
                if not k.startswith("_") and v]   # Ground.by_key(key) must be non-empty


def _collect_tags(node, found):
    """Every string in a "tags" array anywhere in parsed JSON (EffectVocab._collect_tags)."""
    if isinstance(node, dict):
        for key, val in node.items():
            if key == "tags" and isinstance(val, list):
                for tag in val:
                    if isinstance(tag, str) and tag not in found:
                        found.append(tag)
            else:
                _collect_tags(val, found)
    elif isinstance(node, list):
        for item in node:
            _collect_tags(item, found)


def _creature_tags():
    found = list(BUILT_IN_CREATURE_TAGS)
    for path in sorted(glob.glob(os.path.join(ROOT, "resources/data/enemies/*.json"))):
        with open(path, encoding="utf-8") as fh:
            _collect_tags(json.load(fh), found)
    _collect_tags(_json("resources/data/races.json"), found)
    _collect_tags(_json("resources/data/summon_templates.json"), found)
    return sorted(found)


CREATURE_TAGS = _creature_tags()


def _is_perk_condition(cond):
    """CombatStats.is_perk_condition, including the on_terrain_<ground> family."""
    if cond in CONDITIONS:
        return True
    if cond.startswith(TERRAIN_CONDITION_PREFIX):
        return cond[len(TERRAIN_CONDITION_PREFIX):] in TERRAIN_KEYS
    return False


def _is_number(v):
    # GDScript's int/float; a Python bool is not a number here.
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _j(items):
    return ", ".join(items)


# ── Public API ──────────────────────────────────────────────────────────────
# check_effect's `spell_ctx`: where the effect sits (mirrors EffectVocab's consts).
NOT_SPELL, SPELL_NO_SAVE, SPELL_SAVE = 0, 1, 2


def check_effect(effect, where, intercepting=False, spell_ctx=NOT_SPELL):
    """Validate one effect dict; returns error strings, empty when valid.
    `intercepting`: the effect sits in a trigger in INTERCEPT_TRIGGERS, the one
    place INTERCEPT_OPS may appear. `spell_ctx`: SPELL_NO_SAVE / SPELL_SAVE when
    the effect sits in a spell (on_save then needs the spell's own save)."""
    errs = []
    op = effect.get("op")
    if not isinstance(op, str) or op not in OPS_PY:
        return [f"{where}: unknown op '{op}' (approved: {_j(OPS_PY)})"]
    if op in INTERCEPT_OPS and not intercepting:
        return [f"{where}: '{op}' only works in a status trigger that runs before the "
                f"attack or spell lands (on: {_j(INTERCEPT_TRIGGERS)})"]

    allowed = SHARED_FIELDS + OP_FIELDS[op]
    for key in effect:
        if key not in allowed:
            errs.append(f"{where}: unknown field '{key}' on a {op} effect")

    _validate_shared(effect, where, errs, spell_ctx)
    _validate_op(op, effect, where, errs, spell_ctx)
    return errs


def is_status_category(c):
    """A STATUS_CATEGORIES name, or elemental.<element>."""
    if not isinstance(c, str):
        return False
    if c in STATUS_CATEGORIES:
        return True
    return c.startswith(ELEMENTAL_CATEGORY_PREFIX) and \
        c[len(ELEMENTAL_CATEGORY_PREFIX):] in ELEMENTS


def check_status(d, where):
    """Validate one status definition (new shape); legacy fields tolerated."""
    errs = []
    for key in d:
        if key not in STATUS_FIELDS and key not in LEGACY_STATUS_FIELDS:
            errs.append(f"{where}: unknown status field '{key}'")
    if "polarity" in d and d["polarity"] not in POLARITIES:
        errs.append(f"{where}: polarity '{d['polarity']}' unknown ({_j(POLARITIES)})")
    if isinstance(d.get("categories", []), list) and "innate" in d.get("categories", []) \
            and "magical" in d.get("categories", []):
        errs.append(f"{where}: an innate status is a creature's nature, not magic: not both 'innate' and 'magical'")
    if "scope" in d and d["scope"] not in SCOPES:
        errs.append(f"{where}: scope '{d['scope']}' unknown ({_j(SCOPES)})")
    if "categories" in d:
        if not isinstance(d["categories"], list):
            errs.append(f"{where}: 'categories' must be a list")
        else:
            for c in d["categories"]:
                if not is_status_category(c):
                    errs.append(f"{where}: unknown category '{c}' (approved: "
                                f"{_j(STATUS_CATEGORIES)}, or elemental.<element>)")
    if "duration" in d:
        du = d["duration"]
        if not isinstance(du, dict):
            errs.append(f"{where}: 'duration' must be {{kind, base?}}")
        else:
            for k in du:
                if k not in ("kind", "base"):
                    errs.append(f"{where}: duration has unknown key '{k}'")
            if du.get("kind") not in DURATION_KINDS:
                errs.append(f"{where}: duration kind '{du.get('kind')}' unknown ({_j(DURATION_KINDS)})")
            if "base" in du and not _is_number(du["base"]):
                errs.append(f"{where}: duration base must be a number")
    if "stacking" in d:
        st = d["stacking"]
        if not isinstance(st, dict):
            errs.append(f"{where}: 'stacking' must be {{mode, max?}}")
        else:
            for k in st:
                if k not in ("mode", "max", "grow"):
                    errs.append(f"{where}: stacking has unknown key '{k}'")
            if st.get("mode") not in STACKING_MODES:
                errs.append(f"{where}: stacking mode '{st.get('mode')}' unknown ({_j(STACKING_MODES)})")
            if "max" in st and not _is_number(st["max"]):
                errs.append(f"{where}: stacking max must be a number")
            if "grow" in st:
                _validate_grow(st, where, errs)
    if "upkeep" in d:
        _validate_upkeep(d["upkeep"], where, errs)
    if "flags" in d:
        if not isinstance(d["flags"], list):
            errs.append(f"{where}: 'flags' must be a list")
        else:
            for f in d["flags"]:
                if not isinstance(f, str):
                    errs.append(f"{where}: a flag must be a string")
                elif f.startswith(IMMUNE_FLAG_PREFIX):
                    if len(f) == len(IMMUNE_FLAG_PREFIX):
                        errs.append(f"{where}: flag 'immune:' names nothing")
                elif f not in FLAGS:
                    errs.append(f"{where}: unknown flag '{f}' (approved: {_j(FLAGS)}, or immune:<...>)")
    if "while_active" in d:
        wa = d["while_active"]
        if not isinstance(wa, list):
            errs.append(f"{where}: 'while_active' must be a list of effects")
        else:
            errs.extend(check_effects(wa, where + ".while_active"))
            _validate_while_active(wa, where, errs)
    if "periodic" in d:
        per = d["periodic"]
        if not isinstance(per, dict) or not isinstance(per.get("effects"), list):
            errs.append(f"{where}: 'periodic' must be an object with an 'effects' list")
        else:
            if "when" in per and per["when"] not in PERIODIC_WHEN:
                errs.append(f"{where}: periodic when '{per['when']}' unknown ({_j(PERIODIC_WHEN)})")
            errs.extend(check_effects(per["effects"], where + ".periodic.effects"))
    if "triggers" in d:
        if not isinstance(d["triggers"], list):
            errs.append(f"{where}: 'triggers' must be a list")
        else:
            for i, t in enumerate(d["triggers"]):
                label = f"{where}.triggers[{i}]"
                if not isinstance(t, dict):
                    errs.append(f"{label}: a trigger must be an object")
                    continue
                _validate_trigger(t, label, errs)
    if "save" in d:
        sv = d["save"]
        if not isinstance(sv, dict):
            errs.append(f"{where}: 'save' must be {{stat, dc, when}}")
        else:
            for k in sv:
                if k not in ("stat", "dc", "when"):
                    errs.append(f"{where}: save has unknown key '{k}'")
            if str(sv.get("stat", "")).lower() not in SAVE_ATTRIBUTES:
                errs.append(f"{where}: save stat '{sv.get('stat', '')}' is not an attribute")
            if not _is_number(sv.get("dc")):
                errs.append(f"{where}: save needs a number 'dc'")
            if sv.get("when") not in SAVE_WHEN:
                errs.append(f"{where}: save when '{sv.get('when')}' unknown ({_j(SAVE_WHEN)})")
    if "spread" in d:
        sp = d["spread"]
        if not isinstance(sp, dict):
            errs.append(f"{where}: 'spread' must be {{to, reach?, chance, when}}")
        else:
            for k in sp:
                if k not in ("to", "reach", "chance", "when", "needs"):
                    errs.append(f"{where}: spread has unknown key '{k}'")
            if "needs" in sp and str(sp["needs"]) not in STATUS_TAGS:
                errs.append(f"{where}: spread needs '{sp['needs']}', which is not a status tag")
            if sp.get("to") not in SPREAD_TO:
                errs.append(f"{where}: spread to '{sp.get('to')}' unknown ({_j(SPREAD_TO)})")
            if sp.get("when") not in SPREAD_WHEN:
                errs.append(f"{where}: spread when '{sp.get('when')}' unknown ({_j(SPREAD_WHEN)})")
            c = sp.get("chance")
            if not _is_number(c) or c < 0 or c > 100:
                errs.append(f"{where}: spread chance must be a number from 0 to 100")
            if "reach" in sp and not (_is_number(sp["reach"]) and sp["reach"] >= 1):
                errs.append(f"{where}: spread reach must be a number of tiles, 1 or more")
    if "cleared_by" in d:
        _validate_cleared_by(d["cleared_by"], where, errs)
    if "cured_by" in d:
        cures = d["cured_by"]
        if not isinstance(cures, list) or not cures:
            errs.append(f"{where}: 'cured_by' must be a non-empty list")
        else:
            for cure in cures:
                if not isinstance(cure, dict) or len(cure) != 1 or next(iter(cure)) not in CURED_BY_KINDS:
                    errs.append(f"{where}: each cured_by entry is {{\"damage\": type}} or {{\"status\": name}}")
                elif "damage" in cure:
                    _validate_damage_type(cure["damage"], where + ".cured_by", errs)
                elif _status_error(str(cure["status"])):
                    errs.append(f"{where}: cured_by status '{cure['status']}' is not a status")
    return errs


def _validate_while_active(lst, where, errs):
    """The rules only `while_active` has (EffectVocab._validate_while_active):
    modify only, on the carrier, lasting, not resource/pressure, and no two
    holds on one (expanded) value."""
    held = {}
    for i, e in enumerate(lst):
        if not isinstance(e, dict):
            continue
        label = f"{where}.while_active[{i}]"
        op = str(e.get("op", ""))
        if op != "modify":
            errs.append(f"{label}: while_active holds modify effects only; a '{op}' fires "
                        "once (use a trigger or periodic)")
            continue
        if "to" in e and e["to"] != "target":
            errs.append(f"{label}: a while_active effect holds on the carrier; 'to' must be "
                        f"\"target\" or left out, not '{e['to']}'")
        mode = str(e.get("mode", ""))
        if mode not in LASTING_MODES:
            errs.append(f"{label}: mode '{mode}' is instant, not lasting ({_j(LASTING_MODES)})")
        value = str(e.get("value", ""))
        if value.split(".")[0] in INSTANT_NAMESPACES:
            errs.append(f"{label}: {value} acts once and cannot be held; put it in a trigger "
                        "or periodic")
            continue
        if mode not in HOLD_MODES or _value_path_error(value):
            continue
        for member in expand_value(value):
            key = member + "|" + json.dumps(e.get("if", []), sort_keys=True)
            if key in held:
                errs.append(f"{label}: {member} is already held by while_active[{held[key]}]; "
                            "two holds of one status on one value replace each other")
            else:
                held[key] = i


def _validate_grow(st, where, errs):
    """`stacking.grow` (EffectVocab._validate_grow)."""
    g = st["grow"]
    if not isinstance(g, dict):
        errs.append(f"{where}: stacking grow must be {{on, by, if?}}")
        return
    for k in g:
        if k not in ("on", "by", "if"):
            errs.append(f"{where}: stacking grow has unknown key '{k}'")
    if st.get("mode") != "stack":
        errs.append(f"{where}: only a stacking mode 'stack' can grow")
    if g.get("on") not in STATUS_TRIGGERS or g.get("on") == "expire":
        errs.append(f"{where}: stacking grow on '{g.get('on')}' unknown ({_j(STATUS_TRIGGERS)}, not expire)")
    if not (_is_number(g.get("by")) and g["by"] >= 1):
        errs.append(f"{where}: stacking grow by must be a number, 1 or more")
    if "if" in g:
        if not isinstance(g["if"], list):
            errs.append(f"{where}: stacking grow 'if' must be a list of conditions")
        else:
            for cond in g["if"]:
                msg = _condition_error(cond)
                if msg:
                    errs.append(f"{where}: grow {msg}")


def _validate_upkeep(u, where, errs):
    """`upkeep` (EffectVocab._validate_upkeep)."""
    if not isinstance(u, dict):
        errs.append(f"{where}: 'upkeep' must be {{mana|stamina|hp: n, per: \"turn\"}}")
        return
    costs = 0
    for k, v in u.items():
        if k == "per":
            if v not in UPKEEP_PER:
                errs.append(f"{where}: upkeep per '{v}' unknown ({_j(UPKEEP_PER)})")
        elif k in UPKEEP_RESOURCES:
            costs += 1
            if not (_is_number(v) and v > 0):
                errs.append(f"{where}: upkeep {k} must be a number above 0")
        else:
            errs.append(f"{where}: upkeep has unknown key '{k}' ({_j(UPKEEP_RESOURCES)}, per)")
    if costs == 0:
        errs.append(f"{where}: upkeep names no cost ({_j(UPKEEP_RESOURCES)})")
    if "per" not in u:
        errs.append(f"{where}: upkeep needs per: \"turn\"")


def _validate_trigger(t, label, errs):
    """One entry of a status's `triggers` (EffectVocab._validate_trigger)."""
    for k in t:
        if k not in TRIGGER_FIELDS:
            errs.append(f"{label}: unknown trigger field '{k}' (approved: {_j(TRIGGER_FIELDS)})")
    on = t.get("on")
    if on not in STATUS_TRIGGERS:
        errs.append(f"{label}: unknown trigger '{on}' (approved: {_j(STATUS_TRIGGERS)})")
    if "chance" in t and (not _is_number(t["chance"]) or t["chance"] < 0 or t["chance"] > 100):
        errs.append(f"{label}: trigger chance must be a number from 0 to 100")
    if "consume" in t and not isinstance(t["consume"], bool):
        errs.append(f"{label}: trigger consume must be true or false")
    if "radius" in t and not (_is_number(t["radius"]) and t["radius"] >= 1):
        errs.append(f"{label}: trigger radius must be a number of tiles, 1 or more")
    if "if" in t:
        if not isinstance(t["if"], list):
            errs.append(f"{label}: 'if' must be a list of conditions")
        else:
            for cond in t["if"]:
                msg = _condition_error(cond)
                if msg:
                    errs.append(f"{label}: {msg}")
    if "reach" in t:
        if on not in REACH_TRIGGERS:
            errs.append(f"{label}: a '{on}' trigger takes no reach ({_j(REACH_TRIGGERS)} do)")
        r = t["reach"]
        if not (r == "weapon" or (_is_number(r) and r >= 1)):
            errs.append(f"{label}: reach must be a number of tiles or \"weapon\"")
    if "limit" in t:
        lim = t["limit"]
        if not isinstance(lim, dict):
            errs.append(f"{label}: 'limit' must be {{per, count, once_per_source?}}")
        else:
            for k in lim:
                if k not in ("per", "count", "once_per_source"):
                    errs.append(f"{label}: limit has unknown key '{k}'")
            if lim.get("per") not in LIMIT_PER:
                errs.append(f"{label}: limit per '{lim.get('per')}' unknown ({_j(LIMIT_PER)})")
            if not (_is_number(lim.get("count")) and lim["count"] >= 1):
                errs.append(f"{label}: limit count must be a number, 1 or more")
            if "once_per_source" in lim and not isinstance(lim["once_per_source"], bool):
                errs.append(f"{label}: limit once_per_source must be true or false")
    if "effects" in t:
        if not isinstance(t["effects"], list):
            errs.append(f"{label}: 'effects' must be a list")
        else:
            errs.extend(check_effects(t["effects"], label + ".effects", on in INTERCEPT_TRIGGERS))


def check_effects(effects, where, intercepting=False):
    """Validate a list of effects, labelling each by index."""
    errs = []
    for i, e in enumerate(effects):
        label = f"{where}[{i}]"
        if not isinstance(e, dict):
            errs.append(f"{label}: an effect must be an object, got {type(e).__name__}")
            continue
        errs.extend(check_effect(e, label, intercepting))
    return errs


# ── Shared fields ───────────────────────────────────────────────────────────
def _validate_shared(effect, where, errs, spell_ctx=NOT_SPELL):
    if spell_ctx != NOT_SPELL and "save" in effect:
        errs.append(f"{where}: a spell's save is the spell's own 'save', not an effect's")
    if "to" in effect and effect["to"] not in SELECTORS:
        errs.append(f"{where}: unknown 'to' '{effect['to']}' (approved: {_j(SELECTORS)})")

    if "nearest" in effect and not (_is_number(effect["nearest"]) and effect["nearest"] >= 1):
        errs.append(f"{where}: 'nearest' must be a number, 1 or more")
    if "chance" in effect:
        c = effect["chance"]
        if not _is_number(c) or c < 0 or c > 100:
            errs.append(f"{where}: 'chance' must be a number from 0 to 100, got {c}")

    if "save" in effect:
        s = effect["save"]
        if not isinstance(s, dict):
            errs.append(f"{where}: 'save' must be {{stat, tier}} or {{stat, dc}}")
        else:
            for k in s:
                if k not in SAVE_FIELDS:
                    errs.append(f"{where}: unknown save field '{k}' (approved: {_j(SAVE_FIELDS)})")
            if str(s.get("stat", "")).lower() not in SAVE_ATTRIBUTES:
                errs.append(f"{where}: save stat '{s.get('stat', '')}' is not an attribute")
            if "dc_stat" in s and str(s["dc_stat"]).lower() not in SAVE_ATTRIBUTES:
                errs.append(f"{where}: save dc_stat '{s['dc_stat']}' is not an attribute")
            if "dc" in s:
                if "tier" in s:
                    errs.append(f"{where}: a save has a 'tier' or a 'dc', not both")
                if "dc_stat" in s:
                    errs.append(f"{where}: a fixed 'dc' is not built on a dc_stat")
                if not _is_number(s["dc"]):
                    errs.append(f"{where}: save dc must be a number")
                if "dc_drop_per_pass" in s and not _is_number(s["dc_drop_per_pass"]):
                    errs.append(f"{where}: save dc_drop_per_pass must be a number")
            else:
                if "dc_drop_per_pass" in s:
                    errs.append(f"{where}: dc_drop_per_pass needs a fixed 'dc'")
                if s.get("tier", "") not in SAVE_TIERS:
                    errs.append(f"{where}: save tier '{s.get('tier', '')}' unknown "
                                f"(known: {_j(SAVE_TIERS)})")
    if "on_save" in effect:
        if effect["on_save"] not in ON_SAVE:
            errs.append(f"{where}: 'on_save' must be one of {_j(ON_SAVE)}")
        if "save" not in effect and spell_ctx != SPELL_SAVE:
            errs.append(f"{where}: 'on_save' without a 'save'")

    if "if" in effect:
        if not isinstance(effect["if"], list):
            errs.append(f"{where}: 'if' must be a list of conditions")
        else:
            for cond in effect["if"]:
                msg = _condition_error(cond)
                if msg:
                    errs.append(f"{where}: {msg}")

    if "scale" in effect:
        _validate_scale(effect["scale"], where, errs)

    if "splash" in effect:
        sp = effect["splash"]
        if not _is_number(sp) or isinstance(sp, bool) or int(sp) < 1 or float(sp) != float(int(sp)):
            errs.append(f"{where}: 'splash' is a whole number of tiles, 1 or more")

    if "bonus_vs" in effect:
        bv = effect["bonus_vs"]
        if not isinstance(bv, dict):
            errs.append(f"{where}: 'bonus_vs' must map creature tag to multiplier")
        else:
            for tag in bv:
                if tag not in CREATURE_TAGS:
                    errs.append(f"{where}: bonus_vs names unknown creature tag '{tag}'")
                if not _is_number(bv[tag]):
                    errs.append(f"{where}: bonus_vs['{tag}'] must be a number")

    if "cleared_by" in effect:
        if effect.get("op") != "modify" or effect.get("mode") != "damage":
            errs.append(f"{where}: 'cleared_by' is only valid on a modify with mode \"damage\"")
        _validate_cleared_by(effect["cleared_by"], where, errs)


def _validate_scale(scale, where, errs):
    if not isinstance(scale, dict):
        errs.append(f"{where}: 'scale' must be {{per, amount, cap}}")
        return
    per = scale.get("per", "")
    per_ok = per in SCALE_PER
    if not per_ok and isinstance(per, str) and per.startswith(SCALE_STATUS_STACK_PREFIX):
        per_ok = not _status_error(per[len(SCALE_STATUS_STACK_PREFIX):])
    if not per_ok:
        errs.append(f"{where}: scale.per '{per}' is not approved ({_j(SCALE_PER)}, "
                    f"or {SCALE_STATUS_STACK_PREFIX}<status>)")
    # A number, or any magnitude (10% of the recipient's max HP per stack).
    if isinstance(scale.get("amount"), dict):
        _validate_magnitude(scale, "amount", False, where + " scale", errs)
    elif not _is_number(scale.get("amount")):
        errs.append(f"{where}: scale.amount must be a number or a magnitude")
    if "cap" in scale and not _is_number(scale["cap"]):
        errs.append(f"{where}: scale.cap must be a number")


def _validate_cleared_by(lst, where, errs):
    if not isinstance(lst, list) or not lst:
        errs.append(f"{where}: 'cleared_by' must be a non-empty list")
        return
    for entry in lst:
        if not isinstance(entry, dict) or len(entry) != 1:
            errs.append(f"{where}: each cleared_by entry is a one-key object like {{\"rest\": \"full\"}}")
            continue
        kind = str(next(iter(entry)))
        arg = entry[kind]
        if kind == "rest":
            if arg not in REST_KINDS:
                errs.append(f"{where}: cleared_by rest '{arg}' unknown ({_j(REST_KINDS)})")
        elif kind == "heal":
            if not isinstance(arg, dict):
                errs.append(f"{where}: cleared_by heal takes {{school?, min_level?}}")
                continue
            for k in arg:
                if k not in ["school", "min_level"]:
                    errs.append(f"{where}: cleared_by heal has unknown key '{k}'")
            # Both "white" and "white_magic" are accepted, exactly as in GDScript.
            if "school" in arg and not (str(arg["school"]) + "_magic" in MAGIC_SCHOOLS
                                        or str(arg["school"]) in MAGIC_SCHOOLS):
                errs.append(f"{where}: cleared_by heal school '{arg['school']}' is not a magic school")
            if "min_level" in arg and not _is_number(arg["min_level"]):
                errs.append(f"{where}: cleared_by heal min_level must be a number")
        elif kind == "restore":
            if not isinstance(arg, str):
                errs.append(f"{where}: cleared_by restore takes a value path string")
            else:
                msg = _value_path_error(arg)
                if msg:
                    errs.append(f"{where}: cleared_by restore: {msg}")
        elif kind == "cleanse":
            if not isinstance(arg, dict) or set(arg) != {"category"}:
                errs.append(f"{where}: cleared_by cleanse takes {{\"category\": <status category>}}")
            elif not is_status_category(arg["category"]):
                errs.append(f"{where}: cleared_by cleanse category '{arg['category']}' unknown")
        else:
            errs.append(f"{where}: unknown cleared_by kind '{kind}' (approved: {_j(CLEARED_BY)})")


# ── Ops ─────────────────────────────────────────────────────────────────────
def _require(effect, fields, where, errs):
    for f in fields:
        if f not in effect:
            errs.append(f"{where}: {effect.get('op', '?')} effect needs '{f}'")


def _validate_op(op, effect, where, errs, spell_ctx=NOT_SPELL):
    if op == "damage":
        _require(effect, ["amount", "type"], where, errs)
        _validate_magnitude(effect, "amount", False, where, errs)
        if "type" in effect:
            _validate_damage_type(effect["type"], where, errs)
        if "plain" in effect and not isinstance(effect["plain"], bool):
            errs.append(f"{where}: damage 'plain' must be true or false")
        if "drain" in effect and not (_is_number(effect["drain"]) and effect["drain"] > 0):
            errs.append(f"{where}: damage 'drain' must be a percent above 0")
    elif op == "heal":
        _require(effect, ["amount"], where, errs)
        _validate_magnitude(effect, "amount", True, where, errs)
    elif op == "modify":
        _require(effect, ["value", "mode", "amount"], where, errs)
        _validate_modify(effect, where, errs)
        if "overflow_to" in effect and not (str(effect.get("value", "")).startswith("resource.")
                and effect.get("mode") == "drain" and str(effect["overflow_to"]) in ("hp", "mana", "stamina")):
            errs.append(f"{where}: overflow_to is a resource drain's: hp, mana or stamina")
    elif op == "status":
        _validate_status(effect, where, errs)
        _validate_magnitude(effect, "value", False, where, errs)
    elif op == "move":
        _require(effect, ["mode"], where, errs)
        if "mode" in effect and not (isinstance(effect["mode"], str)
                                     and effect["mode"] in REPOSITION_MODES):
            errs.append(f"{where}: move mode '{effect['mode']}' unknown ({_j(REPOSITION_MODES)})")
        if "per_spellpower" in effect and not _is_number(effect["per_spellpower"]):
            errs.append(f"{where}: move per_spellpower must be a number")
    elif op == "kill":
        if "immune" in effect:
            if not isinstance(effect["immune"], list):
                errs.append(f"{where}: kill 'immune' must be a list of creature tags")
            else:
                for tag in effect["immune"]:
                    if tag not in CREATURE_TAGS:
                        errs.append(f"{where}: kill immune names unknown creature tag '{tag}'")
    elif op == "grant":
        _validate_grant(effect, where, errs)
    elif op == "travel":
        if str(effect.get("how", "")) not in TRAVEL_HOW:
            errs.append(f"{where}: travel how '{effect.get('how', '')}' unknown ({_j(TRAVEL_HOW)})")
    elif op == "reveal":
        if str(effect.get("what", "")) not in REVEAL_WHAT:
            errs.append(f"{where}: reveal what '{effect.get('what', '')}' unknown ({_j(REVEAL_WHAT)})")
        _validate_magnitude(effect, "radius", False, where, errs)
        if "shape" in effect and effect["shape"] not in REVEAL_SHAPES:
            errs.append(f"{where}: reveal shape '{effect['shape']}' unknown ({_j(REVEAL_SHAPES)})")
    elif op == "first_of":
        # Done once (ONCE_WORLD_OPS): its branches name their own recipients.
        if "to" in effect:
            errs.append(f"{where}: first_of takes no 'to' (each branch's effects name theirs)")
        branches = effect.get("of")
        if not isinstance(branches, list) or not branches:
            errs.append(f"{where}: first_of needs 'of', a non-empty list of {{if?, effects}}")
        else:
            for i, b in enumerate(branches):
                if not isinstance(b, dict) or not isinstance(b.get("effects"), list):
                    errs.append(f"{where}.of[{i}]: a branch is {{if?, effects}}")
                    continue
                for k in b:
                    if k not in ("if", "effects"):
                        errs.append(f"{where}.of[{i}]: unknown branch field '{k}'")
                if "if" in b:
                    _validate_conditions(b["if"], f"{where}.of[{i}]", errs)
                for j, e in enumerate(b["effects"]):
                    if not isinstance(e, dict):
                        errs.append(f"{where}.of[{i}].effects[{j}]: must be an effect object")
                    else:
                        errs.extend(check_effect(e, f"{where}.of[{i}].effects[{j}]", False, spell_ctx))
    elif op == "calm":
        _require(effect, ["amount"], where, errs)
        _validate_magnitude(effect, "amount", False, where, errs)
    elif op == "purify_karma":
        _require(effect, ["skill", "tier"], where, errs)
        if "skill" in effect and str(effect["skill"]) not in SKILL_IDS:
            errs.append(f"{where}: purify_karma skill '{effect['skill']}' unknown")
        if "tier" in effect and not (_is_number(effect["tier"]) and 0 <= int(effect["tier"]) <= 3):
            errs.append(f"{where}: purify_karma tier is 0-3")
    elif op == "purge_trait":
        _require(effect, ["by"], where, errs)
        if not isinstance(effect.get("by"), list) or not effect["by"]:
            errs.append(f"{where}: purge_trait by is a list of {{skill, min?}}")
        else:
            for b in effect["by"]:
                if (not isinstance(b, dict) or str(b.get("skill", "")) not in SKILL_IDS
                        or not all(k in ("skill", "min") for k in b)
                        or ("min" in b and not _is_number(b["min"]))):
                    errs.append(f"{where}: purge_trait by entry {b} must be {{skill, min?}}")
        if "ease" in effect and not _is_number(effect["ease"]):
            errs.append(f"{where}: purge_trait ease must be a number")
    elif op == "count":
        _require(effect, ["name", "by"], where, errs)
        if "name" in effect and not str(effect["name"]).endswith("_count"):
            errs.append(f"{where}: a count's name ends in _count ('{effect['name']}')")
        _validate_magnitude(effect, "by", False, where, errs)
    elif op in ("repair", "teach_spell", "camp_event"):
        pass
    elif op == "improve_item":
        _require(effect, ["pct", "slots"], where, errs)
        if "pct" in effect and not (_is_number(effect["pct"]) and effect["pct"] > 0):
            errs.append(f"{where}: improve_item pct must be a number above 0")
        if not isinstance(effect.get("slots"), list) or not effect["slots"]:
            errs.append(f"{where}: improve_item slots is a non-empty list of equipment slots")
    elif op == "cure":
        _require(effect, ["kind", "skill"], where, errs)
        if "kind" in effect and effect["kind"] not in CURE_KINDS:
            errs.append(f"{where}: cure kind '{effect['kind']}' unknown ({_j(CURE_KINDS)})")
        if "skill" in effect and str(effect["skill"]) not in SKILL_IDS:
            errs.append(f"{where}: cure skill '{effect['skill']}' unknown")
        if "all" in effect and not isinstance(effect["all"], bool):
            errs.append(f"{where}: cure all must be true or false")
    elif op == "forage":
        _require(effect, ["skill"], where, errs)
        if "skill" in effect and str(effect["skill"]) not in SKILL_IDS:
            errs.append(f"{where}: forage skill '{effect['skill']}' unknown")
        if "per" in effect and not (_is_number(effect["per"]) and effect["per"] >= 1):
            errs.append(f"{where}: forage per must be a number, 1 or more")
    elif op == "affect_mob":
        if str(effect.get("what", "")) not in AFFECT_MOB_WHAT:
            errs.append(f"{where}: affect_mob what '{effect.get('what', '')}' unknown ({_j(AFFECT_MOB_WHAT)})")
    elif op == "summon":
        _require(effect, ["as"], where, errs)
        if "as" in effect and str(effect["as"]) not in SUMMON_TEMPLATES:
            errs.append(f"{where}: summon template '{effect['as']}' is not in summon_templates.json")
        c = effect.get("count")
        if "count" in effect and not (_is_number(c) or (isinstance(c, dict) and (
                ("base" in c and _is_number(c["base"]) and _is_number(c.get("per_spellpower", 0)))
                or (_is_number(c.get("min")) and _is_number(c.get("max")))))):
            errs.append(f"{where}: summon count must be a number, {{base, per_spellpower}} or {{min, max}}")
        if "duration" in effect and not (_is_number(effect["duration"]) or effect["duration"] == "spellpower"):
            errs.append(f"{where}: summon duration must be a number or \"spellpower\"")
        if "owner" in effect and effect["owner"] not in SUMMON_OWNERS:
            errs.append(f"{where}: summon owner '{effect['owner']}' unknown ({_j(SUMMON_OWNERS)})")
        if "from" in effect and effect["from"] not in SUMMON_FROM:
            errs.append(f"{where}: summon from '{effect['from']}' unknown ({_j(SUMMON_FROM)})")
        # A summon's budget follows a level (CombatManager.summon_budget): a
        # spell's own, else one the effect names (loose ends, Task 3).
        if "level" in effect and not (_is_number(effect["level"]) and 1 <= int(effect["level"]) <= 9):
            errs.append(f"{where}: summon level must be 1-9")
        elif "level" not in effect and spell_ctx == NOT_SPELL:
            errs.append(f"{where}: a summon outside a spell names its level (1-9)")
        if "budget_pct" in effect and not (_is_number(effect["budget_pct"]) and effect["budget_pct"] > 0):
            errs.append(f"{where}: summon budget_pct must be a number above 0")
    elif op == "attack":
        if effect.get("target", "source") not in ATTACK_TARGETS:
            errs.append(f"{where}: attack target '{effect.get('target', '')}' unknown ({_j(ATTACK_TARGETS)})")
        if "power_pct" in effect and not (_is_number(effect["power_pct"]) and effect["power_pct"] > 0):
            errs.append(f"{where}: attack power_pct must be a number above 0")
    elif op in ("negate", "reflect"):
        pass   # no fields: the hook that fired the trigger does the work
    elif op == "zone":
        _require(effect, ["zone"], where, errs)
        if "zone" in effect and str(effect["zone"]) not in ZONES:
            errs.append(f"{where}: zone '{effect['zone']}' is not in zones.json")
        if "sinks" in effect and not isinstance(effect["sinks"], bool):
            errs.append(f"{where}: zone 'sinks' must be true or false")
    elif op == "resurrect":
        _require(effect, ["tier"], where, errs)
        if "tier" in effect and str(effect["tier"]) not in RESURRECT_TIERS:
            errs.append(f"{where}: '{effect['tier']}' is not in Resurrection.TIERS, so nothing "
                        "performs it; the spell would report success and raise nobody")
        if "scope" in effect and str(effect["scope"]) not in RESURRECT_SCOPES:
            errs.append(f"{where}: resurrect scope '{effect['scope']}' unknown ({_j(RESURRECT_SCOPES)})")
        if "hp_pct" in effect and not _is_number(effect["hp_pct"]):
            errs.append(f"{where}: resurrect hp_pct must be a number")
        if "cleanse" in effect and not isinstance(effect["cleanse"], bool):
            errs.append(f"{where}: resurrect cleanse must be true or false")
    elif op == "pick_one":
        _validate_pick_one(effect, where, errs)
    elif op == "choose":
        options = effect.get("of")
        if not isinstance(options, list) or not options:
            errs.append(f"{where}: choose needs 'of', a non-empty list of {{label, effects}}")
        else:
            for i, o in enumerate(options):
                if not isinstance(o, dict) or not isinstance(o.get("label"), str) \
                        or not isinstance(o.get("effects"), list):
                    errs.append(f"{where}.of[{i}]: an option is {{label, effects}}")
                    continue
                for k in o:
                    if k not in ("label", "effects"):
                        errs.append(f"{where}.of[{i}]: unknown option field '{k}'")
                # Each option sits where the choose does (a cast's save reaches it).
                for j, e in enumerate(o["effects"]):
                    if not isinstance(e, dict):
                        errs.append(f"{where}.of[{i}].effects[{j}]: must be an effect object")
                    elif str(e.get("to", "target")) != "target":
                        # (an option reaches whoever the choose reaches)
                        errs.append(f"{where}.of[{i}].effects[{j}]: an option's effect reaches the choose's target ('to' may only be target)")
                    else:
                        errs.extend(check_effect(e, f"{where}.of[{i}].effects[{j}]", False, spell_ctx))
            if "default" in effect and not (_is_number(effect["default"]) and 0 <= effect["default"] < len(options)):
                errs.append(f"{where}: choose default must be the index of an option")
    elif op == "attune":
        adds = effect.get("adds", [])
        if not isinstance(adds, list):
            errs.append(f"{where}: attune adds must be a list of modify effects")
        else:
            for i, a in enumerate(adds):
                if not isinstance(a, dict) or a.get("op") != "modify":
                    errs.append(f"{where}.adds[{i}]: attune adds only modify effects")
                else:
                    errs.extend(check_effect(a, f"{where}.adds[{i}]"))
        if "school" in effect and not isinstance(effect["school"], str):
            errs.append(f"{where}: attune school must be a school name")
    elif op == "terrain":
        # One of four: lay a terrain, lift some (and the clouds), leave an
        # obstacle, or break some.
        modes = int("place" in effect) + int("clear" in effect or "clouds" in effect) \
            + int("obstacle" in effect) + int("break_obstacles" in effect) + int("topple" in effect)
        if modes != 1:
            errs.append(f"{where}: terrain needs one of 'place', 'clear'/'clouds', 'obstacle', 'break_obstacles', 'topple'")
        if "topple" in effect and effect["topple"] is not True:
            errs.append(f"{where}: terrain 'topple' must be true")
        if "hp" in effect and ("obstacle" not in effect or not (
                (_is_number(effect["hp"]) and effect["hp"] >= 1) or isinstance(effect["hp"], dict))):
            errs.append(f"{where}: terrain 'hp' is an obstacle's: a number of 1 or more, or a magnitude")
        if "value" in effect and ("place" not in effect or not _is_number(effect["value"])):
            errs.append(f"{where}: terrain 'value' is a laid terrain's strength: a number")
        if "aoe" in effect:
            _check_area(effect["aoe"], where + ".aoe", errs)
        if "obstacle" in effect and effect["obstacle"] not in OBSTACLE_NAMES:
            errs.append(f"{where}: obstacle '{effect['obstacle']}' unknown ({_j(OBSTACLE_NAMES)})")
        if "break_obstacles" in effect and not (_is_number(effect["break_obstacles"]) and effect["break_obstacles"] >= 1):
            errs.append(f"{where}: terrain 'break_obstacles' must be a number of 1 or more")
        if "place" in effect and effect["place"] not in TERRAIN_NAMES:
            errs.append(f"{where}: terrain '{effect['place']}' unknown ({_j(TERRAIN_NAMES)})")
        if "clear" in effect:
            if not isinstance(effect["clear"], list):
                errs.append(f"{where}: terrain 'clear' must be a list of terrain names")
            else:
                for t in effect["clear"]:
                    if t not in TERRAIN_NAMES:
                        errs.append(f"{where}: terrain '{t}' unknown ({_j(TERRAIN_NAMES)})")
        if "clouds" in effect and not isinstance(effect["clouds"], bool):
            errs.append(f"{where}: terrain 'clouds' must be true or false")
    elif op == "raise":
        if "hp_pct" in effect and not (_is_number(effect["hp_pct"]) and effect["hp_pct"] > 0):
            errs.append(f"{where}: raise hp_pct must be a number above 0")
    elif op == "action":
        if not (_is_number(effect.get("amount")) and effect["amount"] >= 1):
            errs.append(f"{where}: action amount must be a number, 1 or more")
        if "beyond_max" in effect and not isinstance(effect["beyond_max"], bool):
            errs.append(f"{where}: action beyond_max must be true or false")
    elif op == "strike":
        if "power_pct" in effect and not (_is_number(effect["power_pct"]) and effect["power_pct"] >= 0):
            errs.append(f"{where}: strike power_pct must be a number, 0 or more")
        for k in ("accuracy", "armor_ignore_pct", "resist_ignore_pct"):
            if k in effect and not _is_number(effect[k]):
                errs.append(f"{where}: strike {k} must be a number")
        if "hit" in effect and effect["hit"] not in STRIKE_HITS:
            errs.append(f"{where}: strike hit '{effect['hit']}' unknown ({_j(STRIKE_HITS)})")
        if "push" in effect:
            push = effect["push"]
            if not isinstance(push, dict) or not _is_number(push.get("tiles")):
                errs.append(f"{where}: strike push needs a number of tiles")
            else:
                for k in push:
                    if k not in ("tiles", "blocked_damage_bonus_pct", "blocked_damage"):
                        errs.append(f"{where}: strike push field '{k}' unknown")
    elif op == "imbue":
        if "spell" in effect and not isinstance(effect["spell"], str):
            errs.append(f"{where}: imbue spell must be a spell id")
    elif op == "chant":
        if not (_is_number(effect.get("advance")) and effect["advance"] >= 1):
            errs.append(f"{where}: chant advance must be a number, 1 or more")
    elif op == "corpse":
        _require(effect, ["action"], where, errs)
        if "action" in effect and effect["action"] not in CORPSE_ACTIONS:
            errs.append(f"{where}: corpse action '{effect['action']}' unknown ({_j(CORPSE_ACTIONS)})")


def _validate_pick_one(effect, where, errs):
    """EffectVocab._validate_pick_one: {op: pick_one, of: [effect ...]}."""
    members = effect.get("of")
    if not isinstance(members, list) or not members:
        errs.append(f"{where}: pick_one needs 'of', a non-empty list of effects")
        return
    for i, m in enumerate(members):
        label = f"{where}.of[{i}]"
        if not isinstance(m, dict):
            errs.append(f"{label}: a pick_one member must be an effect object")
            continue
        for k in PICK_ONE_MEMBER_REFUSED:
            if k in m:
                errs.append(f"{label}: '{k}' belongs on the pick_one group, not on a member")
        op = m.get("op", "")
        if op == "pick_one" or op in ("summon", "zone"):
            errs.append(f"{label}: a pick_one member cannot be a '{op}'")
            continue
        errs.extend(check_effect(m, label))


def _validate_modify(effect, where, errs):
    mode = effect.get("mode")
    if "mode" in effect and mode not in MODES_PY:
        errs.append(f"{where}: unknown mode '{mode}' (approved: {_j(MODES_PY)})")
    if "value" in effect:
        msg = _value_path_error(str(effect["value"]))
        if msg:
            errs.append(f"{where}: {msg}")
        elif mode in MODES_PY:
            path = str(effect["value"])
            if path.startswith(SUMMONS_PREFIX):
                path = path[len(SUMMONS_PREFIX):]
                if mode not in SUMMONS_MODES:
                    errs.append(f"{where}: a summons. value is held: mode '{mode}' is not one of "
                                f"{_j(SUMMONS_MODES)}")
            ns = path.split(".")[0]
            if mode not in MODES_BY_NAMESPACE[ns]:
                errs.append(f"{where}: mode '{mode}' is not allowed on {ns}. values "
                            f"(allowed: {_j(MODES_BY_NAMESPACE[ns])})")
            elif ns == "stat" and path.split(".")[1] in FLAT_ONLY_STATS \
                    and mode not in ("fortify", "drain"):
                errs.append(f"{where}: {effect['value']} is a number of points; only fortify "
                            "and drain change it")
            elif ns == "stat" and str(effect["value"]).split(".")[1] in MULTIPLY_ONLY_STATS \
                    and mode != "multiply":
                errs.append(f"{where}: {effect['value']} is a multiplier; only multiply changes it")
            elif ns == "affinity" and _reads_value(effect.get("amount"), str(effect["value"])):
                errs.append(f"{where}: a modify of {effect['value']} cannot read its amount "
                            f"from {effect['value']} itself")
    if "applies_to" in effect:
        at = effect["applies_to"]
        narrowed = str(effect.get("value", ""))
        if not (narrowed.startswith("propagation.") or narrowed in APPLIES_TO_STATS):
            errs.append(f"{where}: 'applies_to' is read only on a propagation. value or "
                        f"{_j(APPLIES_TO_STATS)}")
        if not isinstance(at, dict) or not at:
            errs.append(f"{where}: 'applies_to' must be an object like {{\"school\": \"air\"}}")
        else:
            for k in at:
                if k not in APPLIES_TO_KEYS:
                    errs.append(f"{where}: applies_to has unknown key '{k}' (approved: {_j(APPLIES_TO_KEYS)})")
            if "delivery" in at and at["delivery"] not in DELIVERY_KINDS:
                errs.append(f"{where}: applies_to delivery '{at['delivery']}' unknown ({_j(DELIVERY_KINDS)})")
            for_blows = "attack" in at or "weapon_type" in at
            if for_blows and ("school" in at or "tag" in at or "delivery" in at):
                errs.append(f"{where}: applies_to names a blow (attack, weapon_type) or a spell "
                            "(school, tag, delivery), not both")
            if for_blows and narrowed.split(".")[1:2] and narrowed.split(".")[1] not in ATTACK_PROPAGATIONS:
                errs.append(f"{where}: a weapon blow carries only {_j(ATTACK_PROPAGATIONS)}")
    _validate_magnitude(effect, "amount", False, where, errs)


def _reads_value(m, value):
    """EffectVocab._reads_value: does the magnitude borrow or pct_of `value`?"""
    if not isinstance(m, dict):
        return False
    for key in ("from", "pct_of"):
        if key not in m:
            continue
        src = str(m[key])
        if src == value:
            return True
        prefix = src.split(".")[0]
        if prefix in BORROW_UNIT_PREFIXES and src[len(prefix) + 1:] == value:
            return True
    return False


def _validate_status(effect, where, errs):
    _require(effect, ["action"], where, errs)
    action = effect.get("action", "")
    if "action" in effect and not (action == "apply" or action in STATUS_OPS):
        errs.append(f"{where}: status action '{action}' unknown (apply, {_j(STATUS_OPS)})")
        return
    if action == "apply":
        _require(effect, ["status"], where, errs)
        if "status" in effect and str(effect["status"]) != "event.statuses":
            msg = _status_error(str(effect["status"]))
            if msg:
                errs.append(f"{where}: {msg}")
    elif "action" in effect:
        _require(effect, ["select"], where, errs)
        sel = effect.get("select", {})
        if not isinstance(sel, dict):
            errs.append(f"{where}: 'select' must be {{names}} or {{tag}} plus optional count")
        else:
            names = sel.get("names", [])
            # GDScript would hit a runtime error iterating a non-list; fail loudly here.
            if not isinstance(names, list):
                errs.append(f"{where}: select 'names' must be a list of status names")
                names = []
            for n in names:
                msg = _status_error(str(n))
                if msg:
                    errs.append(f"{where}: select: {msg}")
            if "tag" in sel and str(sel["tag"]) not in STATUS_TAGS:
                errs.append(f"{where}: select: '{sel['tag']}' is neither a status name nor a "
                            "StatusOps.TAGS group, so it selects nothing")
            # The keys StatusOps reads off a selector; any other is silently ignored.
            for k in sel:
                if k not in ("names", "tag", "count", "duration_at_most"):
                    errs.append(f"{where}: select: '{k}' unknown (names, tag, count, duration_at_most)")
            # duration_at_most: only entries with at most that many turns left.
            if "duration_at_most" in sel:
                d = sel["duration_at_most"]
                if not (_is_number(d) and d >= 0 and float(d).is_integer()):
                    errs.append(f"{where}: select: duration_at_most must be a whole number of turns, 0 or more")
    # Fields one kind of status operation reads (EffectVocab._validate_status).
    for k in STATUS_TRANSFER_FIELDS:
        if k in effect:
            if action not in ("steal", "transfer") and not (action == "share" and k == "from"):
                errs.append(f"{where}: '{k}' is read only by a steal, transfer or share")
            elif effect[k] not in STATUS_ROLES:
                errs.append(f"{where}: {k} '{effect[k]}' unknown ({_j(STATUS_ROLES)})")
    # A share's cap and an amplify's factor (perks P2).
    if "max_duration" in effect and (action != "share" or not (
            _is_number(effect["max_duration"]) and effect["max_duration"] >= 1)):
        errs.append(f"{where}: 'max_duration' is a share's, a number 1 or more")
    if "factor" in effect and (action != "amplify" or not (
            _is_number(effect["factor"]) and effect["factor"] >= 2)):
        errs.append(f"{where}: 'factor' is an amplify's, a number 2 or more")
    for k in STATUS_CONVERT_FIELDS:
        if k in ("max_duration", "factor"):
            continue
        if k in effect and action != "convert":
            errs.append(f"{where}: '{k}' is read only by a convert")
    if action == "transfer" and "onto" not in effect:
        errs.append(f"{where}: a transfer needs 'onto' (who receives the statuses)")
    if action == "convert":
        if effect.get("into", "") not in STATUS_INTO:
            errs.append(f"{where}: convert 'into' must be one of {_j(STATUS_INTO)}")
        if not _is_number(effect.get("per_status")):
            errs.append(f"{where}: convert needs a number 'per_status'")
        if "radius" in effect and not _is_number(effect["radius"]):
            errs.append(f"{where}: convert radius must be a number")
        if "damage_type" in effect:
            _validate_damage_type(effect["damage_type"], where, errs)


def _validate_grant(effect, where, errs):
    """EffectVocab._validate_grant."""
    what = str(effect.get("what", ""))
    if what not in GRANT_FIELDS:
        errs.append(f"{where}: grant what '{what}' unknown ({_j(list(GRANT_FIELDS))})")
        return
    for k in effect:
        if k in OP_FIELDS["grant"] and k != "what" and k not in GRANT_FIELDS[what]:
            errs.append(f"{where}: a grant of {what} has no '{k}'")
    for k in GRANT_REQUIRED.get(what, []):
        if k not in effect:
            errs.append(f"{where}: a grant of {what} needs '{k}'")
    if what == "item" and ("id" in effect) == ("one_of" in effect):
        errs.append(f"{where}: a grant of item names its 'id' or a 'one_of' list, one of the two")
    if "one_of" in effect and (not isinstance(effect["one_of"], list) or not effect["one_of"]):
        errs.append(f"{where}: grant one_of is a non-empty list of item ids")
    if "count" in effect:
        if "one_of" not in effect:
            errs.append(f"{where}: grant count goes with one_of")
        _validate_magnitude(effect, "count", False, where, errs)
    if what == "charm":
        if not isinstance(effect.get("schools"), list) or not effect["schools"]:
            errs.append(f"{where}: a grant of charm names its 'schools'")
        for k in ("min", "middling_at"):
            if k in effect and not _is_number(effect[k]):
                errs.append(f"{where}: grant charm {k} must be a number")
    if "add" in effect and not _is_number(effect["add"]):
        errs.append(f"{where}: grant flag add must be a number")
    if "own" in effect and not isinstance(effect["own"], bool):
        errs.append(f"{where}: grant own must be true or false")
    if "amount" in effect:
        a = effect["amount"]
        tokens_ok = what in ("gold", "supply") and isinstance(a, str) and a in GRANT_TOKENS
        if isinstance(a, dict) and what in ("xp", "supply", "gold"):
            _validate_magnitude(effect, "amount", False, where, errs)
        elif not (_is_number(a) or tokens_ok):
            errs.append(f"{where}: grant amount must be a number"
                        + (" or one of " + _j(GRANT_TOKENS) if what in ("gold", "supply") else ""))
    if what == "supply" and "kind" in effect and effect["kind"] not in SUPPLY_KINDS:
        errs.append(f"{where}: supply kind '{effect['kind']}' unknown ({_j(SUPPLY_KINDS)})")
    if what == "karma" and "realm" in effect and str(effect["realm"]) not in WORLD_IDS:
        errs.append(f"{where}: karma realm '{effect['realm']}' unknown")
    if what == "quest" and not isinstance(effect.get("quest"), dict):
        errs.append(f"{where}: a quest grant's 'quest' is the quest definition (an object)")


def _validate_magnitude(effect, field, allow_full, where, errs):
    if field not in effect:
        return
    m = effect[field]
    if _is_number(m):
        return
    if isinstance(m, str):
        if not (allow_full and m == "full"):
            errs.append(f"{where}: '{field}' string '{m}' not allowed"
                        + ("" if allow_full else " (\"full\" is for heal only)"))
        return
    if not isinstance(m, dict):
        errs.append(f"{where}: '{field}' must be a number or a magnitude object")
        return
    keys = sorted(m.keys())
    if "live" in m:
        if not isinstance(m["live"], bool) or "pct_of" not in m:
            errs.append(f"{where}: {field} 'live' is true or false, on a pct_of")
        keys.remove("live")
    if keys == ["base", "per_spellpower"] or keys == ["base"]:
        if not (_is_number(m["base"]) and _is_number(m.get("per_spellpower", 0))):
            errs.append(f"{where}: {field} base/per_spellpower must be numbers")
    elif keys == ["max", "min"]:
        if not (_is_number(m["min"]) and _is_number(m["max"])) or m["min"] > m["max"]:
            errs.append(f"{where}: {field} {{min, max}} must be numbers with min <= max")
    elif "pct_of" in keys and "value" in keys and all(k in ("pct_of", "value", "round", "min") for k in keys):
        if "min" in m and not _is_number(m["min"]):
            errs.append(f"{where}: {field} pct_of min must be a number")
        if "round" in m and m["round"] not in ROUNDINGS:
            errs.append(f"{where}: {field} pct_of round '{m['round']}' unknown ({_j(ROUNDINGS)})")
        msg = _pct_of_error(str(m["pct_of"]))
        if msg:
            errs.append(f"{where}: {msg}")
        # The share may itself be borrowed (the Curse Devourer's average loss).
        if isinstance(m["value"], dict) and "from" in m["value"]:
            _validate_borrow(m["value"], field + " pct_of value", where, errs)
        elif not _is_number(m["value"]):
            errs.append(f"{where}: {field} pct_of value must be a number or a borrowed value")
    elif "from" in m:
        _validate_borrow(m, field, where, errs)
    else:
        errs.append(f"{where}: '{field}' object has keys {keys}; expected "
                    "{base, per_spellpower}, {pct_of, value}, {min, max} or {from, ...}")


def _validate_borrow(m, field, where, errs):
    """A borrowed magnitude {from, pct?, default?, add?, round?, min?}."""
    for k in m:
        if k not in BORROW_FIELDS:
            errs.append(f"{where}: {field} borrowed value has unknown key '{k}' "
                        f"(approved: {_j(BORROW_FIELDS)})")
    msg = borrow_source_error(str(m["from"]))
    if msg:
        errs.append(f"{where}: {msg}")
    # `pct` may itself be borrowed (Golden Armor's gold rate is its value).
    if isinstance(m.get("pct"), dict):
        if "from" not in m["pct"]:
            errs.append(f"{where}: {field} borrowed pct object must be {{from, ...}}")
        else:
            _validate_borrow(m["pct"], field + ".pct", where, errs)
    for k in ("pct", "default", "add", "min", "cap"):
        if k == "pct" and isinstance(m.get(k), dict):
            continue
        if k in m and not _is_number(m[k]):
            errs.append(f"{where}: {field} borrowed '{k}' must be a number")
    if "round" in m and m["round"] not in ROUNDINGS:
        errs.append(f"{where}: {field} borrowed round '{m['round']}' unknown ({_j(ROUNDINGS)})")
    if "or_from" in m:
        if not isinstance(m["or_from"], list):
            errs.append(f"{where}: {field} borrowed or_from is a list of sources")
        else:
            for src in m["or_from"]:
                other = borrow_source_error(str(src))
                if other:
                    errs.append(f"{where}: {other}")
    if "per" in m and not (_is_number(m["per"]) and m["per"] > 0):
        errs.append(f"{where}: {field} borrowed per must be a number above 0")
    if "chance_rest" in m and not isinstance(m["chance_rest"], bool):
        errs.append(f"{where}: {field} borrowed chance_rest is true or false")


def borrow_source_error(source):
    """Empty when a magnitude may borrow from `source`, otherwise the reason."""
    if source in BORROW_SOURCES:
        return ""
    prefix = source.split(".")[0]
    if prefix in BORROW_UNIT_PREFIXES and source.count(".") == 2:
        inner = source[len(prefix) + 1:]
        # A sheet's derived number (CombatStats.DERIVED): crafting yield ...
        if inner.split(".")[0] == "derived":
            return "" if inner.split(".")[1] in DERIVED else f"cannot borrow from '{source}': not a derived stat"
        if inner.split(".")[0] in UNREADABLE_NAMESPACES:
            return (f"cannot borrow from '{source}': a number cannot be read from a "
                    "group or from pressure")
        msg = _value_path_error(inner)
        return "" if not msg else f"borrowed from '{source}': {msg}"
    return (f"cannot borrow from '{source}' ({_j(BORROW_SOURCES)}, or "
            f"{'/'.join(BORROW_UNIT_PREFIXES)}.<value path>)")


def _validate_damage_type(t, where, errs):
    unknown = "'%s' is not in damage_types.json, so no resistance key can match it and the damage arrives unresisted"
    if isinstance(t, str):
        if t not in DAMAGE_TYPES:
            errs.append(f"{where}: {unknown % t}")
    elif isinstance(t, dict):
        total = 0.0
        for name in t:
            if str(name) not in DAMAGE_TYPES:
                errs.append(f"{where}: {unknown % name}")
            if not _is_number(t[name]):
                errs.append(f"{where}: damage split share for '{name}' must be a number")
            else:
                total += float(t[name])
        if not t or abs(total - 1.0) > 0.001:
            errs.append(f"{where}: damage split shares sum to {total}, must be 1")
    else:
        errs.append(f"{where}: damage 'type' must be a name or a {{type: share}} split")


# ── Names ───────────────────────────────────────────────────────────────────
def _value_path_error(path):
    """Empty string when `path` is a valid value path, otherwise the reason."""
    if path.startswith(SUMMONS_PREFIX):
        inner = path[len(SUMMONS_PREFIX):]
        if inner.split(".")[0] not in SUMMONS_NAMESPACES:
            return f"'{path}': summons. takes a {_j(SUMMONS_NAMESPACES)} value"
        return _value_path_error(inner)
    parts = path.split(".")
    # The one 3-word path: skills.element.<element>.
    if len(parts) == 3 and parts[0] == "skills" and parts[1] == "element":
        if parts[2] in ELEMENTS:
            return ""
        return f"unknown element '{parts[2]}' in '{path}' (approved: {_j(ELEMENTS)})"
    # The other 3-word path: propagation.<kind>.<number>.
    if len(parts) == 3 and parts[0] == "propagation":
        if parts[1] not in PROPAGATION_NUMBERS:
            return f"unknown propagation '{parts[1]}' in '{path}' (approved: {_j(list(PROPAGATION_NUMBERS))})"
        if parts[2] not in PROPAGATION_NUMBERS[parts[1]]:
            return f"'{parts[2]}' is not a number of {parts[1]} (approved: {_j(PROPAGATION_NUMBERS[parts[1]])})"
        return ""
    if parts[0] == "propagation":
        return f"value path '{path}' must look like propagation.<kind>.<number>"
    if len(parts) != 2:
        return f"value path '{path}' must look like namespace.name"
    ns, name = parts
    if ns not in NAMESPACES:
        return f"unknown namespace '{ns}' in '{path}' (approved: {_j(NAMESPACES)})"
    if ns == "attribute":
        if name not in ATTRIBUTES:
            return f"unknown attribute '{name}' in '{path}'"
    elif ns == "resource":
        if name not in RESOURCES:
            return f"unknown resource '{name}' in '{path}' (approved: {_j(RESOURCES)})"
    elif ns == "stat":
        if name not in STATS:
            return f"unknown stat '{name}' in '{path}' (approved: {_j(STATS)})"
    elif ns == "world":
        if name not in WORLD_VALUES:
            return f"unknown world value '{name}' in '{path}' (approved: {_j(WORLD_VALUES)})"
    elif ns == "skill":
        if not SKILL_IDS:
            return f"skills.json is not loaded, so '{path}' cannot be checked"
        if name not in SKILL_IDS:
            return f"unknown skill '{name}' in '{path}'"
    elif ns == "skills":
        if name not in SKILL_GROUP_CATEGORIES:
            return (f"unknown skill group '{name}' in '{path}' (approved: "
                    f"skills.element.<element>, {_j(SKILL_GROUP_CATEGORIES)})")
    elif ns == "attributes":
        if name != "all":
            return f"unknown attribute group '{name}' in '{path}' (approved: attributes.all)"
    elif ns in ("affinity", "pressure"):
        if name not in ELEMENTS:
            return f"unknown element '{name}' in '{path}' (approved: {_j(ELEMENTS)})"
    elif ns == "resist":
        # resist.<Status name> (stage 4): the % chance a status is shrugged off.
        if not (name in RESIST_GROUPS or name in DAMAGE_TYPES or name in AFFLICTIONS
                or name in DELIVERIES
                or name in STATUS_RESIST_GROUPS or not _status_error(name)):
            return (f"unknown resist '{name}' in '{path}' (a damage type, an affliction, "
                    f"a delivery ({_j(DELIVERIES)}), a status, or {_j(RESIST_GROUPS)})")
    return ""


def _pct_of_error(source):
    """pct_of names a value path, or target./caster. plus a CombatStats.DERIVED key."""
    for prefix in ("target.", "caster."):
        if source.startswith(prefix):
            key = source[len(prefix):]
            if key in DERIVED:
                return ""
            if key.startswith("sheet.") and key[len("sheet."):] in DERIVED:
                return ""
            return f"pct_of '{source}': '{key}' is not a derived stat"
    if source.split(".")[0] in UNREADABLE_NAMESPACES:
        return f"pct_of '{source}': a number cannot be read from a group or from pressure"
    return _value_path_error(source)


def _status_error(status_name):
    if not STATUS_NAMES:
        return f"statuses.json is not loaded, so '{status_name}' cannot be checked"
    if status_name not in STATUS_NAMES and not any(
            status_name.startswith(p) and len(status_name) > len(p) for p in ANONYMOUS_STATUS_PREFIXES):
        return f"status '{status_name}' is not in statuses.json"
    return ""


def _validate_conditions(conds, where, errs):
    """EffectVocab._validate_conditions: a list of conditions (an `if`)."""
    if not isinstance(conds, list):
        errs.append(f"{where}: 'if' must be a list of conditions")
        return
    for cond in conds:
        msg = _condition_error(cond)
        if msg:
            errs.append(f"{where}: {msg}")


def _condition_error(cond):
    """One entry of an `if` list. Empty string means valid."""
    if isinstance(cond, str):
        if _is_perk_condition(cond):
            return ""
        return f"unknown condition '{cond}'"
    if isinstance(cond, dict) and len(cond) == 1:
        key = str(next(iter(cond)))
        arg = str(cond[key])
        if key == "target_has":
            if arg in STATUS_TAGS or not _status_error(arg):
                return ""
            return f"target_has '{arg}' is neither a status nor a status tag"
        if key == "target_is":
            if arg in CREATURE_TAGS:
                return ""
            return f"target_is '{arg}' is not a creature tag"
        if key == "target_lacks":
            if arg in STATUS_TAGS or not _status_error(arg):
                return ""
            return f"target_lacks '{arg}' is neither a status nor a status tag"
        if key == "spell_school":
            if arg.lower() in SPELL_SCHOOLS:
                return ""
            return f"spell_school '{arg}' is not a school ({_j(SPELL_SCHOOLS)})"
        if key == "target_has_status":
            if not _status_error(arg):
                return ""
            return f"target_has_status '{arg}' is not a status"
        if key == "target_side":
            if arg in TARGET_SIDES:
                return ""
            return f"target_side '{arg}' must be one of {_j(TARGET_SIDES)}"
        if key in ("target_hp_at_most", "target_hp_above"):
            m = cond[key]
            if _is_number(m) or (isinstance(m, dict) and "base" in m and _is_number(m["base"])
                                 and _is_number(m.get("per_spellpower", 0))):
                return ""
            return f"{key} needs a number or {{base, per_spellpower}}"
        if key in ("target_hp_pct_at_most", "target_hp_pct_above"):
            if _is_number(cond[key]) and cond[key] >= 0:
                return ""
            return f"{key} needs a percentage"
        if key in ("skill_at_least", "supply_at_least", "flag_at_least", "count_at_least"):
            m = cond[key]
            if not isinstance(m, dict) or not m or not all(_is_number(v) for v in m.values()):
                return f"{key} needs {{name: number, ...}}"
            for name in m:
                if key == "skill_at_least" and str(name) not in SKILL_IDS:
                    return f"skill_at_least: unknown skill '{name}'"
                if key == "supply_at_least" and str(name) not in SUPPLY_KINDS:
                    return f"supply_at_least: unknown supply '{name}' ({_j(SUPPLY_KINDS)})"
            return ""
        if key == "has_unlock":
            if is_unlock(arg):
                return ""
            return f"has_unlock '{arg}' is not an unlock"
        if key == "stacks_at_least":
            if _is_number(cond[key]) and cond[key] >= 1:
                return ""
            return "stacks_at_least needs a number, 1 or more"
        if key in ("target_summoned_by_caster", "target_attacked_recently"):
            if isinstance(cond[key], bool):
                return ""
            return f"{key} needs true or false"
        if key == "caster_has_status":
            if not _status_error(arg):
                return ""
            return f"caster_has_status '{arg}' is not a status"
        if key == "target_within":
            if _is_number(cond[key]) and not isinstance(cond[key], bool) and cond[key] >= 0:
                return ""
            return "target_within needs a number of tiles, 0 or more"
        if key == "every_n_turns":
            if _is_number(cond[key]) and cond[key] >= 1:
                return ""
            return "every_n_turns needs a number of turns, 1 or more"
        if key == "target_had_recently":
            if not _status_error(arg):
                return ""
            return f"target_had_recently '{arg}' is not a status"
        if key == "target_in_terrain":
            if arg in TERRAIN_NAMES:
                return ""
            return f"target_in_terrain '{arg}' is not a terrain ({_j(TERRAIN_NAMES)})"
        if key == "units_near":
            u = cond[key]
            if not isinstance(u, dict) or str(u.get("side", "")) not in TARGET_SIDES + ["any"] \
                    or not _is_number(u.get("range")):
                return "units_near needs {side: ally|enemy|any, range, at_least?, at_most?, tag?}"
            for k in u:
                if k not in ("side", "range", "at_least", "at_most", "tag", "status"):
                    return f"units_near: unknown key '{k}'"
            if "status" in u and _status_error(str(u["status"])):
                return f"units_near: '{u['status']}' is not a status"
            for k in ("at_least", "at_most"):
                if k in u and not _is_number(u[k]):
                    return f"units_near {k} needs a number"
            return ""
        if key == "target_has_flag":
            return "" if arg in FLAGS else f"target_has_flag '{arg}' is not a flag"
        if key in ("source_fell", "spell_area", "blow_landed", "removed_any", "target_is_self", "blow_killed"):
            return "" if isinstance(cond[key], bool) else f"{key} needs true or false"
        if key == "stat_at_most":
            sm = cond[key]
            if not isinstance(sm, dict) or len(sm) != 1 or next(iter(sm)) not in STATS \
                    or not _is_number(next(iter(sm.values()))):
                return "stat_at_most needs {stat: amount}"
            return ""
        if key == "spell_did":
            return "" if arg in SPELL_DID else f"spell_did '{arg}' is not one of {_j(SPELL_DID)}"
        if key == "spell_damage_type":
            return "" if arg in DAMAGE_TYPES else f"spell_damage_type '{arg}' is not a damage type"
        if key == "spell_tag":
            return "" if isinstance(cond[key], str) and cond[key] else "spell_tag needs a tag name"
        if key == "summon_school":
            return "" if isinstance(cond[key], str) and cond[key] else "summon_school needs a school name"
        if key == "examined":
            return "" if isinstance(cond[key], bool) else "examined is true or false"
        if key == "round_at_most":
            return "" if _is_number(cond[key]) and cond[key] >= 1 else "round_at_most needs a round, 1 or more"
        if key in ("damage_at_least_pct_of_hp", "hits_on_target_at_least"):
            return "" if _is_number(cond[key]) and cond[key] > 0 else f"{key} needs a number above 0"
        if key == "source_has":
            return "" if not _status_error(arg) else f"source_has '{arg}' is not a status"
        if key == "has_resource":
            h = cond[key]
            if not isinstance(h, dict) or len(h) != 1 or next(iter(h)) not in ("mana", "stamina", "hp") \
                    or not _is_number(next(iter(h.values()))):
                return "has_resource needs {mana|stamina|hp: amount}"
            return ""
        if key in ("any_of", "against", "none_of"):
            if not isinstance(cond[key], list) or not cond[key]:
                return f"{key} needs a list of conditions"
            for c in cond[key]:
                inner = _condition_error(c)
                if inner:
                    return f"{key}: {inner}"
            return ""
        if key == "offhand_wielding":
            if arg in WEAPON_KINDS:
                return ""
            return f"offhand_wielding '{arg}' is not a weapon kind ({_j(WEAPON_KINDS)})"
        if key == "target_status_count":
            t = cond[key]
            if not isinstance(t, dict) or not isinstance(t.get("names", []), list) \
                    or not _is_number(t.get("at_least")):
                return "target_status_count needs {names?: [statuses], at_least} (no names: any status)"
            for n in t.get("names", []):
                if _status_error(str(n)):
                    return f"target_status_count: '{n}' is not a status"
            return ""
        return f"unknown condition form '{key}' (approved: {_j(CONDITION_KEYS)})"
    return f"a condition is a name or a one-key object, got {cond}"


# ── Auras and zones (stage 2b, Task 8) ──────────────────────────────────────
# Mirrors EffectVocab.validate_aura / validate_zone / _validate_inside_effect.

def _check_inside_effect(e, label, errs):
    """One effect of a while_inside list: a read-time modify or a per-turn op."""
    if not isinstance(e, dict):
        errs.append(f"{label}: an effect must be an object")
        return
    op = str(e.get("op", ""))
    if op != "modify":
        if op not in PER_TURN_OPS:
            errs.append(f"{label}: while_inside fires {_j(PER_TURN_OPS)} each turn; "
                        f"'{op}' is not one of them")
            return
        errs.extend(check_effect(e, label))
        return
    errs.extend(check_effect(e, label))
    if str(e.get("value", "")).split(".")[0] not in READ_TIME_NAMESPACES:
        errs.append(f"{label}: a while_inside modify is read where the number is used, so "
                    f"it changes {'/'.join(READ_TIME_NAMESPACES)}. values only")
    if str(e.get("mode", "")) not in READ_TIME_MODES:
        errs.append(f"{label}: a while_inside modify adds or multiplies ({_j(READ_TIME_MODES)})")
    if "if" in e:
        for c in (e["if"] if isinstance(e["if"], list) else [e["if"]]):
            if not isinstance(c, dict) and str(c) not in EMITTER_CONDITIONS:
                errs.append(f"{label}: a while_inside 'if' takes object conditions only, not '{c}'")
    for k in ("chance", "save", "on_save", "scale", "bonus_vs", "cleared_by"):
        if k in e:
            errs.append(f"{label}: '{k}' cannot work on a number that is read, not applied")
    m = e.get("amount", 0)
    if isinstance(m, dict):
        if "from" in m and str(m["from"]) not in READ_TIME_BORROWS:
            errs.append(f"{label}: a while_inside modify may borrow only {_j(READ_TIME_BORROWS)}")
        elif "pct_of" in m and not str(m["pct_of"]).startswith("target."):
            errs.append(f"{label}: a while_inside pct_of reads the recipient's own sheet (target.<stat>)")
        elif "from" not in m and "pct_of" not in m:
            errs.append(f"{label}: a while_inside modify's amount is a number, a status borrow or a pct_of")


DELIVERY_FIELDS = vocab_list("EffectVocab", "DELIVERY_FIELDS")
DELIVERY_KINDS = vocab_list("EffectVocab", "DELIVERY_KINDS")
PROPAGATIONS = vocab_list("EffectVocab", "PROPAGATIONS")
ATTACK_PROPAGATIONS = vocab_list("EffectVocab", "ATTACK_PROPAGATIONS")
PROPAGATION_FIELDS = vocab_dict("EffectVocab", "PROPAGATION_FIELDS")
PROPAGATION_NUMBERS = vocab_dict("EffectVocab", "PROPAGATION_NUMBERS")
APPLIES_TO_KEYS = vocab_list("EffectVocab", "APPLIES_TO_KEYS")
APPLIES_TO_STATS = vocab_list("EffectVocab", "APPLIES_TO_STATS")
STATUS_RESIST_GROUPS = vocab_list("EffectVocab", "STATUS_RESIST_GROUPS")
CASCADE_ON = vocab_list("EffectVocab", "CASCADE_ON")


def _check_delivery(d, where, errs):
    """Mirror of EffectVocab._validate_delivery."""
    if not isinstance(d, dict):
        errs.append(f"{where}: must be an object {{kind?, propagation?}}")
        return
    for k in d:
        if k not in DELIVERY_FIELDS:
            errs.append(f"{where}: unknown key '{k}' (approved: {_j(DELIVERY_FIELDS)})")
    if "kind" in d and d["kind"] not in DELIVERY_KINDS:
        errs.append(f"{where}: kind '{d['kind']}' is not built ({_j(DELIVERY_KINDS)})")
    prop = d.get("propagation", {})
    if not isinstance(prop, dict):
        errs.append(f"{where}: propagation must be an object")
        return
    for k in prop:
        if k not in PROPAGATIONS:
            errs.append(f"{where}: propagation '{k}' is not built ({_j(PROPAGATIONS)})")
    for kind, p in prop.items():
        if kind not in PROPAGATIONS:
            continue
        if kind == "return":
            if not isinstance(p, bool):
                errs.append(f"{where}: return must be true or false")
            continue
        if not isinstance(p, dict):
            errs.append(f"{where}: {kind} must be an object ({_j(PROPAGATION_FIELDS[kind])})")
            continue
        for k in p:
            if k not in PROPAGATION_FIELDS[kind]:
                errs.append(f"{where}: {kind} has unknown key '{k}'")
        for k in PROPAGATION_NUMBERS.get(kind, []):
            if k not in p:
                continue
            n = p[k]
            grows = isinstance(n, dict) and "base" in n and _is_number(n["base"]) \
                and _is_number(n.get("per_spellpower", 0))
            if not (_is_number(n) or (grows and k == "count")):
                errs.append(f"{where}: {kind}.{k} must be a number"
                            + (" or {base, per_spellpower}" if k == "count" else ""))
        if kind == "cascade" and p.get("on") not in CASCADE_ON:
            errs.append(f"{where}: cascade on '{p.get('on')}' unknown ({_j(CASCADE_ON)})")
        if kind == "linger" and str(p.get("zone", "")) not in ZONES:
            errs.append(f"{where}: linger zone '{p.get('zone', '')}' is not in zones.json")
        if "falloff" in p and _is_number(p["falloff"]) and not 0 <= p["falloff"] < 1:
            errs.append(f"{where}: chain falloff must be a number from 0 to below 1")


def check_item(item, where):
    """Mirror of EffectVocab.validate_item (stage 4)."""
    errs = []
    for k in item:
        if str(k).startswith("_"):
            continue
        if k in LEGACY_ITEM_FIELDS:
            errs.append(f"{where}: '{k}' is an old item field nothing reads any more")
        elif not (k in ITEM_BASE_FIELDS or k in ITEM_FIELDS or k in ITEM_PENDING_FIELDS):
            errs.append(f"{where}: unknown item field '{k}'")
    if "targeting" in item and item["targeting"] not in ITEM_TARGETINGS:
        errs.append(f"{where}: targeting '{item['targeting']}' unknown ({_j(ITEM_TARGETINGS)})")
    if "effects" in item:
        if not isinstance(item["effects"], list):
            errs.append(f"{where}: 'effects' must be a list")
        else:
            errs.extend(check_effects(item["effects"], where + ".effects"))
    if "area" in item:
        _check_area(item["area"], where + ".area", errs)
    if "technique" in item:
        if not isinstance(item["technique"], dict):
            errs.append(f"{where}: 'technique' must be an object")
        else:
            errs.extend(check_technique(item["technique"], where + ".technique"))
    if "range" in item and not (_is_number(item["range"]) and item["range"] >= 0):
        errs.append(f"{where}: range must be a number of tiles")
    if "status" in item:
        if not isinstance(item["status"], dict) or "name" in item["status"]:
            errs.append(f"{where}: 'status' must be a status definition without a name")
        else:
            errs.extend(check_status(dict(item["status"], name="item_status"), where + ".status"))
    worn = {"name": "worn"}
    for k in ("flags", "triggers", "periodic", "aura"):
        if k in item:
            worn[k] = item[k]
    if "while_equipped" in item:
        worn["while_active"] = item["while_equipped"]
        # Wearing holds a value while worn; it never harms one for good.
        if isinstance(item["while_equipped"], list):
            for e in item["while_equipped"]:
                if isinstance(e, dict) and e.get("op") == "modify" and e.get("mode") not in HOLD_MODES:
                    errs.append(f"{where}.while_equipped: mode '{e.get('mode')}' is not a hold "
                                f"({_j(HOLD_MODES)})")
    if len(worn) > 1:
        errs.extend(check_status(worn, where))
    if "grants_statuses" in item:
        if not isinstance(item["grants_statuses"], list):
            errs.append(f"{where}: grants_statuses must be a list of status names")
        else:
            for st in item["grants_statuses"]:
                msg = _status_error(str(st))
                if msg:
                    errs.append(f"{where}: grants_statuses: {msg}")
    return errs


UPGRADE_FIELDS = vocab_list("EffectVocab", "UPGRADE_FIELDS")
UNLOCKS = vocab_list("EffectVocab", "UNLOCKS")
UNLOCK_PREFIXES = vocab_list("EffectVocab", "UNLOCK_PREFIXES")
SHEET_CONDITIONS = vocab_list("EffectVocab", "SHEET_CONDITIONS")


def is_unlock(what):
    """Mirror of EffectVocab.is_unlock."""
    return what in UNLOCKS or any(what.startswith(p) and len(what) > len(p) for p in UNLOCK_PREFIXES)
SHEET_STATS = vocab_list("CombatStats", "DERIVED")


def check_sheet_modifies(lst, where, errs, allow_pressure=False):
    """Mirror of EffectVocab.validate_sheet_modifies."""
    if not isinstance(lst, list):
        errs.append(f"{where}: 'effects' must be a list of modifies")
        return
    for i, e in enumerate(lst):
        at = f"{where}.effects[{i}]"
        if not isinstance(e, dict) or e.get("op") != "modify":
            errs.append(f"{at}: a sheet effect must be a modify")
            continue
        value = str(e.get("value", ""))
        ns, _, name = value.partition(".")
        mode = str(e.get("mode", ""))
        if "if" in e:
            if not isinstance(e["if"], list):
                errs.append(f"{at}: a sheet modify's 'if' is a list")
            else:
                for c in e["if"]:
                    if str(c) not in SHEET_CONDITIONS:
                        errs.append(f"{at}: '{c}' is not a sheet condition ({_j(SHEET_CONDITIONS)}); "
                                    "a live condition belongs in while_active")
        if not _is_number(e.get("amount")):
            errs.append(f"{at}: a sheet modify's amount is a number")
        if ns == "stat":
            if name not in SHEET_STATS:
                errs.append(f"{at}: '{name}' is not a derived stat (CombatStats.DERIVED)")
            if mode not in ("fortify", "drain", "multiply"):
                errs.append(f"{at}: mode '{mode}' on a sheet stat (fortify, drain, multiply)")
        elif ns in ("attribute", "skill", "resist") or (allow_pressure and ns == "pressure"):
            msg = _value_path_error(value)
            if msg:
                errs.append(f"{at}: {msg}")
            if mode not in ("fortify", "drain"):
                errs.append(f"{at}: mode '{mode}' on a sheet {ns} (fortify, drain)")
        elif ns == "world":
            msg = _value_path_error(value)
            if msg:
                errs.append(f"{at}: {msg}")
            if mode not in MODES_BY_NAMESPACE["world"]:
                errs.append(f"{at}: mode '{mode}' on a world value ({_j(MODES_BY_NAMESPACE['world'])})")
        else:
            errs.append(f"{at}: '{value}' is not something a sheet sums")


def check_upgrade(up, where):
    """Mirror of EffectVocab.validate_upgrade."""
    errs = []
    for k in up:
        if k not in UPGRADE_FIELDS:
            errs.append(f"{where}: unknown upgrade field '{k}'")
    if "effects" in up:
        check_sheet_modifies(up["effects"], where, errs)
    fight = {"name": "upgrade"}
    for k in ("while_active", "triggers"):
        if k in up:
            fight[k] = up[k]
    if len(fight) > 1:
        errs.extend(check_status(fight, where))
    for u in up.get("unlocks", []):
        if not is_unlock(str(u)):
            errs.append(f"{where}: unknown unlock '{u}' ({_j(UNLOCKS)})")
    return errs


PERK_FIELDS = vocab_list("EffectVocab", "PERK_FIELDS")
PERK_FIGHT_FIELDS = vocab_list("EffectVocab", "PERK_FIGHT_FIELDS")


TECHNIQUE_FIELDS = vocab_list("EffectVocab", "TECHNIQUE_FIELDS")
TECHNIQUE_COSTS = vocab_list("EffectVocab", "TECHNIQUE_COSTS")
TECHNIQUE_USES = vocab_list("EffectVocab", "TECHNIQUE_USES")
TECHNIQUE_ACTIONS = vocab_list("EffectVocab", "TECHNIQUE_ACTIONS")


def check_technique(t, where):
    """Mirror of EffectVocab.validate_technique."""
    errs = []
    for k in t:
        if k not in TECHNIQUE_FIELDS:
            errs.append(f"{where}: unknown technique field '{k}' ({_j(TECHNIQUE_FIELDS)})")
    for k, v in (t.get("cost") or {}).items():
        if k not in TECHNIQUE_COSTS or not _is_number(v) or v < 0:
            errs.append(f"{where}: technique cost '{k}' must be one of {_j(TECHNIQUE_COSTS)}, a number 0 or more")
    for k in t.get("uses") or {}:
        if k not in TECHNIQUE_USES:
            errs.append(f"{where}: technique uses '{k}' unknown ({_j(TECHNIQUE_USES)})")
    if "action" in t and t["action"] not in TECHNIQUE_ACTIONS:
        errs.append(f"{where}: technique action '{t['action']}' unknown ({_j(TECHNIQUE_ACTIONS)})")
    if "requires_weapon" in t and not isinstance(t["requires_weapon"], bool):
        errs.append(f"{where}: requires_weapon is true or false")
    if "requires" in t:
        if not isinstance(t["requires"], list):
            errs.append(f"{where}: requires must be a list of conditions")
        else:
            for cond in t["requires"]:
                bad = _condition_error(cond)
                if bad:
                    errs.append(f"{where}: requires: {bad}")
    for key, d in (t.get("statuses") or {}).items():
        if not isinstance(d, dict):
            errs.append(f"{where}: statuses.{key} must be a status definition")
            continue
        errs.extend(check_status(dict(d, name=f"technique:{where}.{key}"), f"{where}.statuses.{key}"))
    as_spell = {k: t[k] for k in ("target", "area", "save", "effects", "delivery") if k in t}
    errs.extend(check_spell(as_spell, where))
    return errs


def check_perk(perk, where):
    """Mirror of EffectVocab.validate_perk."""
    errs = []
    if "technique" in perk:
        if not isinstance(perk["technique"], dict):
            errs.append(f"{where}: 'technique' must be an object")
        else:
            errs.extend(check_technique(perk["technique"], where + ".technique"))
    for k in perk:
        if k not in PERK_FIELDS:
            errs.append(f"{where}: unknown perk field '{k}'")
    if "effects" in perk:
        check_sheet_modifies(perk["effects"], where, errs)
    fight = {"name": "perk"}
    for k in PERK_FIGHT_FIELDS:
        if k in perk:
            fight[k] = perk[k]
    if len(fight) > 1:
        errs.extend(check_status(fight, where))
    for u in perk.get("unlocks", []):
        if not is_unlock(str(u)):
            errs.append(f"{where}: unknown unlock '{u}' ({_j(UNLOCKS)})")
    return errs


LEGACY_TRAIT_FIELDS = vocab_list("EffectVocab", "LEGACY_TRAIT_FIELDS")


def check_trait(t, where):
    """Mirror of EffectVocab.validate_trait."""
    errs = [f"{where}: '{k}' is retired (use effects)" for k in LEGACY_TRAIT_FIELDS if k in t]
    if "effects" in t:
        check_sheet_modifies(t["effects"], where, errs, allow_pressure=True)
    return errs


def check_spell(spell, where):
    """Validate one spells.json entry in the migrated shape (spec 4.3).

    Mirror of EffectVocab.validate_spell. Overworld fields are tolerated; an
    old block (LEGACY_SPELL_FIELDS) fails, since nothing reads it any more, and
    so does any other unknown key. A spell may carry a `save` that no effect
    reads."""
    errs = []
    for k in spell:
        if str(k).startswith("_"):
            continue
        if k in LEGACY_SPELL_FIELDS:
            errs.append(f"{where}: '{k}' is an old spell block that nothing reads any more "
                        "(tools/migrate_spells.py turns it into effects)")
        elif k not in SPELL_FIELDS:
            errs.append(f"{where}: unknown spell field '{k}' (approved: {_j(SPELL_FIELDS)})")

    if "cost" in spell:
        cost = spell["cost"]
        if not isinstance(cost, dict):
            errs.append(f"{where}: 'cost' must be an object like {{\"mana\": 40}}")
        else:
            for k in cost:
                if k not in COST_FIELDS:
                    errs.append(f"{where}: unknown cost '{k}' (approved: {_j(COST_FIELDS)})")
            if "mana" in cost and (not _is_number(cost["mana"]) or cost["mana"] < 0):
                errs.append(f"{where}: cost.mana must be a number, 0 or more")

    if "target" in spell:
        _check_target(spell["target"], where + ".target", errs)
    # `requires`: conditions on the caster, as a technique's.
    if "requires" in spell:
        if not isinstance(spell["requires"], list):
            errs.append(f"{where}: requires must be a list of conditions")
        else:
            for cond in spell["requires"]:
                bad = _condition_error(cond)
                if bad:
                    errs.append(f"{where}: requires: {bad}")
    if "delivery" in spell:
        _check_delivery(spell["delivery"], where + ".delivery", errs)
        dl = spell["delivery"] if isinstance(spell["delivery"], dict) else {}
        kind = str(dl.get("kind", "instant"))
        aim = str((spell.get("target") or {}).get("type", ""))
        if kind in ("bolt", "touch") and aim != "single":
            errs.append(f"{where}.delivery: a {kind} needs a single target, not '{aim}'")
        if kind == "beam" and str((spell.get("area") or {}).get("shape", "")) != "line":
            errs.append(f"{where}.delivery: a beam needs a line area")
    if "area" in spell:
        _check_area(spell["area"], where + ".area", errs)
    if "duration" in spell:
        _check_spell_duration(spell["duration"], where + ".duration", errs)

    has_save = "save" in spell
    if has_save:
        _check_spell_save(spell["save"], where + ".save", errs)

    if "world_effects" in spell:
        if not isinstance(spell["world_effects"], list):
            errs.append(f"{where}: 'world_effects' must be a list")
        else:
            for i, e in enumerate(spell["world_effects"]):
                errs.extend(check_effect(e, f"{where}.world_effects[{i}]"))
    if "effects" in spell:
        effects = spell["effects"]
        if not isinstance(effects, list):
            errs.append(f"{where}: 'effects' must be a list")
        else:
            ctx = SPELL_SAVE if has_save else SPELL_NO_SAVE
            for i, e in enumerate(effects):
                label = f"{where}.effects[{i}]"
                if not isinstance(e, dict):
                    errs.append(f"{label}: an effect must be an object")
                else:
                    errs.extend(check_effect(e, label, False, ctx))
                    # The cast adds the spellpower bonus to a spell's damage
                    # (SpellPipeline.damage), so its amount is the bare base.
                    amount = e.get("amount")
                    if e.get("op") == "damage" and isinstance(amount, dict) and "per_spellpower" in amount:
                        errs.append(f"{label}: a spell's damage amount is the bare base; the cast "
                                    "adds the spellpower bonus itself, so per_spellpower would count it twice")
    return errs


def _check_target(t, where, errs):
    if not isinstance(t, dict):
        errs.append(f"{where}: must be an object")
        return
    for k in t:
        if k not in TARGET_FIELDS:
            errs.append(f"{where}: unknown target field '{k}' (approved: {_j(TARGET_FIELDS)})")
    if "type" not in t:
        errs.append(f"{where}: needs a 'type'")
    elif t["type"] not in TARGET_TYPES:
        errs.append(f"{where}: unknown target type '{t['type']}' (approved: {_j(TARGET_TYPES)})")
    if "eligible" in t and t["eligible"] not in TARGET_ELIGIBLE:
        errs.append(f"{where}: unknown eligible '{t['eligible']}' (approved: {_j(TARGET_ELIGIBLE)})")
    if "aim_holds" in t and t["aim_holds"] not in TARGET_AIM_HOLDS:
        errs.append(f"{where}: aim_holds must be one of {_j(TARGET_AIM_HOLDS)}")
    if "map" in t:
        m = t["map"]
        if not isinstance(m, dict) or str(m.get("aim", "")) not in MAP_AIMS:
            errs.append(f"{where}: map must be {{aim: {'|'.join(MAP_AIMS)}, range?}}")
    if "range" in t:
        r = t["range"]
        if not (_is_number(r) and r >= 0) and not (isinstance(r, str) and r in TARGET_RANGE_WORDS):
            errs.append(f"{where}: range must be a number of tiles or one of {_j(TARGET_RANGE_WORDS)}")


def _check_area(a, where, errs):
    """An `area` block (a spell's or a zone's): shape, size, origin, width."""
    if not isinstance(a, dict):
        errs.append(f"{where}: must be an object")
        return
    for k in a:
        if k not in AREA_FIELDS:
            errs.append(f"{where}: unknown area field '{k}' (approved: {_j(AREA_FIELDS)})")
    if "shape" not in a:
        errs.append(f"{where}: needs a 'shape'")
    elif a["shape"] not in AREA_SHAPES:
        errs.append(f"{where}: unknown area shape '{a['shape']}' (approved: {_j(AREA_SHAPES)})")
    if "size" in a:
        sz = a["size"]
        if not _is_number(sz) and not (isinstance(sz, str) and sz in AREA_SIZE_WORDS):
            errs.append(f"{where}: size must be a number or {_j(AREA_SIZE_WORDS)}")
    if "origin" in a and a["origin"] not in AREA_ORIGINS:
        errs.append(f"{where}: unknown origin '{a['origin']}' (approved: {_j(AREA_ORIGINS)})")
    if "width" in a and not _is_number(a["width"]):
        errs.append(f"{where}: width must be a number")
    if "safe_center" in a and not isinstance(a["safe_center"], bool):
        errs.append(f"{where}: safe_center must be true or false")


def _check_spell_duration(d, where, errs):
    if _is_number(d):
        if d < 0:
            errs.append(f"{where}: duration cannot be negative")
    elif not (isinstance(d, str) and d in DURATION_WORDS):
        errs.append(f"{where}: duration must be a number or one of {_j(DURATION_WORDS)}")


def _check_spell_save(s, where, errs):
    if not isinstance(s, dict):
        errs.append(f"{where}: must be {{stat, tier}}")
        return
    for k in s:
        if k not in SPELL_SAVE_FIELDS:
            errs.append(f"{where}: unknown save field '{k}' (approved: {_j(SPELL_SAVE_FIELDS)})")
    if "dc_stat" in s and str(s["dc_stat"]).lower() not in SAVE_STATS:
        errs.append(f"{where}: save dc_stat '{s['dc_stat']}' is not an attribute (approved: {_j(SAVE_STATS)})")
    if str(s.get("stat", "")).lower() not in SAVE_STATS:
        errs.append(f"{where}: save stat '{s.get('stat', '')}' is not an attribute (approved: {_j(SAVE_STATS)})")
    if "tier" in s and s["tier"] not in VOCAB_SAVE_TIERS:
        errs.append(f"{where}: save tier '{s['tier']}' unknown (approved: {_j(VOCAB_SAVE_TIERS)})")
    if "dc" in s and (not _is_number(s["dc"]) or "tier" in s or "dc_stat" in s):
        errs.append(f"{where}: save dc is a fixed number, instead of tier and dc_stat")
    if "rolls" in s and not (_is_number(s["rolls"]) and s["rolls"] >= 1):
        errs.append(f"{where}: save rolls must be a number, 1 or more")


def check_aura(d, where):
    """Validate one auras.json definition; returns error strings."""
    errs = []
    for k in d:
        if not str(k).startswith("_") and k not in AURA_FIELDS:
            errs.append(f"{where}: unknown aura field '{k}' (approved: {_j(AURA_FIELDS)})")
    if "affects" in d and d["affects"] not in AURA_AFFECTS:
        errs.append(f"{where}: aura affects '{d['affects']}' unknown ({_j(AURA_AFFECTS)})")
    if "radius" in d and not _is_number(d["radius"]):
        errs.append(f"{where}: aura radius must be a number")
    effects = d.get("while_inside", [])
    if not isinstance(effects, list) or not effects:
        errs.append(f"{where}: an aura needs a non-empty 'while_inside' list of effects")
        return errs
    for i, e in enumerate(effects):
        label = f"{where}.while_inside[{i}]"
        if isinstance(e, dict) and "to" in e:
            errs.append(f"{label}: an aura's effect has no 'to'; the aura's affects and radius decide")
        _check_inside_effect(e, label, errs)
    return errs


def check_zone(d, where):
    """Validate one zones.json definition; returns error strings."""
    errs = []
    count = 0
    for k in d:
        if not str(k).startswith("_") and k not in ZONE_FIELDS:
            errs.append(f"{where}: unknown zone field '{k}' (approved: {_j(ZONE_FIELDS)})")
    if "affects" in d and d["affects"] not in ZONE_AFFECTS:
        errs.append(f"{where}: zone affects '{d['affects']}' unknown ({_j(ZONE_AFFECTS)})")
    if "drift" in d and d["drift"] not in ZONE_DRIFTS:
        errs.append(f"{where}: zone drift '{d['drift']}' unknown")
    if "pair" in d and d["pair"] not in ZONE_PAIR_ROLES:
        errs.append(f"{where}: zone pair '{d['pair']}' unknown")
    if "area" in d:
        _check_area(d["area"], f"{where}.area", errs)
    if "duration" in d:
        _check_spell_duration(d["duration"], f"{where}.duration", errs)
    for trigger in ZONE_TRIGGERS:
        if trigger not in d:
            continue
        effects = d[trigger]
        if not isinstance(effects, list):
            errs.append(f"{where}.{trigger} must be a list of effects")
            continue
        count += len(effects)
        for i, e in enumerate(effects):
            label = f"{where}.{trigger}[{i}]"
            if not isinstance(e, dict):
                errs.append(f"{label}: an effect must be an object")
                continue
            op = str(e.get("op", ""))
            if "to" in e and e["to"] not in ZONE_SELECTORS:
                errs.append(f"{label}: a zone effect's 'to' is one of {_j(ZONE_SELECTORS)}")
            if op in POSITION_OPS and "to" in e:
                errs.append(f"{label}: a {op} happens once at the tile; give the zone an "
                            "'affects' instead of a 'to'")
            if op == "summon" and e.get("from", "") == "corpse" and trigger != "on_death_inside":
                errs.append(f"{label}: summon from 'corpse' only means something in on_death_inside")
            if str(e.get("value", "")) == "stat.max_hp":
                errs.append(f"{label}: a zone cannot change stat.max_hp (nothing refreshes it "
                            "when the zone moves or ends)")
            if trigger == "while_inside":
                _check_inside_effect(e, label, errs)
                continue
            errs.extend(check_effect(e, label))
            if op == "modify" and str(e.get("mode", "")) in ("fortify", "drain", "set", "multiply"):
                errs.append(f"{label}: a lasting modify in {trigger} would never be released; "
                            "put it in while_inside")
    # A gate end does its work by being stepped on (pair: gate).
    if count == 0 and str(d.get("pair", "")) != "gate" and not d.get("hides_traps"):
        errs.append(f"{where}: a zone with no effects under any trigger does nothing")
    return errs
