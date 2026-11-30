#!/usr/bin/env python3
"""Stage 4: move items.json onto the effect language, one kind at a time
(docs/superpowers/plans/2026-11-30-effect-normalization-stage4.md).

Each step converts what it owns and deletes the old field; a step whose items
are already converted does nothing, so the script is re-runnable. Dry run by
default; --write applies.

  consumables   potions, herbs, medicine and bombs: `effect` becomes
                `targeting` + `effects` (+ `area` and `range` for a bomb, and
                an inline `status` for an elixir's lasting bonus)
  oils          an inline status lasting so many landed blows, its `hit`
                trigger the oil's damage and status
  charms        an inline status holding the school's stat.mana_cost_pct and
                stat.spellpower_pct, spent by a `casts` trigger of that school
  worn          passive, resistances, grants_status, on_crit_status and
                passive_aura become while_equipped, flags, triggers,
                grants_statuses and aura (ItemInfo.migrate_old_shape does the
                same for generated and saved items)
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ITEMS = ROOT / "resources/data/items.json"


def consumable(item):
    """A potion, herb or medicine: what its `effect` said, as effects."""
    e = item.pop("effect")
    kind = e.get("type")
    item["targeting"] = e.get("targeting", "self")
    effects = []
    if kind == "heal":
        effects.append({"op": "heal", "amount": e["value"]})
        if "max_hp_bonus" in e:
            item["status"] = {"polarity": "positive", "categories": ["magical"], "scope": "combat",
                              "duration": {"kind": "turns", "base": e.get("max_hp_duration", 5)},
                              "while_active": [{"op": "modify", "value": "stat.max_hp",
                                                "mode": "fortify", "amount": e["max_hp_bonus"]}]}
    elif kind in ("restore_mana", "restore_stamina"):
        resource = kind.split("_")[1]
        effects.append({"op": "modify", "value": "resource." + resource, "mode": "restore",
                        "amount": e["value"]})
        if "spellpower_bonus" in e:
            item["status"] = {"polarity": "positive", "categories": ["magical"], "scope": "combat",
                              "duration": {"kind": "turns", "base": e.get("spellpower_duration", 5)},
                              "while_active": [{"op": "modify", "value": "stat.spellpower",
                                                "mode": "fortify", "amount": e["spellpower_bonus"]}]}
    elif kind == "buff":
        effects.append({"op": "status", "action": "apply", "status": e["status"],
                        "duration": e.get("duration", 3)})
    elif kind == "cleanse":
        effects.append({"op": "status", "action": "remove",
                        "select": {"names": list(e["statuses_removed"])}})
    elif kind == "full_restore":
        effects += [{"op": "heal", "amount": "full"},
                    {"op": "modify", "value": "resource.mana", "mode": "restore", "amount": 9999},
                    {"op": "modify", "value": "resource.stamina", "mode": "restore", "amount": 9999},
                    {"op": "status", "action": "remove", "select": {"tag": "all_negative"}}]
    else:
        raise SystemExit(f"unknown consumable effect {kind!r}")
    if "status" in item:
        effects.append({"op": "status", "action": "apply", "status": None,
                        "duration": item["status"]["duration"]["base"]})
    item["effects"] = effects


def bomb(item):
    """A bomb: damage and statuses on whoever its blast catches."""
    e = item.pop("effect")
    item["targeting"] = "ground" if e.get("hits_all") else "enemy"
    item["range"] = e.get("range", 4)
    item["area"] = {"shape": "circle", "size": e.get("aoe_radius", 1), "origin": "target"}
    effects = []
    if e.get("damage", 0) > 0:
        effects.append({"op": "damage", "amount": e["damage"], "type": e["damage_type"]})
    for raw in e.get("statuses", []):
        entry = raw if isinstance(raw, dict) else {"name": raw, "duration": e.get("status_duration", 2)}
        name = entry["name"]
        # The plague flask's `contagious` was never read: its disease is the
        # spreading Plague now (stage 3b), which is what contagious meant.
        if e.get("contagious") and name == "Diseased":
            name = "Plague"
        eff = {"op": "status", "action": "apply", "status": name, "duration": entry.get("duration", 2)}
        if entry.get("chance", 100) < 100:
            eff["chance"] = entry["chance"]
        effects.append(eff)
    item["effects"] = effects
    # `terrain_effect: fire` (Inferno Bomb) is what its fire damage already
    # leaves on the ground (_create_ground_effects_from_damage); nothing read
    # the key, and nothing needs to.
    if "terrain_effect" in e:
        item["notes"] = (item.get("notes", "") + " Its old terrain_effect '%s' is what its %s damage "
                         "already leaves on the ground." % (e["terrain_effect"], e["damage_type"])).strip()


def step_consumables(items):
    n = 0
    for iid, item in items.items():
        if not isinstance(item, dict) or "effect" not in item:
            continue
        if item.get("type") in ("potion", "herb", "medicine"):
            consumable(item)
            for eff in item["effects"]:
                if eff.get("op") == "status" and eff.get("action") == "apply" and "status" in eff and eff["status"] is None:
                    eff["status"] = "item:" + iid
            n += 1
        elif item.get("type") == "bomb":
            bomb(item)
            n += 1
    return n


def oil(iid, item):
    """An oil: an inline status, lasting so many landed blows, whose `hit`
    trigger adds its damage (and its status, at its chance) to each."""
    e = item.pop("effect")
    on_hit = [{"op": "damage", "amount": e["bonus_damage"], "type": e["bonus_damage_type"],
               "to": "source"}]
    if e.get("status"):
        eff = {"op": "status", "action": "apply", "status": e["status"],
               "duration": e.get("status_duration", 2), "to": "source"}
        if e.get("status_chance", 100) < 100:
            eff["chance"] = e["status_chance"]
        on_hit.append(eff)
    # Dragon's Blood: "each wound fuels the wielder" (lifesteal_pct, unread).
    if e.get("lifesteal_pct"):
        on_hit.append({"op": "heal", "to": "caster",
                       "amount": {"from": "event.damage", "pct": e["lifesteal_pct"], "round": "down"}})
    status = {"polarity": "positive", "categories": ["physical", "oil"], "scope": "combat",
              "duration": {"kind": "attacks", "base": e.get("attacks", 3)},
              "stacking": {"mode": "refresh"},
              "triggers": [{"on": "hit", "effects": on_hit}]}
    if e.get("crit_bonus"):
        status["while_active"] = [{"op": "modify", "value": "stat.crit_chance", "mode": "fortify",
                                   "amount": e["crit_bonus"]}]
    # Warding: "bypass magic resistance" (magic_penetration, unread);
    # Sovereign: "bypassing all resistances" (pierce_all_resistance, unread).
    flags = []
    if e.get("magic_penetration"):
        flags.append("pierces_magic_resistance")
    if e.get("pierce_all_resistance"):
        flags.append("pierces_all_resistance")
    if flags:
        status["flags"] = flags
    item["targeting"] = "self"
    item["status"] = status
    item["effects"] = [{"op": "status", "action": "apply", "status": "item:" + iid,
                        "duration": e.get("attacks", 3)}]


def step_oils(items):
    n = 0
    for iid, item in items.items():
        if isinstance(item, dict) and item.get("type") == "oil" and "effect" in item:
            oil(iid, item)
            n += 1
    return n


def charm(iid, item):
    """A charm: an inline status holding its school's discount (and its
    spellpower %), spent when a spell of that school is cast."""
    e = item.pop("effect")
    school = e["school"]
    held = [{"op": "modify", "value": "stat.mana_cost_pct", "mode": "drain",
             "amount": round(e.get("mana_reduction", 0) * 100), "applies_to": {"school": school}}]
    if e.get("spellpower_bonus"):
        held.append({"op": "modify", "value": "stat.spellpower_pct", "mode": "fortify",
                     "amount": round(e["spellpower_bonus"] * 100), "applies_to": {"school": school}})
    item["targeting"] = "self"
    item["status"] = {"polarity": "positive", "categories": ["magical", "charm"], "scope": "combat",
                      "duration": {"kind": "permanent"}, "while_active": held,
                      "triggers": [{"on": "casts", "if": [{"spell_school": school}],
                                    "consume": True, "effects": []}]}
    item["effects"] = [{"op": "status", "action": "apply", "status": "item:" + iid}]


def step_charms(items):
    n = 0
    for iid, item in items.items():
        if isinstance(item, dict) and item.get("type") == "charm" and "effect" in item:
            charm(iid, item)
            n += 1
    return n


def worn(item):
    """What an authored item does while worn, as effects: the same mapping as
    ItemInfo.migrate_old_shape (which converts generated and saved items)."""
    held = item.get("while_equipped", [])
    flags = item.get("flags", [])
    triggers = item.get("triggers", [])
    for key, v in item.pop("passive", {}).items():
        if key == "status_immunity":
            flags += ["immune:" + s for s in v]
        elif key.endswith("_resistance"):
            name = key[:-len("_resistance")]
            held.append({"op": "modify", "value": "resist." + ("debuffs" if name == "debuff" else name),
                         "mode": "fortify", "amount": v})
        else:
            raise SystemExit(f"{item['name']}: passive key {key!r} has no mapping here")
    for name, v in item.pop("resistances", {}).items():
        held.append({"op": "modify", "value": "resist." + name, "mode": "fortify", "amount": v})
    if item.get("grants_status"):
        item["grants_statuses"] = [item.pop("grants_status")]
    if item.get("on_crit_status"):
        triggers.append({"on": "crit", "effects": [{"op": "status", "action": "apply",
                         "status": item.pop("on_crit_status"),
                         "duration": item.pop("on_crit_duration", 1), "to": "source"}]})
    if item.get("passive_aura"):
        item["aura"] = item.pop("passive_aura")
    for k in ("grants_status", "on_crit_status", "on_crit_duration", "passive_aura"):
        item.pop(k, None)
    for k, v in (("while_equipped", held), ("flags", flags), ("triggers", triggers)):
        if v:
            item[k] = v


def step_worn(items):
    n = 0
    for item in items.values():
        if isinstance(item, dict) and any(k in item for k in
                ("passive", "resistances", "grants_status", "on_crit_status", "passive_aura")):
            worn(item)
            n += 1
    return n


STEPS = [("consumables", step_consumables), ("oils", step_oils), ("charms", step_charms),
         ("worn", step_worn)]


def main(write):
    data = json.loads(ITEMS.read_text(encoding="utf-8"))
    for name, step in STEPS:
        print(f"{name}: {step(data['items'])} items converted")
    if write:
        ITEMS.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    else:
        print("(dry run; --write applies)")


if __name__ == "__main__":
    main("--write" in sys.argv)
