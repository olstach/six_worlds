# Content editor phase 3 — the atlas, read-only — Implementation Plan

**Goal:** `python3 tools/editor/serve.py`, then a browser: every kind of
content in tabs, each entry with its description, draft, flavor, data and
links both ways; search over the data; the gaps; coverage grids; what
changed since HEAD. It reads and writes nothing else.

**Architecture:**

- `tools/editor/atlas.py`: the model. One registry of kinds (tab, file,
  loader, rules-text kind), loaders that take a `read(name)` so the same
  code reads the disk or git HEAD, a reference index built from the data,
  and the queries (`listing`, `entry`, `search`, `gaps`, `coverage`,
  `changed`, `diff`). Rules text, states and problems come from
  `tools/rules_text`, the same code `validate_data.py` runs.
- `tools/editor/serve.py`: standard-library `http.server` on 127.0.0.1,
  JSON endpoints over the atlas, the static page. The atlas is rebuilt when
  a data file changes.
- `tools/editor/static/`: `index.html`, `app.js` (plain ES module, no build
  step), `style.css`. Routes in the address bar's `#`.

**Spec:** `docs/superpowers/specs/2026-12-09-content-editor-design.md` 5.8,
6 phase 3.

## Decisions taken in this plan

- **References are read off the data, by key.** A string names another entry
  when it sits under a key known to hold that kind (`REF_KEYS`) and is an id
  of that kind. No schema says which fields are references; a test lists any
  key whose strings are ids and that is in neither `REF_KEYS` nor the
  test's `NOT_REFS`, so a new referencing field is noticed.
- **Techniques are a view of perks** (the perks with a `technique`); items
  that carry one stay on the Items tab.
- **Wounds, worlds and relationship bands get tabs**: TODO asked for them to
  be data before the atlas shows them, and Task 1 does that.
- **Search is over the data, not the wording**: `key:value`, `key=value`,
  `key:`, `kind:`, `ref:`, `state:`, bare words. Every term must match the
  entry, not the same effect within it; enough for "what uses fire damage".

## Global constraints

- `tools/verify_all.sh` green at every commit.
- Standard library only; the page has no dependencies and no build step.
- The atlas writes nothing (a test checks the data files' mtimes).

---

### Task 1: the content tables out of GDScript

**Files:** `resources/data/{wounds,worlds,relationships}.json`,
`scripts/autoload/{wound_system,game_state,relationship_system}.gd`,
`scripts/effects/vocab_data.gd`, `tools/validate_data.py`,
`tools/effect_check.py`, `tools/test_vocab.py`

- [x] `WoundSystem.WOUND_TYPES`, `GameState.WORLDS` (without
  `boss_defeated`, which is run state), `RelationshipSystem.BANDS` move to
  data files, field meanings in each `_comment`.
- [x] `VocabData.data_file(name)` reads any data file with whole numbers as
  ints; the three autoloads fill their vars from it.
- [x] The Python readers read the JSON; their `GD_READERS_ALLOWED` lines go.

### Task 2: the model

**Files:** `tools/editor/atlas.py`, `tools/rules_text/catalog.py` (a `read`
parameter)

- [x] The kinds: perks, techniques, spells, statuses, auras, zones, items,
  item tables, upgrades, traits, races, backgrounds, companions, enemies,
  encounters, summons, terrain, camp, shops, wounds, worlds, relationship
  bands, glossary; events and quests read-only.
- [x] Links both ways from `REF_KEYS` and `status:` tokens in the writing.
- [x] Search, gaps (realms, check problems, description states, perks by the
  system they wait on, statuses nothing names, duplicate statuses),
  coverage (spells school × level, perks skill × level, statuses by
  category), what changed (per entry, against `git show HEAD:`).

### Task 3: the server and the page

**Files:** `tools/editor/serve.py`, `tools/editor/static/*`

- [x] Endpoints: kinds, list, entry, search, gaps, coverage, changed, diff,
  glossary. Static files confined to `static/`.
- [x] Tabs, a grouped side list with state badges and a filter, the entry
  (tokens colored, hover for the path or the glossary line; the data as a
  tree; raw JSON; HEAD beside now), search, gaps, coverage, changed, help.

### Task 4: tests and documentation

**Files:** `tools/test_editor.py`, README, TODO, CLAUDE.md, the spec's
"as built"

- [x] Every tab loads; rules kinds equal the generator's catalog; links both
  ways; every referencing key known; search; gaps and coverage; nothing
  written; every endpoint answers.
