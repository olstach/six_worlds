#!/usr/bin/env python3
"""Move resources/data/spells.json onto the effect shape (stage 3a, Task 4).

A spell used to say what it did with about thirty named blocks (`damage` +
`damage_type`, `heal`, `statuses_caused`, `aoe`, `save_type`,
`on_failed_save`, `push` ...), each with its own reader in
CombatManager._apply_spell_effects. In the new shape a spell is a container of
effects, like a status (spec section 4.3):

    "fireball": {"name": "Fireball", ..., "cost": {"mana": 75},
                 "target": {"type": "aoe", "eligible": "enemy"},
                 "area": {"shape": "circle", "size": 2, "origin": "target"},
                 "effects": [
                   {"op": "damage", "amount": 45, "type": "fire"},
                   {"op": "status", "action": "apply", "status": "Burning",
                    "duration": "spellpower"}]}

TODAY'S NUMBERS ARE KEPT. tools/fixtures/spell_baseline.json records what
every spell did before this script ran, and verify_spells.tscn casts every
spell again and compares. The mapping, block by block (the effects come out in
the order the old reader handled the blocks, because that order is part of
what a cast does: the slam of a push uses the spell's damage type, a save is
rolled after the damage lands, and so on):

  mana_cost         -> cost {mana}
  damage + damage_type -> {op: damage, amount, type}; a null or 0 damage is no
                       effect (the old reader skipped it). Formulas:
                         spellpower x m      -> amount {from: caster.stat.spellpower, pct: m*100}
                         target_max_hp_pct p -> amount {pct_of: target.max_hp, value: p}
                         status_stacks       -> amount 0 + scale {per: status_stack:<s>,
                                                amount: per_stack}, then (consumes) a
                                                status remove of <s>
  push              -> {op: move, mode: push, tiles, blocked_damage, ...}
  reposition (at a target, the caster moves) -> {op: move, mode: behind|adjacent|swap}
  scatter           -> {op: move, mode: scatter, tiles: range}
  heal              -> {op: heal, amount} ("full" stays "full"; null is nothing)
  statuses_caused   -> {op: status, action: apply, status, duration: <spell duration>}
  on_enemies / on_allies -> the same, with `if: [{target_side: enemy|ally}]`;
                       a branch with its own save_type gets on_save: fail and
                       gives the spell its `save`
  save_type / save_tier -> save {stat, tier}
  on_failed_save / on_passed_save -> effects with on_save fail / pass:
                         statuses             -> status apply
                         random_one_of        -> {op: pick_one, of: [status apply ...]}
                         damage_pct_of_max_hp -> plain damage {pct_of: target.max_hp}
                                                (no spellpower, as before)
                         instant_kill         -> {op: kill}
  resource_ops (transfer) -> {op: modify, value: resource.<r>, mode: absorb}, one
                       per term of the old amount (pct_of_current, per_spellpower)
  statuses_removed  -> {op: status, action: remove, select} (StatusOps'
                       selector_from_removed_list: names, or a tag)
  resurrection      -> {op: resurrect, tier, hp_pct, scope, cleanse}
  status_ops        -> {op: status, action: remove|steal|transfer|convert, ...}
                       (`to` of a transfer becomes `onto`; `on` is the recipient)
  summon (+ summon_count) -> {op: summon, as, count} (placed at the aimed tile)
  zone              -> {op: zone, zone, duration: <spell duration>} (placed)
  reposition (self) -> {op: move, to: caster, mode: teleport, tiles: range} (placed)
  aoe               -> area {shape, size, origin, width?, safe_center?}:
                         base_size / radius -> size ("battlefield_width" -> "battlefield")
                         origin             -> the anchor the engine USED: an
                                               explicit origin, else caster for
                                               around_caster or a caster-centred
                                               target block, else target
                         upgradeable / upgrade_scaling -> upgrades (data only)
                         centered_on / from_caster / note -> notes, when they say
                                               something the engine does not do
  range (top level) -> target.range
  enemy_only        -> the tag "enemy_only" (it says who may LEARN the spell)
  damage_per_turn, cost_modifier, damage_modifier, aura -> removed; nothing
                       read them. The spell gets a notes line "Unbuilt: ...".
  duration "permanent_until_used" -> removed (nothing read it; notes)

Re-runnable and idempotent: it only acts on the old blocks it finds, so a
migrated spell comes back unchanged.

Usage:
    python3 tools/migrate_spells.py           dry run: says what would change
    python3 tools/migrate_spells.py --write   rewrites spells.json

After --write run `python3 tools/content_sync.py --write`.
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPELLS = os.path.join(ROOT, "resources", "data", "spells.json")

# StatusOps.TAGS: the group words a statuses_removed list may use.
STATUS_TAGS = ["all_negative", "negative", "positive", "mental_negative", "magical"]

# The blocks that become something else. Anything not listed is copied as is.
LEGACY = [
    "mana_cost", "damage", "damage_type", "heal", "statuses_caused", "statuses_removed",
    "status_ops", "resource_ops", "aoe", "save_type", "save_tier", "on_failed_save",
    "on_passed_save", "on_allies", "on_enemies", "requires_status", "summon",
    "summon_count", "zone", "push", "reposition", "scatter", "resurrection", "aura",
    "enemy_only", "range", "damage_per_turn", "cost_modifier", "damage_modifier",
]

# Where the new keys go: right after `tags`, in this order.
NEW_KEYS = ["cost", "target", "area", "save", "duration", "effects", "upgrades"]


def _note(notes, text):
    if text not in notes:
        notes.append(text)


def _status_apply(name, duration):
    e = {"op": "status", "action": "apply", "status": name}
    if duration is not None:
        e["duration"] = duration
    return e


def _damage_effect(sp, notes):
    """The spell's own damage, and what must follow it (a consumed status)."""
    raw = sp.get("damage")
    dtype = sp.get("damage_type", "physical")
    if raw is None:
        return []
    if isinstance(raw, (int, float)):
        return [] if raw <= 0 else [{"op": "damage", "amount": raw, "type": dtype}]
    formula = raw.get("formula")
    if formula == "spellpower":
        # SpellDamage: caster.get_spellpower() * multiplier, plus the cast's bonus.
        pct = round(float(raw.get("multiplier", 1.0)) * 100)
        return [{"op": "damage", "amount": {"from": "caster.stat.spellpower", "pct": pct},
                 "type": dtype}]
    if formula == "target_max_hp_pct":
        return [{"op": "damage", "amount": {"pct_of": "target.max_hp",
                                            "value": raw.get("percent", 0)},
                 "type": dtype}]
    if formula == "status_stacks":
        status = raw["status"]
        out = [{"op": "damage", "amount": 0, "type": dtype,
                "scale": {"per": "status_stack:" + status, "amount": raw.get("per_stack", 0)}}]
        if raw.get("consumes"):
            out.append({"op": "status", "action": "remove", "select": {"names": [status]}})
        return out
    sys.exit(f"spell '{sp.get('name')}': damage formula {raw} has no mapping")


def _move_push(push):
    e = {"op": "move", "mode": "push"}
    for k in ("tiles", "blocked_damage", "variance", "direction", "per_spellpower"):
        if k in push:
            e[k] = push[k]
    extra = set(push) - {"tiles", "blocked_damage", "variance", "direction", "per_spellpower"}
    if extra:
        sys.exit(f"push block has keys with no mapping: {sorted(extra)}")
    return e


def _area(sp, notes):
    aoe = sp["aoe"]
    target = sp.get("target", {})
    shape = aoe.get("type", "circle")
    area = {"shape": shape}
    size = aoe.get("size", aoe.get("base_size", aoe.get("radius")))
    if isinstance(size, str):
        if size != "battlefield_width":
            sys.exit(f"aoe size word '{size}' has no mapping")
        size = "battlefield"
    if size is not None:
        area["size"] = size
    # The anchor CombatManager.get_spell used: these words inside `aoe`
    # (centered_on, from_caster) were never read, so they are not the origin.
    if "origin" in aoe:
        origin = aoe["origin"]
    elif shape == "around_caster" or target.get("origin") == "caster" \
            or target.get("centered_on") == "caster":
        origin = "caster"
    else:
        origin = "target"
    area["origin"] = origin
    for k in ("width", "safe_center"):
        if k in aoe:
            area[k] = aoe[k]
    centred = aoe.get("centered_on")
    if centred is not None and centred != origin:
        _note(notes, f"The area was written as centred on the {centred} (aoe.centered_on), "
                     f"which nothing read: the engine anchors it at the {origin}, and so "
                     "does `area` (3b).")
    if aoe.get("from_caster"):
        _note(notes, "The line was written as starting from the caster (aoe.from_caster), "
                     f"which nothing read: the engine anchors it at the {origin}, and so "
                     "does `area` (3b).")
    if "note" in aoe:
        _note(notes, "Area note: " + str(aoe["note"]))
    upgrades = {k: aoe[k] for k in ("upgradeable", "upgrade_scaling") if k in aoe}
    extra = set(aoe) - {"type", "size", "base_size", "radius", "origin", "width", "safe_center",
                        "centered_on", "from_caster", "note", "upgradeable", "upgrade_scaling"}
    if extra:
        sys.exit(f"aoe block has keys with no mapping: {sorted(extra)}")
    return area, upgrades


def _branch_effects(branch, on_save, duration, dtype):
    out = []
    for s in branch.get("statuses", []):
        e = _status_apply(s, duration)
        e["on_save"] = on_save
        out.append(e)
    pool = branch.get("random_one_of", [])
    if pool:
        out.append({"op": "pick_one", "on_save": on_save,
                    "of": [_status_apply(s, duration) for s in pool]})
    if "damage_pct_of_max_hp" in branch:
        out.append({"op": "damage", "amount": {"pct_of": "target.max_hp",
                                               "value": branch["damage_pct_of_max_hp"]},
                    "type": dtype, "plain": True, "on_save": on_save})
    if "damage" in branch:
        sys.exit("a save branch with flat damage has no mapping (none existed)")
    if branch.get("instant_kill"):
        out.append({"op": "kill", "on_save": on_save})
    extra = set(branch) - {"statuses", "random_one_of", "damage_pct_of_max_hp", "instant_kill"}
    if extra:
        sys.exit(f"save branch has keys with no mapping: {sorted(extra)}")
    return out


def _resource_effects(op):
    if op.get("op") != "transfer" or op.get("from", "target") != "target" \
            or op.get("to", "caster") != "caster":
        sys.exit(f"resource op {op} has no mapping (only target -> caster transfers existed)")
    res = op.get("resource", "mana")
    amount = op.get("amount", {})
    out = []
    # ResourceOps.amount_for adds the terms together; each becomes one absorb.
    if "pct_of_current" in amount:
        out.append({"op": "modify", "value": "resource." + res, "mode": "absorb",
                    "amount": {"pct_of": "resource." + res, "value": amount["pct_of_current"]}})
    if "per_spellpower" in amount:
        out.append({"op": "modify", "value": "resource." + res, "mode": "absorb",
                    "amount": {"from": "caster.stat.spellpower",
                               "pct": round(float(amount["per_spellpower"]) * 100)}})
    extra = set(amount) - {"pct_of_current", "per_spellpower"}
    if extra:
        sys.exit(f"resource amount has keys with no mapping: {sorted(extra)}")
    return out


def _removed_selector(removed):
    """StatusOps.selector_from_removed_list: a group tag wins over names."""
    names, tag = [], ""
    for entry in removed:
        if str(entry) in STATUS_TAGS:
            tag = str(entry)
        else:
            names.append(str(entry))
    sel = {}
    if names:
        sel["names"] = names
    if tag:
        sel["tag"] = tag
    return sel


def _status_op_effect(op):
    kind = op.get("op")
    e = {"op": "status", "action": kind, "select": op["select"]}
    if kind == "remove":
        if op.get("on", "target") != "target":
            sys.exit(f"status op {op}: a remove on '{op['on']}' has no mapping")
    elif kind == "steal":
        if op.get("from", "target") != "target":
            e["from"] = op["from"]
        if op.get("to", "caster") != "caster":
            e["onto"] = op["to"]
    elif kind == "transfer":
        e["from"] = op.get("from", "caster")
        e["onto"] = op.get("to", "target")
    elif kind == "convert":
        # The convert spends the statuses of its `on` unit; the recipient is it.
        for k in ("into", "per_status", "damage_type", "radius"):
            if k in op:
                e[k] = op[k]
    return e


def migrate_one(sid, sp):
    if not any(k in sp for k in LEGACY) and not sp.get("duration") == "permanent_until_used":
        return sp
    notes = []
    if sp.get("notes"):
        notes.append(sp["notes"])
    duration = sp.get("duration")
    new = {}

    new["cost"] = {"mana": sp["mana_cost"]} if "mana_cost" in sp else sp.get("cost")
    target = dict(sp.get("target", {}))
    if "range" in sp and "range" not in target:
        target["range"] = sp["range"]
    new["target"] = target

    upgrades = dict(sp.get("upgrades", {}))
    if "aoe" in sp:
        area, up = _area(sp, notes)
        new["area"] = area
        upgrades.update(up)
    elif "area" in sp:
        new["area"] = sp["area"]
    elif target.get("type") in ("aoe", "circle"):
        sys.exit(f"spell '{sid}' is an area spell with no aoe block (no mapping)")

    # The save: the spell's own, or a side branch's.
    save = dict(sp.get("save", {}))
    if "save_type" in sp:
        save = {"stat": str(sp["save_type"]).lower()}
        if sp.get("save_tier", "normal") != "normal":
            save["tier"] = sp["save_tier"]
    for side in ("on_enemies", "on_allies"):
        branch = sp.get(side, {})
        if "save_type" in branch:
            if save:
                sys.exit(f"spell '{sid}' has two saves (no mapping)")
            save = {"stat": str(branch["save_type"]).lower()}
            if branch.get("save_tier", "normal") != "normal":
                save["tier"] = branch["save_tier"]
    if save:
        new["save"] = save

    if duration == "permanent_until_used":
        _note(notes, "Its duration was \"permanent_until_used\", which nothing read: the "
                     "gate stays until it is used whatever the spell says.")
        duration = None
    if duration is not None:
        new["duration"] = duration

    dtype = sp.get("damage_type", "physical")
    effects = list(sp.get("effects", []))
    effects += _damage_effect(sp, notes)
    if "push" in sp:
        effects.append(_move_push(sp["push"]))
    rp = sp.get("reposition")
    if rp is not None and not rp.get("self", False):
        if rp.get("mover", "caster") != "caster":
            sys.exit(f"spell '{sid}': a reposition moving the target has no mapping")
        effects.append({"op": "move", "mode": rp["mode"]})
    if "scatter" in sp:
        effects.append({"op": "move", "mode": "scatter", "tiles": sp["scatter"].get("range", 2)})
    heal = sp.get("heal")
    if heal == "full" or (isinstance(heal, (int, float)) and heal > 0):
        effects.append({"op": "heal", "amount": heal})
    for s in sp.get("statuses_caused", []):
        effects.append(_status_apply(s, duration))
    for side, word in (("on_enemies", "enemy"), ("on_allies", "ally")):
        branch = sp.get(side)
        if branch is None:
            continue
        for s in branch.get("statuses", []):
            e = _status_apply(s, duration)
            e["if"] = [{"target_side": word}]
            if "save_type" in branch:
                e["on_save"] = "fail"
            effects.append(e)
        extra = set(branch) - {"statuses", "save_type", "save_tier"}
        if extra:
            sys.exit(f"spell '{sid}' {side} has keys with no mapping: {sorted(extra)}")
    if "on_failed_save" in sp:
        effects += _branch_effects(sp["on_failed_save"], "fail", duration, dtype)
    if "on_passed_save" in sp:
        effects += _branch_effects(sp["on_passed_save"], "pass", duration, dtype)
    for op in sp.get("resource_ops", []):
        effects += _resource_effects(op)
    if sp.get("statuses_removed"):
        effects.append({"op": "status", "action": "remove",
                        "select": _removed_selector(sp["statuses_removed"])})
    if "resurrection" in sp:
        r = sp["resurrection"]
        e = {"op": "resurrect", "tier": r.get("tier", "revive")}
        for k in ("hp_pct", "scope", "cleanse"):
            if k in r:
                e[k] = r[k]
        effects.append(e)
    for op in sp.get("status_ops", []):
        effects.append(_status_op_effect(op))
    # Placed effects: once per cast, at the tile it was aimed at.
    if "summon" in sp:
        e = {"op": "summon", "as": sp["summon"]}
        if "summon_count" in sp:
            e["count"] = sp["summon_count"]
        effects.append(e)
    if "zone" in sp:
        e = {"op": "zone", "zone": sp["zone"]}
        if duration is not None:
            e["duration"] = duration
        effects.append(e)
    if rp is not None and rp.get("self", False):
        e = {"op": "move", "to": "caster", "mode": rp.get("mode", "teleport")}
        if "range" in rp:
            e["tiles"] = rp["range"]
        effects.append(e)

    # requires_status gates every effect of the spell on the target.
    if sp.get("requires_status"):
        cond = {"target_has_status": sp["requires_status"]}
        for e in effects:
            if cond not in e.get("if", []):
                e["if"] = list(e.get("if", [])) + [cond]

    # Read by nothing: removed, and said so.
    if sp.get("damage_per_turn"):
        if sp.get("statuses_caused"):
            _note(notes, "Unbuilt: damage_per_turn was set, and nothing read it; any "
                         "damage over time is the applied status's own periodic tick.")
        else:
            _note(notes, "Unbuilt: damage_per_turn was set, and nothing read it; the "
                         "spell applies no status, so nothing deals damage each turn.")
    if "cost_modifier" in sp:
        _note(notes, f"Unbuilt: cost_modifier {sp['cost_modifier']} was set, and nothing "
                     "read it; the mana cost is the number in cost.")
    if "damage_modifier" in sp:
        _note(notes, f"Unbuilt: damage_modifier {sp['damage_modifier']} was set, and "
                     "nothing read it; the damage is the number in effects.")
    if "aura" in sp:
        _note(notes, "The old `aura` block was a copy of what the status it applies does "
                     "(the status names its aura in auras.json); nothing read it.")
    new["effects"] = effects
    if upgrades:
        new["upgrades"] = upgrades

    tags = list(sp.get("tags", []))
    if sp.get("enemy_only") and "enemy_only" not in tags:
        tags.append("enemy_only")

    # Rebuild in a stable order: the old non-block keys where they were, the
    # new keys right after `tags`, then the notes.
    out = {}
    for k, v in sp.items():
        if k in LEGACY or k in NEW_KEYS or k == "notes":
            continue
        out[k] = tags if k == "tags" else v
        if k == "tags":
            for nk in NEW_KEYS:
                if new.get(nk) not in (None, {}, []) or nk == "effects":
                    out[nk] = new[nk]
    if "effects" not in out:
        for nk in NEW_KEYS:
            if new.get(nk) not in (None, {}, []) or nk == "effects":
                out[nk] = new[nk]
    if notes:
        out["notes"] = " ".join(notes)
    return out


# ── Files ────────────────────────────────────────────────────────────────────

def _load():
    with open(SPELLS, encoding="utf-8") as fh:
        return json.load(fh)


def _dump(doc):
    return json.dumps(doc, indent=2, ensure_ascii=False) + "\n"


def migrate(doc):
    doc = dict(doc)
    doc["spells"] = {sid: (migrate_one(sid, sp) if not sid.startswith("_") else sp)
                     for sid, sp in doc["spells"].items()}
    return doc


def main(argv):
    doc = _load()
    new = migrate(doc)
    before, after = _dump(doc), _dump(new)
    if before == after:
        print("spells.json is already migrated; nothing to do")
        return 0
    changed = sum(1 for k in new["spells"] if new["spells"][k] != doc["spells"][k])
    print(f"{changed} of {len(new['spells'])} spells change")
    if "--write" in argv:
        with open(SPELLS, "w", encoding="utf-8") as fh:
            fh.write(after)
        print("wrote", SPELLS, "- now run: python3 tools/content_sync.py --write")
    else:
        print("dry run; pass --write to apply")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
