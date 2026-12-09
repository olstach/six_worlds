#!/usr/bin/env python3
"""Perk normalization P3, Task 1: class every description-only perk.

`build` perks get the P3 task that builds them (by skill; cross perks in
Task 7). `system` perks wait on a system the game does not have yet; each
system has a line in TODO §14 naming what it would need. The builder may move
a perk from `system` to `build` when a small universal hook suffices (with a
ruling in the P3 ledger), never the other way without one.

    python3 tools/p3_triage.py           # what it would write
    python3 tools/p3_triage.py --write   # tools/fixtures/p3_triage.json

Re-running keeps the open tasks already closed (the file's `open_tasks`) and
every class already written: it only adds perks the file does not list yet.
"""
import json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "tools/fixtures/p3_triage.json"
MECHANICS = {"effects", "while_active", "triggers", "flags", "aura", "unlocks",
             "technique", "status"}

TASK_OF_SKILL = {}
for task, skills in {
    2: ["axes", "swords", "daggers", "maces", "spears", "ranged", "unarmed",
        "martial_arts", "armor", "might", "grace"],
    3: ["fire_magic", "air_magic", "earth_magic", "water_magic", "space_magic"],
    4: ["sorcery", "enchantment", "white_magic", "black_magic", "summoning", "ritual"],
    5: ["leadership", "performance", "comedy", "medicine", "yoga", "learning", "guile"],
    6: ["alchemy", "smithing", "trade", "thievery", "logistics", "persuasion"],
}.items():
    for skill in skills:
        TASK_OF_SKILL[skill] = task
CROSS_TASK = 7

# The systems the game does not have, and the perks waiting on each.
SYSTEMS = {
    "dialogue_checks": [
        "say_it_like_you_mean_it", "halftruth", "they_think_it_was_their_idea",
        "ask_the_right_question", "good_with_a_crowd", "read_the_room", "steal_the_scene",
        "command_the_narrative", "first_impression", "master_orator", "the_room_agrees",
        "web_of_words", "the_word_that_turns", "soothing_presence", "voice_of_compassion",
        "say_something_stupid", "disarming_humor", "nobody_wants_to_be_the_straight_man",
        "it_was_a_joke", "living_library", "karmic_insight", "gentleman_thief"],
    "crafting": [
        "bomb_maker", "quick_brew", "experimental_batch", "philosophers_approach",
        "potent_mixture", "master_brewer", "apprentice_smith", "journeymans_touch", "salvage",
        "armor_specialist", "weapon_specialist", "socket", "efficient_salvage",
        "master_craftsman", "masterwork_enhancement", "legendary_artisan", "master_enchanter",
        "field_workshop", "witch_doctor"],
    "identification": ["transmuters_eye", "appraisers_eye", "appraiser", "know_the_market"],
    "theft": [
        "light_touch", "nimble_fingers", "trap_sense", "sticky_fingers", "master_locksmith",
        "nothing_is_locked", "turn_the_tables", "cat_burglar", "everything_is_carried_loosely",
        "saboteur"],
    "merchants": [
        "black_market_contacts", "fence", "patron_of_the_arts", "supply_and_demand",
        "luxury_goods", "the_golden_word"],
    "battle_plans": [
        "roles_assigned", "tactical_synergy", "battle_doctrine", "perfect_execution",
        "tactical_assessment"],
    "spell_preparation": ["prepared_caster", "theoretical_breakthrough"],
    "bestiary": ["nothing_surprises_me_twice", "nihil_novi", "battle_analyst"],
    "travel_fatigue": ["extended_march", "supply_cache"],
    # Task 2 rulings: falls and jumps; blows that count as magic.
    "climbing": ["cats_landing"],
    "magic_weapons": ["hands_like_iron"],
    # Task 3 rulings.
    "spell_riders": ["crushing_gravity", "forced_translation", "waters_memory",
                     "this_place_is_fixed", "fortify_position"],
    "spell_crits": ["critical_combustion"],
}
SYSTEM_OF = {pid: name for name, ids in SYSTEMS.items() for pid in ids}


def description_only() -> list[tuple[str, dict, bool]]:
    """(id, perk, is_cross) for every perk with no mechanics."""
    data = json.loads((ROOT / "resources/data/perks.json").read_text(encoding="utf-8"))
    out = []
    for section, cross in (("skill_perks", False), ("cross_perks", True)):
        for pid, perk in data[section].items():
            if pid.startswith("_") or not isinstance(perk, dict):
                continue
            if not set(perk) & MECHANICS:
                out.append((pid, perk, cross))
    return out


def main() -> None:
    old = json.loads(OUT.read_text(encoding="utf-8")) if OUT.exists() else {}
    perks = dict(old.get("perks", {}))
    added = 0
    for pid, perk, cross in description_only():
        if pid in perks:
            continue
        added += 1
        if pid in SYSTEM_OF:
            perks[pid] = {"class": "system", "system": SYSTEM_OF[pid]}
        else:
            task = CROSS_TASK if cross else TASK_OF_SKILL.get(perk.get("skill", ""))
            if task is None:
                sys.exit(f"perk {pid}: skill {perk.get('skill')!r} has no P3 task")
            perks[pid] = {"class": "build", "task": task}
    unknown = sorted(set(SYSTEM_OF) - {p for p, _, _ in description_only()} - set(perks))
    if unknown:
        sys.exit(f"SYSTEMS names perks that are not description-only: {unknown}")
    out = {
        "_comment": "Perk normalization P3: every perk with no mechanics, as `build` "
                    "(the task that builds it) or `system` (the system it waits on, "
                    "listed in TODO §14). Written by tools/p3_triage.py; each build task "
                    "takes its number out of open_tasks when its perks work.",
        "open_tasks": old.get("open_tasks", [2, 3, 4, 5, 6, 7]),
        "perks": dict(sorted(perks.items())),
    }
    build = sum(1 for v in perks.values() if v["class"] == "build")
    print(f"{added} added; {build} to build, {len(perks) - build} waiting on a system")
    if "--write" in sys.argv:
        OUT.write_text(json.dumps(out, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"wrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
