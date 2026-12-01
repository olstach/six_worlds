# Perk Normalization P1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every passive perk that works today says in data what it does — a
perk is an effect container — and the ~164 hard-coded `has_perk` checks are
gone, with no unledgered change in behaviour.

**Architecture:** A perk carries `effects` (sheet modifies, summed like a
trait's or an upgrade's) and a fight part (`while_active`, `triggers`,
`flags`, `aura`) that `prepare_unit_for_combat` puts on any unit owning it as
the anonymous status `perk:<id>` — the upgrade code path, shared. Each group
of hard-coded checks is moved into its perks' data, gated by a perk baseline
recorded before anything changes. Out-of-combat perks `unlock` an activity
whose effects are data.

**Tech Stack:** Godot 4.7 / GDScript; Python 3 tools.

**Spec:** `docs/superpowers/specs/2026-12-01-perk-normalization-design.md`
(this plan is its stage P1: §5.1, §5.3, §5.4, §5.4b, §5.4c, §7b), and the
effect normalization spec `2026-11-25-effect-normalization-design.md` §4.6,
§10.10-10.11 for the machinery.

## Global Constraints

- All 605 perks are in scope: `perks.json` skill perks AND `cross_perks`.
- The code's behaviour is the perk (§5.4c): numbers carry over exactly; every
  mismatch with the description is listed for Olaf (a table in the ledger).
- Enemies, summons and the party are equal: `perk:<id>` goes on any unit
  whose sheet owns the perk.
- New vocabulary is universal (usable by any container), never perk-named.
- Rulings: decide, ledger `Ruling: <what> — <why> — <cost if wrong>`, carry on.
- `verify_all.sh` green at every commit; migrators idempotent; data backed up
  under `.superpowers/backups/<date>-before-perks-p1-tN`; `content_sync.py
  --write` after JSON changes; both validators and both renderers agree;
  never stage `project.godot` (restore it from
  `.superpowers/backups/project.godot.pre3b` after each Godot run).
- Commit trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **An enemy owning a perk** (guaranteed_perks, or a party member turned by
   Dominate) gets exactly what a party member gets — no `team` check survives.
2. **A perk owned twice or gained mid-fight** (a level-up between fights, a
   fight status refreshed by `prepare_unit_for_combat` re-running on a weapon
   swap) is counted once, and its once-a-fight limits are not reset.
3. **Conditional bonuses read live** (wielding a sword, below half HP,
   packmates, stationary) still switch on and off mid-fight as before.
4. **Re-entrancy:** a perk trigger whose effect causes the same event (damage
   that answers damage) does not loop (the old `_resolving_perk_trigger` guard
   must have a successor).
5. **Saves:** a character's `perks` list is unchanged; nothing on the sheet
   needs migrating; a game loaded mid-run plays its perks as before.

---

### Task 1: The perk baseline

**Files:**
- Create: `tools/perk_measure.gd`, `tools/verify_perks.gd` + `.tscn`,
  `tools/fixtures/perk_baseline.json`, `tools/fixtures/perk_changes_p1.json`

**Interfaces:**
- Produces: `PerkMeasure.perk_ids() -> Array[String]` (every perk a script
  names today: the 129 passive + any other `has_perk` target, cross perks
  included), `PerkMeasure.measure(host, grid, perk_id) -> Dictionary` (a
  trace), and `verify_perks.gd --write-baseline` / compare mode with
  `perk_changes_p1.json` groups ({why, entries: {perk: {path: value}}}) as
  `verify_items` does.
- A trace runs, for a reference unit that owns ONLY that perk, with the
  perk's skill at its required level and a weapon of that skill's type (or a
  spell of its school) — and for the same unit without the perk — a fixed
  set of probes, recording each probe's numbers: derived stats and getters
  (dodge, accuracy, armor, initiative, damage, spellpower, crit, movement);
  a melee and a ranged exchange (hp/mana/stamina deltas both sides, statuses
  after); a spell cast of the cheapest single-target spell of the perk's
  school (or of each school for a school-less perk); being hit; killing an
  enemy; a dodge; a turn start; applying each of 6 probe statuses (Feared,
  Charmed, Stunned, Poisoned, Slowed, Pushed via a push). Measure mode holds
  the dice (`SpellMeasure._hold_still`). Only the probes whose numbers differ
  from the perk-less run are kept (the trace says what the perk does).

- [ ] **Step 1:** Write `perk_measure.gd` and `verify_perks.gd` (compare mode
  fails on any difference not in `perk_changes_p1.json`; a perk in the
  baseline missing from the run fails).
- [ ] **Step 2:** Run `godot --headless --path . tools/verify_perks.tscn --
  --write-baseline` BEFORE any other change. Expected: `wrote ... (N perks)`
  with N ≥ 129; a perk whose trace is empty (its effect is outside every
  probe: rest, camp, stealth, examine, AI) is listed in the run's output and
  gets a hand-written check in the task that moves it.
- [ ] **Step 3:** Run compare mode. Expected: `VERIFY OK`.
- [ ] **Step 4:** Commit `Perks P1 Task 1: the perk baseline`.

### Task 2: The perk container

**Files:**
- Modify: `scripts/effects/effect_vocab.gd`, `tools/effect_check.py`
  (`validate_perk` / `check_perk`: allowed keys, sheet modifies via
  `validate_sheet_modifies`, the fight part via `validate_status`)
- Modify: `scripts/autoload/character_system.gd` (`static_modifies` gains
  owned perks), `scripts/autoload/combat_manager.gd`
  (`prepare_unit_for_combat`: one loop for upgrades AND perks), anonymous
  prefix `perk:` in `ANONYMOUS_STATUS_PREFIXES`
- Modify: `scripts/ui/tooltip_text.gd` + `tools/content/sections/perks.py`
  (a perk's tooltip/CONTENT context line worded from its data under the
  description, both sides agreeing)
- Test: `tools/verify_perks.gd` (`_check_perk_container`), `tools/test_effect_vocab.py`

**Interfaces:**
- Produces: perk fields `effects`, `while_active`, `triggers`, `flags`,
  `aura`, `unlocks` (validated); `CombatManager.sheet_container_status(kind:
  String, id: String, def: Dictionary) -> String` registering and returning
  `upgrade:<id>` / `perk:<id>`; perk fight statuses category `innate`,
  polarity positive, permanent; a re-run does not reset trigger limits (the
  entry is kept when present, as upgrades' already are).

- [ ] **Step 1: Failing tests:** a test perk registered with `effects`
  (+2 Finesse), `while_active` (+5 dodge `if wielding_sword`), a trigger
  (`hit`, chance 100, Slowed to source) and a flag: a party unit AND an enemy
  unit owning it get the same sheet Finesse, the `perk:<id>` status, the
  conditional dodge only with a sword, the Slowed on hit; a dispel leaves it;
  `prepare_unit_for_combat` run twice keeps one entry and its `limit` count.
  Python: `check_perk` accepts the shape, refuses an unknown key and a
  `while_active` op that is not a modify.
- [ ] **Step 2:** Run; expected FAIL.
- [ ] **Step 3:** Implement. Upgrades and perks share the fight-status code.
- [ ] **Step 4:** Run `verify_perks` and `verify_all.sh`; expected PASS.
- [ ] **Step 5:** Commit `Perks P1 Task 2: a perk is an effect container`.

### Task 3: The old typed format and the odd keys

**Files:** `tools/migrate_perks_p1.py` (create; re-runnable, the migrator for
all P1 data tasks, one function per group), `resources/data/perks.json`,
`scripts/autoload/perk_system.gd`, `scripts/autoload/combat_manager.gd`,
`scripts/combat/combat_stats.gd`, both validators, `scripts/autoload/map_manager.gd`

- The 6 typed perks: `stat_bonus` → `effects` modify (conditional ones →
  `while_active` with `if`); `resistance` → `effects` resist; `stat_conversion`
  → a modify whose amount borrows the source stat (`{"from":
  "target.stat.<src>", "pct": N}`; read-time-safe or a ruling);
  `on_trigger` → `triggers` (PERK_TRIGGERS names mapped onto STATUS_TRIGGERS;
  ledger any that has no status trigger).
- `non_combat: true` → `unlocks: ["<activity id>"]`; `grants_movement_ability`
  → `unlocks: ["movement:<ability>"]` read by MapManager.
- Delete `PerkSystem.get_passive_*`, `get_combat_passives`,
  `_fire_perk_triggers`, `_apply_trigger_effect`, `PERK_TRIGGERS`
  (`PERK_CONDITIONS` stays: it is condition vocabulary).

- [ ] **Step 1: Failing test:** `verify_perks._check_no_typed_perks`: no perk
  has a typed `effects` entry (a dict with `type`), `non_combat` or
  `grants_movement_ability`; Sure Step still opens its ground (an existing
  verify_overworld_spells check stays green).
- [ ] **Step 2:** Run; FAIL. **Step 3:** migrate + delete. **Step 4:**
  `verify_perks` compare (baseline unchanged) and `verify_all.sh`; PASS.
- [ ] **Step 5:** Commit `Perks P1 Task 3: the typed perk format is gone`.

### Tasks 4-8: Moving the hard-coded checks, group by group

Each task takes one group of functions (inventory at
`.superpowers/sdd/<plan>/perk_checks.txt`, regenerated at task start), and for
every `has_perk(..., "<id>")` branch in them: writes the perk's data in
`migrate_perks_p1.py` (a hold with `if`, a trigger, a flag the engine
already reads, an aura), adds any universal vocabulary the branch needs
(validators, resolver, both renderers), deletes the branch, and keeps
`verify_perks` compare green — a difference is either fixed or recorded in
`perk_changes_p1.json` with a ledgered ruling. A perk whose baseline trace was
empty gets its own `verify_perks` check, written failing first (the perk's
data absent), before its branch is deleted.

| Task | Functions (checks) |
|---|---|
| 4 Stats | `get_continuous_stat_bonus` (24), `_calculate_hit_chance` (8), `_calculate_physical_damage` (13), `calculate_equipment_stats` heavy_armor_training (1), `_walking_meditation_bonus` (1), `_get_conditional_perk_bonus` and `_perk_condition_met` readers |
| 5 Blows | `_process_on_hit_perks` (27), `_process_on_dodge_perks` (3), `_check_zoc_reactions` (5), `_kill_unit` (5), `attack_unit` (3), `apply_damage` hit_back_harder (1), `_trigger_cleave` (1), `_crit_wound_negated`, `_opening_is_an_invitation`, `_crit_turned_by_living_fortress`, `arm_chain_fire_chance` (2) |
| 6 Spells | `_process_spell_cast_perks` (22), `SpellPipeline.heal/damage/cleansed` (6), `_cast_spell_resolve` (3), `continuous_recitation` (2, arena + AI), `_apply_status_effect` kindled / lingering_touch (2) |
| 7 States | `_check_perk_status_immunity` (12), `_process_turn_start_perks` (4), `_apply_combat_start_perks` (1), stealth (`_run_stealth_detection`, `_enter_stealth`, `_leave_stealth`, `_on_status_expired`: 4), `use_combat_item` field_surgeon, `_apply_oil` poisoner, `wound_system` (2), `combat_unit.trigger_unbroken`, `_show_examine_window` observe_carefully |
| 8 World | `overworld._do_rest` / `_process_rest_perks` (3), `camp_system` (`perk_req` activities, `_exec_forage`, `_exec_field_surgery`), `shop_system` INVESTMENT_PERK — §5.4b: the perk `unlocks` the activity; the activity's effects are an effect list run by `resolve_world` |

Each: **Step 1** regenerate the inventory and write the failing checks for
empty-trace perks; **Step 2** run, FAIL; **Step 3** migrate the group's data,
add vocabulary, delete the branches; **Step 4** `verify_perks` compare and
`verify_all.sh` PASS; **Step 5** commit `Perks P1 Task N: <group> are data`.
Task 5 also adds `_check_perk_triggers_do_not_loop`: two units each owning a
perk whose `damaged` trigger deals damage back end the exchange (the status
triggers' anonymous damage keeps it finite; assert it terminates and the
total is the first hit plus a bounded echo). Task 4 also adds whatever live conditions the holds need (e.g. "parried last
turn", "stationary N turns", "N allies within R") to `CONDITION_KEYS` in both
validators, read by `EffectResolver._condition_met`.

### Task 9: No perk id in a script; docs

**Files:** `tools/validate_data.py` (a check: no perk id as a string literal
in `scripts/**/*.gd` except a documented allow-list for genuine ownership
checks — requirements, the perk screen, `PerkSystem` itself), spec §"As built
P1", `TODO.md` (the description/code mismatch table for Olaf; P2/P3 next),
`CLAUDE.md`, `README.md`.

- [ ] **Step 1:** Write the check; run; it must PASS (Tasks 4-8 removed every
  branch) — if it fails, the named perks are finished first.
- [ ] **Step 2:** Docs. **Step 3:** `verify_all.sh`. **Step 4:** Commit
  `Perks P1 Task 9: no perk id in a script; documentation`.
