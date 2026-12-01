"""Perk normalization P1's data migrator (docs/superpowers/plans/
2026-12-01-perk-normalization-p1.md). Re-runnable: each group writes the
shape it owns, whatever was there. Dry run by default; --write applies.

    python3 tools/migrate_perks_p1.py [--write]

Groups, one function each, added task by task:
  typed   Task 3: the old typed `effects` list, `non_combat` and
          `grants_movement_ability` become effects / while_active /
          triggers / unlocks.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PERKS = ROOT / "resources/data/perks.json"
STATUSES = ROOT / "resources/data/statuses.json"


def _mod(value, amount, mode="fortify", cond=None):
    m = {"op": "modify", "value": value, "mode": mode, "amount": amount}
    if cond:
        m["if"] = list(cond)
    return m


ELEMENTS = ["fire", "ice", "lightning", "space"]

# ── Task 3: the typed perks ─────────────────────────────────────────────────
# perk -> the fields it gets (the typed `effects` list is replaced).
TYPED = {
    "calm_mind": {"effects": [_mod("stat.mental_resistance_pct", 15)]},
    "aegis_of_tranquility": {"effects": [_mod(f"resist.{e}", 20) for e in ELEMENTS]},
    # A live condition (did it move this turn?), so a fight hold.
    "patient_aim": {"while_active": [_mod("stat.accuracy", 8, cond=["did_not_move", "wielding_ranged"])]},
    # What is worn is known from the sheet: a sheet modify with a sheet `if`.
    "armored_skin": {"effects": [_mod(f"resist.{e}", 10, cond=["wearing_heavy_armor"]) for e in ELEMENTS]},
    "stone_body": {"effects": [_mod("resist.bleed", 25), _mod("resist.poison", 25)]},
    # A melee blow missed it, bare-handed: +20 crit on its next landed blow.
    "borrowed_opening": {"triggers": [{"on": "dodged", "effects": [
        {"op": "status", "action": "apply", "status": "Seized_Opening", "duration": 1,
         "to": "caster", "if": ["unarmed"]}]}]},
}

# The status Borrowed Opening applies: spent by the carrier's next landed blow.
SEIZED_OPENING = {
    "name": "Seized_Opening", "icon": "↗", "polarity": "positive",
    "categories": ["physical", "stance"], "scope": "combat",
    "duration": {"kind": "attacks", "base": 1},
    "while_active": [_mod("stat.crit_chance", 20)],
    "description": "An opening seen in a missed blow: the next strike that lands is likelier to crit.",
}

# perk -> its `unlocks` (replacing non_combat / grants_movement_ability).
UNLOCKS = {
    "guided_practice": ["camp:guided_practice"],
    "scout_ahead": ["camp:scout_ahead"],
    "reinforce": ["camp:reinforce"],
    "inspiring_sermon": ["camp:inspiring_sermon"],
    "investment": ["shop:investment"],
    "sure_step": ["movement:surefoot_forest", "movement:surefoot_hills", "movement:surefoot_ruins"],
    # forage: the activity is everyone's, the perk improves it (Task 8);
    # supply_and_demand: not built yet (P3). Both just lose the flag.
}


def _perk(perks, pid):
    for section in ("skill_perks", "cross_perks"):
        if pid in perks[section]:
            return perks[section][pid]
    raise KeyError(pid)


def typed(perks, statuses):
    for pid, fields in TYPED.items():
        p = _perk(perks, pid)
        if any(isinstance(e, dict) and "type" in e for e in p.get("effects", [])):
            p.pop("effects")
        p.update(json.loads(json.dumps(fields)))
        print(f"typed: {pid} -> {', '.join(fields)}")
    for section in ("skill_perks", "cross_perks"):
        for pid, p in perks[section].items():
            for k in ("non_combat", "grants_movement_ability"):
                if k in p:
                    del p[k]
                    print(f"typed: {pid} drops {k}")
    for pid, unlocks in UNLOCKS.items():
        _perk(perks, pid)["unlocks"] = list(unlocks)
    rows = statuses["statuses"]
    names = [s["name"] for s in rows]
    if SEIZED_OPENING["name"] in names:
        rows[names.index(SEIZED_OPENING["name"])] = SEIZED_OPENING
    else:
        rows.append(SEIZED_OPENING)


GROUPS = [typed]


def _indent(path):
    head = path.read_text(encoding="utf-8")[:200]
    return "\t" if "\n\t" in head else 2


def main(write):
    perks = json.loads(PERKS.read_text(encoding="utf-8"))
    statuses = json.loads(STATUSES.read_text(encoding="utf-8"))
    for group in GROUPS:
        group(perks, statuses)
    if write:
        PERKS.write_text(json.dumps(perks, indent=_indent(PERKS), ensure_ascii=False) + "\n", encoding="utf-8")
        STATUSES.write_text(json.dumps(statuses, indent=_indent(STATUSES), ensure_ascii=False) + "\n",
                            encoding="utf-8")
    else:
        print("(dry run; --write applies)")


if __name__ == "__main__":
    main("--write" in sys.argv)
