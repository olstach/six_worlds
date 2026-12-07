#!/usr/bin/env python3
"""One difficulty ladder (normalization loose ends, Task 2; spec
docs/superpowers/specs/2026-12-07-normalization-loose-ends-design.md 5.1).

Rewrites the data so there is one ladder of six words
(trivial easy medium hard very_hard impossible) and no encounter tiers:

- every fight (an event outcome or a map mob template naming `enemy_group`)
  gets the ladder word nearest its old size, tier x difficulty (ties go to
  the harder word); a fight that said "boss" marks its encounter `boss: true`;
- every event roll word gets its ladder name (normal -> medium ...);
- encounters lose `tier`; their fixed entries and groups get the `share`
  their tier rank gave them; archetypes lose `tier`;
- encounter_budgets.json gets the six-word difficulty table and loses
  tier_multipliers, difficulty_aliases and the boss entry.

The old tier of each encounter is read from the before-snapshot
(tools/fixtures/loose_ends_baseline.json), which today's code derived. A
report of every fight goes to tools/fixtures/difficulty_migration.json.

Re-runnable: a second run finds only ladder words and changes nothing.
Backups go to .superpowers/backups/ (pre_loose2) before anything is written.

Usage: python3 tools/migrate_difficulty.py
"""
import glob
import json
import os
import shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORDS = ["trivial", "easy", "medium", "hard", "very_hard", "impossible"]
LADDER = {"trivial": 0.5, "easy": 0.75, "medium": 1.0, "hard": 1.35, "very_hard": 1.75, "impossible": 2.25}
OLD_WORDS = {"normal": "medium", "moderate": "medium", "difficult": "hard",
             "very_difficult": "very_hard", "almost_impossible": "impossible",
             "brutal": "very_hard", "boss": "impossible"}
TIER_ORDER = ["imp", "beast", "shade", "devil", "boss"]


def path(p):
    return os.path.join(ROOT, p)


def load(p):
    with open(path(p), encoding="utf-8") as f:
        return json.load(f)


def save(p, data):
    with open(path(p), "w", encoding="utf-8") as f:
        f.write(json.dumps(data, indent="\t", ensure_ascii=False) + "\n")


def backup(p):
    dst = path(".superpowers/backups/" + p.replace("/", "__") + ".pre_loose2")
    if not os.path.exists(dst):
        shutil.copy(path(p), dst)


def nearest(mult):
    best = None
    for w in WORDS:  # ascending: <= on a tie takes the harder word
        if best is None or abs(LADDER[w] - mult) <= abs(LADDER[best] - mult) + 1e-9:
            best = w
    return best


def main():
    budgets_p = "resources/data/enemies/encounter_budgets.json"
    budgets = load(budgets_p)
    base = load("tools/fixtures/loose_ends_baseline.json")
    enc_tier = {k: v["tier"] for k, v in base["encounters"].items()}
    old_tiers = budgets.get("tier_multipliers", {})
    old_diff = budgets.get("difficulty", {})
    aliases = budgets.get("difficulty_aliases", {})
    already = "tier_multipliers" not in budgets

    def old_mult(encounter, word):
        """The fight's size before the ladder: tier x difficulty, as
        EnemySystem.resolve_party_budget had it."""
        word = word or "normal"
        if word in WORDS and already:
            return LADDER[word]
        w = aliases.get(word, word)
        settings = old_diff.get(w, old_diff.get("normal", {"xp_multiplier": 1.0}))
        tier = enc_tier.get(encounter, "devil")
        min_tier = settings.get("min_tier", "")
        if min_tier and TIER_ORDER.index(min_tier) > TIER_ORDER.index(tier):
            tier = min_tier
        return float(old_tiers.get(tier, 1.0)) * float(settings.get("xp_multiplier", 1.0))

    fights = []
    boss_encounters = set()
    starter_files = sorted(glob.glob(path("resources/data/events/*.json"))
                           + glob.glob(path("resources/data/map_configs/*.json")))
    for full in starter_files:
        rel = os.path.relpath(full, ROOT)
        data = load(rel)
        changed = [False]

        def walk(x, where, under_roll=False):
            if isinstance(x, dict):
                if isinstance(x.get("enemy_group"), str) and x.get("enemy_group"):
                    word = str(x.get("difficulty", "") or "")
                    if word not in WORDS or not already:
                        m = old_mult(x["enemy_group"], word)
                        new = nearest(m)
                        if word == "boss":
                            boss_encounters.add(x["enemy_group"])
                        fights.append({"where": f"{rel}:{where}", "encounter": x["enemy_group"],
                                       "old_word": word or "(none)", "old_mult": round(m, 4), "new": new})
                        if x.get("difficulty") != new:
                            x["difficulty"] = new
                            changed[0] = True
                if under_roll and isinstance(x.get("difficulty"), str) and x["difficulty"] not in WORDS:
                    x["difficulty"] = OLD_WORDS.get(x["difficulty"], x["difficulty"])
                    changed[0] = True
                for k, v in x.items():
                    walk(v, f"{where}/{k}", k == "roll")
            elif isinstance(x, list):
                for i, v in enumerate(x):
                    walk(v, f"{where}[{i}]", under_roll)

        walk(data, "")
        if changed[0]:
            backup(rel)
            save(rel, data)

    # Encounters: shares from the old tier rank, no tier, boss flag.
    for full in sorted(glob.glob(path("resources/data/enemies/*_encounters.json"))):
        rel = os.path.relpath(full, ROOT)
        data = load(rel)
        table = data.get("encounters", data)
        arch = {}
        for af in glob.glob(path("resources/data/enemies/*_archetypes.json")):
            ad = load(os.path.relpath(af, ROOT))
            for k, v in ad.get("archetypes", ad).items():
                if isinstance(v, dict):
                    arch[k] = v
        for eid, t in table.items():
            if not isinstance(t, dict) or eid.startswith("_"):
                continue
            if t.get("fixed"):
                for entry in t.get("enemies", []):
                    if "share" not in entry:
                        a_tier = arch.get(entry.get("archetype", ""), {}).get("tier", "devil")
                        entry["share"] = max(1, TIER_ORDER.index(a_tier) + 1)
            for group in t.get("groups", []):
                if "share" not in group:
                    group["share"] = max(1, TIER_ORDER.index(group.get("tier", "devil")) + 1)
                group.pop("tier", None)
            t.pop("tier", None)
            if eid in boss_encounters:
                t["boss"] = True
        backup(rel)
        save(rel, data)

    for full in sorted(glob.glob(path("resources/data/enemies/*_archetypes.json"))):
        rel = os.path.relpath(full, ROOT)
        data = load(rel)
        for k, v in data.get("archetypes", data).items():
            if isinstance(v, dict):
                v.pop("tier", None)
        backup(rel)
        save(rel, data)

    # The budget table.
    backup(budgets_p)
    for key in ("tier_multipliers", "_comment_tier", "difficulty_aliases", "_comment_aliases"):
        budgets.pop(key, None)
    budgets["difficulty"] = {
        "_comment": "The one ladder (scripts/combat/difficulty.gd). A fight's party XP budget is "
                    "realm_base x band x this. A boss encounter (encounters: boss true) never rolls a rare band.",
    }
    for w in WORDS:
        budgets["difficulty"][w] = {"xp_multiplier": LADDER[w]}
    if "_comment" in budgets:
        budgets["_comment"] = ("Absolute per-realm party XP budgets. party_xp = realm_base * band * difficulty "
                               "(the ladder in scripts/combat/difficulty.gd). Expected to move in playtesting.")
    save(budgets_p, budgets)

    report = {"_comment": "Every fight's old size (tier x difficulty) and the ladder word it became "
                          "(tools/migrate_difficulty.py; nearest, ties harder).",
              "boss_encounters": sorted(boss_encounters), "fights": fights}
    if fights or not os.path.exists(path("tools/fixtures/difficulty_migration.json")):
        save("tools/fixtures/difficulty_migration.json", report)
    moved = {}
    for f in fights:
        moved[(f["old_word"], f["new"])] = moved.get((f["old_word"], f["new"]), 0) + 1
    print(f"{len(fights)} fights; boss encounters {sorted(boss_encounters)}")
    for (o, n), c in sorted(moved.items()):
        print(f"  {o:>12} -> {n:<11} x{c}")


if __name__ == "__main__":
    main()
