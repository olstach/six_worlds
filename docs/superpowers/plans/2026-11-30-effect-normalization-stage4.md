# Effect Normalization — Stage 4: Items, Upgrades, Traits, Mantras — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Everything an item, upgrade, trait or mantra *does* is written in the effect language: containers of `effects`, `flags` and `triggers` that the existing resolver and status machinery run. The bespoke readers go: `weapon_oil`, `charm_buff`, the proc-chance table, `_get_talisman_perks`, `passive` lifesteal, `on_crit_status`, `mantra_stat_bonuses` and `_apply_mantra_tick`.

**Architecture:**
- **Task 1** captures an item baseline first: each consumable used, each oil and charm applied, each passive item worn, all in a scratch fight in measure mode.
- **Task 2** adds the vocabulary: an item container and an anonymous status.
  - A consumable is `targeting` + `effects`, as a spell is.
  - Anything that lasts (an oil, a charm, a worn item's passive, an upgrade's trigger) is a **status**. It is either named in `statuses.json`, or defined inline on its owner as an anonymous status registered under `"<kind>:<id>"`. Then flags, triggers, holds, auras, saves and stacking all come for free.
- **Tasks 3–5:** consumables and bombs, then oils, then charms.
- **Task 6** makes worn equipment a container:
  - authored passives;
  - generated weapon and armor traits;
  - talisman perks;
  - granted statuses and auras;
  - plus a save-game migration for items already generated.
- **Task 7:** ammo.
- **Task 8:** upgrades.
- **Task 9:** traits.
- **Tasks 10–11:** mantras.
- **Task 12:** docs.

**Tech Stack:** Godot 4.7 / GDScript, Python 3, `tools/verify_all.sh`.

**Spec:** `docs/superpowers/specs/2026-11-25-effect-normalization-design.md`:
- §4.6 (items, upgrades, traits, mantras);
- §6 stage 4;
- §7 (deliberate changes);
- §10.5, §10.7–10.9 (what the effect language is as built).

## Global Constraints

- **Branch and git.**
  - Work on the current branch (`normalization-stage3b-special`, equal to `master`); a new branch name needs a checkout, which the main tree does not allow. Never `git checkout`, `stash` or `reset` in the main tree.
  - `project.godot` is never staged. Every commit lists its files explicitly and ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Backups.** Before the first data write, copy these to `.superpowers/backups/2026-11-30-before-stage4/`:
  - `CONTENT.md`, `tools/content_base.json`;
  - `items.json`, `ammo.json`, `upgrades.json`, `traits.json`, `perks.json`, `statuses.json`, `auras.json`;
  - `equipment_tables.json`, `talisman_tables.json`.

  Never delete a backup.
- **Verification.**
  - After any JSON change, run `python3 tools/content_sync.py --write`.
  - Every task ends with `tools/verify_all.sh` printing `ALL CHECKS PASSED`.
  - After any lone godot run: `cp .superpowers/backups/project.godot.pre3b project.godot`.
- **Numbers are preserved.** The item baseline (Task 1) must match after every task, except for the entries in `tools/fixtures/item_changes_4.json`. That fixture is grouped like `spell_changes_3b.json`, and each group says why its entries changed.
  - **Allowed changes:** the unbuilt-made-built items in Tasks 6 and 8 (Magic Mirror on 24 talismans, the nine unread upgrade effects).
  - Anything else that moves is a bug.
- **Owner rulings (binding):**
  - One character sheet: enemies wear, drink and chant through the same paths.
  - Effects stack by default.
  - Perks are out of scope (§4.6). Every perk that touches these systems keeps working (Alchemy and Poisoner lengthening oils, Chöd, the damaru, the phurba throw). Mantras are in scope as the spec names them.
- **One shape per thing.** When a reader moves to the new shape, the old field is deleted from the data and the validator refuses it (as `special` was).

## Review Focus

1. **An old save holding a generated item in the old shape** (`passive`, `traits` with `poison_chance` …) must load and work as the new shape. Task 6 adds `SaveManager._migrate_item_shapes` and a test that loads such an item.
2. **Gear changed between fights** must leave no stale worn status: worn containers are rebuilt at every combat start (Task 6 test: swap an amulet, start a new fight, the old one's Magic Mirror is gone).
3. **The same item worn twice** (two rings) gives both their effects: worn status ids are per slot (`worn:<slot>`), not per item id (Task 6 test).
4. **An enemy with equipment** gets the same worn containers as a party member (Task 6 test with an enemy wearing a Magic-Mirror talisman).
5. **A second oil or a charm of another school:**
   - a new oil replaces the old one (one oil at a time, as today);
   - a charm is spent only by a spell of its own school.

   Tests in Tasks 4 and 5.

---

### Task 1: The item baseline

**Files:**
- Create: `tools/item_measure.gd`, `tools/verify_items.gd`, `tools/verify_items.tscn`, `tools/fixtures/item_baseline.json`, `tools/fixtures/item_changes_4.json` (empty groups)
- Modify: `tools/verify_all.sh` (run `verify_items`)

**Interfaces:**
- Produces: `ItemMeasure.trace(item_id: String, caster_power: String) -> Dictionary` (`"normal"` / `"strong"`, as `SpellMeasure`). It records the same unit fields `SpellMeasure._flags` does, plus `weapon_oil`, `charm_buff`, `mantra_stat_bonuses` and every derived stat, after:
  - using the item (consumable, bomb, oil, charm);
  - or wearing it, starting a fight, being struck once and striking once (equipment).

  `verify_items.tscn -- --write-baseline` writes the fixture, `-- --all-diffs` lists every difference, and with no flag it compares baseline plus changes against now.

- [ ] **Step 1:** Write `verify_items.gd`. It compares every item in `items.json` of a consumable, oil, charm, bomb or equipment type (and one generated weapon, armor and talisman per trait/perk, seeded) against `item_baseline.json`, applying `item_changes_4.json` as `verify_spells` applies `spell_changes_3b.json`.
- [ ] **Step 2:** Run it with `-- --write-baseline` on the unchanged code. Expected: the fixture has an entry per item and power.
- [ ] **Step 3:** Run it without flags. Expected: `VERIFY OK`.
- [ ] **Step 4:** Commit.

### Task 2: The item vocabulary and the anonymous status

**Files:**
- Modify: `scripts/effects/effect_vocab.gd`, `tools/effect_check.py`, `tools/test_effect_vocab.py`, `tools/validate_data.py`, `scripts/autoload/combat_manager.gd` (status table registration)

**Interfaces:**
- Produces:
  - `EffectVocab.ITEM_FIELDS`: the fields an item may carry beyond today's descriptive ones: `targeting`, `effects`, `area`, `range`, `status`, `while_equipped`, `flags`, `triggers`, `aura`.
  - `EffectVocab.LEGACY_ITEM_FIELDS`, grown by each later task as it retires a field.
  - `EffectVocab.validate_item(item: Dictionary, where: String) -> Array[String]`, mirrored by `effect_check.check_item`.
  - An inline `status` on an item is a status definition without `name`. It validates as one.
  - `CombatManager.register_anonymous_status(id: String, def: Dictionary) -> void` adds a definition to the status table under `id` (`"item:<item_id>"`, `"worn:<slot>"`, `"upgrade:<id>"`). Anonymous statuses never appear in `statuses.json` or `CONTENT.md`.
  - Duration kind `attacks`: the entry's `duration` counts down by one each time its carrier's weapon blow lands (`hit`), not each turn.
- [ ] **Step 1:** Write failing tests in `tools/test_effect_vocab.py`:
  - `test_item_container` accepts a potion with `targeting: "self"` and `effects: [{"op": "heal", "amount": 30}]`;
  - it refuses `targeting: "sky"`;
  - it accepts an inline `status` with `duration: {"kind": "attacks", "base": 3}`;
  - it refuses an item `while_equipped` modify of mode `damage`.
- [ ] **Step 2:** Run `python3 tools/test_effect_vocab.py`. Expected: FAIL.
- [ ] **Step 3:** Implement the lists, `validate_item` and its mirror, `attacks` in `DURATION_KINDS` (counted down in `_process_status_weapon_enchants` for the attacker's entries of that kind), and `register_anonymous_status`. `validate_data.py` runs `check_item` on every item.
- [ ] **Step 4:** Run the Python tests and `verify_all.sh`. Expected: PASS, item baseline unchanged.
- [ ] **Step 5:** Commit.

### Task 3: Consumables and bombs use `effects`

**Files:**
- Modify: `resources/data/items.json` (via `tools/migrate_items_4.py`, re-runnable, dry run by default); `scripts/autoload/combat_manager.gd` (`use_combat_item` and its type branches); `scripts/combat/combat_arena.gd` (item menus and AI potion and bomb choice); `scripts/ui/item_tooltip.gd`; `tools/content/sections/items.py` if it words effects
- Create: `scripts/effects/item_info.gd` (`class_name ItemInfo`; commit `.godot/global_script_class_cache.cfg`)

**Interfaces:**
- Consumes: `EffectResolver.resolve`, `EffectContext` with `container_kind = "item"`.
- Produces:
  - `ItemInfo.effects_of(item) -> Array`, `ItemInfo.heal_of(item) -> int`, `ItemInfo.restores(item, resource: String) -> int`, `ItemInfo.is_bomb(item) -> bool`.
  - The mapping:
    - `effect {type: heal, value}` → `heal`;
    - `restore_mana` / `restore_stamina` → `modify resource.<r> restore`;
    - `cleanse` + `statuses_removed` → `status remove {names}`;
    - `full_restore` → heal full + both restores;
    - `buff` → `status apply`.
  - A bomb's `effect {damage, damage_type, aoe_radius, range, statuses}` → `effects` (damage, status applies) + `area {shape: circle, size}` + `range`. It resolves through the cast path (`_resolve_cast` with an item context, no mana).
- [ ] **Step 1:** Add a test to `verify_items.gd` that each migrated consumable's trace equals its baseline (it already will, once the data moves), plus one asserting `ItemInfo.heal_of` of `health_potion` is 30.
- [ ] **Step 2:** Write the migration script. Run it, then `content_sync --write`, then add `effect` to `LEGACY_ITEM_FIELDS`.
- [ ] **Step 3:** Point every reader at `ItemInfo` / the resolver, and delete the `effect.type` match branches.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS, no item diffs.
- [ ] **Step 5:** Commit.

### Task 4: Oils are statuses

**Files:**
- Modify: `resources/data/items.json`, `resources/data/statuses.json` (10 `*_Oil` statuses, category `oil`), `scripts/autoload/combat_manager.gd` (`_apply_weapon_oil`, the oil use path), `scripts/combat/combat_unit.gd` (`weapon_oil`, `consume_oil_charge` deleted), `scripts/combat/combat_arena.gd` (oil menu and damage text)

**Interfaces:**
- Produces:
  - Each oil item is `effects: [{"op": "status", "action": "apply", "status": "<Name>_Oil", "duration": <attacks>}]`.
  - Each oil status has:
    - `duration {kind: attacks}`;
    - `stacking.mode: "refresh"`;
    - a `hit` trigger dealing its bonus damage `to: source`, plus its status at its chance;
    - `crit_bonus` as a `while_active` modify of `stat.crit_chance`.
  - Applying an oil first removes any status of category `oil` (one oil at a time).
  - The Alchemy (+1/+2) and Poisoner (×2) perks still lengthen it: they change the applied duration where the oil is used.
- [ ] **Step 1:** Write failing tests in `verify_items.gd`:
  - `flame_oil` gives three landed blows +5 fire each and then ends;
  - a second oil replaces the first;
  - Poisoner doubles the count.
- [ ] **Step 2:** Run `verify_items`. Expected: FAIL.
- [ ] **Step 3:** Migrate the data (the script gains an oils step) and point the reader at it. Delete `weapon_oil`, `consume_oil_charge` and `_apply_weapon_oil`'s body; the `hit` trigger does the work.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS. Item traces are unchanged except `weapon_oil` gone and an `*_Oil` status present. Record that as group `oils_are_statuses`.
- [ ] **Step 5:** Commit.

### Task 5: Charms are statuses

**Files:**
- Modify: `resources/data/items.json` (40 charms gain an inline `status`); `scripts/autoload/combat_manager.gd`:
  - `mana_cost_pct_of`;
  - `_calculate_spell_bonus`;
  - charm use;
  - the `charm_buff` reads.

  Also `scripts/combat/combat_unit.gd` (`charm_buff` deleted), `scripts/ui/item_tooltip.gd`, `scripts/combat/combat_arena.gd`.

**Interfaces:**
- Consumes: `applies_to` (stage 3c), `trigger.consume` (3b).
- Produces:
  - A charm is `effects: [{"op": "status", "action": "apply", "status": "item:<id>"}]` with an inline `status`:
    - `while_active` `modify stat.mana_cost_pct drain <reduction×100>` and `modify stat.spellpower fortify <bonus>`, each with `applies_to: {"school": <school>}`;
    - a `casts` trigger with `if: [{"spell_school": <school>}]` and `consume: true`.
  - `applies_to` is read on `stat.mana_cost_pct` and `stat.spellpower` holds when a spell is being cast:
    - `mana_cost_pct_of(caster: Node, spell: Dictionary = {}) -> int`;
    - `_calculate_spell_bonus(caster, spell)` (already takes the spell);
    - a hold whose `applies_to` does not fit the spell does not count.
  - The vocabulary's "only on propagation" rule for `applies_to` widens to these two values.
- [ ] **Step 1:** Write failing tests in `verify_items.gd`:
  - a white charm makes a White spell 15% cheaper, and a Fire spell full price;
  - the White cast ends the charm and the Fire cast does not.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Migrate the data and the readers; delete `charm_buff`.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS, charm traces unchanged except the buff's new home (group `charms_are_statuses`).
- [ ] **Step 5:** Commit.

### Task 6: Worn equipment is a container

**Files:**
- Modify:
  - `resources/data/items.json`: `passive`, `resistances`, `grants_status`, `on_crit_status` and `passive_aura` become `while_equipped` / `flags` / `triggers` / `aura`;
  - `resources/data/equipment_tables.json`: weapon and armor traits' chance and steal keys become `triggers`, and their resistances `while_equipped`;
  - `resources/data/talisman_tables.json`: `perks` become flags (`immune:<Status>`) or `while_equipped` `resist.<affliction>`;
  - `scripts/autoload/item_system.gd`: generation writes the new shape; `_add_item_stats` sums `while_equipped` `stat.` / `resist.` fortify for the sheet;
  - `scripts/autoload/combat_manager.gd`: delete the proc table near `"poison_chance": "Poisoned"`, `passive` lifesteal, `on_crit_status` and `_get_talisman_perks`;
  - `scripts/autoload/save_manager.gd`;
  - `scripts/combat/aura_system.gd`: the equipment source reads `aura`.

**Interfaces:**
- Produces:
  - At `start_combat` (and at deployment), every unit gets one anonymous status per equipped slot whose item has `flags`, `triggers`, `aura` or `while_equipped` entries the sheet does not already count. Its id is `"worn:<slot>"`, its duration `permanent`, scope `combat`.
  - A `while_equipped` `stat.` / `resist.` fortify is counted once, by the sheet (`_add_item_stats`), never again by the worn status.
  - `grants_status: "Magic_Mirror"` becomes `grants_statuses: ["Magic_Mirror"]`: named statuses applied, permanent, at combat start, beside the worn status.
  - A crit becomes a trigger event: `on: "crit"` is added to `STATUS_TRIGGERS`, fired where `on_crit_status` was read.
  - `SaveManager._migrate_item_shapes(item: Dictionary) -> Dictionary` converts a saved item's old keys to the new shape, called on every item loaded from a save.
- [ ] **Step 1:** Write failing tests in `verify_items.gd`:
  - Review Focus 1–4;
  - a generated `venomous` weapon poisons at its chance (seeded);
  - a `bleed_immune` talisman refuses Bleeding;
  - a Magic-Mirror talisman reflects.
- [ ] **Step 2:** Run it. Expected: FAIL (Magic Mirror is new: the 24 talismans never granted it; record those entries in `item_changes_4.json` group `grants_status_built`).
- [ ] **Step 3:** Migrate the data and generation, add the worn containers and the save migration, and delete the old readers. `passive`, `resistances`, `grants_status` and `on_crit_status` join `LEGACY_ITEM_FIELDS`.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS.
- [ ] **Step 5:** Commit.

### Task 7: Ammo carries triggers

**Files:**
- Modify: `resources/data/ammo.json` (`special_effect` → `triggers`), `scripts/autoload/combat_manager.gd` (`_process_ammo_special_effect` deleted; the loaded ammo is a worn-like status `"ammo:<id>"` refreshed when the ammo changes), `scripts/combat/combat_arena.gd` (ammo tooltip)

**Interfaces:**
- Consumes: Task 6's worn container.
- Produces:
  - A `status` special effect → a `hit` trigger `{chance, effects: [status apply, to: source]}`.
  - The fire-arrow AoE → a `hit` trigger with `radius` and `to: enemies_in_area`.
- [ ] **Step 1:** Write a failing test: a Silencing Arrow silences at 80% (seeded) through the trigger.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Migrate the data and the reader.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS, no item diffs.
- [ ] **Step 5:** Commit.

### Task 8: Upgrades are effects and unlocks

**Files:**
- Modify: `resources/data/upgrades.json`, `scripts/autoload/character_system.gd` (`update_derived_stats` applies upgrade modifies), `scripts/autoload/combat_manager.gd` (`_party_has_tactician` reads `unlocks`; upgrade triggers as `"upgrade:<id>"` statuses at combat start), `scripts/effects/effect_vocab.gd` + mirror (`UPGRADE_FIELDS`, `UNLOCKS: ["manual_deployment"]`, condition `target_hp_pct_at_most`)

**Interfaces:**
- Produces:
  - `effects`, the static modifies the sheet sums:
    - `max_hp_percent 10` → `modify stat.max_hp multiply 1.1`, read by `update_derived_stats` (flat-only applies to holds, not to the sheet's own multiply step);
    - `initiative 5`, `dodge 5` and `spellpower 3` → `stat.` fortify;
    - `max_mana_percent 15` → multiply 1.15;
    - `ranged_range 1` → `stat.range` fortify;
    - `magic_resistance_all 10` → `resist.magic` fortify 10.
  - `triggers`:
    - second wind → `{on: damaged, if: [{target_hp_pct_at_most: 25}], limit: {per: combat, count: 1}, effects: [heal 25% max hp]}` (`limit.per: combat` added to `LIMIT_PER`);
    - first strike → `{on: hit, limit: {per: combat, count: 1}, effects: [damage {from: event.damage, pct: 50} to: source]}`.
  - `unlocks: ["manual_deployment"]`.
- [ ] **Step 1:** Write failing tests in `verify_items.gd`:
  - a character with `battle_hardened` has 10% more max HP;
  - one with `second_wind` heals once below 25%;
  - `tactician` still enables deployment.
- [ ] **Step 2:** Run it. Expected: FAIL for the nine upgrades nothing read (record them as group `upgrades_built`).
- [ ] **Step 3:** Migrate the data and the readers.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS.
- [ ] **Step 5:** Commit. The note that nothing *grants* upgrades yet moves to TODO, unchanged.

### Task 9: Traits are effects

**Files:**
- Modify:
  - `resources/data/traits.json`;
  - `scripts/autoload/character_system.gd`: around `skill_modifiers` at ~1282, and attributes from traits;
  - `scripts/autoload/trait_system.gd`: `pressure_modifiers` apply and undo;
  - `scripts/ui/main_menu.gd` ~916: the trait list wording;
  - `tools/content/sections/traits.py` if it words modifiers.

**Interfaces:**
- Produces: a trait is `effects`:
  - `stat_modifiers {attr: n}` → `modify attribute.<attr> fortify n`;
  - `skill_modifiers` → `modify skill.<s> fortify n`;
  - `resistances` → `modify resist.<r> fortify n`;
  - `pressure_modifiers` → `modify pressure.<el> fortify n`, applied once when the trait is gained and reversed when it is lost, as `trait_system` does today.

  These are read statically by `update_derived_stats` (one helper, `CharacterSystem.static_modifies(character) -> Array`, shared with Task 8's upgrades). `food_multiplier` and `rest_recovery_multiplier` stay as they are, noted for stage 5 (`world.` / `party.` values).
- [ ] **Step 1:** Write failing tests:
  - `strong` gives +1 Strength through `effects`;
  - `venom_ward` gives poison resistance 50;
  - gaining and losing a trait with `pressure_modifiers` leaves pressure where it was.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Migrate the data and readers. The old keys join a `LEGACY_TRAIT_FIELDS`, checked by `validate_data.py`.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS; party and enemy derived stats unchanged.
- [ ] **Step 5:** Commit.

### Task 10: Mantras are statuses — the frame and the Space and White mantras

**Files:**
- Modify: `resources/data/statuses.json` (one `Mantra_<Name>` status per mantra, category `mantra`; each has its auras in `auras.json`), `resources/data/perks.json` (a mantra perk gains `"status": "Mantra_<Name>"`), `scripts/autoload/combat_manager.gd` (`_process_mantra_effects_and_auras`, `_apply_mantra_tick`, chant start and `_interrupt_mantras`), `scripts/combat/combat_unit.gd` (`active_mantras`, `tick_mantras`, `mantra_stat_bonuses`)

**Interfaces:**
- Produces:
  - Chanting a mantra applies its status to the chanter. The status has:
    - `stacking {mode: stack, max: 5, grow: {on: turn_start, by: 1}}`;
    - its self part as `while_active` modifies (`amount: {from: status.stacks, ...}`);
    - its field part as an `aura` whose `while_inside` effects scale by the carrier's stacks (`{from: "status.stacks"}`, which the aura's `status_entry` already carries).
  - The deity-yoga form is a second status, `Mantra_<Name>_Deity`, applied instead when the chanter's Yoga reaches the level the perk names.
  - Interrupting ends the status.
- [ ] **Step 1:** Write failing tests in `verify_items.gd`:
  - three turns of `lady_of_the_turquoise_mirror_mantra` give +15 dodge;
  - `lotus_refuge_mantra` heals allies within 3 by 3% × stacks;
  - interrupting ends both.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Build the frame and move the Space and White mantras. Their `match` branches go.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS; the moved mantras' traces match a before-run recorded in Step 1 (mantras are perks, so `verify_items` gains them here).
- [ ] **Step 5:** Commit.

### Task 11: The remaining mantras; the mantra code goes

**Files:**
- Modify: as Task 10, for every other mantra perk; delete `_apply_mantra_tick`, `mantra_stat_bonuses` and its reads in every `CombatUnit` getter.

**Interfaces:**
- Consumes: Task 10's frame.
- Produces: no mantra name appears in a `match` anywhere. Mantra effects that need something the vocabulary lacks are listed, each with what it needs, in the task's report. Example: "rise as a summon on a kill within 4", which is `on_death_inside` on a zone.
- [ ] **Step 1:** Record each remaining mantra's trace with the old code. Write a test per mantra that compares it.
- [ ] **Step 2:** Move them school by school, running the test after each.
- [ ] **Step 3:** Delete the old code.
- [ ] **Step 4:** Run `verify_all.sh`. Expected: PASS.
- [ ] **Step 5:** Commit.

### Task 12: Documentation

**Files:**
- Modify: spec (§10.10 "As built (stage 4)"), `CLAUDE.md` ("Notable data conventions": items, upgrades, traits and mantras are containers), `TODO.md` (stage 4 done; what moved to stage 5), `README.md` if it describes items

- [ ] **Step 1:** Write the docs.
- [ ] **Step 2:** Run `verify_all.sh` and `content_sync --check`. Expected: PASS.
- [ ] **Step 3:** Commit.
