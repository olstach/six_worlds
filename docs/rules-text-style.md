# Rules text — style guide (DRAFT for Olaf's review)

How a `description` is written: the sentence a player reads to know exactly
what something does. Spec: `docs/superpowers/specs/2026-12-09-content-editor-design.md`
(5.2-5.4). The model is Magic: The Gathering's templating. The mechanics may be
complex, but the text is complete, exact, and always worded the same way, so a
player who has read one card can read them all.

`flavor` is the other field and none of this applies to it.

Open questions are marked **[?]** and collected at the end.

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
> **Blinded** for 3 rounds.

Several effects: one sentence each, in the order the game resolves them.

## 3. Who

- **You**: the owner of the perk, trait or item; the caster of a spell or
  technique.
- **The target**: the one unit a single-target effect is aimed at.
- **Each enemy / each ally / each unit in the area**: an area effect. "Each",
  never "all" (each unit is affected separately; each makes its own save).
- **It**: the unit carrying a status, inside that status's own text.
- **Its source**: whoever applied the status.

**[?]** A status's text is read on whoever carries it, often an enemy. "You"
is wrong there. Proposal: a status speaks of "it" and "its source"; a perk,
item or spell speaks of "you".

## 4. Time

Fixed words, nothing else:

| Words | Meaning |
|---|---|
| at the start of your turn / its turn | once, as that unit's turn begins |
| at the end of your turn / its turn | once, as that unit's turn ends |
| for N rounds | **[?]** see below |
| until the end of the fight | the rest of this fight |
| once per turn / once per fight | the limit on a trigger |
| this turn / this round | until that turn / round ends |

**[?] Turns or rounds.** A round is every unit acting once; a turn is one
unit's. Today the tooltips say "turns" for status durations. The guide should
pick the word that matches how durations count down (by the carrier's turns,
or by rounds), and the glossary defines both. To check in code before the
generator is written.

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

- Always digits: "3 rounds", "5 fire damage", never "three".
- A number that grows is a token (spec 5.4), worded as what it equals:
  - "damage equal to twice your spellpower"
  - "20 fire damage plus your spellpower"
  - "1 more creature per 40 spellpower"
- Percentages: "25% of its maximum HP", "+10% dodge".
- A range: "2–12" with an en dash.
- **Every limit is stated.** A duration kept within 2–12 rounds says so: "for
  rounds equal to your spellpower (2–12)". A trigger's default limit (3 per
  turn) is stated whenever the trigger has one.
- No placeholder phrases. "(or the spell's value)" and "(the spell's
  duration)" are not rules text; the generator states the number, or the token
  that gives it.
- No sentinel numbers. "999 turns" is "until the end of the fight" (or
  whatever the game really does).

## 7. Saves

One template:

> The target must make a Constitution save (medium). On a fail, it is
> **Poisoned** for 3 rounds. On a pass, it takes half damage.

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

- British spelling in player text ("armour", "colour", "defence"). **[?]** The
  data and code say `armor`; the player-facing word can differ from the key.
- Damage types in lower case: "fire damage", "physical damage".
- Attributes capitalised: Strength, Finesse, Focus.
- Resources lower case: HP, mana, stamina.

## 11. Before and after

| Today | Rules text |
|---|---|
| 1 physical damage (or the spell's value) at the start of each turn | At the start of its turn, it takes `{1|value}` physical damage. (The token shows the number the applying spell set, 1 if none.) |
| at the start of its turn (around it, within 3 tiles): heals 5% of the caster's Spellpower HP | At the start of its turn, each ally within 3 tiles regains HP equal to 5% of its source's spellpower. |
| Mantra Medicine Buddha Deity (999 turns) | ... it gains **Mantra Medicine Buddha Deity** until the end of the fight. |
| Blinded (the spell's duration) | **Blinded** for rounds equal to your spellpower (2–12). |

## 12. Open questions for Olaf

1. Statuses speak of "it" and "its source"; perks, items and spells of "you"?
2. Turns or rounds for durations (once the code is checked).
3. British spelling in player text while keys stay `armor`?
4. Anything from MTG's templating you want kept or avoided?
