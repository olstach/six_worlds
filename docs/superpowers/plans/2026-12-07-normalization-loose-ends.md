# Normalization Loose Ends — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One difficulty ladder for fights, rolls and saves; summons built
like enemies from templates and a spell-level budget; the camp menu as
effect-list data; the item special cases as vocabulary; a ruling list for
the duplicate statuses.

**Architecture:** A small `Difficulty` class holds the six words and their
three tables; `EnemySystem` loses tiers and splits budgets by `share`.
`EnemySystem.build_summon(template_id, xp_budget)` reuses `_build_enemy`'s
attribute/skill/kit steps without birth or background, and
`CombatManager._spawn_summoned_unit` calls it with
`CombatManager.summon_budget(...)`. Camp activities move to
`camp_activities.json`, run by `EffectResolver.resolve_world`. Each change is
measured against a baseline taken first.

**Tech Stack:** Godot 4.7 GDScript; Python 3 tools.

**Spec:** `docs/superpowers/specs/2026-12-07-normalization-loose-ends-design.md`

## Global Constraints

- `tools/verify_all.sh` green after every task; `python3 tools/content_sync.py --write`
  after JSON changes; wording fixtures regenerated with
  `godot --headless --path . tools/verify_tooltips.tscn -- --write-wording`.
- Both validators (`EffectVocab`, `tools/effect_check.py`) and both renderers
  (`TooltipText`, `tools/content/sections/_effects_words.py`) agree.
- Migrators are re-runnable Python in `tools/`, data backed up to
  `.superpowers/backups/` first; never delete backups.
- Never stage `project.godot` (restore it from
  `.superpowers/backups/project.godot.pre3b` after Godot runs); never write
  the real save folder. A new `class_name` commits
  `.godot/global_script_class_cache.cfg`.
- Commit per task, trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`;
  ledger `.superpowers/sdd/2026-12-07-normalization-loose-ends/progress.md`
  with every ruling.
- The words: `trivial easy medium hard very_hard impossible`; no aliases.
- Vocabulary is universal; no template, spell or activity id in a script.

## Review Focus

1. An old game save holding `normal`/`difficult`/`brutal` or a pending fight
   with a tiered encounter: loads and maps the word once (Task 2 test).
2. A summon from a status, zone, raise or the Lord of Death (no spell): gets
   its `level` from data and a sane budget, never 0 HP (Task 3 test).
3. An enemy summoner's summon killed by the party: half XP, no gold even
   under Midas Touch, nothing dropped (Task 4 test).
4. A camp activity whose effect needs a choice (which item, which
   companion) when there is nothing to choose: refuses and spends nothing
   (Task 6 test).
5. The Damaru with a spell that fails to cast: no rhythm; a full rhythm on a
   spell of 0 cost: spent without a negative cost (Task 5 test).

---

### Task 1: The before-snapshot

**Files:**
- Create: `tools/loose_ends_measure.gd`, `tools/verify_loose_ends.gd`, `tools/verify_loose_ends.tscn`,
  `tools/fixtures/loose_ends_baseline.json`
- Modify: `tools/verify_all.sh` (run the new scene)

**Interfaces:**
- Produces: `LooseEndsMeasure.summons() -> Dictionary` — per template id,
  the spawned unit's `{max_hp, damage, armor, dodge, accuracy, initiative,
  movement, max_mana}` for the "normal" reference caster
  (`SpellMeasure.caster_sheet({"caster": "normal", ...})`, Summoning 5) at
  spellpower bonus as cast by its spell (template ids with no spell: bonus 0);
  `LooseEndsMeasure.encounters() -> Dictionary` — per encounter id, the
  party budget and each slot's budget at difficulty `normal` and band
  `common` (`EnemySystem.resolve_party_budget` and the slot split);
  `LooseEndsMeasure.rolls() -> Dictionary` — DC per old roll word at best
  value 10; `LooseEndsMeasure.save_shifts() -> Dictionary`.
- `verify_loose_ends.gd` `--write-baseline` writes the fixture;
  `EXPECTED_CHECKS` counts its checks.

- [ ] **Step 1:** Write the measure and the scene with one check
  `_check_baseline_present` (fails while the fixture is missing).
- [ ] **Step 2:** Run `godot --headless --path . tools/verify_loose_ends.tscn` → FAIL "no baseline".
- [ ] **Step 3:** Run with `-- --write-baseline`; commit the fixture.
- [ ] **Step 4:** Run again → `VERIFY OK (1 checks)`; `tools/verify_all.sh` green.
- [ ] **Step 5:** Commit `Loose ends Task 1: the before-snapshot`.

### Task 2: One difficulty ladder

**Files:**
- Create: `scripts/combat/difficulty.gd` (`class_name Difficulty`), `tools/migrate_difficulty.py`
- Modify: `resources/data/enemies/encounter_budgets.json` (`difficulty` six
  entries 0.5/0.75/1.0/1.35/1.75/2.25; drop `tier_multipliers`,
  `difficulty_aliases`, the `boss` entry), `*_encounters.json` (drop `tier`,
  add `share` per fixed entry and per group, `boss: true` on the four boss
  fights), `*_archetypes.json` (drop `tier`), `events/*.json` and
  `map_configs/*.json` (fight words; roll words), any save spec with
  `tier` in spells/perks/items/zones/terrain;
  `scripts/autoload/enemy_system.gd` (remove `TIER_ORDER`,
  `resolve_encounter_tier`, tier filter in `_pick_archetype_for_role`; split
  by `share`), `scripts/autoload/event_manager.gd` (`DC_TIER_MODIFIERS` →
  `Difficulty.ROLL_DC`), `scripts/combat/save_system.gd` (`TIERS` →
  `Difficulty.SAVE_SHIFT`, default `medium`), `scripts/autoload/save_manager.gd`
  (map old words on load via `Difficulty.from_old`), `combat_arena.gd:407`
  and `overworld.gd:548` and `map_generator.gd:1283` (default `medium`),
  `tools/validate_data.py`, `tools/effect_check.py`, `scripts/effects/effect_vocab.gd`
  (save `tier` from `Difficulty.WORDS`), `tools/verify_enemy_xp.gd` and any
  verifier naming tiers.

**Interfaces:**
- Produces: `Difficulty.WORDS: Array[String]`, `Difficulty.BUDGET_KEY`
  (fight multipliers stay in JSON), `Difficulty.ROLL_DC: Dictionary`
  (2/5/9/13/17/20), `Difficulty.SAVE_SHIFT: Dictionary` (−8/−4/0/4/8/12),
  `Difficulty.from_old(word: String) -> String` (normal→medium,
  difficult→hard, very_difficult→very_hard, almost_impossible→impossible,
  moderate→medium, brutal→very_hard, boss→impossible; a ladder word
  unchanged; else `medium`).
- Python mirror: `effect_check.py` reads `WORDS` from `difficulty.gd` with `_gd_list`.

- [ ] **Step 1: Failing checks** in `verify_loose_ends.gd`
  `_check_difficulty_ladder`: every fight word in events and map configs is
  in `Difficulty.WORDS`; `EnemySystem.resolve_party_budget(id, realm, "medium")`
  for each encounter equals `realm_base × chosen word's multiplier ×` band,
  and its migrated word is the nearest ladder value to the baseline's old
  `tier × difficulty` (ties harder); each slot's share of the budget equals
  the baseline's slot share to within 1 XP; roll DCs per word equal the
  baseline's under `from_old`; `SaveSystem.dc_for(..., "very_hard")` equals
  the baseline's `brutal`; `Difficulty.from_old("difficult") == "hard"`.
  Python test `test_difficulty_words` in `tools/test_effect_vocab.py`:
  `"normal"` refused as a save tier, `"medium"` accepted.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Write `migrate_difficulty.py` (backups, nearest word, ties
  harder; pooled encounters use the pool's most common tier and are
  printed); run it; change the code as listed; old-save mapping in
  `save_manager.gd` for `pending_combat_mob` and saved map mobs.
- [ ] **Step 4:** Run the scene → PASS; `content_sync.py --write`; `verify_all.sh` green.
- [ ] **Step 5:** Ledger (the pooled cases; any fight whose size moved more
  than one ladder step's worth); commit `Loose ends Task 2: one difficulty ladder`.

### Task 3: Summons built like enemies

**Files:**
- Create: `tools/migrate_summons.py`
- Modify: `resources/data/summon_templates.json` (archetype shape:
  `name`, `attribute_weights`, `skill_priorities`, `guaranteed_spells`,
  `guaranteed_perks`, `equipment_template` (natural weapon/hide only),
  `innate`, `resistances`, `tags`, `ai_template`, `actions`, `summoned: true`;
  no `base_*`), `encounter_budgets.json` (`summons.level_base` 1-9),
  `resources/data/ai_templates.json` (an `inert` template for objects),
  `scripts/autoload/enemy_system.gd`, `scripts/autoload/combat_manager.gd`
  (`_spawn_summoned_unit` 5015-5190, the Lord of Death call 3338, `on_kill.raise` 9020),
  `scripts/effects/effect_resolver.gd` (summon op 1216/1236 pass the level),
  `scripts/effects/value_paths.gd` (drop the no-`attributes` exception),
  `scripts/effects/effect_vocab.gd` + `tools/effect_check.py` (summon field
  `level` 1-9 required outside a spell, `budget_pct`), statuses/zones with a
  summon op (add `level`), `tools/validate_data.py` (template shape).

**Interfaces:**
- Consumes: Task 1 baseline `summons()`.
- Produces: `CombatManager.summon_budget(caster: Node, level: int,
  spell_bonus: int, budget_pct: float = 100.0) -> int` =
  `level_base[level] × (1 + spell_bonus/100) × budget_pct/100 ×
  (1 + ValuePaths stat.summon_budget_pct of caster / 100)`;
  `EnemySystem.build_summon(template_id: String, xp_budget: int) -> Dictionary`
  (a character sheet, `update_derived_stats` done, no birth/background, no
  loot kit); `_spawn_summoned_unit(caster, summon_id, target_pos, level: int,
  spell_bonus: int, budget_pct := 100.0)`.
- Calibration (`migrate_summons.py`): weights and skills from each
  template's old numbers and tags (HP → Constitution, damage → Strength or
  its magic school's attribute, dodge/initiative → Finesse/Awareness, its
  `damage_type` element → that school's skill); `level_base[L]` chosen so the
  mean max_hp and damage of level-L summons for the reference caster sit
  nearest the baseline's (one number per level, least squares on both).
  Object templates (no attack or `base_movement` 0 in the old data):
  Constitution only, `ai_template: inert`.

- [ ] **Step 1: Failing checks** `_check_summons_are_built`: every template
  spawned for the reference caster has `character_data.attributes` and
  `derived` from `update_derived_stats`; a level-9 summon's budget exceeds a
  level-1's; doubling spell bonus raises the budget by the formula; a
  status/zone summon with `level` 3 gets `level_base[3] × (1 + bonus/100)`;
  `summoner_id` set; an attribute hold on a summon changes its derived stats;
  each object template has 0 skills and `inert` AI; per-level mean HP and
  damage within 25 % of the baseline (the rest is the balance list). Python:
  a summon effect outside a spell without `level` is refused.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Migrator; `build_summon`; `summon_budget`; rewire the four
  spawn callers; the Summoning skill's `summon_hp_pct` row becomes
  `summon_budget_pct` (same numbers) in `perks.json base_bonuses`, the
  Jeweled Pagoda's `empowers_next_summon` becomes +200 % budget on the next
  summon (a status holding `stat.summon_budget_pct` 200, counted in casts,
  1); remove the old post-build multipliers.
- [ ] **Step 4:** PASS; write the balance list (per template before/after HP,
  damage) into the ledger; `verify_all.sh` green.
- [ ] **Step 5:** Commit `Loose ends Task 3: summons are built like enemies`.

### Task 4: Summons belong to their summoner

**Files:**
- Modify: `scripts/effects/value_paths.gd` (the `summons.` namespace),
  `scripts/effects/effect_vocab.gd`, `tools/effect_check.py`,
  `scripts/ui/tooltip_text.gd`, `tools/content/sections/_effects_words.py`,
  `scripts/autoload/combat_manager.gd` (rewards), `tools/test_effect_vocab.py`.

**Interfaces:**
- Produces: value path prefix `summons.` + any stat path (`summons.stat.max_hp`):
  a hold on a unit under it applies to each living unit whose
  `summoner_id` is that unit, read when the summon's derived stats are
  worked out and refreshed when the summoner's holds change; words
  "your summons: +10% max HP".
- Rewards: a dead unit with `summoner_id` set pays `xp_earned / 2` (rounded
  down), its `on_kill` gold is 0, and it drops nothing.

- [ ] **Step 1: Failing checks** `_check_summons_follow_summoner`: a
  summoner holding `summons.stat.max_hp` fortify 10 % has a summon with
  +10 % max HP, another unit's summon unchanged; removing the hold removes
  it. `_check_summon_rewards`: an enemy summon killed by the party gives half
  its XP, 0 gold with Midas Touch, no loot entry. Python: `summons.stat.max_hp`
  accepted, `summons.summons.x` refused; wording line.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS, wording
  fixtures regenerated, `verify_all.sh` green.
- [ ] **Step 5:** Commit `Loose ends Task 4: summons belong to their summoner`.

### Task 5: The item special cases

**Files:**
- Create: `tools/migrate_item_specials.py`
- Modify: `resources/data/items.json`, `resources/data/statuses.json`
  (`Damaru_Rhythm`), `tools/generate_implements.py`,
  `scripts/autoload/combat_manager.gd` (remove `damaru_charges` 5195-5203,
  `special_attack == "sweep"` 2523, `pass_through` 9337),
  `scripts/combat/combat_unit.gd` (`damaru_charges`), durability code (the
  universal fragile read), `scripts/ui/item_tooltip.gd` and the item name/value
  code (gilding), `scripts/effects/effect_vocab.gd` `ITEM_BASE_FIELDS`, both
  validators.

**Interfaces:**
- `Damaru_Rhythm`: stacking, max 3, permanent in the fight; the Damaru's
  worn `triggers` add a stack on the carrier's `spell_cast` event (a spell
  that actually went off); at 3 stacks a `while_active` hold
  `stat.mana_cost_pct` −`charge_discount` (40) gated `if stacks_at_least 3`,
  and the status is removed by the next spell's cast (a trigger that removes
  it after the discounted spell is paid). Cost never below 0.
- Urumi: `propagation.cleave` hold on the item `applies_to {attack: weapon}`
  with the old sweep's reach and `accuracy` −15 on swept blows.
- Chakram: `propagation.pierce` 1 on its attacks; `retrievable` → a flag
  `returns_when_thrown` the throw code reads universally.
- Fragile: flag `fragile` read by the durability loss code (×2).
- Gilding: stays a field; name prefix "Gilded", value ×1.5, tooltip line
  "Gilded (gold)" — *values my call, ledgered*.

- [ ] **Step 1: Failing checks** `_check_item_specials`: three spells cast
  with a Damaru give 3 stacks, the fourth costs 40 % less and clears them; a
  failed cast adds none; Urumi blow sweeps its neighbours at −15 accuracy;
  Chakram passes through one; obsidian loses 2 durability where steel loses 1;
  no item in data carries `special_mechanic`, `special_attack`,
  `pass_through`, `retrievable`, `charge_max`, `charge_discount`.
- [ ] **Step 2:** FAIL. **Step 3:** Migrator, data, code, generator.
  **Step 4:** PASS; content sync; `verify_all.sh` green.
- [ ] **Step 5:** Commit `Loose ends Task 5: the item special cases are vocabulary`.

### Task 6: Camp activities are data

**Files:**
- Create: `resources/data/camp_activities.json`
- Modify: `scripts/autoload/camp_system.gd` (table and the 27 `_exec_*`
  bodies → a loader and one `execute_activity` that resolves the activity's
  `effects`), `scripts/overworld/overworld.gd` (Safe Campsite 1363-1398,
  Well Rested 1425-1433 → rest-time effects), `scripts/effects/effect_resolver.gd`
  (new world ops), `effect_vocab.gd`, `effect_check.py`, both renderers,
  `tools/content/sections/` (a camp activities section: name, description,
  effect_desc are writing), `tools/validate_data.py`.

**Interfaces:**
- An activity: `{id, name, category, skill_req?, skill_req_any?,
  skill_req_any_weapon?, unlock_req?, min_tier, costs, description,
  effect_desc, enhanced_pct?, effects}`; `execute_activity(id, performer,
  party, enhanced) -> {message, ok}` keeps its signature;
  `resolve_world(effects, ctx)` with `ctx.caster` = performer and
  `ctx.magnitude_mult` 1.5 when enhanced.
- New universal world ops only where an existing op cannot say it (each
  named in the ledger with its reason), e.g. `improve_item {slot_choice,
  pct}`, `teach_spell {}`, `reveal {radius}` (exists) — a choice an op needs
  is made by the existing camp choice UI and passed in `ctx`.
- Rest-time: `rest:` unlock effects run by the rest code at rest end through
  `resolve_world`; Safe Campsite's ambush and disturbance reductions become
  `world.` value holds the rest code reads.

- [ ] **Step 1: Failing checks** `_check_camp_activities`: the JSON has all 27
  ids of the old table with the same requirements and costs; each activity
  run on a fixed-seed party produces the baseline's outcome (Task 1 gains a
  `camp()` measure in this step if not present: message, party state diff);
  an activity needing a choice with nothing to choose refuses and spends no
  cost; `camp_system.gd` has no `_exec_`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS; content
  sync; wording fixtures; `verify_all.sh` green.
- [ ] **Step 5:** Commit `Loose ends Task 6: camp activities are data`.

### Task 7: The duplicate statuses list

**Files:**
- Create: `tools/list_duplicate_statuses.py`; output in TODO §17.

- [ ] **Step 1:** Script groups statuses whose `while_active`, `periodic`,
  `triggers`, `flags`, `stacking`, `upkeep` and `icon`-less content are
  equal, with every reference (spells, items, perks, zones, auras, enemies).
- [ ] **Step 2:** Write the groups into TODO §17 as one line each with a
  proposed merge-or-differentiate; ask Olaf; carry out his rulings in a
  follow-up commit (`Loose ends Task 7: duplicate statuses`).

### Task 8: Docs and the final review

- [ ] README, CLAUDE.md (difficulty words, summons, camp data), TODO (§13a
  loose ends done, §17 items ticked), spec "As built"; `verify_all.sh`;
  commit `Loose ends Task 8: documentation`; fresh opus review of the range;
  fix; report; ask about merge.
