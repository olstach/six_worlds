# Spell migration, stage 3a Task 4 (2026-11-28)

Every one of the 377 spells in `resources/data/spells.json` is now written as
`cost`, `target`, `area`, `save`, `duration` and `effects` (spec
`docs/superpowers/specs/2026-11-25-effect-normalization-design.md` §4.3). The
old named blocks are gone, and so is every reader of them in combat.
`special` is untouched: stage 3b re-expresses it.

The data was converted by `tools/migrate_spells.py` (re-runnable, idempotent,
dry run by default, `--write` applies). Its docstring is the mapping in full;
this file says what it did, what it deleted, and what it left for 3b.

The guard is `tools/fixtures/spell_baseline.json` (stage 3a Task 1): every
spell cast by two reference casters, before anything changed. After the
migration all 878 entries match, except those listed under "Changed numbers"
below, which `verify_spells.gd` keeps in `SPELL_CHANGED_NUMBERS`.

## Block → effect

| Old block | Becomes | Spells |
|---|---|---|
| `mana_cost` | `cost: {mana}` | 377 |
| `damage` + `damage_type` (a number) | `{op: damage, amount, type}` (type `physical` when none was written, the type the old reader used); a `null` or 0 damage is no effect (the old reader skipped it) | 112 |
| `damage: {formula: spellpower, multiplier: 6}` | amount `{from: caster.stat.spellpower, pct: 600}` | implosion |
| `damage: {formula: target_max_hp_pct, percent: 50}` | amount `{pct_of: target.max_hp, value: 50}` | liberate |
| `damage: {formula: status_stacks, status, per_stack, consumes}` | amount 0 + `scale {per: status_stack:Burning, amount: 20}`, then `{op: status, action: remove, select: {names: [Burning]}}` | spontaneous_combustion |
| `heal` | `{op: heal, amount}` (`"full"` stays `"full"`; `null` is nothing) | 19 |
| `statuses_caused` | one `{op: status, action: apply, status, duration}` each, the spell's `duration` copied on | 186 |
| `on_enemies` / `on_allies` | status applies gated by `if: [{target_side: enemy / ally}]`; the branch's `save_type` becomes the spell's `save` and its statuses `on_save: fail` | up_to_eleven |
| `save_type` / `save_tier` | `save: {stat, tier}` (stat in lower case; tier left out when normal) | 31 (+ up_to_eleven's branch save) |
| `on_failed_save` / `on_passed_save` `statuses` | status applies with `on_save: fail / pass` | metal_to_mud, bitter_word, coil_of_the_naga |
| `random_one_of` | `{op: pick_one, on_save: fail, of: [status apply ...]}` (new op, below) | rain_of_mud, scattered_light |
| `damage_pct_of_max_hp` | `{op: damage, amount: {pct_of: target.max_hp, value}, plain: true}` (new field, below) | deathfog |
| `instant_kill` | `{op: kill, on_save: fail}` | midas_touch, deathfog, liberate |
| `resource_ops` transfer, `{pct_of_current: 60, per_spellpower: 0.5}` | two `{op: modify, value: resource.mana, mode: absorb}`: amount `{pct_of: resource.mana, value: 60}`, then `{from: caster.stat.spellpower, pct: 50}` | mana_drain |
| `statuses_removed` | `{op: status, action: remove, select}`, the selector StatusOps.selector_from_removed_list made of it (names, or a tag) | 13 |
| `status_ops` remove / steal | `{op: status, action: remove / steal, select}` | cure, dispel, steal_blessings |
| `status_ops` transfer | `{op: status, action: transfer, select, from, onto}` (new fields, below) | heat_transfer, draw_out_the_venom |
| `status_ops` convert | `{op: status, action: convert, select, into, per_status, damage_type, radius}` (new fields) | flash_of_radiance |
| `resurrection` | `{op: resurrect, tier, hp_pct, scope, cleanse}` (`cleanse` new) | raise_dead, resurrect, breath_of_heaven |
| `push` | `{op: move, mode: push, tiles, blocked_damage, variance, direction, per_spellpower}` (`per_spellpower` new) | 8 |
| `scatter` | `{op: move, mode: scatter, tiles: <range>}` | air_bomb, tornado, dimensional_rift |
| `reposition` at a target (`mover: caster`) | `{op: move, mode: behind / adjacent / swap}`; these modes move the CASTER relative to the recipient | behind_you, burrow, space_swap |
| `reposition` with `self` | `{op: move, to: caster, mode: teleport, tiles: <range>}`, placed at the aimed tile | jump, get_out, blink, teleport |
| `summon` (+ `summon_count`) | `{op: summon, as, count}`, placed | 78 |
| `zone` | `{op: zone, zone, duration}` (the spell's duration copied on), placed; its footprint is the spell's `area` | 7 |
| `requires_status` | `if: [{target_has_status}]` on every effect of the spell | spontaneous_combustion |
| `aoe` | `area {shape, size, origin, width?, safe_center?}`: `base_size` / `radius` → `size`, `"battlefield_width"` → `"battlefield"`; `origin` is the anchor the engine used (below); `upgradeable` / `upgrade_scaling` → `upgrades` unchanged (data only, spec §9) | 79 |
| `range` (top level) | `target.range` | smoke_cloud |
| `enemy_only` | the tag `enemy_only` | burrow |
| `damage_per_turn`, `cost_modifier`, `damage_modifier` | removed, nothing read them; the spell has `notes: "Unbuilt: ..."` | 13, 6, 4 |
| `aura` | removed: a copy of what its status (`Radiant_Visage`, aura `radiant_visage`) does, which nothing read; noted | radiant_visage |
| `duration: "permanent_until_used"` | removed: nothing read it; noted | portal |

Data added: `summon_templates.json` gained `Cloud_Serpent`, with exactly the
fallback stats `_spawn_summoned_unit` used when the template was missing (the
cloud_serpent spell summoned that fallback; now the summon effect validates).

### Deviations from the brief's mapping, and why

- **`aoe.centered_on` / `aoe.from_caster` are not the origin.** The old
  `get_spell` set the origin from `aoe.origin`, `around_caster`, or the
  *target* block's `origin` / `centered_on`; the two words inside `aoe` were
  never read. Mapping them to `origin` would have moved six areas
  (thunderclap, song_of_peace and turn_undead centred on the caster; heat_ray,
  sunbeam and steam_jet starting at the caster), so `area.origin` is the
  anchor the engine used and the authored words went into `notes` (→ 3b).
- **`enemy_only` is not targeting.** CharacterSystem read it as "nobody
  learns this spell" (random starting spells, the party's spell rewards), so it
  became a tag, which those two readers now check. Burrow already had
  `eligible: enemy`.
- **`aura`** had no aura op to become: auras come from statuses, and the
  status this spell applies already names it.

## Vocabulary built for the migration

Each is in `EffectVocab` and mirrored in `tools/effect_check.py`, with tests
in `tools/test_effect_vocab.py`.

- `pick_one` (op): `{op: pick_one, of: [effect ...]}` resolves one member,
  picked by `CombatManager.pick_index`. Members carry no `to`, `if`,
  `chance`, `save` or `on_save` (the group's own decide), and are not placed
  ops or groups. A fail-branch pick_one of status applies counts as "a status
  rides on the save" for Ritual (`SpellPipeline.save_gates_status`).
- `plain` (damage): the amount as written, with none of a spell's additions
  (spellpower bonus, variance, caster perks, spell shields) and no dealer.
- status op fields: `from`, `onto` (steal, transfer; roles in
  `STATUS_ROLES`), `into`, `per_status`, `damage_type`, `radius` (convert).
  The recipient plays `target`: a remove or convert acts on it, a steal or
  transfer takes from it unless `from` says otherwise.
- `per_spellpower` (move): extra tiles per point of the caster's spellpower.
- `cleanse` (resurrect).
- duration word `combat` (CombatManager._calculate_status_duration reads it:
  999 turns). `permanent_until_used` was read by nothing and was removed
  instead.
- `validate_spell` now refuses the old blocks (`LEGACY_SPELL_FIELDS`), and
  `validate_data.py` runs `check_spell` on every spell (the stage 3a Task 2
  gate on `effects` is gone).
- `area.size: "battlefield"` is the full width of the field
  (`AoEResolver._resolve_size`), as the old `battlefield_width` sentinel was;
  `AoEResolver.shape_of` reads an area's `shape` or an `aoe` block's `type`.

## Readers deleted or repointed

Line numbers are those of commit `8108b48`, before this task.

**Deleted** (`scripts/autoload/combat_manager.gd`):

| Line | Reader |
|---|---|
| 3690–3780 | `get_spell`'s normalisation of `aoe` (base_size / radius aliases, battlefield_width → -1, origin defaults, `aoe_radius`) and of a target type `aoe`/`circle` with no aoe block. `get_spell` now only works out `targeting` and `range` |
| 4097 | the `summon` + ground branch (now the placed summon effects) |
| 4115 | `spell.zone` (now the placed zone effect) |
| 4136 | self `reposition` (now the placed `move to: caster`) |
| 4303 | ground effects from `damage_type` (now `SpellInfo.damage_type_of`) |
| 4454 | `_spell_is_offensive` (now `SpellInfo.is_offensive`) |
| 4602–4850 | every block reader in `_apply_spell_effects`: `requires_status` 4634, `damage` via `SpellDamage.resolve` 4639, `push` 4654, target `reposition` 4668, `scatter` 4676, `heal` 4685, `statuses_caused` 4692, the side branch 4704, the save gate 4731, `resource_ops` 4735, `statuses_removed` 4746 (and Gentle Removal there, moved to `SpellPipeline.cleansed`), `resurrection` 4760, `status_ops` 4769, the legacy `effects` array 4790. The function now resolves `SpellPipeline.target_effects` and keeps `special` |
| 9247 | `_save_gates_status` |
| 9264 | `_apply_save_gated` |
| 9405 | `_apply_resource_op` |
| 9456 | `_spell_save` |
| 3811, 3927, 4528–4531, 5232, 6930, 6951 | `mana_cost` reads (now `SpellInfo.mana_cost`) |
| 5054 | `_process_spell_cast_perks`'s `damage_type` (now `SpellInfo.damage_type_of`) |

Also deleted: `scripts/combat/spell_damage.gd` (`SpellDamage`, the `damage`
formula reader) and its call in `scripts/effects/spell_pipeline.gd:73`
(`consumes_status`). In `tools/validate_data.py`: the checks on the old blocks
(damage formulas, `save`-as-misspelling, `reposition`, `status_ops`,
`statuses_removed`, `resurrection`, the save branches, `resource_ops`,
`on_allies`/`on_enemies`), replaced by `check_spell` on every spell.

**Repointed at `SpellInfo`** (`scripts/effects/spell_info.gd`, new; Task 5
converts the rest):

| File:line (8108b48) | Read |
|---|---|
| `scripts/ui/main_menu.gd:1409, 1435, 1620, 1650, 1803` | `mana_cost` |
| `scripts/ui/main_menu.gd:1488–1497` | spellbook `damage`, `heal`, `statuses_caused` |
| `scripts/ui/main_menu.gd:1683, 1713` | `resurrection` |
| `scripts/ui/main_menu.gd:1794–1795, 1853, 1882` | map `heal`, `statuses_removed`, `statuses_caused`, `status_ops` |
| `scripts/ui/shop_ui.gd:462–485` | `damage`, `heal`, `statuses_caused`, `aoe`, `mana_cost` |
| `scripts/combat/combat_arena.gd` | `aoe` (now `area`), `mana_cost`, `summon`, the AI's `heal`, `damage`, `statuses_caused`, self `reposition` |
| `scripts/autoload/character_system.gd:308, 351` | `enemy_only` (now the tag) |
| `tools/content/sections/spells.py` | the CONTENT.md context line (`mana_cost`, `damage`) |
| `tools/migrate_statuses.py` | `world_statuses` (reads the status apply effects too) |

`SpellInfo` has the six helpers Task 5 named (`damage_of`, `heal_of`,
`statuses_applied`, `is_offensive`, `mana_cost`, `has_ground_effect`) plus
`deals_damage`, `damage_type_of`, `removals`, `resurrection_of`, `summon_of`,
`moves_caster`, `is_placed` and `effects_of`, which the readers above needed.

## How a cast runs now

`CombatManager._cast_spell_resolve` keeps its cost, spellpower and targeting
logic (perk hooks included). It builds one context
(`CombatManager.spell_effects_context(caster, spell, power)`, then
`target_pos`, `area_units` and the aimed unit), then:

1. the placed effects, once, at the aimed tile, in today's order: summons
   (only when the spell is aimed at the ground, as before), zones (the cast
   fails if the ground will not hold one, and ends there if nobody is in the
   area), the caster's own move (it is the whole spell, so the cast ends);
2. the `special` illusion and smoke branches, unchanged;
3. per target, `_apply_spell_effects`: the `to: target` effects in data
   order through EffectResolver, then `prevents_resurrection`, the rest of
   `special`, and the on-cast perks;
4. the effects whose `to` picks its own recipients, once;
5. kill rewards, ground effects from the damage type, the zone report.

`_spell_log_entries` turns the resolver's log into the entry shapes the old
blocks reported (`damage`, `status`, `cleanse`, `push`, `save`,
`instant_kill` ...), which the arena, the on-cast perks and the baseline read.
A spell reflected by a magic mirror or a talisman keeps the cast's context.

## Changed numbers

Each is in `SPELL_CHANGED_NUMBERS` (verify_spells.gd) where the baseline sees
it.

- **rejuvenate heals in full in combat.** Its `heal: "full"` was a string the
  old reader skipped, so in a fight it only cleansed. The brief maps it to a
  heal effect with amount "full", which heals (max HP, plus half the
  spellpower bonus, as every spell heal). The map always healed it in full.
- **mudling calls three Mudlings.** `summon_count: 3` was read by nothing; the
  brief maps it to the summon effect's `count`.
- **mana_drain** reports two transfers (one per absorb). The mana moved is the
  same in the baseline; in general `int(a) + int(b)` can be one less than
  `int(a + b)` when 60% of the target's mana is not a whole number.
- **spontaneous_combustion** reports the cleanse that spends its Burning, and
  counts Burning's stacks (`scale per status_stack`) where the old formula
  counted Burning entries. Since statuses stack by default (one entry with a
  `stacks` count), the old formula saw 1 for any Burning; the baseline's
  target has one stack, so no number moves there.
- **up_to_eleven** reports each enemy's save before its Stunned, as every
  save spell does.
- **Gentle Removal** (White 1 perk) now heals after any White spell's status
  removal, cure and dispel included; it used to fire only for
  `statuses_removed`. No reference caster has perks, so the baseline cannot
  see it.
- **Spell heals clear lasting damage** their `cleared_by` accepts, on party
  members, as the heal op always did (spec §4.2); the old spell `heal` block
  did not. Not visible in the baseline (the probes are not party members).
- **Sonic Boom chips the ground** (accepted ruling, review of Task 4). Its
  damage (35, no `damage_type`) was always physical; now that the damage
  effect names the type, an area cast chips every obstacle in its radius for
  10 (`_create_ground_effects_from_damage`), which it never did. Gust of Wind
  (`damage: 0`, no damage effect) keeps its old chip: the ground type falls
  back to the slam's physical for a spell whose only harm is a push into a
  wall (`SpellInfo.ground_damage_type`; check `gust_of_wind_chips_obstacles`).
- **The kill op finishes a bleeding-out target** where the old instant kill
  left it bleeding (Task 3's note). Midas Touch, Deathfog and Liberate are
  on `kill` now. No baseline target is bleeding out, so nothing moved.

## Left for 3b

**Saves nothing reads ("save unbuilt → 3b").** These 23 spells carry a
`save` (their old `save_type`), but no effect has an `on_save`, so their
statuses still always land, as they did:
tangleroot, earthen_pit, petrify, flash_freeze, hands_of_the_drowned,
wilting_curse, vajra_binding, charm, berserk, dominate, suffocate, phantasm,
void_stare, confusion, forgetfulness, chaos, dread, pacify, song_of_peace,
turn_undead, hands_of_the_damned, flash_of_radiance, sonic_boom.

**Target types and eligibles that behave oddly** (preserved; the baseline
records each):

- `type: party` (intervention, planar_shift, portal, following_wind,
  rahulas_cloak, a_vision_of_plenty), `corpse` (fungal_zombie),
  `multi_target` (tongues_of_fire), `two_allies` (karmic_bond) and `special`
  (heat_transfer) give no combat targets: "No valid targets".
- `eligible: self`, `ally_or_self`, `all`, `any`, `living_enemy`,
  `undead_enemy` on a single-target spell become a plain single target with
  the enemy picker (stone_shell, inner_flame, blazing_and_dripping,
  space_swap, dispel); `global` ignores the living / undead filter
  (wilting_curse).
- A summon on a spell aimed at a unit never resolves: summons come only from
  a ground-aimed cast (stone_shell, stone_prison; fungal_zombie fails earlier
  on its corpse target type).
- An area's authored `centered_on: caster` / `from_caster` (six spells, noted
  in each).
- `flash_step` and `cloudstep` move nobody (their teleport is in `special`).

**Compound damage types** (`fire_black`, `physical_fire`, `white_fire`:
shrapnel_blast, meteor_shower, cursed_flame, balefire, hellfire, funeral_pyre)
stay compound strings: the damage arrives as the part the target resists
least (`Resistance.concrete_type`). A split `{fire: 0.5, black: 0.5}` would
resist each half separately and change the numbers.

**Unbuilt keys removed**, each spell noted: `damage_per_turn` (13 spells; the
status carries its own tick), `cost_modifier` (6), `damage_modifier` (4).
