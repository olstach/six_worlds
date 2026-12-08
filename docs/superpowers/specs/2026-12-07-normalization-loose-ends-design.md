# Normalization loose ends — design (2026-12-07)

## 1. Intent

Perk normalization P1 and P2 moved perks onto the shared effect vocabulary.
A few places still mean "special code somewhere": a word only one function
understands, a table written in GDScript, a number system that overlaps
another. This stage clears them, so that:

- nothing in the content works by a hidden rule, and
- the planned content editor (a web UI, loosely Morrowind's construction set,
  built after normalization) can show and edit everything as data.

Olaf's rules hold throughout: one character sheet for everyone, universal
vocabulary (no content id quoted in a script), unbuilt features get built,
effects stack by default, both validators and both renderers agree.

## 2. Goals

1. **One difficulty ladder** for fights, event rolls and saves.
2. **Summons built like enemies**, from per-summon templates and a budget.
3. **Camp activities as data** (`camp_activities.json`, effect lists).
4. **Item special cases** turned into vocabulary (Damaru rhythm, Urumi
   sweep, Chakram pass-through and return, fragile obsidian, gilding).
5. **Duplicate statuses**: a list for Olaf to rule on, then the rulings
   carried out.

## 3. Non-goals and anti-goals

- **Non-goal:** the three perk flags whose rule is universal code
  (`stands_fast`, `treats_wounds`, `stays_hidden`). Flags read by universal
  code are the project's normal pattern; they stay.
- **Non-goal:** the description-only perks (that is P3, next).
- **Non-goal:** the editor itself, and the vocabulary schema export (the
  stage after P3).
- **Anti-goal:** a summon or a fight whose size depends on two hidden
  factors. One word per fight, one budget formula per summon.
- **Anti-goal:** a summon template that names a spell, or a spell id quoted
  in the summon builder.

## 4. Approaches considered

**Summons.** (a) Built like enemies from templates and an XP budget —
*chosen by Olaf*: summons are characters, and a summon spell should give
its own kind of creature (an Agnideva spell never a skeleton). (b) A fixed
sheet reproducing today's numbers plus a "Summoned" scaling status —
rejected: growth stays a formula, not a real build. (c) A share of the
summoner's own XP — rejected: the spell level should decide the base.

**Difficulty.** (a) One word per fight at the place the fight starts,
encounters hold only who is in it — *chosen*. (b) A word on the encounter
shifted by the event's word — rejected: two factors again, the hidden rule
this stage removes. Tiers (imp/shade/devil/boss) and the difficulty aliases
are removed rather than kept beside the ladder (Olaf: "to avoid the
confusion").

## 5. The design

### 5.1 One difficulty ladder

The words, everywhere: `trivial`, `easy`, `medium`, `hard`, `very_hard`,
`impossible`. No aliases; the validators refuse any other word in data.

| | trivial | easy | medium | hard | very_hard | impossible |
|---|---|---|---|---|---|---|
| Fight budget × (`encounter_budgets.json` `difficulty`) | 0.5 | 0.75 | 1.0 | 1.35 | 1.75 | 2.25 |
| Event roll DC = best party value + | 2 | 5 | 9 | 13 | 17 | 20 |
| Save DC shift (`SaveSystem.TIERS`) | −8 | −4 | 0 | +4 | +8 | +12 |

Where each table lives stays where it is today (the fight table in
`encounter_budgets.json`; the roll and save tables as their GD constants),
but all three are keyed by the same six words, and one list of the words
(`Difficulty.WORDS` or equivalent, one place) is what every validator reads.

**Fights.** The encounter budget becomes `realm_base × band × difficulty`.
How that budget is shared out inside a fight keeps today's shape: the tier
also ranked each slot (a boss's share is larger than the guards beside it,
`enemy_system.gd` today), so the migrator writes an explicit `share` weight
on every `fixed` entry and every `groups` group, taken from the old tier
rank, and the builder splits the budget by `share` (default 1). *(Builder
check; my call.)*
`tier_multipliers`, encounter `tier`, archetype `tier`, `TIER_ORDER`,
`resolve_encounter_tier` and `difficulty_aliases` are removed. Archetypes
are picked by role and realm (and region) only. The old `boss` difficulty
becomes a `boss: true` flag on the encounter: the budget is never a rolled
rare band (`common` always), as today. A one-off migrator
(`tools/migrate_difficulty.py`) rewrites every place a fight starts (event
outcomes, quest outcomes, map mobs, any other starter it finds) with the
ladder word nearest to the fight's old effective multiplier
`tier × difficulty` (tier from the encounter, or derived as
`resolve_encounter_tier` does today); ties go to the harder word. A starter
whose encounter is chosen at random from a pool uses the pool's typical
tier (the most common one), and the migrator lists those cases.

**Event rolls.** Today's numbers under the new names: trivial 2, easy 5,
normal → medium 9, difficult → hard 13, very_difficult → very_hard 17,
almost_impossible → impossible 20. A bare integer DC stays allowed.

**Saves.** easy −4, normal → medium 0, hard +4, brutal → very_hard +8;
trivial −8 and impossible +12 are new. The default tier is `medium`.

Old saves (game saves) may hold the old words (a map mob's difficulty, a
pending event): the loader maps them once, with the migrator's table, and
nowhere else.

### 5.2 Summons built like enemies

A summon template (`summon_templates.json`) becomes an archetype-shaped
definition: `name`, `attribute_weights`, `skill_priorities`,
`guaranteed_spells`, `guaranteed_perks`, `equipment_template`, `innate`
statuses, `resistances`, `tags`, `ai_template`, `actions` and the like — the
fields enemy archetypes already use, read by the same builder. It has no
birth or background (a summon is not reborn); the builder skips that step
when the definition says so (`summoned: true` or equivalent).

**Budget.** `summon_budget = level_base[level] × (1 + spell_bonus / 100) × (1 + summon_budget_pct / 100)`
where `spell_bonus` is the number `CombatManager._calculate_spell_bonus`
already gives the cast (spellpower + 2 per level of the spell's schools) and
`level_base` is a table in data (levels 1-9, a number per level, in
`encounter_budgets.json` or a `summons` section beside it). A spell's
`summon` effect may scale its own budget (`budget_pct`, default 100), for a
spell that calls several weaker creatures.

- *Where the level comes from (builder check; my call):* inside a spell,
  the spell's level and bonus. A `summon` anywhere else (a status, a zone,
  a technique, a spell's `on_kill.raise`, the Lord of Death's raising) names
  its own `level` in data, and the bonus is its owner's (the status's or
  zone's source, the technique's user) spell bonus with no school term.
- *Summon strength bonuses work on the budget (Olaf):* the summoner's
  `stat.summon_budget_pct` multiplies it, and the Summoning skill's summon
  bonus and the Jeweled Pagoda's empowered summon become holds on it (the
  Pagoda's x3 HP / x2 damage becomes +200% budget, spent like any other).
  Before/after numbers go on the balance list.

**Summons are tagged to their summoner (Olaf).** Every summon already
carries `summoner_id` (and the condition `target_summoned_by_caster`
exists). On top of that, a summoner's holds in a `summons.` namespace
(`summons.stat.max_hp` fortify 10 %, `summons.stat.damage` …) apply to every
summon it owns, live, through the same derivation as its own holds: "+10 %
HP for all my summons" is one modify on the summoner. Both validators know
the namespace; both renderers word it ("your summons: +10% max HP").

**Rewards (Olaf):** a summon killed pays half the XP its budget would as an
enemy, no gold (Midas Touch and other `on_kill` gold read zero), and drops
no loot. Its gear is natural (part of the template, never dropped).

**Starting numbers.** The `level_base` values are chosen so that a
reference caster's summons (the "normal" caster sheet the measures already
use) come out near today's HP and damage on average across that level's
summons. Exact matches are not required; the measured before/after per
summon is recorded for Olaf as a balance list.

**Objects** (Stone Wall, Living Hedge, Fool's Gold, Spore Explosion and any
other template that today has no attack or no movement) are templates too:
Constitution only, no skills, an AI template that does nothing on its turn.
Whatever made them special today (no movement, blocks a tile, explodes)
becomes `innate` statuses or flags.

**What goes:** `_spawn_summoned_unit`'s scaling (`scale`, `scaled_*`, the
hand-built `derived`), the `base_*` template fields, and
`ValuePaths.refresh_character`'s exception for a unit without
`attributes`. A summon's sheet is derived by
`CharacterSystem.update_derived_stats` like every other.

### 5.3 Camp activities as data

`resources/data/camp_activities.json` holds the whole camp menu (today the
table in `camp_system.gd`): `id`, `name`, `category`, the requirements
(`skill_req`, `skill_req_any`, `skill_req_any_weapon`, `unlock_req`,
`min_tier`), `costs`, `description`, `effect_desc` and `effects` — an effect
list run by `EffectResolver.resolve_world` with the performer as the
caster. Each `_exec_*` function is replaced by its effect list. Where an
activity's body cannot be said yet, the missing op is added to the
vocabulary as a universal op (for example: improve an equipped item's main
stat by a percentage; teach a known spell to a party member who can work
its school; reveal the map around the party; a choice among party members
or items when the activity needs one), both validators and both renderers.
Rest activities and the rest-time hooks the perks unlock (`rest:` /
`camp:` unlocks such as Well Rested's boons, Safe Campsite's ambush
reduction) move into the same data where they are activity-shaped; where
they are a rule of resting itself they become effects run at rest time.
`description` and `effect_desc` are writing and go through `CONTENT.md`.

### 5.4 Item special cases

- **Damaru rhythm** (35 items, broken today: data says `rhythm_charge`, code
  checks `damaru_charges`): as the item descriptions say, each spell cast
  adds a stack of a stacking status (`Damaru_Rhythm`, max the item's old
  `charge_max`, 3) through the item's worn `triggers`; at full rhythm the
  next spell costs `charge_discount` (40 %) less and spends the rhythm. Not
  a discount per stack. *(Builder check; my call, from the descriptions.)* `special_mechanic`, `charge_max`,
  `charge_discount` and `CombatUnit.damaru_charges` go.
  `generate_implements.py` writes the new shape.
- **Urumi sweep** (`special_attack: sweep`, `sweep_accuracy_penalty`): a
  weapon cleave, the same mechanism TODO already plans for the Axes perk —
  a `propagation.cleave` hold on the item with `applies_to` its attacks,
  with the accuracy penalty on the swept blows.
- **Chakram** `pass_through`: a `propagation.pierce` hold on its attacks;
  `retrievable`: a thrown Chakram is not used up (it returns).
- **Fragile** (obsidian weapons): loses durability twice as fast (a hold or
  flag on the item that the durability code reads universally).
- **Gilding** (7 items): kept as a material word, read by the item's name,
  value and tooltip text (it is unread today).

### 5.5 Duplicate statuses

About 14 groups of statuses are identical (`Physical_Resist` =
`Armored_Major` = `Phasing` = `Golden_Defense` …). The builder lists every
group (statuses whose `while_active`, `periodic`, `triggers`, `flags`,
`stacking` and `upkeep` are equal) with their users, and Olaf rules per
group: merge (one name kept, every reference moved) or differentiate (what
each should do). This task waits on his rulings; the rest of the stage does
not.

## 6. Constraints

- Code behaviour wins where nothing above changes it on purpose; every
  deliberate change is recorded (ledger, and fixtures where a measure
  exists), as in P1/P2.
- `EffectVocab` and `tools/effect_check.py` agree; `tooltip_text.gd` and
  the Python renderers agree; `content_sync.py --write` after JSON changes;
  `tools/verify_all.sh` green at every commit.
- Measure before changing: summons (and fights) get a before snapshot from
  the current code, as `technique_baseline.json` did for P2.
- Old game saves load: words mapped once at load; a saved summon is
  rebuilt or dropped at fight end as summons are today.
- Never stage `project.godot`; never write the real save folder.

## 7. Left to the builder

- Task order and size (the ladder first is natural: it touches the encounter
  data the summon budget table sits beside).
- Exact field names where the design says "or equivalent".
- The `level_base` numbers (calibrated as 5.2 says), and per-template
  attribute weights and skills (derived from today's numbers and tags: a
  fire deva weights Focus and fire magic, a bear Strength and Constitution).
- Which new ops the camp bodies need, as long as each is universal.

## 8. As built (2026-12-08)

Plan `docs/superpowers/plans/2026-12-07-normalization-loose-ends.md`,
commits `0b25054..` on `normalization-stage3b-special`; every ruling is in
`.superpowers/sdd/2026-12-07-normalization-loose-ends/progress.md`.

- **Ladder (5.1):** `scripts/combat/difficulty.gd` — trivial, easy, medium,
  hard, very_hard, impossible for fights, rolls and saves; the 206 fights
  migrated (`tools/fixtures/difficulty_migration.json`); an old saved word is
  mapped once at load. No fight picks from a pool, so there was nothing to
  list there.
- **Summons (5.2):** built by `EnemySystem.build_summon` from their template
  and `CombatManager.summon_budget` (level base × spell bonus × budget_pct ×
  (1 + summon_budget_pct)); `level_base` was refitted so per-level HP and
  damage stay within 10% of before, and summons get no breadth skills.
  Objects (no attack) are templates; Ice Totem and Crystal Guardian attack
  standing still (innate Immovable). `summons.<path>` holds are lent through
  `ValuePaths._holds_of`. Half XP, no gold, no loot.
- **Camp (5.3):** `camp_activities.json`, effect lists run by
  `resolve_world`; eleven new ops and five new conditions, each universal.
  All 31 measured outcomes match the old code
  (`tools/fixtures/camp_baseline.json`). Not done: the rest-time Well Rested
  and Safe Campsite (rest flow, TODO §17); Craft Item is a stub because its
  four items do not exist.
- **Items (5.4):** the Damaru rhythm is two statuses (Damaru_Rhythm stacks
  to 3, Damaru_Peak takes 40% off the next spell); the Urumi sweep is
  `propagation.cleave`; the Chakram's pass-through is `propagation.pierce`;
  `fragile` and `retrievable` dropped (material fragility already does the
  first, nothing reads the second); gilding is said in the tooltip.
- **Duplicates (5.5):** `tools/list_duplicate_statuses.py`, 16 groups with
  a proposal each in TODO §17; Olaf's rulings are still to come.
