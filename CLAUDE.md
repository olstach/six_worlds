# Six Worlds - Project Context for Claude

## Project Overview
**Six Worlds** is a tactical RPG roguelike set in Tibetan Buddhist cosmology, built in Godot 4.7 using GDScript.

**Visual Style**: Tibetan thangka painting aesthetics combined with classic pixel art - ornate UI frames with sacred colors (deep reds, golds, indigos) surrounding pixel art characters and environments.

**Core Philosophy**: Buddhist concepts drive gameplay mechanics - karma systems affect reincarnation, no traditional leveling (pure XP-based progression reflects gradual enlightenment), party composition matters for skill checks.

## Development Workflow

### File Locations
- **Project directory**: `/home/gnoll/Documents/1_Projects/six_worlds/`
- Always write files directly to this directory
- Test scenes go in `scenes/ui/`
- AutoLoad singletons go in `scripts/autoload/`
- Data files (JSON) go in `resources/data/`

### Content Creation Pattern
All of the game's writing lives in **`CONTENT.md`** at the project root —
Olaf's one place to edit. The JSON in `resources/data/` is what the game reads;
`python3 tools/content_sync.py` keeps the two in agreement (dry run by default,
`--write` applies, `--check` is what `verify_all.sh` runs).

- Olaf writes new ideas in the **Inbox** at the top of `CONTENT.md`, any shape.
  When he asks to integrate Inbox items, turn them into data in the JSON, run
  `python3 tools/content_sync.py --write` so they appear in their proper
  section, and delete them from the Inbox.
- Writing fields (names, descriptions, flavor, bios, event text) edited in
  `CONTENT.md` import into the JSON on `--write`. Numbers stay in the JSON.
- `notes:` on any entry is kept in `tools/content_base.json` and never reaches
  the game.
- After changing the JSON from code, run `content_sync.py --write` too, or
  `verify_all.sh` fails on the mismatch.

### Verifying a change

`tools/verify_all.sh` is the single entry point: parse, boot, data, and the
in-engine verifier scenes. Run it after any change. `validate_data.py` alone is
not sufficient — it parses JSON in Python and never exercises a GDScript
loader, which is how `animal_events.json` once loaded 0 of its 86 events while
the validator reported no issues.

Adding a new `class_name` requires committing `.godot/global_script_class_cache.cfg`,
or the class fails to resolve at runtime while the parse stays clean.

### Code Style
- Comment code clearly - Olaf is at beginner-intermediate level with Godot
- Provide explanations alongside code for learning purposes
- Follow Godot best practices: scene composition, signals for communication, AutoLoad for global systems
- Build incrementally, test frequently

## GDScript Quirks
- Use `not x in y` instead of `x not in y` (e.g., `while not angle in range(-360, 360):`)
- Always initialize typed Arrays: `Array[Dictionary]` not just `Array`
- Variable scope in for loops - variables declared inside loops aren't accessible after `break`

## Core Systems Architecture

### Attributes (7 total)
| Attribute | Role |
|-----------|------|
| Strength | Physical damage, carrying capacity |
| Constitution | HP, stamina (half) |
| Finesse | Dodge, initiative, movement, stamina (half), crit |
| Focus | Spellpower |
| Awareness | Mana pool, initiative, environmental checks, crit |
| Charm | Social interactions, leadership |
| Luck | Critical chance, loot quality |

### Derived Stats
- **HP**: Constitution
- **Mana**: Awareness
- **Stamina**: 1/2 Constitution + 1/2 Finesse
- **Initiative**: Finesse + Awareness
- **Movement Speed**: Finesse
- **Spellpower**: Focus
- **Dodge**: Finesse

### Skills (35 total, 7 per element)
| Element | Skills |
|---------|--------|
| **Space** | Swords, Martial Arts, Space magic, White magic, Black magic, Persuasion, Yoga |
| **Air** | Ranged, Daggers, Air magic, Ritual, Learning, Comedy, Guile |
| **Fire** | Axes, Unarmed, Fire magic, Sorcery, Might, Leadership, Performance |
| **Water** | Spears, Water magic, Enchantment, Grace, Medicine, Alchemy, Thievery |
| **Earth** | Maces, Armor, Earth magic, Summoning, Logistics, Trade, Smithing |

### Elemental Affinities
- Each skill point in an element-tagged skill adds to that element's affinity total
- Example: Maces 2 + Earth Magic 3 + Summoning 1 = Earth affinity 6
- Affinities provide gradual bonuses (e.g., Earth = HP, money bonus)

### Magic System
- Spells are tagged with multiple schools (e.g., Fireball = Fire + Sorcery)
- **To cast**: Need at least ONE tagged skill at the spell's required level
- **Bonuses**: All applicable skills contribute bonuses to damage/cost reduction
- Schools: 5 elements + Sorcery (instant effects), Enchantment (duration buffs), Summoning (creatures/objects), White (healing/buffs), Black (debuffs/necromancy)
- Ritual skill: Passive spellpower enhancement + mandala creation for item-boosted casting

## Event/Dialogue System (FTL-style)

### Three Choice Types
1. **Grey (Default)**: Always available, basic options
2. **Blue (Requirement)**: Needs attribute/skill threshold to appear, always beneficial
3. **Yellow (Roll)**: Dice roll required (d20 + best party attribute vs DC)

### Party-Wide Checking
- ANY party member meeting a requirement enables that choice
- Makes companion selection strategically meaningful
- UI shows which character enables the choice

### Karma Integration
- Every choice can modify karma across multiple realms
- Karma is completely hidden from the player (thematic!)
- Highest karma at death determines next reincarnation realm

## Current Implementation Status

**See `README.md` for the current state and `TODO.md` for the open work —
both are kept current; this section is only a summary.**

### Working Systems (21 autoloads)
- Characters, karma/reincarnation, events (dynamic DCs, gated rolls), grid
  combat (spells/AoE/statuses/AI), overworld (real-time movement, mobs,
  portals with boss gating), shops/guilds/training, procedural items
  (weapons/armor/talismans/implements), 604 perks, psychology/pressure,
  traits, wounds, body plans (multi-arm species), camp/rest/time/lunar
  calendar, save/load (3 slots), audio, cheat console
- Realms with content: hell, hungry_ghost, animal (human/asura/god empty)

### Notable data conventions
- The vocabulary of the data language (every list of ops, stats, flags,
  triggers, shapes, the difficulty ladder ...) is `resources/data/vocab.json`,
  grouped by the class that uses it. GDScript reads it through `VocabData`
  (`static var OPS: Array[String] = VocabData.list("EffectVocab", "OPS")`, so
  the code still writes `EffectVocab.OPS`); Python through `tools/vocab.py`.
  A class that keeps its own name for another class's list reads the file
  itself, never `= OtherClass.LIST` (a static var copied before the other
  class fills it is empty). No tool reads a value out of a `.gd` file
  (`tools/test_vocab.py`)
- Flavor text is `flavor` on every entry; `description` is the mechanics,
  player-facing (content editor spec 5.2), drafted from the data by
  `tools/rules_text/` (wording in `vocab.json` `RulesText`/`Glossary`); a
  rule the code applies that the draft cannot state is a gap to fix, not to
  hide. American spelling throughout
  (Olaf, 2026-12-09): fix a British spelling where you meet it, no sweeps
- The content editor is `tools/editor/` (`serve.py`, stdlib; the model is
  `atlas.py`, every write `edit.py`). A description shown in the game goes
  through `TooltipText.rules_text` (tokens → words until phase 7). A new data field that names other entries goes in
  `atlas.REF_KEYS` (`tools/test_editor.py` fails until it is classified).
  Wounds, worlds and relationship bands are data (`wounds.json`,
  `worlds.json`, `relationships.json`, read via `VocabData.data_file`)
- Character trait/quirk lists live in `character["traits"]` (traits.json);
  the old QuirkSystem/quirks.json are gone
- Statuses, auras and zones in `statuses.json`/`auras.json`/`zones.json` are
  effect lists, validated by `EffectVocab`, mirrored in `tools/effect_check.py`.
  A status has `while_active`, `periodic`, `triggers`, `stacking` and `upkeep`;
  an aura has `while_inside`; a zone has `while_inside`, `on_enter`,
  `turn_start_inside`, `turn_end_inside` and `on_death_inside`. See spec
  `docs/superpowers/specs/2026-11-25-effect-normalization-design.md` 10.5
- A spell in `spells.json` is `cost`, `target`, `area`, `save` (`{stat, tier}`,
  on the spell) and an `effects` list; an effect uses the save with
  `on_save: fail|pass`. `SpellPipeline` resolves one context per cast and
  `SpellInfo` answers questions about a spell; nothing reads the old blocks
  (`damage`, `statuses_caused` ...). `special` is gone too (3b: built,
  dropped or kept in `notes`; tools/migrate_special_3b.py). A spell's
  `delivery` (kind instant/bolt/beam/touch, and `propagation`: chain,
  cascade, pierce, bounce, split, linger, return) is 3c; a status or item can
  hold `propagation.<kind>.<number>` with `applies_to`. Spec 10.7-10.9
- Items, upgrades, traits and mantras are effect containers (stage 4, spec
  10.10). An item is `targeting` + `effects` (+ inline `status` as
  `item:<id>`), or worn: `while_equipped`, `flags`, `triggers`, `periodic`,
  `grants_statuses`, `aura`; `ItemInfo` reads them and
  `ItemInfo.migrate_old_shape` converts generated/saved items. An upgrade is
  `effects`/`while_active`/`triggers`/`unlocks`; a trait one `effects` list
  (sheet sums via `CharacterSystem.sheet_sum`). A mantra perk names its
  `status` (`Mantra_<Name>`, Deity form `_Deity`; table in
  `tools/migrate_mantras_4.py`). Vocabulary added for one container is
  universal
- Stage 5 (spec 10.11): a creature's features are `innate` statuses (any
  sheet, any side); terrain hazards are effect lists in `terrain.json`. Off
  the battlefield a character is a `SheetUnit` (statuses in `statuses`, holds
  in `holds`; nothing dies there) and `EffectResolver.resolve_world` runs
  effects on the party: event/quest outcomes and shrines are `effects` (op
  `grant` for XP, gold, items, flags, karma, traits ...), a spell's map side
  is `world_effects`, map buffs are `Map_Boon_*` statuses
  (`CharacterSystem.give_party_boon`), `world.` values via
  `CharacterSystem.world_value`
- Perks (perk normalization P1, spec
  `docs/superpowers/specs/2026-12-01-perk-normalization-design.md`): a passive
  perk is `effects` (sheet modifies, a sheet `if` only for SHEET_CONDITIONS),
  `while_active` / `triggers` / `flags` / `aura` (the `perk:<id>` fight status,
  category innate, on every owner at `prepare_unit_for_combat`) and `unlocks`
  (`camp:` / `shop:` / `rest:` / `examine:` / `movement:<ability>`), validated by
  `EffectVocab.validate_perk`. No perk id is quoted in a script
  (`validate_data.py` perk-in-code). An active perk (perks P2) is a
  `technique`: `cost`, `target`, `area`, `save`, `effects`, `delivery`,
  `uses`, `action` (free / standard / ends_turn), `requires_weapon`,
  `requires` and its own `statuses` (registered `technique:<id>.<key>`),
  resolved through the spell pipeline by `CombatManager.use_technique`; an
  item may carry one too (Kangling, Phurba). There is no `combat_data` any
  more; the arena and AI read techniques (`_techniques_of`)
- Perks P3 (spec 11): the description-only perks built from the vocabulary;
  the rest wait on a system named in TODO §14 (`tools/fixtures/p3_triage.json`).
  Universal additions: caster stats `spell_range` / `spell_area` / `spell_dc` /
  `push_tiles` / `spell_splash(_pct)` (`CombatManager.spell_as_cast_by`),
  `summon_school` / `examined` / `spell_tag` conditions, `ally_downed`
  trigger, party-wide `world.` values (`CharacterSystem.party_world_value`:
  prices, restock, investments, daily gold, mercenaries, wear), auras
  `worn_by: summons`; morale is Air pressure; a fallen emitter projects no aura
- Loose ends (spec `docs/superpowers/specs/2026-12-07-normalization-loose-ends-design.md`):
  one difficulty ladder for fights, event rolls and saves — `trivial`,
  `easy`, `medium`, `hard`, `very_hard`, `impossible`, no aliases
  (`Difficulty`). A summon is built like an enemy from its template and a
  budget (`CombatManager.summon_budget`, `EnemySystem.build_summon`);
  `summons.<path>` holds are lent to the owner's summons; a summon gives half
  XP, no gold, no loot. Camp activities are `camp_activities.json` rows whose
  `effects` run through `resolve_world` (`CampSystem.execute_activity`)
- The crafting skill is `smithing` in code/data; races use `birth`
  terminology in UI code

## Design Decisions Already Made

### No Levels
XP is a pure currency spent freely on attributes and skills. No level-up milestones. This reflects Buddhist philosophy of gradual improvement.

### Character Power Assessment
Instead of levels, use relative XP comparison with descriptive labels ("slightly stronger", "vastly weaker", etc.) for mercenary hiring, enemy assessment, etc.

### Skill Categories
- Combat: Swords, Martial Arts, Ranged, Daggers, Axes, Unarmed, Spears, Maces, Armor
- Magic: Space, Air, Fire, Water, Earth, Sorcery, Enchantment, Summoning, White, Black
- General: Persuasion, Yoga, Ritual, Learning, Comedy, Guile, Might, Leadership, Performance, Grace, Medicine, Alchemy, Thievery, Logistics, Trade, Smithing

### Ritual vs Yoga
- **Ritual**: External ceremony - mandala creation, material components to enhance spells
- **Yoga**: Internal cultivation - mantras, karma insight, pacifist dialogue options

## Key Files Reference

### AutoLoad Singletons
- `scripts/autoload/game_state.gd` - World/run management
- `scripts/autoload/character_system.gd` - Character stats, skills, party
- `scripts/autoload/karma_system.gd` - Hidden karma, reincarnation
- `scripts/autoload/event_manager.gd` - Events, choices, outcomes

### Data Files
- `resources/data/races.json` - Race definitions with modifiers
- `resources/data/skills.json` - Skill definitions by category/element

### Content
- `CONTENT.md` - all the game's writing; Olaf edits here, and its Inbox takes new ideas
- `tools/content_sync.py` - keeps `CONTENT.md` and the JSON in agreement (`--write` to apply)

### Documentation
- `README.md` - current state, how to run and verify, where things live
- `TODO.md` - open work, deferred decisions, designs waiting to be built
- `docs/superpowers/specs/` - approved designs not yet implemented
- `tools/verify_all.sh` - run this after any change

## What is still open

This section listed the overworld map, tactical combat and save/load as
"planned" long after all three shipped. It is not maintained here any more —
`TODO.md` is the live list, and it is organised so that open work, deferred
decisions and unbuilt designs are separate things.

The largest remaining gaps, for orientation only:

- **Three realms have no content at all** — human, asura, god.
- **Nothing has been played end to end.** Systems are verified individually;
  the full reincarnation loop has not been sat down with.
- **156 perks are description-only**, each waiting on one of 39 systems
  named in `TODO.md` §14 (dialogue checks, crafting, summon rules, theft ...);
  `tools/fixtures/p3_triage.json` is the accounting.
- **Long-standing design questions:** realm-specific mechanics (hell = combat,
  human = dialogue), the klesha system (affinities causing emotional statuses),
  and Yidam/Dharmapala — the last two have complete designs in `TODO.md` Part II.

## Things to Remember

1. **Buddhist thematic elements matter** - Design choices should reflect concepts like karma, impermanence, and gradual cultivation
2. **This is a passion project** - Room for iteration and experimentation
3. **Clarify ambiguous requirements** before implementing
4. **Break large systems into testable components**
5. **Olaf may still have a spell list** (~150+ spells by school/level) that was never in git. If it turns up, it goes in the `CONTENT.md` Inbox
6. **Party-wide skill bonuses** - Some skill-table payouts are prefixed
   `party_`: one member's skill pays the whole party, best member only.
   Designed, not built - see TODO. The older "logistics train" framing
   (support-only party members) is retired; every character runs on the
   same system now.
7. **Skill bonuses are a formula, not a table** - `perks.json -> base_bonuses`
   gives each stat `curve` (`climb` or `steady`), `at_5` and `at_10`, and
   `PerkSystem.curve_value` works out the number; there is no level cap.
   Boosts (holds) count everywhere except perks, XP purchase and learning a
   spell in a shop, which use the bought level.
8. **One character sheet** - party, companions and enemies are the same
   dictionary shape, derived by `CharacterSystem.update_derived_stats`; a
   unique feature is a trait, status or effect, never a parallel code path.
   Every character runs on the same systems too: enemies feel pressure and
   have emotions, so "should enemies also get X?" is answered yes.
9. **Effects stack by default** - a status with no `stacking` block keeps one
   entry with a stack count, numbers multiplied by it (a `multiply` compounds,
   a `set` does not scale), no cap unless `max`. `stacking.mode: "refresh"`
   opts a status out for balance. An aura or zone keeping its own status up
   each round only refreshes it.
10. **Earned power stays in** - the game rewards understanding the mechanics
    and playing them to your benefit (Morrowind, Rift Wizard, Caves of Qud,
    Heroes 3). A strong combination found by knowing the rules is the point;
    don't nerf it. What isn't wanted is power without understanding: a cheap
    spell that trivializes half a run because the dice handed it out. No
    arbitrary caps either - a limit is either visible in the rules text or
    it doesn't exist.
