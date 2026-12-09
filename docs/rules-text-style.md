# Rules text — style guide

How a `description` is written: the sentence a player reads to know exactly
what something does. Spec: `docs/superpowers/specs/2026-12-09-content-editor-design.md`
(5.2-5.4). What is taken from Magic: The Gathering is one thing: a clean split
between a no-nonsense description of the mechanics and the flavor. The
mechanics may be complex, but the description is complete, exact, and always
worded the same way, so a player who has read one entry can read them all.

`flavor` is the other field and none of this applies to it.

Settled with Olaf on 2026-12-09 (section 12).

## 1. What a description must do

- **Complete.** Everything the game does is in the text: every number, every
  limit, every default. If a rule is not in the description or the glossary,
  the player cannot know it, and the spec says such a rule must not exist.
- **Exact.** The words map to one behaviour. "Slightly", "powerful",
  "sometimes" are not rules text.
- **The same words for the same thing**, everywhere. The glossary fixes each
  term's meaning; a term is never used loosely.
- **Short.** Complete first, short second. A long entry is fine; a padded one
  is not.

## 2. The shape of a sentence

One effect per sentence, in this order:

    [When/While/If ...,] [who] [does what] [how much] [for how long] [limits].

> At the start of your turn, each enemy within 2 tiles takes 5 fire damage.
>
> Each enemy in the area must make a Finesse save (hard). On a fail, it is
> **Blinded** for 3 turns.

Several effects: one sentence each, in the order the game resolves them.

## 3. Who

- **You**: the owner of the perk, trait or item; the caster of a spell or
  technique.
- **The target**: the one unit a single-target effect is aimed at.
- **Each enemy / each ally / each unit in the area**: an area effect. "Each",
  never "all" (each unit is affected separately; each makes its own save).
- **It**: the unit carrying a status, inside that status's own text.
- **Its source**: whoever applied the status.

A status's text is read on whoever carries it, often an enemy, so a status
speaks of "it" and "its source"; a perk, item, trait, spell or technique
speaks of "you".

## 4. Time

Fixed words, nothing else:

| Words | Meaning |
|---|---|
| at the start of your turn / its turn | once, as that unit's turn begins |
| at the end of your turn / its turn | once, as that unit's turn ends |
| for N turns | a status: N of its carrier's turns |
| for N rounds | a zone or a summon's lifetime: N rounds |
| until the end of the fight | the rest of this fight |
| once per turn / once per fight | the limit on a trigger |
| this turn / this round | until that turn / round ends |

**Turns and rounds.** A round is every unit acting once; a turn is one unit's
go. A status counts down at the start of its carrier's turn
(`CombatManager._process_status_effects`), so its duration is in **turns**.
Things that belong to the ground or the fight, not to a unit (zones, a
summon's lifetime), count down once per round (`_tick_zones`,
`_tick_decoys`), so theirs is in **rounds**. Usually the same number of
beats, but not always: a unit given a bonus turn burns a turn of each of its
statuses, and a zone does not care. The glossary defines both words.

## 5. When, while, if

- **When** something happens: a one-off trigger.
  "When an enemy enters your reach, you make a free attack against it."
- **Whenever**: never. "When" already means every time; the limit says
  otherwise ("once per turn").
- **While** a state holds: a continuous effect.
  "While you wield a sword, you have +2 armor."
- **If**: a condition checked at the moment of the effect.
  "If the target is **Burning**, it takes 5 more fire damage."

## 6. Numbers

- Always digits: "3 turns", "5 fire damage", never "three".
- A number that grows is a token (spec 5.4), worded as what it equals:
  - "damage equal to twice your spellpower"
  - "20 fire damage plus your spellpower"
  - "1 more creature per 40 spellpower"
- Percentages: "25% of its maximum HP", "+10% dodge".
- A range: "2–12" with an en dash.
- **Every limit is stated.** A zone's lifetime is kept within 2–12 rounds,
  so it says so: "for rounds equal to your spellpower (2–12)". A trigger's
  default limit (3 per turn) is stated whenever the trigger has one.
- No placeholder phrases. "(or the spell's value)" and "(the spell's
  duration)" are not rules text; the generator states the number, or the token
  that gives it.
- No sentinel numbers. "999 turns" is "until the end of the fight" (or
  whatever the game really does).

## 7. Saves

One template:

> The target must make a Constitution save (medium). On a fail, it is
> **Poisoned** for 3 turns. On a pass, it takes half damage.

- The save's attribute is capitalised; the difficulty word follows in
  brackets, from the one ladder: trivial, easy, medium, hard, very hard,
  impossible.
- "On a fail" / "On a pass" / "On a critical fail (missed by 10 or more)". A
  critical fail always states its margin, or the glossary entry does and the
  term is a keyword.

## 8. Keywords: statuses and terms

- A status is a keyword: bold, capitalised as its name ("**Blinded**"), with
  its own text on hover. Its rules are never repeated inline.
- A stack count: "**Burning** (3)" means 3 stacks.
- Glossary terms (spellpower, reach, flanked, upkeep ...) are tokens with
  hover text, written in lower case in the sentence.

## 9. Stacking

Effects stack by default: a second application adds a stack and the numbers
multiply by the count. That rule lives in the glossary entry for **stacks**
and is not repeated. A status that does not stack says so: "Does not stack;
a new application renews its duration."

## 10. Words and spelling

- American spelling everywhere, player text included ("armor", "color",
  "defense"), matching the data keys.
- Damage types in lower case: "fire damage", "physical damage".
- Attributes capitalised: Strength, Finesse, Focus.
- Resources lower case: HP, mana, stamina.

## 11. Before and after

| Today | Rules text |
|---|---|
| 1 physical damage (or the spell's value) at the start of each turn | At the start of its turn, it takes `{1|value}` physical damage. (The token shows the number the applying spell set, 1 if none.) |
| at the start of its turn (around it, within 3 tiles): heals 5% of the caster's Spellpower HP | At the start of its turn, each ally within 3 tiles regains HP equal to 5% of its source's spellpower. |
| Mantra Medicine Buddha Deity (999 turns) | ... it gains **Mantra Medicine Buddha Deity** until the end of the fight. |
| Blinded (the spell's duration) | **Blinded** for the `{spell duration|term:spell_duration}` (glossary: 2 turns, plus the turns your Enchantment adds, plus 1 per 15 spellpower). |

## 12. Settled (Olaf, 2026-12-09)

1. A status speaks of "it" and "its source"; perks, items, traits, spells
   and techniques of "you" (section 3).
2. Durations are in turns. Zones and summon lifetimes count rounds, because
   that is what the game does; the glossary defines both (section 4).
3. American spelling throughout. A British spelling met in the code or the
   docs is fixed then; no sweep.
4. Nothing from MTG beyond the clean split of mechanics and flavor.
