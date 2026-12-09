# Perk Normalization — Design

**Date:** 2026-12-01. **Status:** approved in conversation (Olaf: "that seems
right", "that makes perfect sense! please implement"), pending this document.
Follows the effect normalization (spec 2026-11-25, stages 1-5 done); §4.6 of
that spec gave the intended mapping.

## 1. Intent

Perks are the last large part of the game not written in the effect language.
Olaf wants the whole game "coherent, readable and modifiable via effects": a
perk should say in data what it does, run through the same machinery as a
spell, a status or an item, work the same for an enemy as for the party, and
be worded in its tooltip from that data. And every perk whose description
promises something that does not work gets built (his standing ruling: "all
the effects that got the unbuilt tag have also to be built").

## 2. Where perks are today (survey, 2026-12-01)

- 551 skill perks in `perks.json` (each: name, skill, required_level,
  requires_perks, description, flavor, is_mantra), plus **54 cross perks**
  (`cross_perks`): 605 in all, every one in scope. Four cross perks carry
  `combat_data` (101 active in all), and several hard-coded branches are
  cross perks (elementalist, necromancer, shadow_strike, diamond_body ...).
- **26 mantras**: already normalized (stage 4, `status`).
- **97 active perks** carry `combat_data` {effect, targeting, stamina_cost,
  cooldown, once_per_combat, free_action, ...}: 40 effect kinds, each a branch
  of `CombatManager._dispatch_skill_effect` with hand-written code
  (`use_active_skill`; the arena lists them from descriptions starting
  "Active"; the AI uses them too).
- **6 perks** use the old typed passive format `effects: [{type: stat_bonus |
  resistance | stat_conversion | on_trigger ...}]` (PerkSystem
  `get_passive_*`, `_fire_perk_triggers` / `_apply_trigger_effect`).
- **7 perks** carry `non_combat: true` (overworld abilities); 1 carries
  `grants_movement_ability`; 2 carry `aura`.
- **~129 passive perks work through ~164 hard-coded `has_perk` checks**, 145
  of them in `combat_manager.gd` (6 in spell_pipeline, the rest scattered).
- **290 perks are description-only**: no data, no code reads them. Nearly all
  passive (one active). Every skill has some.
- Enemies get perks too (`guaranteed_perks`, `EnemySystem._build_perks`).
- Base skill bonuses (`perks.json -> base_bonuses`, a formula) are NOT perks
  and are out of scope.

## 3. Goals, non-goals, anti-goals

**Goals**
- A perk is an effect container, like an upgrade (stage 4): sheet effects,
  plus what it does in a fight (holds, triggers, flags, auras) as a status it
  carries (`perk:<id>`), plus — for an active perk — a **technique**.
- An active perk is a technique: `cost` (stamina, mana), `target`, `area`,
  `effects`, usage limits — cast through the same pipeline as a spell. The 40
  effect handlers are deleted.
- The hard-coded `has_perk` checks are replaced by the perk's own data
  wherever the vocabulary can say it; new vocabulary is added (universal, as
  always) where it cannot.
- The 290 description-only perks are built.
- Enemies, summons and the party are equal: an enemy with a perk gets
  exactly what a party member gets.
- Tooltips and CONTENT.md word perks from their data (both renderers agree).

**Non-goals**
- Rebalancing. Numbers stay as the code or description has them; where a
  description gives none, the builder picks one and lists it for Olaf.
- The base skill bonus formula, the perk selection/offer UI, perk prices.
- New perks.

**Anti-goals** (failure even if it technically works)
- A perk that worked before and works differently now without a ledgered
  ruling.
- A per-perk code path dressed as data (a flag named after one perk that only
  that perk's code reads) where the vocabulary could say it.
- Vocabulary that only perks can use.

## 4. Approaches considered

1. **Perks as effect containers + techniques (chosen).** Passive perks reuse
   the upgrade machinery (stage 4: sheet effects via
   `CharacterSystem.static_modifies`, a fight status put on by
   `prepare_unit_for_combat`); active perks become techniques resolved by the
   spell pipeline (SpellPipeline / EffectResolver). One path for everything.
2. **Keep `combat_data`, give each handler an effect list inside.** Smaller
   step, but the 40 handlers' targeting, costs and limits stay bespoke, the AI
   and arena keep their special cases, and enemies would still need parallel
   wiring. Rejected: it is the parallel path the whole project removes.
3. **Translate perks at load time into the old shapes.** Rejected: hides the
   data from Olaf and keeps two formats.

## 5. The design

### 5.1 A passive perk
```
"effects":      [sheet modifies — attributes, skills, resist, stat, world]
"while_active": [holds in a fight, may carry `if`]       ┐ the perk's fight
"triggers":     [status triggers]                         │ status, perk:<id>,
"flags":        [rule flags]                              │ put on at a fight's
"aura":         "<aura id>" | [...]                       ┘ start for anyone
"unlocks":      [...]   (as upgrades: e.g. an overworld ability)
```
`effects` sums into the sheet exactly as a trait's or an upgrade's
(`CharacterSystem.static_modifies` gains perks). The fight part becomes an
anonymous status `perk:<id>` (category `innate`-like: never dispelled;
polarity positive; permanent), applied by `prepare_unit_for_combat` for every
unit whose sheet owns the perk — party and enemies alike. Once-a-fight limits
(`limit: {per: combat}`), conditions (`if`), triggers on hit/crit/kills/
damaged/casts/... all exist already.

### 5.2 An active perk: a technique
```
"technique": {
  "cost":    {"stamina": 4, "mana": 0},
  "target":  {"type": ..., "eligible": ..., "range": ...},   (spell target)
  "area":    {...},                                          (spell area)
  "save":    {...},
  "effects": [...],
  "uses":    {"cooldown": 3 | "once_per_combat": true | "once_per_turn": true},
  "action":  "free" | "standard",
  "requires_weapon": true   (the perk's skill's weapon types, as today)
}
```
Cast by one function (successor of `use_active_skill`) that checks cost,
uses, weapon and target, then resolves through the spell pipeline (a
container kind `technique`: no spellpower bonus unless an effect asks for
it, school = the perk's skill). The arena lists techniques from data, not
from descriptions starting "Active"; the AI chooses among them as it does
now. `_dispatch_skill_effect` and its 40 branches are deleted. Handlers no
existing op can express get a small universal op (stealing an item,
recruiting or pacifying, a trap ...), never a perk-named branch.

### 5.3 The old typed format and the odd keys
`effects: [{type: ...}]` (6 perks), `non_combat`, `grants_movement_ability`
move into the shapes above; `PerkSystem.get_passive_*`,
`_fire_perk_triggers` / `_apply_trigger_effect` and the PERK_TRIGGERS table
go once nothing uses them.

### 5.4 The hard-coded checks
Each `has_perk(...)` branch is moved into its perk's data (a hold with `if`,
a trigger, a flag the engine already reads, a technique). A branch that reads
a perk-specific state the vocabulary cannot reach gets a universal piece of
vocabulary first. At the end `has_perk` is used only for what is genuinely
about owning a perk (requirements, the perk screen), and a check in
`verify_all` fails if a perk id appears in a script.

### 5.4b Out-of-combat perks (camp, shop, map)
A perk that opens a camp activity, a shop option or a map ability `unlocks`
it; the activity's own effects become data (an effect list run off the
battlefield by `EffectResolver.resolve_world`, as world spells since stage 5),
so `CampSystem._exec_<perk>` and the like stop being per-perk code.
*(Builder's call, recorded.)*

### 5.4c When the code and the description disagree
The code's behaviour is the perk: P1 carries its numbers over exactly and
lists every mismatch with the description for Olaf. The hand-written
`description` (edited in CONTENT.md) stays the text a tooltip shows; a line
generated from the data goes under it, as statuses have. *(Builder's call,
recorded.)*

### 5.5 Building the 290
Skill by skill, each description read and built from the vocabulary (new
universal pieces where needed). Where a description gives no number or is
vague, the builder picks one and records it in a table for Olaf (as
stage 3b's placeholders). A perk whose description cannot be built as written
is a ruling with a reason, never a silent drop.

**Perks that need a system the game does not have** (Olaf, 2026-12-01: "middle
way, definitely"): about 56 unbuilt perks describe out-of-combat systems that
do not exist. Those needing only a small hook are built (breathing
underwater, shop restock rate, mercenary tiers, and the like). Those needing a
real new system — dialogue/event checks by category ("rolls involving
deception", "lore checks"), per-dialogue limits, spell preparation (Prepared
Caster), NPC attitudes (The Room Agrees), pickpocketing NPCs (Light Touch) —
are listed in TODO as their own future projects, each with what it would
need; the perk keeps its description and is marked unbuilt there.

## 6. Stages

Each stage: plan, inline execution, a fresh reviewer at the end, merged
before the next.

- **P1 — the frame and the passive perks that already work.** The perk
  container (5.1), the old typed format (5.3), every hard-coded check moved
  into data (5.4), measured before and after (a perk baseline in the manner
  of the spell/item baselines) so nothing that worked changes unledgered.
- **P2 — techniques.** 5.2 for all 97 (+1 unbuilt) active perks; the
  dispatch deleted; arena and AI read techniques.
- **P3 — the 290.** Built skill by skill, in a few sub-stages if large.

## 7. Constraints

- Everything in the effect normalization's Global Constraints carries over
  (verify_all green, migrators idempotent and backed up, content_sync,
  both validators and both renderers in agreement, never stage
  project.godot, commit trailer).
- Saves: a character's `perks` list (ids) is unchanged, so old saves load;
  any per-perk state kept on units today must not break a fight in progress
  on load (fights are not saved).
- Perks stay out of the scope of the base skill bonus formula.

## 7b. Rulings during the build
As in every stage of the effect normalization: where a move cannot be exact
(a per-perk roll, the order of inline bonuses, a leader-presence scan), the
builder decides, records `Ruling: <what> — <why> — <cost if wrong>` in the
ledger and carries on; Olaf reviews the rulings list at each stage's end.
The "no perk id in a script" check allows only a short, documented list of
exceptions (genuine ownership checks: requirements, the perk screen).

## 8. Left to the builder

The order of perks within a stage; how the perk baseline is measured; the
names of new universal ops and fields; how the AI scores a technique (keep
today's behaviour); placeholder numbers (listed for Olaf); whether a perk's
fight status and an upgrade's share one code path (they should).

## 9. As built — P1 (2026-12-02)

Tasks 1-9 of the P1 plan. Every passive perk the old code made work is data:
`effects`, `while_active`, `triggers`, `flags`, `aura`, `unlocks`, written by
`tools/migrate_perks_p1.py` (groups typed, stats, blows, spells, states,
world). `PerkSystem`'s typed readers, `_fire_perk_triggers`,
`_check_perk_status_immunity`, `_process_on_dodge_perks`,
`_apply_combat_start_perks` and the per-perk unit counters are gone; no perk
id is quoted in a script (`validate_data.py` perk-in-code, with a short
same-word allow-list). The universal vocabulary added on the way is listed in
`EffectVocab` (each with a "Perks P1" comment) and mirrored in
`tools/effect_check.py`; the wording of conditions, shares and the new
triggers is in both renderers. `verify_perks` measures all 605 perks against
`tools/fixtures/perk_baseline.json` (written before any change; the expected
differences are `tools/fixtures/perk_changes_p1.json`, each group with its
ruling) and pins in real scenarios the perks no probe reached. The rulings
are in the P1 ledger; what Olaf should look at is TODO §13a.


## 10. As built — P2 (2026-12-07)

Tasks 1-8 of the P2 plan. Every active perk is a `technique` (written by
`tools/migrate_perks_p2.py`, groups 3-6 plus the items group): a
spell-shaped container `{cost, target, area, save, effects, delivery, uses,
action, requires_weapon, requires, statuses}` validated by
`EffectVocab.validate_technique` (mirrored in `tools/effect_check.py`).
`CombatManager.technique_spell` makes it a spell (`technique: true`, square
reach), `technique_targets` lists its aims, `technique_refusal` says why it
cannot be used now, and `use_technique(user, id, at, source, choice)` casts
it through `_resolve_cast` and then pays its cost, action and uses. An item
carries a technique the same way (`source` is the item): every Kangling's
offering and Phurba's throw.

The universal vocabulary added on the way: ops `strike`, `imbue`, `mark`,
`action`, `examine`, `choose`, `attune`, `recruit`, `steal_item`; move modes
`dash`, `withdraw`; area shape `wall` and a working `field_of_view`;
`terrain` with `aoe`, `hp`, `value`, `topple`; target `aim_holds`; a save's
fixed `dc` and `rolls` with on_save `mixed`; a drain's `overflow_to`; item
field `technique`. Both renderers word all of it.

The arena (`_techniques_of`) lists a unit's techniques — perks' and equipped
items' — for the party and enemies alike; the AI scores them from their
shape. Deleted: `use_active_skill`, `_dispatch_skill_effect` and its 40
handlers, `get_active_skill_targets`, `_skill_save`, `_units_in_skill_aoe`,
`CombatStats.TARGETING`, `CombatUnit.chod_spellpower_bonus` and the arena's
`combat_data` builders; a perk may not carry `combat_data`.
`verify_techniques` measures the techniques against
`tools/fixtures/technique_baseline.json` (taken on the old code; the expected
differences are `tools/fixtures/technique_changes_p2.json`, each with its
ruling). What Olaf should look at is TODO §13a.


## 11. As built — P3 (2026-12-09)

Tasks 1-8 of the P3 plan (`docs/superpowers/plans/2026-12-09-perk-normalization-p3.md`).
The description-only perks were triaged (`tools/fixtures/p3_triage.json`):
167 are built from the vocabulary by `tools/build_perks_p3.py` (the table is
the record of what each became), 156 wait on a system named in TODO §14. The
accounting is enforced: `validate_data.py` (category `perk-p3`) and
`verify_perks._check_p3_accounted` refuse a description-only perk that is not
listed, a listed system TODO §14 does not name, and a working perk still
listed as waiting.

The universal vocabulary added on the way, each in both validators and both
renderers:

- caster stats `spell_range`, `spell_area` (`CombatManager.spell_as_cast_by`,
  called by every cast and technique), `spell_dc`, `push_tiles`,
  `spell_splash` / `spell_splash_pct` (a single-target spell spreads to the
  aimed unit's side at a share of its damage, heal and status turns),
  `save_bonus`, `status_turns_taken`, `stamina_cost_pct`, `cover_ignore_pct`,
  `damage_soak`; applies_to keys `category`, and statuses read their casting
  spell's tags;
- conditions `spell_tag`, `summon_school` (summons carry their calling
  spell's schools), `examined` (examine_unit remembers the studying sides),
  `damage_at_least_pct_of_hp`, `hits_on_target_at_least`, and the words
  `target_ranged`, `reaction_blow`, `target_not_acted`, `on_high_ground`,
  `wearing_full_set`, `two_handed`, `against_area`, `wielding_shield`;
- trigger `ally_downed`; a `resurrect` aimed at `source` reaches the fallen;
- flags `ignores_difficult_terrain`, `cannot_be_flanked`;
- party-wide `world.` values read where each system decides
  (`CharacterSystem.party_world_value`, the best member's):
  `shop_price_pct`, `restock_rate_pct`, `mercenary_cost_pct`,
  `investment_slots`, `investment_return_pct`, `daily_gold_pct`,
  `daily_gold_min`, `wear_pct`;
- auras `worn_by: "summons"` (+ `summon_school`), carried by each of the
  holder's summons and resolved as the owner's; an aura `if` may hold words
  about the emitter's own kit (`EffectVocab.EMITTER_CONDITIONS`), judged on
  the emitter.

Rules changed on purpose: a fallen emitter (dead or bleeding out) projects no
aura; "morale" is emotional pressure on Air (owner ruling 2026-12-09), and
pressure pushes are worded ("Air pressure +2 (toward wisdom)"); weapon wear
carries its fraction on the item so a cut is exact over time. Defects found
and fixed: the aura reader got 0 from `target.sheet.<stat>`; a splash was
dropped when range and area did not grow. `verify_perks` gained one scenario
check per group (`_check_p3_*`, 17 checks in all) and resets the grid and the
fight round before the baseline comparison. What Olaf should look at is
TODO §13a (the number table) and the rulings in `perk_changes_p3.json`.
