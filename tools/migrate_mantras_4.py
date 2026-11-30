#!/usr/bin/env python3
"""Stage 4 Tasks 10-11: mantras become statuses
(docs/superpowers/plans/2026-11-30-effect-normalization-stage4.md).

A chanted mantra is a status on the chanter, `Mantra_<Name>`: one stack when
the chant begins, one more at each of its turn starts, up to 5. Its self part
is `while_active` (numbers per stack); its field is an aura that
`scales_with_stacks`; at 5 stacks a turn_start trigger (once a fight) fires
the Deity Yoga burst and puts on `Mantra_<Name>_Deity`, the lasting form.
Interrupting the chant ends both (category `mantra`).

MANTRAS below is the one table: per perk, the status, its self holds, its
auras, the Deity Yoga burst and the Deity status's auras or holds. The numbers
are what _apply_mantra_tick / _trigger_deity_yoga did. Re-runnable: a mantra
already written is replaced with the same thing. Dry run by default; --write.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATUSES = ROOT / "resources/data/statuses.json"
AURAS = ROOT / "resources/data/auras.json"
PERKS = ROOT / "resources/data/perks.json"


def mod(value, amount, mode="fortify", **kw):
    return {"op": "modify", "value": value, "mode": mode, "amount": amount, **kw}


def status(name, duration, to=None, **kw):
    e = {"op": "status", "action": "apply", "status": name, "duration": duration, **kw}
    if to:
        e["to"] = to
    return e


def sp(pct):
    """pct% of the chanter's spellpower, rounded up (as the old ceili did)."""
    return {"from": "caster.stat.spellpower", "pct": pct, "round": "up"}


def max_hp(pct):
    return {"pct_of": "target.max_hp", "value": pct, "round": "up"}


# perk id -> definition. `aura`/`deity_aura`: {id: aura definition}.
MANTRAS = {
    # ---- SPACE ----
    "lady_of_the_turquoise_mirror_mantra": {
        "name": "Mantra_Turquoise_Mirror",
        "self": [mod("stat.dodge", 5), mod("resist.magic", 5)],
        "burst": [status("Reflect", 3, to="caster")],
        "deity_aura": {"mantra_turquoise_mirror_deity": {
            "name": "Hall of Reflections", "radius": 3, "affects": "allies",
            "while_inside": [mod("stat.dodge", 25)]}},
    },
    "diamond_nail_mantra": {
        "name": "Mantra_Diamond_Nail",
        "aura": {"mantra_diamond_nail": {
            "name": "Diamond Nail", "radius": 3, "affects": "enemies",
            "while_inside": [status("Slowed", 2)]}},
        "burst_radius": 4,
        "burst": [{"op": "damage", "amount": sp(50), "type": "space", "to": "enemies_in_area"},
                  status("Rooted", 2, to="enemies_in_area")],
    },
    # ---- WHITE ----
    "lotus_refuge_mantra": {
        "name": "Mantra_Lotus_Refuge",
        "aura": {"mantra_lotus_refuge": {
            "name": "Lotus Refuge", "radius": 3, "affects": "allies", "self_included": True,
            "scales_with_stacks": True, "while_inside": [{"op": "heal", "amount": max_hp(3)}]}},
        "burst_radius": 3,
        "burst": [{"op": "heal", "amount": max_hp(20), "to": "caster"},
                  {"op": "heal", "amount": max_hp(20), "to": "allies_in_area"},
                  status("Fortified", 2, to="caster"), status("Fortified", 2, to="allies_in_area")],
    },
    "golden_wheel_mantra": {
        "name": "Mantra_Golden_Wheel",
        "aura": {"mantra_golden_wheel": {
            "name": "Golden Wheel", "radius": 99, "affects": "enemies", "line_of_sight": True,
            "while_inside": [status("Weakened", 2)]}},
        "burst_radius": 99,
        "burst": [status("Inspired", 3, to="caster"), status("Inspired", 3, to="allies_in_area"),
                  status("Weakened", 3, to="enemies_in_area")],
    },
    "immovable_light_mantra": {
        "name": "Mantra_Immovable_Light",
        "self": [mod("stat.armor", 5)],
        "burst_radius": 3,
        "burst": [status("Invincible", 3, to="caster"), status("Fortified", 3, to="allies_in_area")],
    },
}


def build(perk_id, m):
    """The statuses and auras one mantra needs."""
    name = m["name"]
    auras = dict(m.get("aura", {}))
    auras.update(m.get("deity_aura", {}))
    deity = None
    if m.get("deity_aura") or m.get("deity_self"):
        deity = {"name": name + "_Deity", "icon": "\u2638", "polarity": "positive",
                 "categories": ["mantra"], "scope": "combat",
                 "duration": {"kind": "permanent"}, "stacking": {"mode": "refresh"}}
        if m.get("deity_self"):
            deity["while_active"] = m["deity_self"]
        if m.get("deity_aura"):
            ids = list(m["deity_aura"])
            deity["aura"] = ids[0] if len(ids) == 1 else ids
    burst = list(m.get("burst", []))
    if deity:
        burst.append(status(deity["name"], 999, to="caster"))
    st = {"name": name, "icon": "\U0001F549", "polarity": "positive", "categories": ["mantra"],
          "scope": "combat", "duration": {"kind": "permanent"},
          "stacking": {"mode": "stack", "max": 5, "grow": {"on": "turn_start", "by": 1}}}
    if m.get("self"):
        st["while_active"] = m["self"]
    if m.get("aura"):
        ids = list(m["aura"])
        st["aura"] = ids[0] if len(ids) == 1 else ids
    if burst:
        trig = {"on": "turn_start", "if": [{"stacks_at_least": 5}],
                "limit": {"per": "combat", "count": 1}, "effects": burst}
        if m.get("burst_radius"):
            trig["radius"] = m["burst_radius"]
        st["triggers"] = [trig]
    return [st] + ([deity] if deity else []), auras


def _perk(perks, perk_id):
    found = []

    def walk(o):
        if isinstance(o, dict):
            for k, v in o.items():
                if k == perk_id and isinstance(v, dict) and v.get("is_mantra"):
                    found.append(v)
                else:
                    walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
    walk(perks)
    if len(found) != 1:
        raise SystemExit(f"mantra perk {perk_id!r} found {len(found)} times")
    return found[0]


def main(write):
    statuses = json.loads(STATUSES.read_text(encoding="utf-8"))
    auras = json.loads(AURAS.read_text(encoding="utf-8"))
    perks = json.loads(PERKS.read_text(encoding="utf-8"))
    by_name = {s["name"]: i for i, s in enumerate(statuses["statuses"])}
    for perk_id, m in MANTRAS.items():
        sts, new_auras = build(perk_id, m)
        for st in sts:
            if st["name"] in by_name:
                statuses["statuses"][by_name[st["name"]]] = st
            else:
                statuses["statuses"].append(st)
                by_name[st["name"]] = len(statuses["statuses"]) - 1
        auras["auras"].update(new_auras)
        _perk(perks, perk_id)["status"] = m["name"]
        print(f"{perk_id}: {', '.join(s['name'] for s in sts)}; auras {', '.join(new_auras) or '-'}")
    if write:
        STATUSES.write_text(json.dumps(statuses, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8")
        AURAS.write_text(json.dumps(auras, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        PERKS.write_text(json.dumps(perks, indent=_indent(PERKS), ensure_ascii=False) + "\n", encoding="utf-8")
    else:
        print("(dry run; --write applies)")


def _indent(path):
    head = path.read_text(encoding="utf-8")[:200]
    return "\t" if "\n\t" in head else 2


if __name__ == "__main__":
    main("--write" in sys.argv)
