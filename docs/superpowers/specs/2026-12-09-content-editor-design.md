# Content editor and rules text — design (2026-12-09)

## 1. Intent

The effect, perk and loose-ends normalization stages put every mechanic into
data. The code that reads that data is now far too large to read for an
overview. This stage gives Olaf two things:

- **An atlas and editor**: a local web app with a tab per kind of content
  (perks, spells, items, companions ...), where any entry can be read, its
  description and flavor written, its effects picked from the vocabulary
  with tooltips, and its numbers tweaked. It also shows what everything does
  and where the gaps are.
- **Player-facing rules text**: every entry's `description` is a clear,
  complete sentence about its mechanics, MTG-style. The mechanics may be
  complex, but they are fully transparent. In the game the moving parts of
  that sentence show their live value, in colour, with an explanation on
  hover.

Olaf's rules hold throughout: one character sheet for everyone, universal
vocabulary, effects stack by default, both validators agree. Two more come
from this stage:

- **The editor grows no rules.** It is a simpler way of introducing,
  tweaking and balancing content, and it writes the same JSON the game
  reads. No editor database, no sidecar files, no second structure.
- **Overpowered but earned stays in.** The game rewards understanding the
  mechanics and playing them to your benefit (Morrowind, Rift Wizard, Caves
  of Qud, Heroes 3). A strong combination found by knowing the rules is the
  point. What is not wanted is power without the understanding: a cheap
  spell that trivializes half a run because the dice handed it out. Example
  of the first kind: summons have no count cap (5.9).

## 2. Goals

1. **`vocab.json`**: the vocabulary (names, field tables, defaults, wordings,
   glossary) as data, read by Godot, the Python validator, the rules-text
   generator and the editor.
2. **`description` / `flavor` split**: `description` is the mechanics
   sentence, generated from the effects and hand-polishable; `flavor` is
   flavor.
3. **Tokenized descriptions**: the moving parts of a description point at
   the data, so the game can show their live value.
4. **The editor**: atlas (read-only) first, then editing, then building
   effects, then creating, duplicating and deleting entries.
5. **The game shows the stored descriptions** with live values, colour and
   hover tooltips, and stops wording effects itself.
6. **Hidden defaults surfaced**: every implicit limit is either stated in
   the text or removed.

## 3. Non-goals and anti-goals

- **Non-goal:** editing events and quests. A 70k-line branching dialogue
  needs a graph view, which is a stage of its own. The atlas still lists and
  searches them.
- **Non-goal:** sharing the editor with players as a modding tool. If that
  ever happens, it is tinkered with then.
- **Non-goal:** localization. The tokens and glossary make it possible
  later; nothing here builds it.
- **Anti-goal:** a rule implemented in the editor. Validation is
  `tools/effect_check.py`; wording is the one generator; numbers come from
  the game's resolver.
- **Anti-goal:** a second rules-text renderer. Today there are two
  (`scripts/ui/tooltip_text.gd` and its Python port
  `tools/content/sections/_effects_words.py`); at the end there is one.
- **Anti-goal:** a limit a player cannot read. A cap, clamp or default
  either appears in the description or does not exist.
- **Anti-goal:** the editor needing Godot. It runs on `python3` and a
  browser alone, so it works on WSL at work. Godot is needed only for
  `verify_all.sh` and the optional balance export (5.11).

## 4. Approaches considered

**Who words the effects.** (a) The game, with the editor asking a headless
Godot process for every tooltip. Rejected: the editor would need Godot
running, so no work on it at work. (b) A JavaScript renderer in the editor.
Rejected: a third copy of the wording. (c) Python writes the description
into the data, and the game displays it, filling in live values. *Chosen*:
one renderer, no Godot for the editor, and the game cannot drift because it
no longer words effects at all.

**Where the vocabulary lives.** (a) Export a schema from `EffectVocab`.
Rejected: three copies (GDScript, the Python mirror, the schema). (b) A data
file every reader loads. *Chosen*: it removes the regex mirror and the
"change it here, change it there" duty.

**The flavor key.** `flavor` (605 entries, read by code) vs `flavour`.
*Chosen*: the key is `flavor`, the smaller migration, and (Olaf, 2026-12-09)
the project uses American spelling throughout, labels included. `flavor_text` (118
entries, companions only) merges into `flavor`.

## 5. The design

### 5.1 `vocab.json`

`resources/data/vocab.json` holds what `EffectVocab` holds as `const`
today:

- every approved list (ops, stats, flags, triggers, area shapes, save
  stats ...);
- the field tables: per op and per container, each field's type
  (`int`, `number`, `word:<list>`, `ref:<file>`, `effects`, `amount` ...),
  whether it is required, and its default;
- the numbers that are rules: `DEFAULT_TRIGGER_LIMIT`, `RECENT_ROUNDS`,
  `CRIT_FAIL_MARGIN`, the `spellpower` duration clamp ...;
- a wording for every name: a short label and a one-line explanation, the
  text the editor's picker shows and the generator uses;
- the glossary (5.6).

`EffectVocab` loads it once and keeps its validators; the lists stop being
`const`. `tools/effect_check.py` loads the same file and drops its regex
reading of the `.gd` source. Lists borrowed from another class today
(`Difficulty.WORDS`, `CombatStats.PERK_CONDITIONS`) move into the file too,
and those classes read it.

The rule "a list contains only what is built" stays. A new check: a name
with no wording fails validation, as `verify_tooltips`' every-flag check
does today.

### 5.2 Description and flavor

- `description` is the mechanics: clear, complete, player-facing. It is
  stored in the entry, written by the generator from the effects, and may
  be polished by hand.
- `flavor` is flavor. The generator never touches it.
- The 156 description-only perks keep their descriptions as they are. There
  the text is the design of a system not yet built (TODO §14), and the
  generator has no effects to word.

**Hand-written text is never overwritten.** A record (kept tool-side, in
`tools/content_base.json` beside `notes`, never reaching the game) holds,
for each hand-written description, a fingerprint of the effects it was
written against. An entry's description is therefore one of:

| State | Meaning | What happens |
|---|---|---|
| generated | equals the generator's output for the current effects | regenerated freely |
| hand-written | a record exists and its fingerprint matches | left alone |
| stale | a record exists but the effects changed | flagged; the atlas shows the text beside a fresh draft |
| untriaged | text predates this stage | in the review queue (5.8) |

An edit made through `CONTENT.md` counts as hand-written exactly as an edit
in the editor does; `content_sync` gets a test for it, or a round trip
would quietly re-mark texts as generated. **A stale description fails
`verify_all`** (Olaf: otherwise the discrepancies stay in and pile up).
Untriaged descriptions do not fail; the review queue counts them down.

### 5.3 The rules-text style guide

`docs/rules-text-style.md`, written before the wordings, as MTG templates
its rules text:

- fixed phrasings for timing and conditions ("At the start of your turn,",
  "When an enemy enters your reach,", "for 3 rounds");
- every number stated, every clamp and default stated;
- statuses named as keywords, bold, with their own text on hover;
- one term, one meaning: a word in the glossary is never used loosely.

Claude drafts the wordings against the guide; Olaf reviews them a tab at a
time in the atlas.

### 5.4 Tokens

A description is text with tokens for its moving parts:

    Deals fire damage equal to {twice your spellpower|effects.0.amount}.

- `{words|path}`: `path` points into the entry's own data. Curly braces
  because `CONTENT.md` is opened in Obsidian, where `[[...]]` is a link.
- `{Burning|status:Burning}`: a keyword reference, hover shows the status's
  own description. `term:<name>` does the same for a glossary term.
- In the editor and `CONTENT.md` a token shows its words (in the editor as
  a coloured chip). The editor inserts tokens; Olaf rarely types one.
- In the game, `{words|path}` renders as "twice your spellpower **(24)**"
  in the moving-part colour; hover explains the term and where the number
  comes from (Focus plus bonuses).
- Validation: every path must resolve in the entry, every `status:` and
  `term:` must exist. A hand-edit that breaks a token fails the check.

### 5.5 Live values: what the game will use

The tooltip shows the number the game will use, never a recomputation.

- The game resolves a token by asking the same code that resolves the
  effect. Where that computation sits inside a larger function, it is
  extracted so both call it; this is a refactor, not a new rule.
- Whose sheet: a spell or technique in a spellbook uses its caster; a perk
  or trait its owner; an item its wearer; in a shop or with no one
  selected, the selected party member, or no number at all.
- Snapshot vs live is decided once per kind of value, by what the game
  does: an applied status whose magnitude was stored at application (its
  `value`) shows that stored number, not today's spellpower.
- Godot side: `RichTextLabel` with BBCode `[color]` and meta tags,
  `meta_hover_started` opening the nested tooltip. Moving parts in yellow
  (`#E6C040`, beside the UI's existing gold), keywords and terms in blue
  (`#7FB2E5`, a light lapis). Placeholders until the UI is drawn; both live
  in one place in the theme.

### 5.6 The glossary

Terms the descriptions lean on: spellpower, save, tier, stacks, reach,
flanked, upkeep, recent, crit fail ... Each has a player-facing
explanation in `vocab.json`. The glossary entry for **stacks** states the
default ("effects stack; numbers are multiplied by the count"), and the
generator says so when an entry opts out with `refresh`. The editor gets a
Glossary tab; the in-game codex later reuses it.

### 5.7 Generated content describes its parts

A rolled weapon, a budget-built enemy or a summon has no stored entry. Its
building blocks do: each affix, table row, upgrade and summon template
carries its own tokenized description, and the game joins the fragments.
The game still words nothing: it concatenates. The specifics will need
tweaking per generator; the direction is fixed.

### 5.8 The editor

`tools/editor/`: a `serve.py` on the Python standard library only (no
Flask, no pip install, so it runs at work as is) and a static page of plain
JS modules (no npm, no build step). `python3 tools/editor/serve.py`, then
the browser.

It reads and writes only the files in `resources/data/` (and
`vocab.json`), through `tools/content/jsonio.py`, so a git diff shows only
what changed. Git is the undo. Every save runs `effect_check`, regenerates
non-hand-written descriptions, and runs `content_sync --write`. On start it
runs `content_sync --write` first, so edits made in Obsidian come in, and
it warns if `CONTENT.md` changes while it is open. A Verify button runs
`tools/verify_all.sh` (at home, where Godot is).

**Tabs**: Perks, Spells, Techniques, Statuses, Auras, Zones, Items and the
item generation tables, Upgrades, Traits, Races, Companions, Enemies,
Summons, Terrain, Camp, Shops, Glossary, plus read-only Events and Quests.

**Each entry**: description (tokens as chips), flavor, the numbers, the
effects as an indented tree, the raw JSON one click away, and links both
ways: a status lists the spells, perks and items that apply it; a perk
lists the statuses it uses.

**Search** across everything: "what uses fire damage", "everything that
drains stamina", "every perk that reads flanked". It searches the data,
not text, so it finds by op, field, value and reference.

**Gaps**: description-only perks grouped by the system they wait on
(`tools/fixtures/p3_triage.json`); statuses nothing applies; entries with
no description; stale and untriaged descriptions; what each realm has and
lacks; the duplicate-status list.

**Coverage maps**: perks per skill per tier, spells per school per level,
statuses per category; empty cells are the holes.

**What changed**: per entry, from `git diff` against HEAD.

**The review queue** for the existing descriptions: each beside its
generated draft, with three actions: keep (it becomes hand-written), take
the draft, or move it to flavor and take the draft. Nothing is changed in
bulk.

**The effect builder**: "add effect" opens the ops grouped by what they do
(damage, statuses, movement, world, summons ...), each with its wording as
a tooltip. Picking an op shows only that op's fields; `ref:` fields get a
picker of existing ids with "new ..." inline; nested lists (a trigger's
effects, `pick_one`'s options) nest in the tree.

**Create, duplicate, delete**: duplicating is the usual way to make
something new. Delete is refused while anything references the entry.

### 5.9 Hidden defaults

Every implicit limit found while moving constants into `vocab.json` is
either stated in descriptions or removed. Ruled already:

- **No summon count cap.** `MAX_SUMMON_COUNT` (5, for a growing count) and
  the 99 for a fixed one (`effect_resolver.gd`, summon) go. Summons stay
  within combat and never join the party; the party keeps its hard cap. An
  authored `max_owned` stays: it is in the data, so it is in the text.
- The `spellpower` duration clamp (2..12), the default trigger limit (3),
  "recent" (2 rounds) and the crit-fail margin (10) are stated wherever
  they apply.

### 5.10 Retiring the game's own wording

When the game shows stored descriptions, the effect wording in
`tooltip_text.gd` (`describe_effects`, `describe_triggers`,
`_spell_effect_text` ...) is removed. What stays is combat UI: remaining
rounds, current stacks, hit chance, damage previews. The Python generator
grows out of `_effects_words.py` and becomes the only wording code,
moving out of `tools/content/sections/` to where both `content_sync` and
the editor import it.

### 5.11 Balance export (home only)

A Godot batch scene writes computed values for a few sample sheets
(spellpower 5, 10, 15 ...) to a file the atlas reads if it exists: damage
per mana by level, healing per stamina, and so on. The editor computes
nothing; without the file the balance view is simply absent.

## 6. Phases

1. **Vocabulary as data.** `vocab.json`, the readers switched over, the
   regex mirror gone. The summon cap removed; `flavor_text` merged into
   `flavor`. The style guide.
2. **The generator.** Full vocabulary coverage, tokens, the glossary, the
   description states and their checks in `verify_all`.
3. **The atlas, read-only.** Server, tabs, entries, links, search, gaps,
   coverage, what changed.
4. **Editing.** Numbers, description, flavor; the review queue.
5. **The effect builder.**
6. **Create, duplicate, delete.**
7. **The game shows the descriptions** (home): tokens with live values,
   colour and hover, fragments for generated content, `TooltipText`'s
   effect wording retired.
8. **Balance export** (home).

Phases 3 onward can start once phase 2 covers the containers they show;
phase 7 needs only phases 1 and 2.

## 7. Open for Olaf

- Ruled 2026-12-09: a stale description fails `verify_all`; token colours
  are placeholder yellow and blue (5.5).
- Ruled 2026-12-09: the "earned power" rule is `CLAUDE.md` Things to
  Remember 10.

## 8. Constraints

- `tools/verify_all.sh` green at every commit; `content_sync.py --write`
  after JSON changes.
- Code behaviour wins where nothing above changes it on purpose; every
  deliberate change is recorded.
- Old saves load: `flavor_text` and item text are mapped once at load
  (`ItemInfo.migrate_old_shape`).
- Olaf's existing text is never rewritten without his say: the review
  queue is the only path.
- Never stage `project.godot`; never write the real save folder.

## 9. As built

### Phase 1 (2026-12-09)

Plan: `docs/superpowers/plans/2026-12-09-content-editor-phase1.md`.

- `resources/data/vocab.json` holds 176 constants of 16 classes (the lists
  `EffectVocab` held and the ones it borrowed, `Difficulty`, and the zone
  turn numbers of `CombatManager`). `VocabData` and `tools/vocab.py` read it;
  every former `const` is a `static var` of the same name. `verify_vocab`
  checks each against a snapshot taken from the code before the move (types
  included) and each alias against what it stands for.
- Found on the way: a `static var` that copies another class's static var
  (`= EffectVocab.IMMUNE_FLAG_PREFIX`) can run before that class has filled
  it and stay empty. It broke the smoked lenses' immunity to Blinded until
  every alias read the file itself. CLAUDE.md records the rule.
- No Python tool reads a value from GDScript, except three content tables
  still written in code (`WOUND_TYPES`, relationship bands, `WORLDS`, to move
  to data files of their own), `FLAG_LABELS` (wording, phase 2) and one scan
  of code; `tools/test_vocab.py` holds the list.
- No summon cap, and no placement radius either (it was a second hidden cap:
  48 tiles). Recorded in `spell_changes_3b.json` (Mirror Image, strong caster:
  39 images).
- `flavor_text` merged into `flavor`, labelled `flavor:` in `CONTENT.md`
  (for a day it was `flavour:`; `mdformat.LABEL_ALIASES` still reads that). Old saves
  migrate (`SaveManager.migrate_character_fields`).
- `docs/rules-text-style.md`: the style guide; Olaf answered its four
  questions the same day (statuses speak of "it", durations in turns,
  American spelling, no MTG habits beyond the clean split of mechanics and
  flavor).
- Deferred as the plan said: field types (phase 5, with the effect builder
  that reads them), wordings and the glossary (phase 2).

### Phase 2 (2026-12-09)

Plan: `docs/superpowers/plans/2026-12-09-content-editor-phase2.md`.

- `tools/rules_text/` writes a draft description for every status, aura,
  zone, spell, perk (and technique), trait, upgrade and item: 2284 entries,
  every part worded. `tools/rules_text.py --report <kind>` puts each draft
  beside today's description; `--entry kind:id`, `--unworded`, `--states`.
  Nothing is written into the data yet (phase 4's review queue does that).
- Wording lives in `vocab.json`: `RulesText` (triggers and conditions in a
  "you" and an "it" form, stats, selectors, durations, world values, and
  flags as person-neutral templates: `<It> <is> rooted`) and `Glossary`
  (`TERMS`). TooltipText's own dictionaries (`FLAG_LABELS`,
  `TRIGGER_WORDS` ...) moved to `vocab.json` too, under `TooltipText`,
  unchanged; the `CONTENT.md` port reads them there. Phase 7 retires them.
  (The plan said one `Words` group; two groups keep the tooltip's
  phrase-fragments apart from the generator's sentences until then.)
- Description states (`rules_text/states.py`): generated, hand-written,
  stale, untriaged. The record of hand-written ones is
  `tools/descriptions_record.json` (a fingerprint of the data each was
  written against), not `content_base.json`, which the sync rewrites whole.
  `validate_data.py` fails on a stale description, an unworded part, or a
  token that does not resolve (`rules_text/check.py`). Today: 1934
  descriptions untriaged, none written against the record yet.
- Tokens: `{words|path}`, `{Name|status:id}`, `{words|term:name}`, and
  `{words|aura:<id>.<path>}` for a number in an aura a status or perk carries.
- Rules the code applied silently, now stated by the generator (and the
  glossary):
  - a spell's power is spellpower plus 2 per level in each of its schools;
    its damage adds that with ±15% variance, its heals add half. A
    technique's damage and heals add nothing.
  - a status put on "for the spell duration" lasts 2 turns + the
    Enchantment table + 1 per 15 spell power, not "turns equal to
    spellpower" (the style guide's example was wrong and is fixed).
  - a zone's or summon's lifetime is kept within 2-12 rounds, fixed numbers
    included.
  - shop discounts stop at 50%.
  - `spell_damage_reduction` and `ranged_damage_reduction` are 25%.

### Phase 3 (2026-12-10)

Plan: `docs/superpowers/plans/2026-12-10-content-editor-phase3.md`.

- `python3 tools/editor/serve.py`, then http://127.0.0.1:8765. Standard
  library only; the page is plain JS with no build step. Read-only.
- `tools/editor/atlas.py` is the model: 25 tabs (spec 5.8's, plus
  backgrounds, encounters, wounds, worlds and relationship bands), links
  both ways, search over the data (`op:damage type=fire`, `kind:perk
  flanked`, `ref:Burning`, `state:stale`), gaps, coverage grids, and what
  changed per entry against `git show HEAD:`. Rules text, states and
  problems come from `tools/rules_text`, as in `validate_data.py`.
- References are read off the data by key (`atlas.REF_KEYS`); a test fails
  on a key whose strings are ids and that the atlas does not classify.
- `WoundSystem.WOUND_TYPES`, `GameState.WORLDS` and
  `RelationshipSystem.BANDS` are data now (`wounds.json`, `worlds.json`,
  `relationships.json`), read through `VocabData.data_file`.

### Phase 4 (2026-12-10)

Plan: `docs/superpowers/plans/2026-12-10-content-editor-phase4.md`.

- The editor edits numbers, description and flavor (`tools/editor/edit.py`).
  Every save syncs `CONTENT.md` in, refuses an entry changed since the page
  read it, writes through `jsonio`, keeps generated descriptions generated
  (across entries: an aura's number moves the status that carries it),
  records hand-written ones, runs `validate_data.py` and restores every
  file if it fails, then syncs `CONTENT.md` out.
- The review queue (`#review/<kind>`): keep, take the draft, move to flavor
  and take the draft; "still true" for a stale entry. Nothing in bulk.
- Tokens reach the data with the first draft taken, so the game shows them
  as their words now (`TooltipText.rules_text`, the one function phase 7
  changes). `CONTENT.md` shows them raw.
- An edit in `CONTENT.md` now marks a description hand-written (5.2); phase
  2 had left this out.
