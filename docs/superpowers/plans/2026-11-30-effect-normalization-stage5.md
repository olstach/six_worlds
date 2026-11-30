# Effect Normalization Stage 5 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move the last parallel effect formats onto the effect language:
enemy and summon features, terrain hazards and weapon-attack propagation
(5a); events, quests, map buffs, shrines, camp boons, world statuses, world
spells and the traits' world numbers (5b). Every unbuilt feature they name
gets built.

**Architecture:** 5a is combat-side and reuses stage 4's machinery. A
creature's unique feature is an *innate status* that `prepare_unit_for_combat`
puts on, exactly as worn gear is. Terrain hazards become effect lists in
`terrain.json`, and attacks read `propagation.*` holds. 5b adds one piece: a
`SheetUnit`, a Node that wraps a character dictionary off the battlefield so
that `EffectResolver` runs the same ops on it. Statuses on a character live
in one `statuses` list carried between map and fight. Events, shrines and
world spells become `effects` lists resolved with `container_kind: "world"`.

**Tech Stack:** Godot 4.7 / GDScript, Python 3 tools (`effect_check.py`,
`content_sync.py`, migrators).

**Spec:** `docs/superpowers/specs/2026-11-25-effect-normalization-design.md`
(§4.6, §6 stage 5, §8 "attributes changed mid-fight", §9; §10.10 for the
stage 4 machinery this builds on).

## Global Constraints

- Every piece of vocabulary is universal: usable by spells, perks, items,
  statuses, events alike (Olaf, stage 4).
- **Enemies, summons and the party run on the same rules** (Olaf,
  2026-11-30). Nothing here is gated by allegiance. An enemy can carry a
  persistent status, a summon an innate one; a feature that exists only for
  one side is a finding.
- Unbuilt features named in data are built in this stage, not dropped
  (Olaf, stage 3). A feature too vague to build gets a number picked and a
  ledger ruling.
- Each sub-stage ends with `tools/verify_all.sh` green and the old reader
  **deleted**; migrators are re-runnable and idempotent; `content_sync.py
  --write` after JSON changes; wording in `TooltipText` and the Python
  renderer agree (fixtures regenerated with `--write-wording`).
- Never stage `project.godot`; restore it from
  `.superpowers/backups/project.godot.pre3b` after each Godot run. Back up
  data before each migrator run (`.superpowers/backups/<date>-before-stage5-tN`).
- Saves from before stage 5 load (migrate at load, as `ItemInfo.migrate_old_shape` does).
- Perks stay out of scope (spec §4.6), except where a perk's own code reads a
  format this stage deletes (point it at the new one).
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A save from before stage 5** with live `active_map_buffs` and
   `overworld_statuses` (a poisoned member, a Well-Rested buff) loads with
   both still working.
2. **An event that hurts the party** never kills anyone off the battlefield
   (HP stops at 1, as `hp_loss` did), and a resistance applies to it as it
   would in a fight.
3. **A persistent status crossing into a fight and back.** It is on the unit
   during the fight, its combat count goes down once per fight, and it is
   back on the sheet afterwards with its remaining duration.
4. **An enemy and a summon with the same innate status** behave the same.
   The status is not dispellable (category `innate`, not `magical`).
5. **Terrain hazards for flyers, levitators and ground-immune units** keep
   today's rules: flyers ignore everything, and levitators still get blessed
   ground.

---

## Part 5a — characters and the battlefield

### Task 1: Innate statuses — a creature's features are effects

**Files:**
- Modify: `scripts/autoload/combat_manager.gd` (`prepare_unit_for_combat`, `_spawn_summoned_unit`)
- Modify: `scripts/autoload/enemy_system.gd` (archetype → sheet)
- Modify: `scripts/combat/combat_unit.gd` (`get_pack_bonus` goes)
- Modify: `scripts/effects/effect_vocab.gd`, `tools/effect_check.py` (category `innate`; archetype/template validation)
- Create: `tools/migrate_creatures_5.py`
- Data: `resources/data/enemies/*_archetypes.json`, `resources/data/summon_templates.json`, `resources/data/statuses.json`
- Test: `tools/verify_creatures.gd` + `.tscn` (new scene, registered in `verify_all.sh`)

**Interfaces:**
- Produces: archetype and summon-template field `innate: [status names]`.
  `EnemySystem` copies it to the enemy sheet as `character["innate"]`. A
  companion or party sheet may have one too (a race could, later).
  `prepare_unit_for_combat` applies each innate status (source = the unit,
  duration permanent), and on a re-run it first removes the innate statuses
  it put on, as it does for worn ones.
- Produces: status category `innate`. A dispel, cleanse, steal or transfer
  never takes it (`StatusOps.matches` already needs `magical`; the
  validator refuses `innate` together with `magical`).
- Consumes: stage 4 triggers, auras, flags and `summon`.

**Mapping** (the migrator writes these; numbers from today's data or code):

| Today | Becomes |
|---|---|
| `ai_behavior: pack_bonus` (+3 acc/dodge per packmate beyond the 2nd, cap 12) | innate `Pack_Hunter`: an aura `affects: allies`, radius 99, with a new condition on aura modifies: `same_kind` (same `archetype_id`, or the same summon template). Its scale uses `scale.per: kin_beyond: 1`, capped at 12. **Ruling for the builder:** if a read-time aura modify cannot scale per kin, give the status a `turn_start` trigger that re-applies a stacking `Pack_Strength` (+3/+3 a stack, `max` 4) at stacks = kin − 1 (`modify` mode `set` on stacks). Pick whichever is smaller and ledger it. |
| `special.immovable` | flag `immune:Pushed` on innate `Immovable` |
| `special.spawns_on_turn {unit/archetype, count, every_n_turns}` | innate `Spawner_<id>`: `turn_start` trigger, `if: [{every_n_turns: N}]` (new condition: the status's `turns_active` divisible by N), `summon as count` |
| `on_hit {Status: {chance}}` (archetype and template) | innate `<Id>_Strikes`: `hit` trigger, `status apply ... chance` to `source` |
| `on_turn_start_heal_allies: N` | innate aura, `affects allies`, heal N per turn |
| `special.invisible_until_triggered` | innate `Hidden_Mine`: flags `grants_stealth`, `cannot_be_targeted`; ends on `enemy_enters_reach` reach 1 (`consume`) |
| `special.explodes_on_enemy_contact {damage, type, radius, statuses}` | the same mine status: `enemy_enters_reach` reach 1 → damage to `enemies_in_area` (trigger `radius`), statuses, then `kill` on `caster` (the mine is spent) |
| `special.ignores_smoke_cloud_penalty` | flag `see_through_smoke` (new). Read where smoke blocks sight for attacks. |
| `special.auto_attack_nearest_enemy` | AI, not an effect: `ai_template` gets it. **Ruling:** summons already attack the nearest foe; check it and drop the key if so |
| `special.attack_damage_type` | stays a template field (`damage_type`, already a sheet field); the `special` copy is merged into it |
| `statuses: [...]` on templates (Mirror Image's Ghostly) | renamed `innate` |
| `fixed_hp`, `movement_mode`, `mover`, `duel_stop_hp_pct` | stay sheet/template fields: they are what a creature IS, not effects (ledger ruling) |

After this task nothing reads `special`, `on_hit`, `ai_behavior: pack_bonus`
or template `statuses`, and the validator rejects `special`.
`ai_behavior` keeps `erratic_movement` and `burrow_emerge`, which are AI.

- [ ] **Step 1: Write the failing tests** in `tools/verify_creatures.gd`:
  - `_check_innate_statuses_land` covers three units: an enemy built from `domain_smoking_mirror`, a summoned `Smoking_Mirror`, and a party unit given the same `innate` list. All three carry `Immovable`, and a push moves none of them.
  - `_check_spawner_every_two_turns`: the mirror summons 2 Smoke Imps at its 2nd and 4th turn starts, and none at the 1st and 3rd.
  - `_check_on_hit_is_a_trigger`: a mudling hit applies Slowed with measure mode on (chance lands).
  - `_check_pack_bonus_is_an_aura`: with 4 packmates, each gets +6 accuracy and +6 dodge; with 2, +0; with 7, capped at +12.
  - `_check_mine`: a `Glass_Mine` cannot be targeted. An enemy stepping beside it takes 25 slashing damage and Bleeding within radius 2, and the mine is gone.
  - `_check_innate_not_dispellable`: a dispel and a cleanse leave `Immovable` on.
  - `_check_heal_allies_template`: a Guiding Light heals allies within its aura by 3 at its turn.
- [ ] **Step 2: Run** `godot --headless --path . tools/verify_creatures.tscn`. Expected: FAIL. `innate` is unread, so `Immovable` is missing.
- [ ] **Step 3: Implement.**
  - Add the vocabulary to both validators: category `innate`, condition `every_n_turns`, flag `see_through_smoke`, and the `same_kind` aura condition or the stacking fallback.
  - `prepare_unit_for_combat` applies `character["innate"]`. `_spawn_summoned_unit` copies the template's `innate` onto the summon's sheet; it is applied when the summon is placed, since prepare has already run.
  - `EnemySystem` copies `innate`.
  - Remove `get_pack_bonus` and its two callers.
- [ ] **Step 4: Write `tools/migrate_creatures_5.py`.** It applies the mapping to archetypes and templates and writes the new statuses and auras (with icons). Dry run by default, `--write`. Run it, then run `content_sync.py --write`.
- [ ] **Step 5: Run** `verify_creatures` and `verify_effects`, then add the new names to `verify_effects._added_after_baseline`. Then run `tools/verify_all.sh`. Expected: PASS.
- [ ] **Step 6: Commit** `Stage 5 Task 1: a creature's features are innate statuses`.

### Task 2: Terrain hazards are effect lists

**Files:**
- Modify: `scripts/combat/combat_grid.gd` (`TERRAIN_HAZARDS` keeps name/colour/flags only)
- Modify: `scripts/autoload/combat_manager.gd` (`_process_terrain_effects`)
- Modify: `scripts/ui/tooltip_text.gd` (`terrain_hazard_text`), Python mirror if any
- Data: `resources/data/terrain.json` (a `hazards` block keyed by effect name)
- Test: `tools/verify_creatures.gd` (`_check_terrain_hazards`), `tools/verify_terrain_skills.gd` stays green

**Interfaces:**
- Produces: `terrain.json` → `hazards.<fire|poison|...>`, each with:
  - `turn_start_inside`: an effect list. Its damage amount is borrowed: `{"from": "tile.value"}`, a new borrow source holding the tile's `effect_value` (the hazard's `default_value` when the tile gives none).
  - The flags `water` and `blocks_sight`.
  - `status_chance` 0.3 becomes `chance: 30` on the status effect, and `status_blocked_by` becomes `if: [{target_lacks: ...}]`.
- `CombatGrid.TERRAIN_HAZARDS` keeps `name`, `color`, `default_value`,
  `water` and `blocks_sight` for the renderer. `_process_terrain_effects`
  resolves the hazard's list through `EffectResolver`
  (`container_kind: "terrain"`, no dealer). The flyer, levitate and immunity
  rules stay where they are.

- [ ] **Step 1: Failing test** `_check_terrain_hazards`. A unit standing on each of the 10 hazards gets exactly today's damage, status and chance; the expected values are copied from today's table into the test. A flyer gets nothing. A levitator gets blessed-ground healing only. `Frozen` blocks Ice's Slowed. Wet applies Slowed and Soaked.
- [ ] **Step 2: Run** it. It fails because the borrow source `tile.value` is unknown and the hazards block is missing.
- [ ] **Step 3: Implement** the borrow source in both validators, the data and the resolver call. Delete the old hazard branches.
- [ ] **Step 4: Run** `verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `Stage 5 Task 2: terrain hazards are effect lists`.

### Task 3: Weapon attacks read propagation

**Files:**
- Modify: `scripts/autoload/combat_manager.gd` (`attack_unit` path; `propagation_of`, `_applies_to_spell`)
- Modify: both validators (`applies_to` gains `attack: true` and `weapon_type`)
- Test: `tools/verify_creatures.gd` (`_check_attack_propagation`)

**Interfaces:**
- Produces: a `propagation.<kind>.<field>` hold with `applies_to: {"attack": true}` or `{"weapon_type": "axe"}` reaches weapon attacks. `attack_unit`, after a hit, asks `propagation_of(attacker, {"attack": true, "weapon_type": T})` and runs the same `_propagate`. A spell-shaped dict stands in for the attack: its damage is the blow's, and its statuses are the on-hit ones. Kinds that mean something for a blow: `chain`, `pierce`, `cleave` (new: hits the enemies adjacent to the target, at `pct`). A kind that cannot apply to a blow is refused by the validator when `applies_to.attack` is set.
- The Axes perk's hard-coded `_trigger_cleave` stays (perks are out of scope); a ledger line notes it can become `cleave` later.

- [ ] **Step 1: Failing test.**
  - Three holds go on an attacker: `propagation.chain.count 1`, `applies_to {attack:true}`. A hit on the enemy also hits the nearest second enemy, at the chain's falloff.
  - A `weapon_type: spear` pierce reaches the unit behind the target only with a spear.
  - A spell's `applies_to: {school}` hold does not reach attacks.
- [ ] **Step 2: Run.** FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `verify_all.sh` (verify_spells' baseline must not move). Expected: PASS.
- [ ] **Step 5: Commit** `Stage 5 Task 3: weapon attacks read propagation`.

---

## Part 5b — the world

### Task 4: SheetUnit and one status list per character

**Files:**
- Create: `scripts/effects/sheet_unit.gd` (`class_name SheetUnit extends Node`; commit the class cache)
- Modify: `scripts/effects/effect_resolver.gd` (`container_kind "world"`: damage, heal, resource, status, modify)
- Modify: `scripts/autoload/combat_manager.gd` (statuses carried into and out of a fight)
- Modify: `scripts/combat/status_ops.gd` (`tick_overworld` → resolves `periodic` of world-scope statuses through SheetUnit)
- Modify: `scripts/autoload/save_manager.gd` (migrate `overworld_statuses` → `statuses`)
- Modify: `scripts/effects/effect_vocab.gd`, `tools/effect_check.py` (duration kinds `combats`, `steps`, `hours`; selectors `leader`, `random_member`, `chooser`)
- Test: `tools/verify_world.gd` + `.tscn` (new)

**Interfaces:**
- Produces: `SheetUnit.of(character: Dictionary) -> SheetUnit`, a Node that wraps the very dictionary:
  - `character_data`, `unit_name`, `team` (from the sheet; PLAYER for the party);
  - `current_hp`, `max_hp`, `current_mana`, `max_mana`, `current_stamina`, read and written in `derived`;
  - `heal(n)`, `take_damage(n)`, `has_status(name)`;
  - `status_effects`, the character's `statuses` array;
  - `effect_holds`, the character's `holds` array, so holds survive saving;
  - `is_dead`, always false here; no `grid_position`.

  `ValuePaths` reads its holds as it reads a unit's.
- Produces: `character["statuses"]`, one list for every status a character carries off the battlefield (scope `world` or `persistent`). A status's scope decides where it acts:
  - `world` ticks on map steps;
  - `persistent` is carried into a fight: `prepare_unit_for_combat` moves it onto the unit, and the end of combat moves what is left back;
  - `combat` never leaves a fight.

  Duration kinds `steps`, `combats` and `hours`. A `combats` count goes down once at a fight's end.
- Produces: off the battlefield, damage goes through `Resistance.resolve` and then `SheetUnit.take_damage`. HP stops at 1, and there is no bleed-out: **nothing dies off the battlefield** (the `hp_loss` rule, now universal for `world`).
- Produces: `EffectResolver.resolve_world(effects, caster_sheet, targets, extra := {})`, which builds the context (`container_kind "world"`, caster = `SheetUnit.of(caster)`). The selectors `party`, `leader`, `random_member` and `chooser` are read from `CharacterSystem.get_party()` and `extra.chooser`.
- Consumes: stage 4 `register_anonymous_status`, `prepare_unit_for_combat`.

- [ ] **Step 1: Failing tests** in `verify_world.gd`:
  - `_check_sheet_unit_wraps` covers HP set/get and holds surviving a re-wrap.
  - `_check_world_damage_floors_at_1`: 999 fire damage to a member with 20 HP leaves 1. With 50% fire resistance on the sheet, 10 damage takes 5.
  - `_check_world_dot_ticks`: Poisoned at scope world ticks on `StatusOps.tick_overworld` through its `periodic`, not `damage_per_step`.
  - `_check_persistent_crosses_a_fight`: a `combats: 2` +2 Awareness status is on the unit in a fight, then back on the sheet with 1 left; after a second fight it is gone.
  - `_check_old_save_statuses_migrate`: `overworld_statuses` with `damage_per_step` loads into `statuses`.
- [ ] **Step 2: Run** `godot --headless --path . tools/verify_world.tscn`. FAIL (no SheetUnit).
- [ ] **Step 3: Implement.**
  - Delete `damage_per_step` and `OVERWORLD_DOT_STATUSES`. A DoT's own `periodic` and scope `world` say it keeps ticking on the map.
  - The statuses that persist out of a fight are those with scope `world` or `persistent` (data change via the migrator in Task 5).
- [ ] **Step 4: Run** `verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `Stage 5 Task 4: SheetUnit and one status list`.

### Task 5: Map buffs, camp boons, shrines and the traits' world numbers

**Files:**
- Modify: `scripts/autoload/game_state.gd` (`active_map_buffs`, `decrement_combat_buffs` deleted)
- Modify: `scripts/autoload/character_system.gd` (the map-buff block and its `in_party` guard deleted)
- Modify: `scripts/autoload/camp_system.gd`, `scripts/overworld/overworld.gd` (Well-Rested), `scripts/autoload/map_manager.gd` (shrine `type` dispatch → `effects`)
- Modify: `scripts/autoload/trait_system.gd` (`food_multiplier`, `rest_recovery_multiplier` → value reads), overworld callers
- Modify: `scripts/autoload/map_manager.gd` (`grants_travel_speed_pct`, `grants_concealment` → values and flags)
- Modify: `scripts/map_gen/map_generator.gd` (`_resolve_rewards` emits effects)
- Modify: both validators (namespace `world.` with `food_use`, `rest_recovery`, `travel_speed_pct`; flag `conceals_party`)
- Create: `tools/migrate_world_5.py`
- Data: `traits.json`, `statuses.json`, `map_configs/*.json`, `CONTENT.md` via sync
- Test: `tools/verify_world.gd`

**Interfaces:**
- Produces: the `world.<name>` value namespace, held like `stat.`. `food_use` and `rest_recovery` are multipliers (base 1, multiply-only), and `travel_speed_pct` is flat. It is read with `ValuePaths.apply_to(SheetUnit.of(c), "world.food_use", 1.0)`. Traits hold them in `effects`, for example `{"op":"modify","value":"world.food_use","mode":"multiply","amount":1.5}`.
- Produces: one named status per kind of map buff, scope `persistent`, duration `combats`.
  - `Map_Boon_<Stat>` with the stat or attribute fortify. The anonymous form `boon:<source>:<stat>` is allowed when a value varies.
  - Each boon is now a real attribute hold. The old "attribute buffs translate to derived bits" table (character_system.gd:1553) goes away. **Ruling:** +2 Strength now does what +2 Strength does, as spec §7 did for `Finesse_Plus_2`.
- Produces: shrine/simple data `{"effects": [...]}` replacing `{"type": "heal|mana|buff|damage", "value": ...}`, resolved by `resolve_world` on the party.

- [ ] **Step 1: Failing tests.**
  - `_check_map_buff_is_a_status`: a camp training boon gives each party member `Map_Boon_Accuracy` (+4, 1 combat), seen in the next fight and gone after it.
  - `_check_shrine_effects`: a heal shrine heals 25% and a buff shrine gives its boon.
  - `_check_world_values`: the glutton trait doubles food use and halves rest recovery through `world.` values. A status holding `world.travel_speed_pct` sets `MapManager.travel_speed_bonus_pct`, best member, as today.
  - `_check_old_save_map_buffs`: a save's `active_map_buffs` load as boons on every party member.
- [ ] **Step 2: Run.** FAIL.
- [ ] **Step 3: Implement**, then run `migrate_world_5.py --write` and `content_sync.py --write`.
- [ ] **Step 4: Run** `verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `Stage 5 Task 5: map buffs, shrines and world values are effects`.

### Task 6: Event and quest outcomes are effects

**Files:**
- Modify: `scripts/autoload/event_manager.gd` (`apply_outcome`: the `rewards` and `cost` blocks → one `effects` list resolved by `resolve_world`; outcome `type` routing stays)
- Modify: `scripts/ui/event_display.gd` (the result lines come from the effect log, worded by `TooltipText`)
- Modify: `scripts/autoload/game_state.gd` (quest `reward` → `effects`)
- Modify: `tools/validate_data.py` (`HANDLED_REWARD_KEYS` scraping goes; events validated by `effect_check`)
- Modify: both validators, both renderers (op `grant`)
- Create: `tools/migrate_events_5.py`
- Data: `events/*.json`, `quests.json`, `CONTENT.md`
- Test: `tools/verify_world.gd`; `tools/test_effect_vocab.py`

**Interfaces:**
- Produces: op `grant`, written `{"op":"grant","what":W, ...}`. Each `what` is the one handler, moved from `apply_outcome`:

  | `what` | Fields | What it does |
  |---|---|---|
  | `xp` | `amount` | XP to every member |
  | `gold` | `amount`: number or token | gold, as `_resolve_gold_reward` |
  | `item` | `id`, or a random token | an item |
  | `spell` | `school` | a random spell |
  | `supply` | `kind`, `amount`; negative is a cost | food, herbs, reagents |
  | `flag` | `name`, `value` | a world flag |
  | `karma` | `realm`, `amount` | karma |
  | `trait` | `id`, `remove` | a trait added or removed |
  | `wound` | `id`, `body_location` | a wound |
  | `sever` | `part` | a severed body part |
  | `resurrect` | `hp_pct` | the last fallen member returns |
  | `quest` | `quest` | a quest registered |
  | `skill` | `id`, `amount`, `cap` | a skill raised |

- The old reward keys map onto existing ops wherever one fits:
  - `hp_loss` → `damage`, `plain`, `pct_of max_hp` (the tokens 5/10/25/40);
  - `restore` → `modify resource.* restore pct_of`;
  - `buffs` → the `Map_Boon_*` statuses;
  - `pressure` → `modify pressure.<el>`;
  - `attribute_loss` → `modify attribute.* damage` on a random attribute, or `pick_one`;
  - `gamble` → a `pick_one` with `chance`.

  Targets use the selectors `party`, `leader`, `random_member` and `chooser`.
- Kept: outcome `type`, `text`, `enemy_group`, `shop_id`, `companion_id`,
  `follow_up_event`, `on_victory` and `difficulty`. These say where the story
  goes next; they are not effects.

- [ ] **Step 1: Failing tests.**
  - Python: `grant` validation covers every `what`, its fields and its refusals.
  - GD, `_check_outcome_effects`: three migrated real events are applied. Their XP, gold, flags, a wound, a trait and an HP loss change the sheet and `GameState` exactly as the old `apply_outcome` did, with the old results hard-coded in the test.
  - GD, `_check_event_display_lines`: the result text lists the same things.
- [ ] **Step 2: Run.** FAIL.
- [ ] **Step 3: Implement.** Write `migrate_events_5.py` (all 4 event files and `quests.json`; it reports unmapped keys and refuses to write if there are any). Run `--write` and `content_sync.py --write`. Delete every `if "x" in rewards` branch.
- [ ] **Step 4: Run** `verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `Stage 5 Task 6: event and quest outcomes are effects`.

### Task 7: World spells are effects

**Files:**
- Modify: `scripts/ui/main_menu.gd` (`_apply_overworld_spell` → `resolve_world`; `translocate`, `reveal`, `mob_effect`, `provision` → ops)
- Modify: both validators (`WORLD_SPELL_FIELDS` deleted; new ops), both renderers
- Data: `spells.json` (the overworld blocks → effects), via `tools/migrate_world_spells_5.py`
- Test: `tools/verify_overworld_spells.gd` (exists; its expectations stay, and it now exercises the effect path)

**Interfaces:**
- Produces:
  - op `travel` (`mode: translocate|portal|recall`, `range`, `world`);
  - op `reveal` (today's spec, as fields);
  - op `affect_mob` (`what: sleep|befriend|displace|banish`);
  - `provision` as `grant supply` with `up_to` (tops up, never banks).

  A world spell's party effects (heal, stamina, statuses, removals) resolve through `resolve_world`, and the hand-rolled loop in `_apply_overworld_spell` goes. `map_target` and `world_target` stay as `target` fields (`target.type: "map_tile" | "world"`).
- [ ] **Step 1: Failing test.** Add a check to `verify_overworld_spells` that `WORLD_SPELL_FIELDS` keys are absent from every spell. Every existing check still passes.
- [ ] **Step 2: Run.** FAIL.
- [ ] **Step 3: Implement** and migrate.
- [ ] **Step 4: Run** `verify_all.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `Stage 5 Task 7: world spells are effects`.

### Task 8: Docs

- [ ] Spec §10.11 "As built (stage 5)", TODO (stage 5 done; what is left), `CLAUDE.md` data conventions, `README.md`.
- [ ] Commit `Stage 5 Task 8: documentation`.

## Non-goals (ledger them if touched)

- Perks: their `combat_data`, `has_perk` branches and `non_combat` block (perk normalization).
- Races' `attribute_modifiers`, `resistances` and affinities: creation-time sheet values, not effects.
- AI behaviours: `erratic_movement`, `burrow_emerge`, `ai_template`.
- Weather: no system exists to normalize.
