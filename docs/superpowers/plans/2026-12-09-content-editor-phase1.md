# Content editor phase 1 — the vocabulary as data — Implementation Plan

**Goal:** Every vocabulary list and rule number that a Python tool today reads
out of a `.gd` file with a regex lives in `resources/data/vocab.json`, and both
GDScript and Python read it from there. Along the way: the summon count cap
goes, `flavor_text` becomes `flavor`, and the rules-text style guide is drafted.

**Architecture:** About 150 lists sit as `const` literals in 13 GDScript files
(`EffectVocab` and the classes it borrows from: `Zone`, `CombatStats`,
`SaveSystem`, `Difficulty` ...). `tools/effect_check.py` and
`tools/validate_data.py` read them with regexes. After this phase:

- `vocab.json` holds them, grouped by the class that owns them
  (`{"EffectVocab": {"OPS": [...]}, "Zone": {"TRIGGERS": [...]}}`), so a name
  in the code and a key in the file are the same word.
- GDScript: `VocabData` (new `class_name`) loads the file once. Each former
  `const` becomes `static var NAME: Array[String] = VocabData.list("Zone", "TRIGGERS")`,
  so every `Zone.TRIGGERS` in the code keeps working unchanged.
- Python: `tools/vocab.py` gives the same lookups; no tool reads a value out of
  a `.gd` file any more. Scans of code (perk-in-code, `apply_damage` literals,
  the vocabulary baseline) stay: they check code, not read values.

**Tech Stack:** Godot 4.7 / GDScript, Python 3 tools.

**Spec:** `docs/superpowers/specs/2026-12-09-content-editor-design.md`
(5.1, 5.2 flavor, 5.3, 5.9, 6 phase 1).

## Decisions taken in this plan

- **Field types wait for phase 5.** Spec 5.1 lists per-field types in
  `vocab.json`. Nothing reads them until the effect builder does, and "a list
  contains only what is built" applies to the vocabulary file as well. They
  arrive with their reader.
- **Wordings and the glossary wait for phase 2**, with the generator that
  reads them. `FLAG_LABELS` stays in `tooltip_text.gd` until then.
- **Grouping by owner class.** `vocab.json` mirrors the code's names. The
  editor can group differently on screen.

## Global constraints

- `tools/verify_all.sh` green at every commit (run with
  `GODOT=<path to 4.7 binary>`; in a cloud session the binary is downloaded to
  the scratchpad).
- Never stage `project.godot`; restore it after each Godot run.
- Behaviour does not change except where a task says so (summon cap). The
  vocabulary snapshot (Task 1) proves the move changed no value.
- A new `class_name` needs `godot --headless --path . --import` and the
  `.godot/global_script_class_cache.cfg` commit.
- After a JSON change: `python3 tools/content_sync.py --write`.
- `GDScript`: `not x in y`; typed arrays initialised.
- Commit trailer as the session gives it.

## Review focus

1. **A `static var` initialised from another class.** GDScript initialises
   static vars when the class is first used. `VocabData` must load lazily inside
   `list()`, never depend on an autoload, and work in `--headless --script`
   tools, verifier scenes and the editor parse check alike.
2. **A `const` that used one of the moved names** (another `const`, a default
   argument, a `match` pattern) stops compiling. The parse layer of
   `verify_all` finds every one; each becomes a `static var` or reads the name
   directly.
3. **Old saves.** A companion saved with `flavor_text` loads with `flavor`.

---

### Task 1: `vocab.json`, the two loaders, the snapshot

**Files:**
- Create: `tools/build_vocab.py` (one-off extractor, kept for the record like
  the `migrate_*.py` scripts)
- Create: `resources/data/vocab.json`
- Create: `scripts/effects/vocab_data.gd` (`class_name VocabData`)
- Create: `tools/vocab.py`
- Create: `tools/fixtures/vocab_snapshot.json`

- [ ] Write `build_vocab.py`: using effect_check's own regex readers, read every
  name `effect_check.py` and `validate_data.py` read from GDScript (the list in
  `effect_check.py` lines 80-205 and the `validate_data.py` reads of
  `difficulty.gd`, `save_system.gd`, `combat_stats.gd`, `map_manager.gd`,
  `ground.gd`, `damage_type.gd`, `wound_system.gd`, `relationship_system.gd`,
  `event_manager.gd`, plus `_effects_words.py`'s reads of `effect_vocab.gd`),
  and the rule numbers (`DEFAULT_TRIGGER_LIMIT`, `RECENT_ROUNDS`,
  `CRIT_FAIL_MARGIN`, the `spellpower` duration clamp from
  `combat_manager.gd`). Write `vocab.json` grouped by owner class, and the same
  values to `vocab_snapshot.json`.
- [ ] `VocabData`: `list(owner, name) -> Array[String]`, `dict(owner, name) ->
  Dictionary`, `number(owner, name) -> float`, `text(owner, name) -> String`.
  Loads `res://resources/data/vocab.json` once; a missing owner or name is a
  `push_error` naming both, never a silent empty list.
- [ ] `tools/vocab.py`: the same four lookups, `KeyError` with both names.
- [ ] A test (`tools/test_vocab.py`): every name `build_vocab.py` extracted
  resolves through `vocab.py` to the snapshot's value.
- [ ] Import, commit the class cache, `verify_all.sh` green.

### Task 2: Python reads `vocab.json`

**Files:** `tools/effect_check.py`, `tools/validate_data.py`,
`tools/content/sections/_effects_words.py`, `tools/test_effect_vocab.py`,
`tools/test_content_sections_rules.py`

- [ ] Replace each `_gd_list(src, "X")` / `_gd_dict_of_lists` /
  `_gd_dict_keys` / `_gd_string` and each hand regex on a `.gd` value with the
  `vocab.py` lookup.
- [ ] Transition check in `validate_data.py` (category `vocab-drift`): for
  every name, the `.gd` literal (while it still exists) equals `vocab.json`.
  Removed in Task 3.
- [ ] A test: no `tools/*.py` or `tools/content/**/*.py` file calls a `.gd`
  value reader (`_gd_list(` and friends are deleted, so the test greps for
  `const %s` patterns and `open(...gd)` outside the scan allowlist).
- [ ] `verify_all.sh` green; every Python test passes.

### Task 3: GDScript reads `vocab.json`

**Files:** the 13 owner classes, plus every `const` the parse layer reports.

- [ ] Each moved `const NAME: T = <literal>` becomes
  `static var NAME: T = VocabData.<lookup>("<Owner>", "NAME")`. The `##` doc
  comments above each list stay (they are developer documentation).
- [ ] Fix every dependent `const` the parse check reports (Review focus 2):
  `SAVE_TIERS`, `CONDITIONS`, `SaveSystem.TIERS`, `CombatManager.IMMUNE_PREFIX`,
  `EventManager.DC_TIER_MODIFIERS` are known; others as found.
- [ ] `tools/verify_vocab.gd` + `.tscn`: in the engine, every owner/name in the
  snapshot read through the class itself (`EffectVocab.OPS`,
  `Zone.TRIGGERS` ...) equals the snapshot. This is the proof nothing moved.
- [ ] Remove the `vocab-drift` transition check (no `.gd` literal left).
- [ ] Rewrite the file header of `effect_vocab.gd` and `effect_check.py`: the
  "Python mirror reads the literal lists with a regex" rule is gone; the
  validators still mirror each other, the lists do not.
- [ ] `verify_all.sh` green.

### Task 4: rule numbers, and no summon cap

**Files:** `scripts/effects/effect_resolver.gd`, `scripts/effects/effect_vocab.gd`,
`scripts/autoload/combat_manager.gd`, `scripts/ui/tooltip_text.gd`,
`tools/content/sections/_effects_words.py`, `resources/data/vocab.json`

- [ ] `DEFAULT_TRIGGER_LIMIT`, `RECENT_ROUNDS`, `CRIT_FAIL_MARGIN` and the
  `spellpower` duration clamp (min, max) read from `vocab.json`
  (`"rules"` group or their owner class), in both languages.
- [ ] Remove `MAX_SUMMON_COUNT` and the 99 for a fixed count
  (`effect_resolver.gd`, summon). A count is at least 1, otherwise unlimited.
  `max_owned` is unchanged.
- [ ] Check what happens when there are more summons than free tiles: the
  placement code must place what fits and report the rest, never error. If it
  does not, make it so (a summon with no tile does not appear).
- [ ] A verifier case: a growing count above 5 summons above 5 (in a fight with
  room), and a count larger than the free tiles fills the tiles.
- [ ] Wording: drop "at most 5" from `tooltip_text.gd` and `_effects_words.py`;
  regenerate wording (`verify_tooltips -- --write-wording`) and
  `content_sync --write`.
- [ ] `verify_all.sh` green.

### Task 5: `flavor_text` becomes `flavor`

**Files:** `resources/data/companions.json`, `scripts/ui/companion_recruit_popup.gd`,
`scripts/ui/main_menu.gd`, `scripts/ui/shop_ui.gd`,
`scripts/autoload/companion_system.gd`, `scripts/autoload/character_system.gd`
(comments), `scripts/autoload/save_manager.gd`,
`tools/content/sections/companions.py`, `tools/test_content_sections_world.py`,
`CONTENT.md`

- [ ] Rename the key in `companions.json` (118 entries) and every reader.
- [ ] Save migration: a character dictionary loaded with `flavor_text` and no
  `flavor` gets `flavor` (beside `migrate_character_statuses`). A verifier case
  loads a dictionary in the old shape.
- [ ] `CONTENT.md` labels: the field is shown as `flavour:` for companions and
  perks (as built: back to `flavor:` the same day, American spelling; the
  alias reads `flavour:`). The parser accepts `flavor:` too for one release, so an edit Olaf made
  under the old label is not lost; the doc is written with `flavour:`.
- [ ] `content_sync --write`, `verify_all.sh` green.

### Task 6: the rules-text style guide (draft)

**Files:** Create `docs/rules-text-style.md`

- [ ] Draft from the phrasings `tooltip_text.gd` already uses and MTG's
  templating: timing words, conditions, durations, numbers and clamps, keywords,
  "you" vs "the target", the glossary rule (one term, one meaning). Marked
  DRAFT for Olaf's review; no code reads it.

### Task 7: documentation

- [ ] `CLAUDE.md` data conventions, `README.md` "where things live", `TODO.md`:
  `vocab.json` and `VocabData`; the regex mirror gone; summon cap gone;
  `flavor`.
- [ ] Spec: an "As built" section for phase 1.
