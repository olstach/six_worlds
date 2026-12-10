# Content editor phase 4 — editing and the review queue — Implementation Plan

**Goal:** The atlas becomes an editor for numbers, descriptions and flavor,
and the review queue works down the descriptions written before the
generator, one at a time.

**Architecture:**

- `tools/editor/edit.py` (`Editor.save`): the only module that writes. It
  syncs `CONTENT.md` in first, refuses a save made against an entry that has
  changed since the page read it (a `version` hash), writes through
  `jsonio`, keeps generated descriptions generated, records hand-written
  ones, runs `validate_data.py` and puts every file back if it reports
  anything but this entry's own stale description, then syncs `CONTENT.md`
  out.
- `serve.py`: `POST /api/save`, `/api/review`, `/api/sync`; `GET
  /api/review`, `/api/status`. A POST needs the header `X-Six-Worlds: 1`.
- The page: description and flavor as text areas with a live token preview,
  numbers as inputs in the data tree, a stale or untriaged entry's actions
  on its page, the review view, a banner when `CONTENT.md` changes.
- The game: `TooltipText.rules_text(text)` shows each token as its words,
  at every place a status, spell, perk, technique, trait or item
  description is shown. Phase 7 changes only that function.

**Spec:** `docs/superpowers/specs/2026-12-09-content-editor-design.md` 5.2,
5.8, 6 phase 4.

## Decisions taken in this plan

- **Taking a draft writes tokens into the data**, so the game strips them
  now (`rules_text`) rather than in phase 7. `CONTENT.md` shows them raw:
  editing around `{5|periodic.effects.0.amount}` in Obsidian keeps the live
  value; deleting the braces makes it plain text.
- **Review actions**: keep (hand-written), take the draft, move it to
  flavor and take the draft (appended after any flavor already there), and
  on a stale entry "still true". A perk that is only a description says
  which system it waits on; keep is the answer there (spec 5.2).
- **A number on a hand-written description saves and goes stale**, with a
  warning on the page: the alternative (refusing) would make a balance
  change wait on rewording. `verify_all` keeps failing until it is settled.
- **Numbers only.** An entry's other fields are the effect builder's
  (phase 5); the server refuses a number edit at a path that does not hold
  a number.
- **A validator that stops before its report fails the save**, never passes
  it.

## Tasks

- [x] `content_sync` marks a description edited in `CONTENT.md`
  hand-written (phase 2 claimed this; it was not done). Test in
  `test_content_sync.py`; the record path follows the sync's root.
- [x] `TooltipText.rules_text` and its 13 call sites; a check in
  `verify_tooltips`.
- [x] `edit.py`, the endpoints, the page.
- [x] Tests (`test_editor.py` `Editing`, run on a copy of the repository):
  take then a number stays generated; a stale page is refused; a rejected
  save leaves every file as it was; only numbers edit as numbers; keep →
  number → stale → still true; move to flavor; events read-only; a
  glossary term saves.
