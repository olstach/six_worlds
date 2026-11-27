# Effect Normalization — Stage 3a: Spells Converted, Numbers Preserved — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every one of the 377 spells is written as `cost`, `target`, `area`, `save` and `effects`, with today's numbers. Casting, enemy AI, scrolls, overworld casts, tooltips and `CONTENT.md` read only that, and the old spell-block readers are deleted. `special` is left alone for 3b.

**Architecture:**
- **Task 1** captures a per-spell golden baseline *before anything changes*: each spell is cast in a scratch fight in a deterministic "measure mode", and everything it does is recorded.
- **Task 2** adds the spell vocabulary and validator.
- **Task 3** gives the resolver a spell context. Spell damage and heal go through one `SpellPipeline`, which keeps today's perk hooks; the old code is pointed at it first, so behaviour cannot move. Save branches, kill and the other TODO §17 carry-overs land here too.
- **Task 4** migrates `spells.json` with a re-runnable script, switches combat casting onto `effects`, and deletes the block readers. The baseline must match.
- **Tasks 5–6** move every other reader: scrolls, AI, overworld casts, camp and shops, then everything that describes a spell.
- **Task 7** moves dispel onto `categories`.
- **Task 8** renames the 15 number-named statuses.
- **Task 9** writes the docs.

**Tech Stack:** Godot 4.7 / GDScript, Python 3, `tools/verify_all.sh`.

**Spec:** `docs/superpowers/specs/2026-11-25-effect-normalization-design.md`:
- §4.3 (a spell), §4.2 (ops), §6 stage 3, §7 (deliberate changes);
- §10.5 (as built in 2b), §10.6 (the stage 3 split — this plan is 3a).

Stage 2b and its follow-ups are merged on `master` (`11b637f`). Branch `normalization-stage3a` already exists with three commits: the weapon double-count fix, spec §10.6, and this plan.

**Owner rulings (binding):**
- every character runs on the same sheet and the same systems: enemies cast through the same path;
- effects stack by default;
- numbers in status names go (2026-11-27: "the point is consistency … I leave it to your decision").

## Global Constraints

- **Branch.** Work on `normalization-stage3a`.
  - Olaf's uncommitted `project.godot`, `resources/data/companions.json` and `resources/data/shops.json` are **never staged**.
  - **Never run `git stash`, `git checkout -- <file>` or `git reset --hard` in the main tree**, which holds those files.
  - RED runs against old code use a throwaway `git worktree` under `.superpowers/` (git-ignored; copy `.godot/imported` into it, or headless Godot hangs). Remove the worktree afterwards.
  - Every commit lists its files explicitly and ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Data and the content sync.** After any JSON change from code, run `python3 tools/content_sync.py --write`.
  - `CONTENT.md` and `tools/content_base.json` may be committed with that output.
  - Before the first data write, copy `CONTENT.md`, `tools/content_base.json`, `resources/data/spells.json`, `statuses.json`, `items.json`, `perks.json` and `resources/data/enemies/` to `.superpowers/backups/2026-11-27-before-stage3a/`. Never delete any backup folder.
- **Numbers are preserved.** The only exceptions are:
  - spec §7 `kill` on bosses (Task 3);
  - the split-truncation fix (Task 3);
  - rulings recorded in a task report under "Changed numbers", each one listed.
- **Stage rules still hold:**
  - `EffectVocab` lists only what is built, and unknown names fail loudly;
  - every vocabulary change is mirrored in `tools/effect_check.py` and tested in `tools/test_effect_vocab.py` in the same task;
  - a new `class_name` commits `.godot/global_script_class_cache.cfg`;
  - use `not x in y`;
  - write `##` docs for a beginner-intermediate reader;
  - `tools/verify_all.sh` exits 0 at the end of every task.
- **Verifier assertions about today's behaviour are never weakened.**
  - Changing a test's *setup* to go through the real path is fine; list it in the report.
  - `verify_spells`, `verify_effects`, `verify_tooltips`, `verify_combat_procs`, `verify_resistance`, `verify_reactions` … keep their current assertions unless a listed ruling changes them.
- **Saves.** Tests use the scratch `SaveManager.SAVE_DIR`. Never write to the real save folder.
- **Perks are not migrated** (spec §4.6). Every perk hook in today's spell code keeps firing, from `SpellPipeline` (Task 3), with the same numbers.
- **`special` is untouched in 3a.** The ~55 `special` keys that code reads today keep being read. The unread ones wait for 3b.

## Review Focus

1. **One cast, several effects.** For example: damage, then a status, then a push whose slam uses the spell's damage type, then a zone left behind. The order and every number must match today. This is pinned by the baseline (Task 1 records the order of what happened; Task 4 compares).
2. **One save, two branches.** A save spell rolls once per target. That roll decides both its `on_save: fail` and `on_save: pass` effects. Ritual's DC bonus applies, and a boss never takes a `kill` branch. Tested in Task 3.
3. **Enemies cast the migrated spells.** An enemy AI turn picks and casts a damage spell, a buff on an ally, and a summon, all through `effects`. Tested in Task 5.
4. **Scrolls and overworld casts use the same effects.** A scroll of a damage spell deals what the baseline scroll did and fires `casts`. An overworld heal heals by the same amount as before. Tested in Task 5.
5. **A spell nobody described.** Every spell's tooltip and `CONTENT.md` line says in words what it does, from `effects`. Tested in Task 6.

---

### Task 1: Spell baseline, captured before anything changes

**Files:**
- Create: `tools/spell_measure.gd`, `tools/capture_spell_baseline.gd` + `.tscn`, and `tools/fixtures/spell_baseline.json`.
- Modify: `scripts/autoload/combat_manager.gd` for a measure-mode switch only. **No other behaviour change.**
- Modify: `tools/verify_spells.gd`, adding `spell_numbers_match_baseline`.

**Interfaces:**
- Produces:
  - `CombatManager.measure_mode: bool` (default false).
  - `CombatManager.forced_save: int`: -1 means roll normally, 0 means every save fails, 1 means every save passes.
  - `SpellMeasure.measure(host, grid, spell_id, branch: int) -> Dictionary`, the "trace".
  - `SpellMeasure.compare(want, got) -> Array[String]` (human-readable differences).

- [ ] **Step 1: Measure mode.**
  - When `measure_mode` is true:
    - the ±15% variance multiplier is 1.0;
    - every percentage chance roll in the spell, status and perk code succeeds (`randf() < p` reads as true);
    - saves follow `forced_save`.
  - Implement it as one helper, `CombatManager.roll_under(pct: float) -> bool`. Route every `randf()`/`randi()` chance roll in the spell cast path and the code it calls through it, replacing the call site in place. Record in the report every roll that was not routed, and why.
  - Variance goes through `CombatManager.variance(spread: float) -> float`.
  - With `measure_mode` false, every existing verifier passes unchanged. This is the step's whole test.
- [ ] **Step 2: `SpellMeasure.measure`.**
  - It builds a reference caster:
    - party sheet; every magic skill and Ritual at 10; Focus 20; mana 9999;
    - every perk the caster could hold switched off, so perk hooks are measured separately in Task 3.
  - It builds reference targets: an enemy probe, an ally probe, a corpse, and an empty ground tile, chosen by `target.type` / `eligible`.
  - It seeds the RNG, casts with `cast_spell`, and returns a trace with these keys:
    - `mana_spent`;
    - per unit `hp_delta`, `mana_delta` and `statuses` (`[status, duration, value, stacks]`);
    - `spawned` (`[template, team, count]`);
    - `zones` (`[id, tiles, turns]`);
    - `moved` (`[unit, from, to]`);
    - `killed`, `gold`, `success`, `reason`;
    - `log`: the ordered list of effect kinds that happened.
  - A save spell is measured twice, with `branch` 0 and 1. Every other spell is measured once.
- [ ] **Step 3: Capture.**
  - `capture_spell_baseline.tscn` writes the fixture for all 377 spells and every save branch.
  - Like `capture_status_baseline`, it refuses to run if the fixture already exists.
  - Also record the scroll path for one damage, one buff and one heal spell: `_use_scroll` with a generated scroll.
  - Also record the overworld cast of every spell that has `heal` or `statuses_caused` and a map use (main_menu's map-cast path), as `overworld:<id>` entries.
- [ ] **Step 4: `spell_numbers_match_baseline`** in `verify_spells`. It runs `measure` for every fixture entry, and fails on any difference, showing the first 25. It also fails on a spell that is missing from, or added to, the fixture. It passes now.
- [ ] **Step 5:** Run `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 6: Commit** with the message `Effect normalization 3a: spell baseline captured (measure mode)`. Commit the fixture.

---

### Task 2: The spell vocabulary and validator

**Files:**
- Modify: `scripts/effects/effect_vocab.gd`, `tools/effect_check.py`, `tools/test_effect_vocab.py` and `tools/validate_data.py`.

**Interfaces:**
- Produces:
  - `SPELL_FIELDS`, `LEGACY_SPELL_FIELDS`, `WORLD_SPELL_FIELDS`, `TARGET_TYPES`, `TARGET_ELIGIBLE`, `AREA_SHAPES`, `AREA_FIELDS`, `SAVE_TIERS` and `SAVE_STATS`;
  - `EffectVocab.validate_spell(spell: Dictionary, where: String) -> Array[String]`, mirrored as `check_spell`.

- [ ] **Step 1: The lists.**
  - `SPELL_FIELDS`: name, schools, subschool, level, theme, tags, description, notes, cost, target, area, save, duration, effects, on_kill, domain, requires, special, upgrades.
  - `WORLD_SPELL_FIELDS`: translocate, map_target, map_target_range, reveal, mob_effect, world_target, provision. These are overworld casts, read by `main_menu` as today; they move in stage 5.
  - `LEGACY_SPELL_FIELDS`: every block Task 4 removes. These are `mana_cost`, `damage`, `damage_type`, `heal`, `statuses_caused`, `statuses_removed`, `status_ops`, `resource_ops`, `aoe`, `save_type`, `save_tier`, `on_failed_save`, `on_passed_save`, `on_allies`, `on_enemies`, `requires_status`, `summon`, `summon_count`, `zone`, `push`, `reposition`, `scatter`, `resurrection`, `aura`, `enemy_only`, `range`, `damage_per_turn`, `cost_modifier` and `damage_modifier`.
  - `AREA_SHAPES`: exactly the shapes `AoEResolver` resolves today.
  - `SAVE_TIERS`: the tiers `_spell_save` reads today.
- [ ] **Step 2: The checks.**
  - `validate_spell` checks:
    - unknown field;
    - `cost.mana` is a number;
    - the target type, eligible and range;
    - the area shape, its size (number or `"battlefield"`) and origin;
    - save stat and tier;
    - every effect, through `validate_effect` with the spell context, where `on_save` is allowed only when `save` is present;
    - `duration` (number, `spellpower`, `until_save`, `permanent`, `until_destroyed`).
  - A spell still carrying a `LEGACY_SPELL_FIELDS` key is accepted by a pre-3a gate until Task 4 removes the gate: `validate_data` runs `check_spell` only on spells that have `effects`.
  - TODO §17 zone shape validation goes here too: `validate_zone` checks the zone's `area` and `duration` with the same area checks.
- [ ] **Step 3: Python tests** in `test_effect_vocab.py`:
  - a valid migrated-shape spell passes;
  - each of these fails: an unknown field, `on_save` without `save`, a bad area shape, a bad save tier, a zone with a bad area.
- [ ] **Step 4:** Run `python3 tools/test_effect_vocab.py`, then `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** with the message `Effect normalization 3a: spell vocabulary and validator`.

---

### Task 3: The resolver's spell context (SpellPipeline, saves, kill, carry-overs)

**Files:**
- Create: `scripts/effects/spell_pipeline.gd` (`class_name SpellPipeline`; commit the class cache).
- Modify:
  - `scripts/autoload/combat_manager.gd`: `_apply_spell_effects` and `_spell_save` call the pipeline;
  - `scripts/effects/effect_resolver.gd`, `effect_context.gd` and `effect_vocab.gd`, plus the Python mirror;
  - `tools/verify_effects.gd` and `tools/verify_spells.gd`.

**Interfaces:**
- Consumes: Task 1's `roll_under` / `variance`.
- Produces:
  - `SpellPipeline.damage(ctx: EffectContext, target: Node, amount: float, type) -> int`;
  - `SpellPipeline.heal(ctx: EffectContext, target: Node, amount) -> int`;
  - `SpellPipeline.save(ctx: EffectContext, target: Node) -> bool`, true meaning passed;
  - `ctx.save_result: Dictionary`, holding one roll per target id;
  - the conditions `target_side: "ally" | "enemy"` and `target_has_status: <name>`.

- [ ] **Step 1: Move the hooks, change nothing.**
  - Move today's spell-damage body out of `_apply_spell_effects` into `SpellPipeline.damage`, unchanged. It covers calculate_magic_damage, Chains of Suffering, Elementalist, variance, Magic_Shield/Golden_Defense, Lord of Death and status_stacks consumption.
  - Move the heal body into `SpellPipeline.heal` the same way: Healing Waters, Karmic Bond, Lingering Warmth and Purifying Stream.
  - Move the save roll into `SpellPipeline.save`, with Ritual's DC bonus. Add `dc_stat` to `save`: the caster's stat that sets the DC, default `focus` for spells, as today.
  - Point the old code at these functions. The baseline (`spell_numbers_match_baseline`) must still pass. That is this step's test.
- [ ] **Step 2: Write the failing checks.**
  - In `verify_effects`:
    - `spell_ctx_damage_uses_pipeline`: a `damage` effect in a spell context with a Chains of Suffering caster gets the +15%, and the same effect in a status context does not;
    - `spell_ctx_heal_uses_pipeline`;
    - `one_roll_two_branches`: a spell with `save`, a fail-branch status and a pass-branch damage. With forced_save 0 only the status lands; with 1 only the damage. A real roll rolls once per target: count the roll calls;
    - `ritual_dc_on_tier_saves`: Ritual 5 raises the DC by today's amount;
    - `kill_spares_bosses`: a `kill` effect `on_save: fail` against a boss takes the pass branch instead (spec §7);
    - `kill_gives_reward_and_finishes_bleeding_out`: `on_kill` gold is paid, and a bleeding-out target is finished;
    - `push_slam_uses_spell_type`: a push from a fire spell slams for fire;
    - `split_keeps_every_point`: a 10-damage split `{fire: 0.5, black: 0.5}` deals 10 total; a 7-damage split deals 7 (largest remainder);
    - `target_pos_set_for_ground`: a ground-aimed spell's effects see `ctx.target_pos`;
    - `side_condition`: `target_side: ally` gates an effect.
  - Run them. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The resolver's `_do_damage` and `_do_heal` call the pipeline when `ctx.container_kind == "spell"`.
  - `on_save` reads `ctx.save_result`, rolling once per target on first need.
  - `kill` refuses a unit tagged `boss` and resolves its pass branch.
  - `on_kill` is paid by the cast (`_cast_spell_resolve`) for each target the cast killed.
  - Push damage type comes from the spell's first damage effect, else physical.
  - The split uses largest remainder.
  - `_cast_spell_resolve` sets `ctx.target_pos`.
- [ ] **Step 4:** Run the checks, then `tools/verify_all.sh`. Expected: PASS.
  - The baseline still matches, except the split spells. List each one under "Changed numbers" with before and after, and add its entries to a `SPELL_CHANGED_NUMBERS` table in `verify_spells`, as Task 4 of 2b did.
- [ ] **Step 5: Commit** with the message `Effect normalization 3a: spell context in the resolver (pipeline, one save roll, kill, carry-overs)`.

---

### Task 4: Migrate spells.json; combat casting reads `effects`

**Files:**
- Create: `tools/migrate_spells.py`. It is re-runnable and idempotent; it prints a dry run by default and writes with `--write`.
- Modify: `resources/data/spells.json`, `scripts/autoload/combat_manager.gd`, `scripts/effects/effect_vocab.gd` (remove the pre-3a gate) and `tools/validate_data.py`.
- Create: `docs/plans/SPELL_MIGRATION_2026-11.md`, listing block → effect and each reader deleted, with `file:line`.

**Interfaces:**
- Consumes: Tasks 2–3.
- Produces: the migrated `spells.json` and `CombatManager.spell_effects_context(caster, spell, power) -> EffectContext`.

- [ ] **Step 1: The mapping.** The script converts each block, keeping today's numbers.

  | Today | Becomes |
  |---|---|
  | `mana_cost` | `cost: {mana}` |
  | `damage` + `damage_type` | `{op: damage, amount, type}`. Formula dicts become magnitudes (`pct_of`, `scale`, borrowed values); a formula no magnitude expresses stays exactly as written and goes in the doc as "→ 3b" |
  | `heal` | `{op: heal, amount}` (`"full"` stays `"full"`) |
  | `statuses_caused` | one `{op: status, action: apply, status, duration: <spell duration>}` each |
  | `statuses_removed` | `{op: status, action: remove, select: …}`, using the tag names today's code maps them to |
  | `status_ops`, `resource_ops` | the status / modify ops 2b built |
  | `aoe` | `area {shape, size, origin, width?}`. A string `upgrade_scaling` goes into `upgrades` unchanged (data only, spec §9) |
  | `save_type` / `save_tier` | `save {stat, tier}` |
  | `on_failed_save` / `on_passed_save` | effects with `on_save: fail/pass`. `instant_kill` becomes `kill`, `damage_pct_of_max_hp` becomes damage with `pct_of`, and `random_one_of` becomes a `pick_one` group if the vocab has one; otherwise build `pick_one` here |
  | `on_allies` / `on_enemies` | effects gated by `target_side` |
  | `requires_status` | `if: [{target_has_status}]` on the spell's effects |
  | `summon` (+ `summon_count`) | `{op: summon, as, count}` at the target tile |
  | `zone` | `{op: zone, zone}` |
  | `push` / `reposition` / `scatter` | `{op: move, …}` with today's numbers (Task 3 fixed the push slam type) |
  | `resurrection` | `{op: resurrect, …}` |
  | `aura` | the aura op 2b built (Task 8 of 2b) |
  | `range` (top level), `enemy_only` | `target.range` and `target.eligible` |
  | `damage_per_turn`, `cost_modifier`, `damage_modifier` (no reader today) | removed. The spell gets `notes: "Unbuilt: …"` and a row in TODO §16, as 2b Task 5 did |

- [ ] **Step 2: Switch casting.**
  - `_cast_spell_resolve` keeps its cost, spellpower and targeting logic (perk hooks included), reading `cost`, `target` and `area`.
  - Per target, it resolves `spell.effects` with `spell_effects_context`.
  - Summons, zones, self-reposition and ground effects are effects resolved once at `target_pos`, not per target. A ground-level effect is one whose op is `summon`, `zone` or a self `move`.
  - Then delete:
    - every block reader in `_apply_spell_effects`, which becomes a thin wrapper or is deleted;
    - `get_spell`'s targeting normalization for removed keys;
    - `_apply_save_gated`;
    - the side-branch code;
    - the legacy `effects` array support.
  - `special` stays read.
- [ ] **Step 3:** Run the script with `--write`, then `content_sync.py --write`.
- [ ] **Step 4: Checks.** `no_legacy_spell_fields`: no spell has a `LEGACY_SPELL_FIELDS` key, and `validate_spell` runs on all of them. `spell_numbers_match_baseline` passes, with only Task 3's listed changes.
- [ ] **Step 5:** Run `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 6: Commit** with the message `Effect normalization 3a: spells are effects; old spell blocks deleted`.

---

### Task 5: The other casters: scrolls, enemy AI, overworld, camp, shops

**Files:**
- Modify:
  - `scripts/autoload/combat_manager.gd` (`_use_scroll`, `get_spell_targets`, `_spell_is_offensive`);
  - `scripts/combat/combat_arena.gd` (AI and targeting preview);
  - `scripts/ui/main_menu.gd` (overworld casts);
  - `scripts/autoload/camp_system.gd`, `shop_system.gd` and `character_system.gd`.

**Interfaces:**
- Consumes: Task 4.
- Produces: `SpellInfo` static helpers in `scripts/effects/spell_info.gd`, a new class:
  - `damage_of(spell) -> int`
  - `heal_of(spell) -> Variant`
  - `statuses_applied(spell) -> Array[String]`
  - `is_offensive(spell) -> bool`
  - `mana_cost(spell) -> int`
  - `has_ground_effect(spell) -> bool`

  Every reader that used to peek at a block asks these.

- [ ] **Step 1: Write the failing checks.**
  - `scroll_casts_fire_casts`: a scroll of a fire spell fires `casts` with schools `["fire", …]`.
  - `scroll_matches_baseline`: the Task 1 scroll entries match.
  - `ai_casts_migrated_spells`: an enemy AI turn, with a damage spell, an ally buff and a summon available in three set-ups, casts each through `effects`.
  - `overworld_cast_matches_baseline`: the `overworld:` entries match.
  - Run them. Expected: FAIL.
- [ ] **Step 2: Implement.**
  - `_use_scroll` casts through the same `_cast_spell_resolve` path, with its baseline scroll spellpower, and fires `casts`. This is the TODO §17 item.
  - Every block peek in these files goes through `SpellInfo`.
  - `main_menu`'s map heal and map statuses resolve the spell's `heal` / `status` effects. The world fields stay as they are.
- [ ] **Step 3:** Grep: `grep -rnE '"(mana_cost|statuses_caused|damage_type|statuses_removed|on_failed_save)"' scripts/` finds no spell reader left.
- [ ] **Step 4:** Run `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** with the message `Effect normalization 3a: scrolls, AI and overworld cast from effects`.

---

### Task 6: Everything that describes a spell

**Files:**
- Modify:
  - `scripts/ui/tooltip_text.gd`: add `static func spell(spell: Dictionary, caster: Node = null) -> String`, built on `describe_effects` from 2b;
  - `scripts/ui/main_menu.gd` (the spellbook);
  - `scripts/ui/shop_ui.gd`;
  - the combat arena's spell tooltip;
  - `tools/content/sections/spells.py` and its tests;
  - `tools/verify_tooltips.gd`.
- Create: `tools/fixtures/spell_wording.json`, the parity fixture, written the same way as `status_wording.json`.

- [ ] **Step 1: Write the failing checks.**
  - `spell_tooltip_from_effects` for six spells: a damage spell, a save spell with two branches, a summon, a zone, a heal and an area debuff. Each tooltip contains its expected phrase, e.g. `40 fire damage`, `Save (Constitution, hard): on a fail …`, `Summons a Yaksha`.
  - `every_spell_has_words`: every spell's tooltip says more than its name, cost and level.
  - `spell_wording_matches_fixture`, plus a Python parity test against `statuses.py`-style `effect_parts`, as 2b Task 7 did.
  - Run them. Expected: FAIL.
- [ ] **Step 2: Implement.**
  - The spellbook, the shop and the arena all call `TooltipText.spell`.
  - `spells.py` builds its context line from `effects`. It shares the Python describe port with `statuses.py`; factor the port into `tools/content/sections/_effects_words.py`.
- [ ] **Step 3:** Run `content_sync.py --write` and `tools/verify_all.sh`. Expected: PASS. List representative before/after lines in the report.
- [ ] **Step 4: Commit** with the message `Effect normalization 3a: spell descriptions from effects`.

---

### Task 7: Dispel on categories

**Files:**
- Modify: `resources/data/statuses.json`, `scripts/effects/status_ops.gd`, `scripts/effects/effect_vocab.gd` (+ mirror), `tools/migrate_statuses.py`, `tools/verify_effects.gd` and the spells' remove selectors.

- [ ] **Step 1: Write the failing checks.**
  - `dispel_selects_by_category`: a `dispel` remove takes statuses in `magical`, and a `cleanse` remove takes those whose `categories` include what today's `dispel_methods: ["cleanse"]` means.
  - The 2b fixture `tools/fixtures/status_tags.json` still matches: every selector picks the same statuses.
  - `no_dispel_keys`: no status has `dispellable` or `dispel_methods`.
  - Run them. Expected: FAIL.
- [ ] **Step 2: Implement.**
  - Each `dispel_methods` entry becomes a category. A status that is dispellable but whose only method is `cleanse` gets `cleansable`, for example. Add any new category to `STATUS_CATEGORIES`.
  - `StatusOps` selectors read `categories`.
  - Delete the two keys from `STATUS_FIELDS` and from the data.
- [ ] **Step 3:** Run `content_sync.py --write` and `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 4: Commit** with the message `Effect normalization 3a: dispel reads categories`.

---

### Task 8: Statuses named without numbers

**Files:**
- Modify: `resources/data/statuses.json`, every data file that names one of the 15 statuses (spells, items, perks, auras, zones, events), `CONTENT.md` via the sync, and the verifier fixtures' keys.
- Create: `tools/rename_statuses.py`, re-runnable, with its rename table at the top.

- [ ] **Step 1: The rename table.** No number stays in a name. Where one effect comes in several strengths, the names use `Minor` / `Major`. Otherwise the name is plain.

  | Today | New |
  |---|---|
  | `Water_Vulnerable_25` / `Water_Vulnerable_50` | `Water_Vulnerable_Minor` / `Water_Vulnerable_Major` |
  | `Fire_Vulnerable_50` | `Fire_Vulnerable` |
  | `Physical_Resist_50` | `Physical_Resist` |
  | `Fire_Resistance_25` | `Fire_Resistance` |
  | `Armor_Debuff_50` | `Armor_Debuff` |
  | `Melee_Attack_Debuff_50` | `Melee_Attack_Debuff` |
  | `Ranged_Attack_Debuff_50` | `Ranged_Attack_Debuff` |
  | `Ranged_Damage_Debuff_50` | `Ranged_Damage_Debuff` |
  | `Strength_Plus_2` | `Strengthened_Minor` if `Strength_Buff` / `Strengthened` already cover the same effect at another strength; else `Strength_Up` |
  | `Finesse_Plus_2` / `Focus_Plus_3` / `Awareness_Plus_3` | `Finesse_Up` / `Focus_Up` / `Awareness_Up` |
  | `Constitution_Minus_2` / `Focus_Minus_2` | `Constitution_Down` / `Focus_Down` |

  The implementer checks each against existing names for a same-effect family before choosing a plain name, and lists the final table in the report.
- [ ] **Step 2: Write the failing check.** `no_number_in_status_names`: no status name matches `_\d+$` or `_(Plus|Minus)_\d+`; every reference in data resolves; and both golden comparisons — the 2b `status_baseline` and Task 1's `spell_baseline` (whose traces name statuses) — map old names to new through the rename table, read from one place (`tools/fixtures/status_renames.json`, written by the script).
- [ ] **Step 3:** Run the script, then `content_sync.py --write` and `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 4: Commit** with the message `Effect normalization 3a: no numbers in status names`.

---

### Task 9: Documentation

- [ ] **Step 1:**
  - Spec §10.7 "As built (stage 3a)": every name or detail that differs from §4.3, and the measure mode.
  - TODO §17: mark 3a done and tick its carry-overs; list what 3b and 3c inherit; add a "Found during 3a" list.
  - `CLAUDE.md`: one line on the spell shape if a reader needs it.
  - `README.md`, if it describes spell data.
- [ ] **Step 2:** Run `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 3: Commit** with the message `Effect normalization 3a: documented`.
