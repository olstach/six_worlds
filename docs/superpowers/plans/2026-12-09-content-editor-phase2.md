# Content editor phase 2 — the rules-text generator — Implementation Plan

**Goal:** One Python generator that writes the rules text (the player-facing
`description`) of every entry from its data, by `docs/rules-text-style.md`,
with tokens for the moving parts, and the checks that keep descriptions honest.

**Architecture:**

- `tools/rules_text/` (package): `tokens.py` (the `{words|path}` syntax,
  validation against the entry, plain rendering), `words.py` (wordings and
  glossary from `vocab.json`), `effects.py` (one effect → one sentence),
  `containers.py` (status, aura, zone, spell, technique, perk, trait,
  upgrade, item, terrain, camp activity → a description), `states.py`
  (fingerprints and the description states of spec 5.2).
- `tools/rules_text.py`: the command line. `--report [kind]` prints drafts
  beside current descriptions; `--entry kind:id` one entry.
- Wordings move into `vocab.json` (`Words` and `Glossary` groups): every op,
  flag, trigger, stat, condition, selector, duration kind and target type
  gets a label and a one-line explanation. `TooltipText` and the
  `CONTENT.md` port read the same entries (their `FLAG_LABELS`,
  `TRIGGER_WORDS` ... dictionaries go), so wording lives in one place even
  before phase 7 retires them.

**Spec:** `docs/superpowers/specs/2026-12-09-content-editor-design.md` 5.2-5.6,
5.9, 6 phase 2.

## Decisions taken in this plan

- **The generator is new code, not the port.** `_effects_words.py` writes
  `CONTENT.md`'s short context lines and is pinned word for word to
  `TooltipText` by the wording fixtures. The generator writes full sentences
  to the style guide. Both ports retire in phase 7.
- **Phase 2 writes no `description` into the data.** Until phase 7 the game
  shows `description` above `TooltipText`'s own lines, so a generated
  description would say everything twice. Drafts are read through
  `--report` (and in phase 3 the atlas); phase 4's review queue writes them.
- **No drafts fixture.** A file that must be regenerated after every data
  change is friction for every change. The checks that matter are: every
  vocabulary name has wording, every entry generates with no unworded part,
  every token resolves, and no hand-written description is stale.

## Global constraints

- `tools/verify_all.sh` green at every commit.
- Wording moved into `vocab.json` keeps `TooltipText` output identical in the
  task that moves it; wording improvements come after, with the wording
  fixtures regenerated (`verify_tooltips -- --write-wording`).
- American spelling (fix `armour` and kin where met).
- The generator invents no rule: every sentence is read from the data or from
  a rule named in `vocab.json`. A default or a clamp the code applies is
  stated, never hidden.
- Commit trailer as the session gives it.

## Review focus

1. **Hidden rules.** Each container's code path has defaults (trigger limit,
   duration clamp, stacking). The generator must state each one, and Task 2's
   tests list the defaults it checks.
2. **Who.** A status speaks of "it" and "its source"; everything else of
   "you". A trigger's `to: source` names the right unit per trigger.
3. **Tokens resolve.** Every `{words|path}` path points at a field of the
   entry that exists; `status:` and `term:` name things that exist.

---

### Task 1: the frame — words, glossary, tokens, coverage

**Files:** `resources/data/vocab.json` (groups `Words`, `Glossary`),
`tools/rules_text/{__init__,tokens,words}.py`, `tools/rules_text.py`,
`tools/test_rules_text.py`, `scripts/ui/tooltip_text.gd`,
`tools/content/sections/_effects_words.py`, `tools/test_vocab.py`

- [ ] Move `FLAG_LABELS`, `TRIGGER_WORDS`, `SOURCE_WORDS`, `PERIODIC_WORDS`,
  `STAT_WORDS`, `WORLD_WORDS`, `COND_WORDS`, `SPELL_TARGET_WORDS`,
  `SELECT_TAG_WORDS` (both languages' copies) into `vocab.json` `Words`,
  unchanged. `TooltipText` reads them through `VocabData`; the port through
  `vocab.py`. The `tooltip_text.gd` entry leaves `GD_READERS_ALLOWED`.
  Wording fixtures unchanged (proof nothing moved).
- [ ] `Glossary`: spellpower, save, difficulty, stacks, turn, round, reach,
  flanked, upkeep, recent, critical fail, permanent, source.
- [ ] `tokens.py`: parse `{words|path}`, `{Name|status:Name}`,
  `{words|term:name}`; `validate(text, entry)`; `plain(text)` (words only).
- [ ] Coverage test: every name in `OPS`, `FLAGS`, `STATUS_TRIGGERS`,
  `STATS`, `CONDITIONS`, `SELECTORS`, `DURATION_KINDS`, `TARGET_TYPES` has a
  wording, and no wording names something not in the vocabulary.

### Task 2: effects

**Files:** `tools/rules_text/effects.py`, tests

- [ ] One function per op family (damage/heal, modify, status, move, summon,
  zone, kill/resurrect, attack/negate/reflect, pick_one, terrain/corpse,
  grant and the world ops), one for amounts (numbers, borrows, scaling →
  tokens), one for conditions, selectors, saves, durations.
- [ ] Each op tested on an example taken from the data, the expected
  sentence written by hand to the guide.
- [ ] An unworded part renders as `⟨unworded: ...⟩`, never silently.

### Task 3: statuses, auras, zones

- [ ] Status: polarity is not text; duration, stacking (only when it opts
  out), `while_active`, `periodic`, `triggers` (with limits), `flags`,
  `save`, `spread`, `cured_by`, `cleared_by`, `upkeep`, `aura`.
- [ ] Aura and zone texts; a status naming an aura says what the aura does.
- [ ] `--report statuses` reviewed by hand on a sample of 30.

### Task 4: spells and techniques

- [ ] Cost, target, area, save, effects, delivery and propagation; a
  technique's uses, action and requirements.

### Task 5: perks, traits, upgrades, items, terrain, camp

- [ ] Passive perk containers (`effects`, `while_active`, `triggers`,
  `flags`, `aura`, `unlocks`); traits; upgrades; worn and used items;
  generated-item fragments (affixes, table rows); terrain hazards; camp
  activities.

### Task 6: description states and the checks

**Files:** `tools/rules_text/states.py`, `tools/validate_data.py`,
`tools/content_base.json` (a `descriptions` record)

- [ ] `fingerprint(kind, entry)`: a hash of the entry without its writing
  fields. The record holds, per hand-written description, the fingerprint it
  was written against.
- [ ] `state(kind, id, entry)`: generated / hand-written / stale / untriaged.
- [ ] `validate_data.py`: a stale description fails (Olaf's ruling); an
  unworded part anywhere fails; a token that does not resolve fails.
- [ ] `content_sync` keeps the record across a round trip (an edit in
  `CONTENT.md` counts as hand-written).

### Task 7: documentation

- [ ] README, TODO, CLAUDE.md; the spec's "as built".
