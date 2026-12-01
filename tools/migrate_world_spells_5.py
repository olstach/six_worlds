#!/usr/bin/env python3
"""Stage 5 Task 7: world spells are effects
(docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md).

A spell's overworld blocks become its `world_effects` (resolved on the map by
EffectResolver.resolve_world): translocate -> travel, reveal -> reveal,
mob_effect -> affect_mob, provision -> grant supply up_to. Its map aim
(map_target, map_target_range, world_target) becomes target.map
{aim, range}. Re-runnable. Dry run by default; --write applies.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPELLS = ROOT / "resources/data/spells.json"


def migrate(sid, sp):
    fx = list(sp.get("world_effects", []))
    if "translocate" in sp:
        t = sp.pop("translocate")
        fx.append(dict({"op": "travel"}, **t))
    if "reveal" in sp:
        fx.append(dict({"op": "reveal"}, **sp.pop("reveal")))
    if "mob_effect" in sp:
        fx.append(dict({"op": "affect_mob"}, **sp.pop("mob_effect")))
    if "provision" in sp:
        pv = sp.pop("provision")
        fx.append({"op": "grant", "what": "supply", "kind": "food", "up_to": int(pv.get("food_per_member", 6)),
                   "per_member": True})
        fx.append({"op": "grant", "what": "supply", "kind": "herbs", "up_to": int(pv.get("herbs", 4))})
    aim = None
    if sp.pop("world_target", False):
        aim = {"aim": "world"}
    elif "map_target" in sp:
        aim = {"aim": sp.pop("map_target")}
    rng = sp.pop("map_target_range", None)
    if aim is not None:
        if rng is not None:
            aim["range"] = rng
        sp.setdefault("target", {"type": "self"})["map"] = aim
    if fx:
        sp["world_effects"] = fx
        print(f"{sid}: {[e['op'] for e in fx]}" + (f" aim {aim}" if aim else ""))


def _indent(path):
    for line in Path(path).read_text(encoding="utf-8").splitlines()[1:]:
        lead = line[:len(line) - len(line.lstrip())]
        if lead:
            return "\t" if lead.startswith("\t") else len(lead)
    return 2


def main(write):
    data = json.loads(SPELLS.read_text(encoding="utf-8"))
    spells = data.get("spells", data)
    for sid, sp in spells.items():
        if isinstance(sp, dict):
            migrate(sid, sp)
    if write:
        SPELLS.write_text(json.dumps(data, indent=_indent(SPELLS), ensure_ascii=False) + "\n", encoding="utf-8")
    else:
        print("(dry run; --write applies)")


if __name__ == "__main__":
    main("--write" in sys.argv)
