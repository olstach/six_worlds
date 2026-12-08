# Perk Normalization P3 — the description-only perks — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every perk that today is only a description either works (built from
the effect vocabulary) or is listed, with the system it waits on, in TODO §14.

**Architecture:** 323 perks (293 skill perks, 30 cross perks) have no
`effects`/`while_active`/`triggers`/`flags`/`aura`/`unlocks`/`technique`/`status`.
A triage fixture classes each one `build` (with the task that builds it) or
`system` (with the system it needs); a check keeps the two honest at every
commit. Tasks 2-7 build them theme by theme, adding universal vocabulary where a
description needs it, measured by `verify_perks` against the P1 perk baseline
with every behaviour change recorded in a P3 changes fixture.

**Tech Stack:** Godot 4.7 / GDScript, Python 3 tools.

**Spec:** `docs/superpowers/specs/2026-12-01-perk-normalization-design.md`
(5.4c, 5.5, 6 "P3", 7, 7b, 8).

## Global Constraints

- `tools/verify_all.sh` green at every commit, run in the background.
- Never stage `project.godot`; after each Godot run, `cp .superpowers/backups/project.godot.pre3b project.godot`.
- Never write the real save folder. Back up before migrating; never delete backups.
- Vocabulary is universal: no perk id in a script (`validate_data.py` perk-in-code); a piece added for one perk is usable by any container.
- `scripts/effects/effect_vocab.gd` and `tools/effect_check.py` agree; `scripts/ui/tooltip_text.gd` and `tools/content/sections/_effects_words.py` agree.
- After a JSON change: `python3 tools/content_sync.py --write`; regenerate wording with `godot --headless --path . tools/verify_tooltips.tscn -- --write-wording`.
- A new `class_name` needs `godot --headless --path . --import` and the `.godot/global_script_class_cache.cfg` commit.
- One character sheet: every perk works the same on an enemy that has it.
- Effects stack by default; a status opts out with `stacking.mode: "refresh"` (Olaf's rule).
- One status per effect: a perk reuses the existing status for an effect (`tools/list_duplicate_statuses.py`; `validate_data.py` refuses duplicates). A status's length is its applier's (`duration` on the status op), never a reason for a new status.
- The hand-written `description` stays the tooltip's text; the generated line goes under it (spec 5.4c).
- A description with no number or a vague one: the builder picks a number and lists it in the task's ledger table for Olaf (spec 5.5). A perk that cannot be built as written is a ruling with a reason, never a silent drop.
- Rulings: `Ruling: <what> — <why> — <cost if wrong>` in `.superpowers/sdd/2026-12-09-perk-normalization-p3/progress.md`.
- `GDScript`: `not x in y`; typed arrays initialised.
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A perk on an enemy.** Any perk built here, carried by an enemy sheet, must
   work for the enemy and not leak to the party (e.g. a party-wide aura from an
   enemy leader). Each task's scenario check includes one enemy owner for an
   aura or party-wide perk it builds.
2. **Two perks that touch one number.** Perks of one skill often stack on the
   same value (summons' attack, buff duration). Built as holds they add; a
   test in Task 4 owns two summoning perks together and checks the sum.
3. **Once-per-combat / once-per-turn limits** must reset at the next fight /
   turn. Every `uses` limit built gets a check that a second fight has it again.
4. **Out-of-combat hooks with nobody in the party holding the perk** must cost
   nothing and change nothing (shop prices, rest, travel). Task 6's check runs
   each hook once without the perk.
5. **An old save** carrying a perk id is unchanged (ids do not change); a fight
   is never saved, so per-fight perk state needs no migration — but a perk
   whose state lives on the sheet between fights (a counter, a memory of
   enemies) must load from a save made before it existed (default when absent).

---

### Task 1: The P3 frame — triage, the accounting check, the changes fixture

**Files:**
- Create: `tools/fixtures/p3_triage.json`, `tools/p3_triage.py`
- Create: `tools/fixtures/perk_changes_p3.json` (`{"groups": {}}`)
- Modify: `tools/verify_perks.gd` (read both changes fixtures; new check; a write mode)
- Modify: `tools/validate_data.py` (accounting check, Python side)

**Interfaces:**
- Produces: `p3_triage.json` = `{"open_tasks": [2,3,4,5,6,7], "perks": {id: {"class": "build", "task": N} | {"class": "system", "system": "<name>"}}}`.
- Produces: `verify_perks -- --write-p3-changes=<group> --ruling="<text>"`: measures every perk the baseline traced or the triage names, and writes the current differences from the baseline (after P1's changes) into `perk_changes_p3.json` under `<group>` as `{"ruling": ..., "entries": {id: {path: value|null}}}`, keeping every other group.
- Produces: `CHANGES_PATHS: Array[String]` in `verify_perks.gd` = P1's and P3's fixtures, merged per perk (P3 wins on a path both name).

- [ ] **Step 1: Write the failing accounting check** — `_check_p3_accounted()` in
  `verify_perks.gd` and the same rule in `validate_data.py` (category `perk-p3`):
  a perk with none of `effects, while_active, triggers, flags, aura, unlocks,
  technique, status` must be in `p3_triage.json`; a `build` entry is allowed
  only while its `task` is in `open_tasks`; a `system` entry's system must have
  a line in TODO §14 (`grep` the system name under `## 14.`); a perk that has
  mechanics must not be listed as `system`. Bump `EXPECTED_CHECKS` to 11.
- [ ] **Step 2: Run it** — `python3 tools/validate_data.py` → FAIL, 323 `perk-p3` issues.
- [ ] **Step 3: Write `tools/p3_triage.py`** (dry run / `--write`): lists the
  description-only perks and writes `p3_triage.json` from the tables below.
  `build` by skill:
  Task 2 — axes, swords, daggers, maces, spears, ranged, unarmed, martial_arts,
  armor, might, grace; Task 3 — fire, air, earth, water, space magic; Task 4 —
  sorcery, enchantment, white_magic, black_magic, summoning, ritual; Task 5 —
  leadership, performance, comedy, medicine, yoga, learning, guile; Task 6 —
  alchemy, smithing, trade, thievery, logistics, persuasion; Task 7 — the 30
  cross perks. `system` (starting list; the builder may move a perk to
  `build` when a small universal hook suffices, with a ruling — never the
  other way without one):
  - `dialogue_checks` (checks by category, per-dialogue limits, NPC attitudes):
    say_it_like_you_mean_it, halftruth, they_think_it_was_their_idea,
    ask_the_right_question, good_with_a_crowd, read_the_room, steal_the_scene,
    command_the_narrative, first_impression, master_orator, the_room_agrees,
    web_of_words, the_word_that_turns, soothing_presence, voice_of_compassion,
    say_something_stupid, disarming_humor, nobody_wants_to_be_the_straight_man,
    it_was_a_joke, living_library, karmic_insight, gentleman_thief
  - `crafting` (making items, quality, sockets, salvage): bomb_maker,
    quick_brew, experimental_batch, philosophers_approach, potent_mixture,
    master_brewer, apprentice_smith, journeymans_touch, salvage,
    armor_specialist, weapon_specialist, socket, efficient_salvage,
    master_craftsman, masterwork_enhancement, legendary_artisan,
    master_enchanter, field_workshop, witch_doctor
  - `identification`: transmuters_eye, appraisers_eye, appraiser, know_the_market
  - `theft` (locks, traps, pickpocketing): light_touch, nimble_fingers,
    trap_sense, sticky_fingers, master_locksmith, nothing_is_locked,
    turn_the_tables, cat_burglar, everything_is_carried_loosely, saboteur
  - `merchants` (black market, reputation, trade routes, shop tiers):
    black_market_contacts, fence, patron_of_the_arts, supply_and_demand,
    luxury_goods, the_golden_word
  - `battle_plans` (pre-combat choices, roles, formations): roles_assigned,
    tactical_synergy, battle_doctrine, perfect_execution, tactical_assessment
  - `spell_preparation`: prepared_caster, theoretical_breakthrough
  - `bestiary` (enemy knowledge kept between fights): nothing_surprises_me_twice,
    nihil_novi, battle_analyst
  - `travel_fatigue`: extended_march, supply_cache
- [ ] **Step 4: Add each system to TODO §14** — one `- [ ]` line per system:
  what it would need and the perks waiting on it.
- [ ] **Step 5: Write mode and fixture** — `--write-p3-changes` as in
  Interfaces; `perk_changes_p3.json` starts `{"groups": {}}`.
- [ ] **Step 6: Run** `python3 tools/p3_triage.py --write`, then
  `python3 tools/validate_data.py` → 0 issues, and verify_perks → `VERIFY OK (11 checks)`.
- [ ] **Step 7: verify_all (background), commit** `P3 Task 1: the frame — triage and accounting`.

### Tasks 2-7: building one group

Every build task has the same shape; each names its group, the vocabulary it
is expected to need, and its scenario checks. In each:

**Files:** `resources/data/perks.json`; `scripts/effects/effect_vocab.gd`,
`tools/effect_check.py`, `scripts/ui/tooltip_text.gd`,
`tools/content/sections/_effects_words.py` for new vocabulary, and the
resolver/system file that reads it; `tools/verify_perks.gd` (a
`_check_p3_<group>()` per task, `EXPECTED_CHECKS` +1);
`tools/fixtures/perk_changes_p3.json`, `tools/fixtures/p3_triage.json`.

- [ ] **Step 1: Write the scenario check** `_check_p3_<group>()` — for each perk
  the probes cannot reach (out of combat, once-per-combat, two perks together,
  an enemy owner), a scenario with exact expected numbers. Run → FAIL.
- [ ] **Step 2: Build each perk** of the group in `perks.json`: read the
  description, write the effects. New vocabulary: added to both validators and
  both renderers with a `Perks P3` comment, universal. Numbers the description
  lacks: the ledger table.
- [ ] **Step 3: Remove the task's number from `open_tasks`**; every perk of the
  group now has mechanics or was moved to `system` with a ruling.
- [ ] **Step 4: Run verify_perks with `-- --all-diffs`**, read every
  difference against the descriptions; when they are what the descriptions
  say, `-- --write-p3-changes=task<N>_<group> --ruling="..."`.
- [ ] **Step 5: content_sync `--write`, wording regenerated, verify_all
  (background) green; commit** `P3 Task <N>: <group>`.

### Task 2: Weapons, armour and the body (≈ 65 perks)

axes, swords, daggers, maces, spears, ranged, unarmed, martial_arts, armor,
might, grace. Expected vocabulary: a condition on the attack's range class
(`attack_is_ranged`) for Uncatchable / Burning Blood; a per-target hit
counter condition (`hits_on_target_at_least`) for Found the Rhythm / Perfect
Pressure; `target_moved_toward_this_turn` for Read the Line; a
once-per-combat `uses` on triggers (the technique `uses` shape) for Still
Standing / The Immovable Object; forced-movement resistance as a stat
(`stat.forced_move_resist_pct`). Scenario checks: Still Standing leaves 1 HP
once and not twice in one fight, and again in the next fight; Water over Stone
at 3 adjacent foes gives +10% dodge; Unmovable Object is not pushed.

### Task 3: The elemental schools (≈ 52)

fire, air, earth, water, space magic. Expected vocabulary: a spell-tag
condition on the cast (`spell_has_tag`) for "Air spells", "illusion spells",
"teleport spells"; area and range growth as cast modifiers
(`cast.range`, `cast.area` holds, the spell pipeline reads them); a
`terrain_under` condition on the holder for Bedrock / Root and Summit.
Scenario checks: The Sky Leans In adds 1 range and 1 area to an Air spell and
not to a Fire one; Feed the Fire's +20% only against a Burning target.

### Task 4: Sorcery, enchantment, white, black, summoning, ritual (≈ 66)

Expected vocabulary: `summons.` holds filtered by the summon's school
(a `summon_school` condition judged on the summon) for "Black summons" /
"Fire summons"; `stat.summon_cap` (max owned) for Strength in Numbers /
Horde Master / Host of the Faithful, read by every summon spell's
`max_owned`; buff spread to nearby allies as a cast modifier
(`cast.spread_buffs`: tiles, share) for Spreading Warmth / Widened Grace /
Shared Shelter; `effect_duration_turns` already exists (Symbolic Weight).
Scenario checks: two summoning perks on one owner add (Review Focus 2);
Residual Power refunds within 5-10% of the mana spent; a summon cap of 2+1.

### Task 5: Leadership, performance, comedy, medicine, yoga, learning, guile (≈ 60 to build)

The combat halves of these skills (the dialogue halves are `system`).
"Morale" is emotional pressure (Ruling to record: the game has no morale
number; pressure is its home). Expected vocabulary: an `examined` condition
(the target was examined by the holder's side this fight) for Know the
Pattern / Predictive Model; `heal.received_pct` for Natural Remedies;
`event_roll_pct` world value for Friendly Aura (`party_social_roll_pct`
exists — reuse). Scenario checks: The Company You Keep's +2 holds only while
the holder stands, on party and on an enemy leader's side (Review Focus 1);
Preventive Care's shield at fight start equals 10% max HP.

### Task 6: Alchemy, smithing, trade, thievery, logistics, persuasion (≈ 30 to build)

What the game already has a place for: consumable power, equipment wear
(`repair_efficiency_pct`), shop prices, restock, investments, mercenary cost,
rest, camp costs, daily ticks. Expected vocabulary: world values
(`CharacterSystem.world_value`) `shop_price_pct`, `restock_rate_pct`,
`mercenary_cost_pct`, `investment_slots`, `investment_return_pct`,
`daily_gold_pct`, `wear_pct`, `camp_cost_cut`; each read where that system
already decides the number. Scenario checks: each hook once without the
perk changes nothing (Review Focus 4); Trade Empire's daily gold is 3% with a
minimum of 50; Quartermaster's wear is 70% of before.

### Task 7: The cross perks (30, ≈ 15 to build)

Built from the vocabulary Tasks 2-6 added; the rest are `system` already.
Scenario checks: Phalanx Fighter's +15% armour reaches an adjacent ally only
with spear and shield; Storm Summoner's aura on a summon damages an adjacent
enemy at turn end for 10% of the owner's spellpower.

### Task 8: Docs and the final review

- [ ] `open_tasks` empty; `p3_triage.json` holds only `system` entries.
- [ ] README (perks section: every perk works or waits on a named system),
  CLAUDE.md (data conventions: the P3 vocabulary in one line), TODO §13a
  (P3 done; the ledger's number table for Olaf), spec §10 "As built — P3".
- [ ] verify_all (background); commit `P3 Task 8: documentation`; a fresh
  review of the range; fix; report the rulings and the number table; ask
  about merge.
