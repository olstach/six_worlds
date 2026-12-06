# Perk Normalization P2 — Techniques — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The 101 active perks (and the three item actions sharing their
dispatch) become *techniques*: `cost`, `target`, `area`, `save`, `effects`,
`uses`, `action`, `requires_weapon` in data, resolved through the spell
pipeline; `_dispatch_skill_effect`, its ~45 `_resolve_*` handlers and
`use_active_skill` are deleted; the arena and the AI read techniques.

**Architecture:** A technique is a spell-shaped dictionary built from the
perk's `technique` block (`CombatManager.technique_spell(perk_id)`), cast by
`CombatManager.use_technique(user, technique_id, target_pos)`: it checks
uses, cost, weapon and target, then calls the existing `_resolve_cast(caster,
spell, targets, target_pos, spellpower_bonus=0, mana_cost, spend_action)`
with container kind `technique`. Targets come from the same helper spells use
(`get_spell_targets` generalised to a spell dict). Handler behaviour no
existing op expresses gets a small universal op or field, never a perk-named
branch.

**Tech Stack:** Godot 4.7 GDScript; Python 3 tools.

**Spec:** `docs/superpowers/specs/2026-12-01-perk-normalization-design.md`
(§5.2 the technique, §6 P2, §7, §7b; P1 as built §9).

## Global Constraints

- `tools/verify_all.sh` green after every task; `content_sync.py --write`
  after JSON changes; both validators (`EffectVocab`, `tools/effect_check.py`)
  and both renderers (`TooltipText`, `_effects_words.py`) agree.
- Migrator `tools/migrate_perks_p2.py`, re-runnable, data backed up first.
- Never stage `project.godot`; commit trailer
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Enemies, summons and the party run the same technique path (the AI and the
  player both call `use_technique`).
- Vocabulary is universal; numbers carried as the code had them; every
  deviation a ledgered ruling.

## Review Focus

1. A technique used by an enemy (AI) behaves exactly as for the party:
   targets, costs, cooldowns, saves.
2. Uses survive the fight's flow: a cooldown ticks at its owner's turn, a
   once-per-combat technique cannot be used twice, a free action costs no
   action, `ends_turn` ends it.
3. A technique that misses its target, has no legal target, or cannot be paid
   for spends nothing (no stamina, no cooldown, no action).
4. Spell perks and spell triggers (`casts`, `spell_lands`) do not fire on a
   technique unless its schools say so; spellpower never scales a technique
   unless an effect asks for it.
5. Item actions (charm, Chöd offering, phurba) still work from the arena.

---

### Task 1: The technique baseline

**Files:** Create `tools/technique_measure.gd`, `tools/verify_techniques.gd`
+ `.tscn`, `tools/fixtures/technique_baseline.json`.

- Every perk with `combat_data`, used once by a reference unit owning it (its
  skill at the perk's level, a weapon of the skill's type, full pools) on the
  standard field: aimed at the nearest legal target for its targeting (self,
  an enemy, an ally, a downed ally, a tile beside an enemy for areas and
  terrain). Recorded: success, every unit's HP/mana/stamina change and
  status list, positions moved, terrain laid, actions left, the user's
  cooldown on the perk. Dice held, RNG seeded.
- `--write-baseline` writes it BEFORE any other change; compare mode after.
- [ ] Write, write the baseline, compare green, commit
  `Perks P2 Task 1: the technique baseline`.

### Task 2: The technique container and its cast

**Files:** `effect_vocab.gd` / `effect_check.py` (`validate_technique`:
`cost {stamina, mana, hp}`, `target`, `area`, `save`, `effects`, `uses
{cooldown | once_per_combat | once_per_turn}`, `action free|standard|
ends_turn`, `requires_weapon`; the perk field `technique`), `combat_manager.gd`
(`technique_spell`, `use_technique`, `technique_targets`), `tooltip_text.gd`,
`tools/content/sections/perks.py` (a technique worded as a spell is),
`verify_techniques.gd` `_check_technique_cast`.

- [ ] Failing test: a probe perk with a technique (cost stamina 3, single
  enemy within 1, damage effect, cooldown 2) used by a party unit and by an
  enemy: both pay, both hit, both cool down; a second use refused; no
  stamina, nothing spent; spellpower does not change the damage.
- [ ] Implement; PASS; commit `Perks P2 Task 2: a technique is a spell-shaped
  container`.

### Tasks 3-6: The handlers, group by group

Each: write the group's techniques in `migrate_perks_p2.py`, add the
universal vocabulary they need, switch the perks from `combat_data` to
`technique`, keep `verify_techniques` compare green (a difference fixed or
recorded in `tools/fixtures/technique_changes_p2.json` with a ruling), delete
the group's `_resolve_*` handlers, commit `Perks P2 Task N: <group> are
techniques`.

| Task | Handlers |
|---|---|
| 3 Buffs and debuffs | buff_self, stance, buff_ally, buff_allies, debuff_target, debuff_enemies, buff_allies_debuff_enemies, heal_self, heal_ally, cleanse_and_buff, restore_stamina, restore_armor, grant_extra_action, bonus_movement, share_buffs, double_buffs, dispel_and_invert, ignore_resistances, aggro_aura, guard_ally, mark_target, force_miss, overcast |
| 4 Attacks | attack_with_bonus, dash_attack, aoe_attack, aoe_damage_and_status, grapple, imbued_attack |
| 5 Ground and movement | teleport, mass_teleport, retreat, create_terrain, collapse_terrain, destroy_obstacle, open_gate, place_trap, create_images, enter_stealth |
| 6 The odd ones and items | examine, choose_one, recruit_or_pacify, steal_item, revive; the item actions consume_charm, chod_offering, throw_phurba (an item's `technique`) |

### Task 7: The arena and the AI read techniques

**Files:** `combat_arena.gd` (`_get_active_skills` lists techniques from
data, targeting from `technique_targets`, use through `use_technique`; the AI
scores techniques as it scored actives), delete `_dispatch_skill_effect`,
`use_active_skill`, `get_active_skill_targets`, `is_active_skill_effect_
implemented`, CombatStats.TARGETING if unread; verifiers updated.

- [ ] Failing check: no perk or item carries `combat_data`; the arena's list
  for a unit owning three techniques shows three; the AI uses one.
- [ ] Implement; PASS; commit `Perks P2 Task 7: the arena and the AI use
  techniques`.

### Task 8: Docs

- [ ] README, CLAUDE.md, TODO, spec "As built P2"; `verify_all.sh`; commit
  `Perks P2 Task 8: documentation`.
