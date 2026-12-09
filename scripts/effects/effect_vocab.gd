class_name EffectVocab
extends RefCounted
## The approved vocabulary of the shared effect language, and the validator
## that checks authored effects against it.
##
## An "effect" is one JSON object: {"op": "damage", "amount": 20, "type": "fire"}.
## Spells, statuses, items and perks will all write effects in this one shape
## (see docs/superpowers/specs/2026-11-25-effect-normalization-design.md).
##
## RULES FOR THIS FILE
##   * A list contains ONLY what is built. A name is added in the same change
##     that makes the game read it. Listing something unbuilt would let data
##     validate and then silently do nothing, which is the bug this whole
##     refactor exists to end.
##   * Unknown names are errors, never silently defaulted. validate() returns
##     human-readable strings; an empty array means the effect is valid.
##   * tools/effect_check.py (the Python mirror, imported by
##     tools/validate_data.py and tested by tools/test_effect_vocab.py) reads
##     the literal `const NAME: Array[String] = [...]` lists and the two
##     Dictionary consts below with a regex, so every list it needs stays a
##     plain literal of quoted strings. Change a rule here, change it there.

# ── The approved lists ───────────────────────────────────────────────────────

## What an effect can do. aura, cast, grant and the map ops arrive with the
## stages that build them. `attack` (a free weapon attack), `negate` and
## `reflect` came with stage 2b Task 6, for statuses that answer what is done
## to their carrier.
## `pick_one` (stage 3a Task 4) is a group: it resolves ONE of the effects in
## its `of` list, picked by CombatManager.pick_index (a spell's old
## `random_one_of`: Rain of Mud blinds, slows or disarms).
## Stage 3b, from the spells' retired `special` keys:
##   terrain  changes the ground of the cast's area: `place` lays a terrain
##            effect (Smoke Cloud's smoke), `clear` lifts the named ones and
##            `clouds: true` also disperses every zone marked `cloud` (Clear Air),
##            `obstacle` leaves one on the aimed tile (Chasm's rift) and
##            `break_obstacles: N` shatters N obstacles anywhere on the field
##            (Mudra of Touching the Earth). One of the four per effect.
##   corpse   `action: destroy` leaves its recipient no body to raise
##            (Balefire, Funeral Pyre, Death Rites)
const OPS: Array[String] = [
	"damage", "heal", "modify", "status", "move", "kill", "summon", "zone", "resurrect",
	"attack", "negate", "reflect", "pick_one", "terrain", "corpse", "raise", "grant",
	# Stage 5, the map (WorldOps): the party goes somewhere, sees something,
	# or a creature out on the map is put to sleep, pushed away, banished.
	"travel", "reveal", "affect_mob",
	# Perks P1, each universal: the recipient enters stealth (`stealth`),
	# regains `amount` actions up to its most (`action`), advances its
	# chanted mantras by `advance` (`chant`).
	"stealth", "action", "chant",
	# Perks P2: the caster's weapon blow at the recipient — a hit roll and its
	# weapon's damage, no procs, at `power_pct` (the old deals_damage); it
	# tells the effects after it whether it landed (`blow_landed`). And the
	# caster marks the recipient (Call the Shot's mark).
	"strike", "mark",
	# Perks P2 Task 4: the caster's next ranged attack carries a single-target
	# spell it knows (`spell`, or the best it can pay for), paid now.
	"imbue",
	# Perks P1: nobody marks the recipient any more (Call the Shot's marks).
	"unmark",
	# Perks P2 Task 6, each universal: the caster studies the recipient (the
	# arena shows what it learns, `examine`); one option of `of`, as its user
	# chooses (`choose`); the recipient puts on a charm it carries, with
	# `adds` held for that charm's school too (`attune`); the recipient
	# changes to the caster's side (`recruit`); the caster takes one item the
	# recipient carries (`steal_item`).
	"examine", "choose", "attune", "recruit", "steal_item",
	# Normalization loose ends (camp activities as data), each universal and
	# resolved off the battlefield (WorldOps):
	#   first_of      the first of `of` ({if?, effects}) whose `if` holds
	#                 (judged on the effect's target); the rest are skipped
	#   calm          eases each recipient's emotional pressure `amount`
	#                 toward its baseline
	#   purify_karma  a purification at `tier` (0-3), the caster's `skill`
	#                 its strength (KarmaSystem.perform_purification)
	#   purge_trait   tries to shed one trait: for each of `by` ({skill,
	#                 min?}) in turn, the party's best at that skill tries the
	#                 traits that skill purges (and no earlier one does);
	#                 `ease` lowers the difficulty; one at most
	#   count         adds `by` to a counter on the recipient's sheet (`name`;
	#                 the condition count_at_least reads it)
	#   repair        every item the recipient wears back to full durability
	#   teach_spell   the caster teaches the most advanced spell it knows to
	#                 a member who can work its school and lacks it
	#   improve_item  the first of `slots` the caster wears becomes its own
	#                 copy with its biggest stat `pct`% better (at least 1)
	#   cure          wounds healed across the party: `kind` wounds (field
	#                 surgery, the caster's `skill`; `all`: every one) or
	#                 spirit (a spiritual cure by the caster's `skill`)
	#   camp_event    a camp event follows (with the effect's `chance`)
	#   forage        what the ground under the party yields (terrain.json),
	#                 more with the caster's `skill` (one per `per` levels)
	"first_of", "calm", "purify_karma", "purge_trait", "count", "repair", "teach_spell",
	"improve_item", "cure", "camp_event", "forage",
]
## The camp ops above done once per effect, not once per recipient.
const ONCE_WORLD_OPS: Array[String] = ["first_of", "purify_karma", "purge_trait", "teach_spell",
	"improve_item", "cure", "camp_event", "forage"]
## What a `cure` op heals.
const CURE_KINDS: Array[String] = ["wounds", "spirit"]

## `travel` how: a tile on this map (aimed, within `range`), the nearest
## refuge, another plane for `steps` (excursion) or for good (gate, toward
## `world` when the caster chose one), the last place the party healed.
const TRAVEL_HOW: Array[String] = ["tile", "refuge", "excursion", "gate", "sanctuary"]
## `reveal` what (MapManager.reveal): the ground, creatures, places worth
## walking to, the nearest shelter, or all of it; `radius` (-1: the map),
## `nearest` (how many of the nearest).
const REVEAL_WHAT: Array[String] = ["terrain", "mobs", "places", "shelter", "all"]
## The ground a `reveal` maps: a square of `radius` (the default) or a diamond
## (steps along the grid: a watch walking the camp's edge).
const REVEAL_SHAPES: Array[String] = ["square", "diamond"]
## `affect_mob` what (MapManager.MOB_EFFECTS) on the creature at the aimed tile.
const AFFECT_MOB_WHAT: Array[String] = ["sleep", "befriend", "displace", "banish"]
## A spell's map aim (`target.map.aim`): a tile, a creature, a world.
const MAP_AIMS: Array[String] = ["tile", "mob", "world"]

## `grant` (stage 5): something given to (or, with `spend`, taken from) the
## party or a member that is not a number on a sheet — what an event, a
## quest or a shrine hands out (Grants does each). `what` -> its own fields:
const GRANT_FIELDS: Dictionary = {
	"xp": ["amount", "own"],              # to the party, shared as any XP (own: to the recipient)
	"gold": ["amount", "spend"],          # a number or a GRANT_TOKENS word
	"item": ["id", "one_of", "count"],    # an item id or a random token; or `count` picks of `one_of`
	"spell": ["school", "id"],            # that spell, or a random one of the school
	# pct: of the stores; up_to: tops the stores up to that (x the party's
	# size with per_member) and no further.
	"supply": ["kind", "amount", "spend", "pct", "up_to", "per_member"],
	"flag": ["name", "value", "add"],     # a world flag (add: a number added to it)
	"karma": ["realm", "amount"],
	"trait": ["id", "remove"],            # on each recipient
	"wound": ["id", "body_location"],     # on each recipient
	"sever": ["part"],                    # a body part, on each recipient
	"skill": ["id", "amount", "cap"],     # the bought level, to `cap` at most
	"attribute": ["id", "amount"],        # the bought value ("random": any one)
	"resurrect": ["hp_pct"],              # the party's most recent loss
	"quest": ["quest"],                   # a quest definition, registered
	# A charm of the recipient's best school of `schools` (at least `min`, and
	# its `skill` too): middling when the two make `middling_at`, else common.
	"charm": ["schools", "skill", "min", "middling_at"],
}
## The grants given once, however many recipients `to` names (they are the
## party's, not a member's).
const GRANT_ONCE: Array[String] = ["xp", "gold", "item", "spell", "supply", "flag", "karma",
	"resurrect", "quest", "charm"]
## The fields each `what` cannot do without.
const GRANT_REQUIRED: Dictionary = {
	"xp": ["amount"], "gold": ["amount"], "supply": ["kind"],
	"charm": ["schools", "skill"],
	"flag": ["name"], "karma": ["realm", "amount"], "trait": ["id"], "wound": ["id"],
	"skill": ["id"], "attribute": ["id", "amount"], "quest": ["quest"],
}
## The words an amount of gold or supply may be (Grants resolves them).
const GRANT_TOKENS: Array[String] = ["small", "small_moderate", "moderate", "large", "some"]
const SUPPLY_KINDS: Array[String] = ["food", "herbs", "reagents", "scrap"]

## The terrain effects a `terrain` op may name: CombatGrid.TerrainEffect, in
## lower case. A literal, so the Python mirror can read it.
const TERRAIN_NAMES: Array[String] = [
	"fire", "ice", "poison", "acid", "blessed", "cursed", "wet", "stormy", "void", "smoke",
]

## What a `corpse` op does to the body.
const CORPSE_ACTIONS: Array[String] = ["destroy"]

## The obstacles a `terrain` op may leave: CombatGrid.ObstacleType, lower case.
const OBSTACLE_NAMES: Array[String] = ["tree", "rock", "pillar", "barricade", "fallen_tree"]

## Ops that only make sense BEFORE an attack or spell lands, because they
## change what it does: `negate` (it misses outright) and `reflect` (it turns
## back on whoever sent it). They are refused anywhere except in a status
## trigger whose `on` is one of INTERCEPT_TRIGGERS, where the hook that fired
## the trigger reads them and acts on the attack itself.
const INTERCEPT_OPS: Array[String] = ["negate", "reflect"]

## Whom an `attack` op swings at. `source` is whoever set the trigger off.
## `target` is the recipient of the effect (Burrow strikes whom it surfaced by).
const ATTACK_TARGETS: Array[String] = ["source", "target"]

## Whose side a `summon` fights on: the caster's (default) or the target's.
## `target` is for a status whose expiry hatches something out of its carrier
## (Infected), which has always joined the carrier's side.
const SUMMON_OWNERS: Array[String] = ["caster", "target"]

## How a `modify` changes a value.
const MODES: Array[String] = [
	"fortify", "drain", "damage", "restore", "absorb", "set", "multiply", "raise_to",
]

## Which modes each namespace accepts. `resource` modes are all instant
## (restore / drain / absorb act once); the others last while their status does.
const MODES_BY_NAMESPACE: Dictionary = {
	"resource": ["restore", "drain", "absorb"],
	# `raise_to` (leftovers): lifts the value to at least `amount`, as a
	# fortify by the difference worked out when it lands (Multiplying's Deity
	# Yoga casts as if at level 5).
	"attribute": ["fortify", "drain", "damage", "restore", "raise_to"],
	"skill": ["fortify", "drain", "damage", "restore", "raise_to"],
	"stat": ["fortify", "drain", "set", "multiply"],
	"resist": ["fortify", "drain", "set"],
	# Group targets: one effect on many `skill.` / `attribute.` values.
	"skills": ["fortify", "drain", "damage", "restore", "raise_to"],
	"attributes": ["fortify", "drain", "damage", "restore", "raise_to"],
	# Affinity is held on the unit like a stat; pressure is instant.
	"affinity": ["fortify", "drain", "set", "multiply"],
	"pressure": ["fortify", "drain"],
	# A spell's propagation numbers, held by a status or item (stage 3c):
	# `propagation.<kind>.<field>`, filtered by the modify's `applies_to`.
	"propagation": ["fortify", "drain"],
	"world": ["fortify", "drain", "multiply"],
}

## The categories of skills.json a group path `skills.<category>` may name.
const SKILL_GROUP_CATEGORIES: Array[String] = ["magic", "combat", "general"]

## The first word of a value path ("attribute.strength"). `propagation`,
## `spell`, `party` and `world` are added in later stages.
const NAMESPACES: Array[String] = ["attribute", "skill", "resource", "stat", "resist",
	"skills", "attributes", "affinity", "pressure", "propagation", "world"]

## `summons.<path>` (normalization loose ends): a hold its holder keeps for
## every summon it owns (ValuePaths reads it on each one, live) — "+10 max HP
## for all my summons". Only a held value can be lent so, and only by a hold.
const SUMMONS_PREFIX: String = "summons."
const SUMMONS_NAMESPACES: Array[String] = ["stat", "resist", "attribute", "skill", "attributes", "skills"]
const SUMMONS_MODES: Array[String] = ["fortify", "drain", "set", "multiply"]

## The `world.` values (stage 5): numbers about life off the battlefield,
## held like stats (a trait's `effects`, a status's holds) and read through
## CharacterSystem.world_value.
##   food_use          a multiplier (base 1) on what a member eats
##   rest_recovery     a multiplier (base 1) on what a rest restores to them
##   travel_speed_pct  % faster travel; the party moves at its best member's
##   forage_yield      (perks P1) a multiplier (base 1) on what a member forages
##   rest_mantra_pct   (perks P1) % of a member's Yoga added to its mantra
##                     count on every rest (at least 1 when above 0)
##   (perks P3 Task 6, each the party's best member's, read through
##   CharacterSystem.party_world_value where that system decides:)
##   shop_price_pct         % off every shop price (under the 50% cap)
##   restock_rate_pct       % faster shop restocks
##   mercenary_cost_pct     % on a mercenary's recruit cost (the lowest counts)
##   investment_slots       investments that may stand at once, added
##   investment_return_pct  % of the stake added to what one returns
##   daily_gold_pct         % of the gold held paid in at each day's end
##   daily_gold_min         ... at least this much
##   wear_pct               % on how fast weapons wear (the lowest counts)
const WORLD_VALUES: Array[String] = ["food_use", "rest_recovery", "travel_speed_pct",
	"forage_yield", "rest_mantra_pct",
	"shop_price_pct", "restock_rate_pct", "mercenary_cost_pct", "investment_slots", "investment_return_pct", "daily_gold_pct", "daily_gold_min", "wear_pct"]
const WORLD_MULTIPLIERS: Array[String] = ["food_use", "rest_recovery", "forage_yield"]

## Namespaces a number is never READ from (a pct_of or a borrow): a group is
## many values, and pressure is only ever pushed.
const UNREADABLE_NAMESPACES: Array[String] = ["skills", "attributes", "pressure", "propagation"]

const ATTRIBUTES: Array[String] = [
	"strength", "constitution", "finesse", "focus", "awareness", "charm", "luck",
]

const RESOURCES: Array[String] = ["hp", "mana", "stamina", "temp_hp"]

## The stats a `stat.` path may name in stage 1: exactly the ones whose
## CombatUnit getter reads timed modifiers back (CombatStats.MODIFIABLE minus
## save_bonus, which SaveSystem reads instead). Keys from CombatStats.DERIVED
## join this list when a later stage reads them through ValuePaths. A literal
## on purpose, so the Python mirror can read it.
##
## Stage 2b Task 8 added four that auras and zones needed, each with its reader:
##   max_hp                 CombatManager._refresh_aura_max_hp (stored as a delta)
##   magic_damage_taken     apply_damage step 4: a multiplier on magic damage taken
##   physical_damage_taken  the same for everything else (base 1, use multiply)
##   mana_cost_pct          CombatManager.mana_cost_pct_of: % change to a spell's cost
## Stage 3b added:
##   range                  CombatUnit.get_attack_range: a ranged weapon's reach
## Stage 4 added:
##   spellpower_pct         CombatManager._calculate_spell_bonus: a % on a cast's
##                          spellpower bonus (a charm's; any status's)
##   lifesteal_pct          CombatManager._process_on_hit_perks: the % of a
##                          landed weapon blow's damage returned as HP
const STATS: Array[String] = [
	"initiative", "movement", "accuracy", "dodge",
	"damage", "armor", "crit_chance", "spellpower",
	"max_hp", "magic_damage_taken", "physical_damage_taken", "mana_cost_pct",
	"range", "spellpower_pct", "lifesteal_pct",
	# Leftovers (mantra descriptions), each universal:
	#   roll_bonus           added to every d20 save the unit rolls
	#   healing_taken        a multiplier (base 1) on every heal the unit gets
	#   damage_redirect_pct  this % of the damage the unit takes goes instead
	#                        to whoever gives it (an aura's emitter, a
	#                        status's applier)
	#   teleport_block       % chance a placed move (teleport, swap ...) of
	#                        the unit fails
	"roll_bonus", "healing_taken", "damage_redirect_pct", "teleport_block",
	# Stage 5 (map boons): what a member's share of XP and the Luck jackpot
	# are raised by, in % (they were derived numbers a map buff wrote into).
	"xp_gain_pct", "loot_chance_pct",
	# Perks P1, a weapon blow's own numbers (CombatManager._calculate_physical_damage),
	# held by the attacker:
	#   blow_power       a multiplier (base 1) on the blow before armour
	#   blow_armor       a multiplier (base 1) on the armour it meets (set 0: none)
	#   blow_damage      a multiplier (base 1) on what gets through
	#   crit_multiplier  what a crit multiplies the blow by (1.5; set to change)
	"blow_power", "blow_armor", "blow_damage", "crit_multiplier",
	# Perks P1, held by the one struck:
	#   wound_ward_pct  % chance a critical hit's lasting wound is shrugged off
	#   crit_taken      a multiplier (base 1) on critical hits landing (0: none)
	"wound_ward_pct", "crit_taken",
	# Perks P1, held by a caster:
	#   spell_damage    a multiplier (base 1) on its spells' damage
	#   spell_healing   a multiplier (base 1) on its spells' healing
	#   status_turns    turns added to the statuses it puts on (narrowed by
	#                   applies_to: status, polarity, school of the spell cast)
	"spell_damage", "spell_healing", "status_turns",
	# Perks P1: added to the DC an enemy must beat to spot the hidden carrier
	# (Soft Step); a multiplier (base 1) on a weapon oil's doses (Poisoner).
	"stealth_dc", "oil_attacks",
	# Perks P2: % of a spell's mana cost its caster takes as fire damage
	# (Burn the Breath's overcast).
	"cast_burn_pct",
	# Loose ends: % added to the budget its summons are built from
	# (CombatManager.summon_budget; the Jeweled Pagoda's empowered summon).
	"summon_budget_pct",
	# Perks P3 (each universal):
	#   save_bonus          % added to every save the holder rolls (as a
	#                       status's save_bonus: SaveSystem._bonus_for)
	#   status_turns_taken  turns added to the statuses put ON the holder
	#                       (drain shortens; never below 1; narrowed by
	#                       applies_to: status, polarity, category)
	#   stamina_cost_pct    % added to the stamina its techniques cost (drain: cheaper)
	#   cover_ignore_pct    % of a target's cover the holder's ranged attacks ignore
	#   damage_soak         points taken off every hit the holder takes
	"save_bonus", "status_turns_taken", "stamina_cost_pct", "cover_ignore_pct", "damage_soak",
	# Perks P3 Task 3, a caster's (each narrowed by applies_to):
	#   spell_range  tiles added to its spells' range (a touch stays a touch)
	#   spell_area   tiles added to its spells' area size
	#   spell_dc     added to the DC of its spells' saves
	#   push_tiles   tiles added to every push it makes
	"spell_range", "spell_area", "spell_dc", "push_tiles",
	# Perks P3 Task 4, a caster's (narrowed by applies_to):
	#   spell_splash      a single-target spell also lands on the aimed
	#                     unit's side within this many tiles of it
	#   spell_splash_pct  ... at this % of its strength (none: 100)
	"spell_splash", "spell_splash_pct",
]

## Stats read as a plain number of points added to something else, never as a
## total a getter can scale: only fortify and drain mean anything on them.
const FLAT_ONLY_STATS: Array[String] = ["max_hp", "mana_cost_pct", "spellpower_pct", "wound_ward_pct",
	"status_turns", "stealth_dc", "cast_burn_pct", "summon_budget_pct",
	"damage_redirect_pct", "teleport_block", "xp_gain_pct", "loot_chance_pct",
	"save_bonus", "status_turns_taken", "stamina_cost_pct", "cover_ignore_pct", "damage_soak",
	"spell_range", "spell_area", "spell_dc", "push_tiles", "spell_splash", "spell_splash_pct"]

## Stats that ARE a multiplier (base 1): apply_damage multiplies the damage
## taken by them. Only `multiply` means anything here; a fortify of 0.2 would
## turn a x1.2 into a x21 without a word, so the other modes are refused.
const MULTIPLY_ONLY_STATS: Array[String] = ["magic_damage_taken", "physical_damage_taken",
	"healing_taken", "blow_power", "blow_damage", "spell_damage", "spell_healing", "oil_attacks"]

## Extra resist names beyond the damage types in damage_types.json. Each names
## a group of types, and Resistance decides which hits it reaches:
##   all_elemental  the types of category `element` (fire, lightning, space, ice)
##   all            every damage type (Invulnerable)
##   magic          every type marked `magic` (the elements, white, black)
## `resist.physical` also reaches the three physical subtypes; that is
## DamageType.scope_covers(), not a group here.
const RESIST_GROUPS: Array[String] = ["all_elemental", "all", "magic"]
## Resistances to STATUSES rather than damage (stage 4): `resist.<Status>` is
## the % chance that very status is shrugged off, and `resist.debuffs` the %
## chance any negative status is (CombatManager._resists_status).
## `resist.mental` (leftovers): the chance any status of category `mental`
## is (Feared, Charmed, Confused ...).
const STATUS_RESIST_GROUPS: Array[String] = ["debuffs", "mental"]
## `resist.<affliction>` (Resistance.AFFLICTIONS: bleed, poison, disease) is a
## resistance to CATCHING it, read by Resistance.resists_affliction. Poison is
## also a damage type, so resist.poison reduces poison damage as well.

## Where a `summon` may stand its creature. `corpse`: on the tile of the unit
## the effect is aimed at, which must be dead (Grave Soil's raise).
## `corpses_in_area`: one creature on every body in the spell's area, each
## body used up (Spore Explosion raises Fungal Zombies from the dead it made).
const SUMMON_FROM: Array[String] = ["corpse", "corpses_in_area"]

## The fields of a `save`: {stat, tier} builds the DC from the caster's
## `dc_stat` (Focus when it is left out); {stat, dc} is a fixed DC. Both add
## the applier's status-chance bonus (Ritual). A fixed DC may drop by
## `dc_drop_per_pass` each time that recipient passes it.
## `dc_per_stack` (stage 4): a fixed `dc` rises this much per stack of the
## status (or the aura's carrier) the effect comes from: a mantra that grows
## harder to resist.
const SAVE_FIELDS: Array[String] = ["stat", "tier", "dc", "dc_drop_per_pass", "dc_stat",
	"dc_per_stack"]

# ── Spells (stage 3a) ────────────────────────────────────────────────────────

## The keys a migrated spell may have (spec 4.3). `upgrades` is data only
## (spec 9). Anything else fails as a typo; `special` is gone since 3b.
const SPELL_FIELDS: Array[String] = [
	"name", "schools", "subschool", "level", "theme", "tags", "description", "notes",
	"cost", "target", "area", "save", "duration", "effects", "on_kill", "domain", "delivery",
	"requires", "upgrades",
	# Stage 5: what the spell does when cast on the map (WorldOps, grants,
	# and the party ops), resolved by EffectResolver.resolve_world.
	"world_effects",
]

## The old spell blocks, all converted to `cost`, `target`, `area`, `save` and
## `effects` by tools/migrate_spells.py (stage 3a Task 4). Nothing reads them
## any more, so validate_spell refuses a spell that still carries one.
const LEGACY_SPELL_FIELDS: Array[String] = [
	"mana_cost", "damage", "damage_type", "heal", "statuses_caused", "statuses_removed",
	"status_ops", "resource_ops", "aoe", "save_type", "save_tier", "on_failed_save",
	"on_passed_save", "on_allies", "on_enemies", "requires_status", "summon",
	"summon_count", "zone", "push", "reposition", "scatter", "resurrection", "aura",
	"enemy_only", "range", "damage_per_turn", "cost_modifier", "damage_modifier",
	# Stage 3b: every key was dropped, kept as a note, or built
	# (tools/migrate_special_3b.py).
	"special",
]

## What a spell costs. Mana is the only cost the casting code charges.
const COST_FIELDS: Array[String] = ["mana"]

## The keys of a spell's `target` block: the three the game reads plus the
## hints today's spell data carries for the targeting UI.
const TARGET_FIELDS: Array[String] = [
	"type", "eligible", "range", "projectile", "creates", "requires_two_points",
	"requires_los", "origin", "min_count", "max_count", "count_scales_with",
	"upgrade_scaling", "note",
	# Perks P2: the aimed tile must hold an obstacle, or one its user put up
	# (TARGET_AIM_HOLDS).
	"aim_holds",
	# Stage 5: what the spell aims at on the map, {aim, range} (MAP_AIMS).
	"map",
]

## What `target.aim_holds` asks of the aimed tile.
const TARGET_AIM_HOLDS: Array[String] = ["obstacle", "own_obstacle"]

## How a spell picks its target, as written in today's spells.json.
const TARGET_TYPES: Array[String] = [
	"single", "aoe", "ground", "self", "party", "corpse", "global", "multi_target",
	"two_allies", "battlefield", "special",
]

## Who may be picked, as written in today's spells.json.
const TARGET_ELIGIBLE: Array[String] = [
	"enemy", "ally", "all", "self", "corpse", "ally_or_self", "any", "living_enemy",
	"undead_enemy", "dead_ally", "others",
]

## `target.range` besides a number of tiles.
## (Empty since 3c: "melee" became `delivery.kind: touch`.)
const TARGET_RANGE_WORDS: Array[String] = []

## The shapes AoEResolver.get_tiles resolves today.
const AREA_SHAPES: Array[String] = [
	"circle", "nova", "around_caster", "line", "arc", "cone", "cone_forward", "cross",
	"band", "vertical_line", "field_of_view", "wall",
]

## The keys of an `area` block.
## `falloff` (perks P2): % of the damage per ring of the shape, the first ring
## first; the last value holds for every ring after it.
const AREA_FIELDS: Array[String] = ["shape", "size", "origin", "width", "safe_center", "falloff"]

## How sure a `strike` is: its roll; "sure" a 95% hit whatever the dodge (a
## natural miss still misses); "always" no roll at all (a sweep that catches
## whoever stands there).
const STRIKE_HITS: Array[String] = ["roll", "sure", "always"]

## Where an area anchors (AoEResolver._resolve_origin). "ground" is "target".
const AREA_ORIGINS: Array[String] = ["target", "caster", "ground"]

## An area `size` that is not a number: the whole battlefield.
const AREA_SIZE_WORDS: Array[String] = ["battlefield"]

## The save tiers (SaveSystem.TIERS keys, which _spell_save reads).
const SAVE_TIERS: Array[String] = Difficulty.WORDS

## The attributes a save may be rolled on (SaveSystem.ATTRIBUTES).
const SAVE_STATS: Array[String] = [
	"strength", "constitution", "finesse", "focus", "awareness", "charm", "luck",
]

## `duration` besides a number of turns: spellpower scales it, the rest are
## open-ended until something happens.
## "combat" lasts the fight (CombatManager._calculate_status_duration: 999).
const DURATION_WORDS: Array[String] = ["spellpower", "until_save", "permanent", "until_destroyed",
	"combat"]


## The `to` field: who an effect hits, relative to its container.
## `source` is whoever set a status trigger off (the attacker, the mover).
## `touched`: whoever a moving summon passed or burst on (Ball Lightning,
## Searing Orb); CombatManager's mover fills the context's area with them.
const SELECTORS: Array[String] = [
	"target", "caster", "allies_in_area", "enemies_in_area", "all_in_area", "party", "source",
	"touched",
	# Stage 4: of the caster and its allies in the area, the one with the
	# lowest share of its HP (a healer's choice).
	"weakest_ally",
	# Stage 5: the party's leader, one party member at random, and whoever
	# enabled the choice (an event's blue option; the leader when nobody did).
	# Off the battlefield they are party sheets (EffectResolver.resolve_world).
	"leader", "random_member", "chooser",
	# Perks P1: one living enemy of the caster in the area, at random, the
	# trigger's source left out (Wide Arc's splash); the nearest living enemy
	# of the caster beside the source's tile, the source left out (Cleave).
	"random_enemy_in_area", "enemy_beside_source",
	# Perks P1: one living ally of the caster in the area, at random, the
	# caster left out (Hungry Flames spreads from a burning foe to its kin).
	"random_ally_in_area",
]

## What `on_save` may say. `crit_fail` (leftovers): the save failed by 10 or
## more, or rolled a natural 1 (Red Lotus Lady's Deity Yoga dominates those).
## `mixed` (perks P2): a save with `rolls` above 1 that failed some and
## passed some (with rolls, `fail` is every roll failed, `pass` every passed).
const ON_SAVE: Array[String] = ["fail", "pass", "crit_fail", "mixed"]
## How far below the DC a save must land to be a critical failure.
const CRIT_FAIL_MARGIN: int = 10

## Fields any effect may carry, whatever its op.
const SHARED_FIELDS: Array[String] = [
	"op", "to", "chance", "save", "on_save", "if", "scale", "bonus_vs", "cleared_by",
	# Perks P2: of the recipients `to` names, only the `nearest` n to the
	# caster (This Is the Moment's four nearest allies).
	"nearest",
	# `splash` (leftovers): tiles. The effect also lands on every unit on the
	# recipient's side within that many tiles of it, with the amount worked
	# out on the recipient (Lotus Blaze's burning foes explode).
	"splash",
	# Off the battlefield (camp activities): `site` takes the place's 1.5x
	# (ctx.site_mult) on the op's number; `needed`: if this effect does
	# nothing, the whole activity is refused and its costs given back.
	"site", "needed",
]

## What a `scale` may grow with. `status_stack:<name>` is accepted by prefix.
## `turn_active` is the number of turns the status running the effect has been
## on (read from its entry, so it only means something inside a status).
const SCALE_PER: Array[String] = [
	"spellpower", "debuff_on_target", "buff_on_target", "ally_in_area", "turn_active",
]
const SCALE_STATUS_STACK_PREFIX: String = "status_stack:"

## Plain-string conditions: whatever CombatUnit._perk_condition_met answers.
## The structured forms {"target_has": ...} and {"target_is": ...} are checked
## in _condition_error(). See CONDITION_KEYS.
const CONDITIONS: Array[String] = CombatStats.PERK_CONDITIONS
## `target_lacks` is the opposite of `target_has`: a retaliation that only
## stuns someone not already stunned.
## `target_has_status` is true when the recipient carries that very status (a
## spell's old `requires_status`); `target_side` is "ally" or "enemy", judged
## against the caster's team (a spell's old `on_allies` / `on_enemies`).
## Stage 3b, for the spells' unbuilt promises:
##   target_hp_at_most / target_hp_above  a magnitude: a number, or {base,
##       per_spellpower} that grows with the cast (Liberate kills below it,
##       Turn Undead destroys the weak)
##   target_had_recently  the status is on the recipient, or ended on it within
##       the last RECENT_ROUNDS rounds (Ember rekindles a fire just out)
##   target_hp_pct_at_most / _above  the recipient's HP as a % of its max (a
##       number): Lucky Escape's dodge below 25%, a second wind
##   target_summoned_by_caster  (stage 4, true) the recipient is a summon the
##       caster called (a Lord of Death tends only its own dead)
##   stacks_at_least  (stage 4) the status whose trigger or effect this is has
##       at least this many stacks (a mantra's Deity Yoga at 5)
##   caster_has_status  (leftovers) the caster carries that very status (a
##       mantra reads its own Deity Yoga form)
##   target_within  (leftovers) the recipient is at most this many tiles from
##       the caster (Blood Drinkers heals those within 2 of the chanter)
##   target_attacked_recently  (leftovers, true/false) the recipient made an
##       attack this round or the last (the Golden Wheel judges attackers)
##   every_n_turns  (stage 5) the status whose trigger this is has seen a
##       whole number of N-turn spans: true at its Nth, 2Nth ... turn start
##       (a Smoking Mirror calls imps every 2nd turn)
##   target_in_terrain  the recipient stands in that terrain effect
##       (TERRAIN_NAMES; Choking Smoke is worse in smoke)
const CONDITION_KEYS: Array[String] = ["target_has", "target_is", "target_lacks", "spell_school",
	"target_has_status", "target_side", "target_hp_at_most", "target_hp_above",
	"target_had_recently", "target_in_terrain", "target_hp_pct_at_most", "target_hp_pct_above",
	"stacks_at_least", "target_summoned_by_caster", "caster_has_status", "target_within",
	"target_attacked_recently", "every_n_turns",
	# Perks P1, each universal:
	#   units_near   {side: ally|enemy, range, at_least?, at_most?, tag?, status?}: how
	#                many living units of that side (relative to the one judged)
	#                stand within `range` of it, itself left out; `tag` counts
	#                only units whose sheet carries it ("summoned")
	#   any_of       [conditions]: true when any one of them is
	#   against      [conditions]: judged on the OTHER unit of the attack in
	#                progress (perk_attack_target), not on the one holding it
	#   offhand_wielding  a weapon type: what the off hand holds
	#   target_status_count  {names?: [statuses], at_least}: how many of them
	#                the one judged carries (no names: any status at all)
	"units_near", "any_of", "against", "offhand_wielding", "target_status_count",
	#   none_of      [conditions]: true when none of them is
	#   source_fell  true: the trigger's source is down (the blow killed it)
	#   has_resource {mana|stamina|hp: n}: the one judged has at least n of it
	"none_of", "source_fell", "has_resource",
	#   spell_did    damage|status|heal|push|cleanse: the spell that set the
	#                trigger off did that to its source (spell_lands)
	#   spell_damage_type  a damage type: the spell's
	#   spell_area   true: it was an area spell
	#   round_at_most  n: the fight's round is at most n
	#   source_has   a status: the trigger's source carries it
	"spell_did", "spell_damage_type", "spell_area", "round_at_most", "source_has",
	#   blow_landed  true: this cast's `strike` hit (perks P2)
	#   removed_any  true: this cast's status removal took something off
	#   target_is_self  true / false: the one judged is the caster
	#   target_has_flag  a flag the one judged carries
	"blow_landed", "removed_any", "target_is_self", "target_has_flag",
	#   blow_killed  true: this cast's `strike` brought its target down
	"blow_killed",
	#   stat_at_most  {stat: n}: the one judged has at most n of that stat
	#                 (its getter: movement, initiative ...)
	"stat_at_most",
	# Loose ends (camp activities), each universal:
	#   skill_at_least   {skill: n, ...}: the one judged has each at n or more
	#   supply_at_least  {kind: n, ...}: the party's stores hold that much
	#   flag_at_least    {flag: n}: a world flag is a number n or more
	#   has_unlock       an unlock (UNLOCKS) the one judged holds
	#   count_at_least   {counter: n}: a sheet counter (the `count` op's)
	"skill_at_least", "supply_at_least", "flag_at_least", "has_unlock", "count_at_least",
	# Perks P3: the event's damage is at least N% of the struck unit's max HP;
	# the judged unit has been hit N times by the carrier this fight.
	"damage_at_least_pct_of_hp", "hits_on_target_at_least",
	# Perks P3 Task 3: the event's spell carries this tag.
	"spell_tag",
	# Perks P3 Task 4: the one judged is a summon called by this school.
	"summon_school",
	# Perks P3 Task 5: true / false: the one judged was examined this fight
	# by the caster's side.
	"examined"]
const SPELL_DID: Array[String] = ["damage", "status", "heal", "push", "cleanse"]
## What `offhand_wielding` may name.
const WEAPON_KINDS: Array[String] = ["sword", "axe", "mace", "spear", "dagger", "staff",
	"bow", "thrown", "shield"]
## How far back `target_had_recently` looks, in combat rounds.
const RECENT_ROUNDS: int = 2
## What a `target_side` condition may name.
const TARGET_SIDES: Array[String] = ["ally", "enemy"]

## The schools a `spell_school` condition may name (lower case; spells.json
## writes them capitalised and the comparison ignores case). It is true when
## the spell that set the trigger off carries that school, so it is only
## meaningful in a `casts` trigger or a `stacking.grow` that grows on `casts`.
const SPELL_SCHOOLS: Array[String] = [
	"space", "air", "fire", "water", "earth",
	"sorcery", "enchantment", "summoning", "white", "black",
]

## Borrowed values (spec §10.3 extension 3): a magnitude may be read from
## somewhere else instead of written as a number,
##   {"from": "caster.skill.leadership", "pct": 50}
## "half the caster's Leadership". `from` is one of BORROW_SOURCES, or one of
## BORROW_UNIT_PREFIXES followed by a value path ("target.attribute.focus"):
##   status.value    the status entry's `value` (what the spell that applied
##                   it put there, e.g. a Burning that ticks 9)
##   status.stacks   the entry's stack count
##   event.damage    the damage of the event that fired the trigger (the blow
##                   that struck, the hit that landed)
##   trigger.damage_dealt  (leftovers) the damage the effects before this one
##                   in the same list dealt, all recipients together (Blood
##                   Drinkers heals with what it drew)
##   kin_count       (stage 5) the recipient's living allies of the same kind
##                   (the same archetype, or summon template), itself left
##                   out: a pack hunts better in numbers. Readable by a
##                   while_inside modify, so an aura's number follows the pack.
##   tile.value      (stage 5) the number of the battle tile whose ground
##                   effect this is (terrain.json hazards)
##   allies.hp_lost_pct  (leftovers) the share of their max HP the caster's
##                   side has lost, averaged over its living units (the Curse
##                   Devourer repays it)
##   caster.<path>   the unit the effects belong to (who applied a status, or
##                   the carrier, in a trigger that answers something)
##   target.<path>   the recipient
##   source.<path>   whoever set the trigger off
## The other keys are optional, applied in this order:
##   pct      percent of the borrowed value (default 100)
##   default  used instead when the borrowed value is missing or not above 0
##   add      a flat number added after that
##   round    "down" or "up" to a whole number
##   min      the smallest the result may be
##   cap      the largest (Mana Flare takes half a target's mana, at most 40)
const BORROW_SOURCES: Array[String] = ["status.value", "status.stacks", "event.damage",
	"event.heal", "event.mana_cost",
	# Perks P1: how many living allies the recipient has (itself left out).
	"allies.count",
	"trigger.damage_dealt", "allies.hp_lost_pct", "kin_count", "tile.value",
	# Perks P3: the armour pieces the recipient wears (head, chest, legs, feet, hands).
	"armor.pieces"]
const BORROW_UNIT_PREFIXES: Array[String] = ["caster", "target", "source"]
## per: whole divisions of the raw number first (1 + alchemy / 3); or_from:
## more sources, the biggest of them all read; chance_rest: the fraction left
## after `per` is a chance of one more (loose ends, camp activities).
const BORROW_FIELDS: Array[String] = ["from", "pct", "default", "add", "round", "min", "cap",
	"per", "or_from", "chance_rest"]
const ROUNDINGS: Array[String] = ["down", "up"]

## What may clear a `damage`-mode modify. `cleanse` clears when a status of the
## named category is removed ({"cleanse": {"category": "curse"}}); `service`
## and `time` come in stage 5.
const CLEARED_BY: Array[String] = ["rest", "heal", "restore", "cleanse"]

# ── The status shape (stage 2b) ──────────────────────────────────────────────
# A status is a container of effects, like a spell. validate_status() checks
# one definition against these lists. They are literals so the Python mirror
# (tools/effect_check.py) can read them.

## Is the status good or bad for whoever carries it.
const POLARITIES: Array[String] = ["positive", "negative", "neutral"]

## What a status IS, for cleansing and immunity. `elemental.<element>` is also
## accepted, by prefix, for each of ELEMENTS.
const STATUS_CATEGORIES: Array[String] = [
	"magical", "physical", "mental", "disease", "poison", "curse", "blessing",
	"control", "stance", "transformation", "stealth", "shield", "aura", "wound", "quest",
	# A weapon coating and a charm (stage 4): one of each at a time, a new
	# one replaces the old.
	"oil", "charm",
	# A chanted mantra and its Deity Yoga form (stage 4): ended together when
	# the chant is interrupted or stopped.
	"mantra",
	# What a creature is by nature (stage 5, a sheet's `innate` list): never
	# dispelled, cleansed, stolen or moved, so never also `magical`.
	"innate",
	# How a status leaves. `cleansable` is INFORMATION ONLY: the old design word
	# for "a cleanse lifts it", kept for stage 3b and read by nothing. What a
	# cleanse really takes is every negative `magical` status (StatusOps
	# `negative` / `all_negative`). `breaks_on_damage` ends when its carrier
	# takes damage (Pacified).
	"cleansable", "breaks_on_damage",
]
const ELEMENTAL_CATEGORY_PREFIX: String = "elemental."
const ELEMENTS: Array[String] = ["space", "air", "fire", "water", "earth"]

## Where a status lives: one fight, the overworld clock, or until removed.
const SCOPES: Array[String] = ["combat", "world", "persistent"]

## What `duration.kind` may be.
## `attacks` (stage 4): counted down by one each time the carrier's weapon blow
## lands, not each turn (an oil lasts so many blows).
## `combats` (stage 5): a count of fights, spent at each fight's end (a camp
## boon, a shrine's blessing); it does not run down by turns. A status whose
## `scope` is not `combat` lives on a character off the battlefield too: its
## turns run down one a map step there, and it crosses into a fight and back
## (CombatManager.carry_statuses_in / carry_statuses_out).
const DURATION_KINDS: Array[String] = [
	"turns", "spellpower", "until_save", "until_destroyed", "permanent", "instant", "attacks",
	"combats",
	# Perks P1: spent by the carrier's next cast (when its spellpower is
	# worked out): Spell Like a Knife's +50%.
	"casts",
]

## What `stacking.mode` may be. A status with no `stacking` block stacks
## (owner ruling 2026-11-27: stacking is the default; refresh is the opt-out).
##   refresh      one entry; a second application keeps the longer duration
##   stack        one entry with a `stacks` count, no cap unless `max`; its
##                numbers multiply by the count (a multiply compounds, a set
##                does not scale) and it keeps the longer duration. The same
##                aura or zone owner keeping it up each round only refreshes.
##   independent  every application is its own entry with its own duration
##                (Burning: two fires burn twice)
const STACKING_MODES: Array[String] = ["refresh", "stack", "independent"]

## The `modify` modes that LAST (and so may sit in a status's `while_active`).
## restore and absorb are instant, so they belong in `periodic` or a trigger.
const LASTING_MODES: Array[String] = ["fortify", "drain", "set", "multiply", "damage", "raise_to"]

## Namespaces a `while_active` modify may not change, whatever its mode: every
## change to a resource (hp, mana ...) and every push of pressure happens once,
## so it would never be released, and it would run again each time a stack is
## gained or lost (CombatManager._refresh_status_holds).
const INSTANT_NAMESPACES: Array[String] = ["resource", "pressure"]

## The modes that become holds (ValuePaths.add_hold). Two of these on the same
## value in one `while_active` list would share one source id, and a hold
## replaces any other hold of its source on that value, so the first would be
## lost without a word. `damage` is not a hold (it lives on the character).
const HOLD_MODES: Array[String] = ["fortify", "drain", "set", "multiply"]

## Rule flags a status may carry: the yes/no rules statuses.json used to say
## as words in `effects` (and the status-name lists CombatManager kept in code).
## Each is enforced where the code asks StatusRules.has_flag(unit, "<flag>");
## validate_data.py fails on a flag nothing asks for. The form
## `immune:<status name | category | polarity>` is always accepted as well.
## Alphabetical. The word-by-word record is docs/plans/STATUS_MIGRATION_2026-11.md.
const FLAGS: Array[String] = [
	# Perks P1: the carrier's moves set off no reactions (Skirmisher); its
	# ranged attacks keep it hidden unless an enemy spots it (Shady Dealings);
	# when an arm's blow kills, the rest of the chain finds a new target
	# (Coordinated Strikes).
	"disengages", "ranged_keeps_stealth", "chain_redirects",
	# Perks P1: casting a spell does not break the carrier's chant.
	"chants_through_casting",
	# Perks P1: an invisibility running out leaves the carrier hidden (Blend
	# In); once a fight, a blow that would take it below a quarter of its HP
	# leaves it at a quarter with its armour doubled that turn (Unbroken);
	# its medical items also try to treat a wound, d20 + Medicine vs 14
	# (Field Surgeon).
	"stays_hidden", "stands_fast", "treats_wounds",
	# Perks P2: the AI goes for the carrier first (Taunt); a blow at the
	# carrier may strike the status's applier instead, the entry's value the
	# % chance (Stalwart Guardian); the carrier's spells ignore resistance
	# (Too Fast to React, spent with its cast).
	"taunting", "guarded", "spells_unresisted",
	# Stage 4, mantras' Deity Yoga: the carrier's summons act at once, and a
	# foe dying within 4 may rise for it (the Lord of Death); its next summon
	# comes at triple HP and double damage, which spends the status (the
	# Jeweled Pagoda).
	"commands_the_dead", "empowers_next_summon",
	# Leftovers (mantra descriptions), each universal:
	#   no_critical_fail        a natural 1 on the carrier's save is not an
	#                           automatic failure
	#   statuses_unresistable   statuses the carrier applies skip the
	#                           recipient's saves and resistances
	#   buffs_undispellable     the carrier's positive statuses cannot be
	#                           dispelled, cleansed or removed by an enemy
	#   debuffs_uncleansable    the carrier's negative statuses cannot be
	#                           cleansed or removed
	#   buffs_suppressed        the carrier's positive statuses hold nothing
	# Stage 5: smoke does not block the carrier's sight (a Smoke Imp's); the
	# party on the map is hidden from creatures while one member carries
	# conceals_party (Rahula's Cloak).
	"see_through_smoke", "conceals_party",
	"no_critical_fail", "statuses_unresistable", "buffs_undispellable",
	"debuffs_uncleansable", "buffs_suppressed",
	"attack_breaks_invisibility", "attack_damage_buff_when_ally_dies",
	"attacks_closest_creature", "attacks_have_miss_chance",
	"breaks_concentration", "breaks_on_damage_from_source", "breaks_on_offensive_action",
	"can_move_through_enemies", "cannot_act", "cannot_attack", "cannot_be_targeted",
	"cannot_cast", "cannot_deal_physical", "cannot_die", "cannot_flee",
	"cannot_make_weapon_attacks", "cannot_move", "cannot_target_enemies",
	"cannot_target_spells", "cannot_use_ranged",
	"charm_chance_on_enemy_melee_approach",
	"copies_absorb_attacks", "counts_as_demoralized", "crit_vulnerability",
	"damage_on_move_attempt", "death_resistance",
	"disengaged_from_combat", "enters_stealth", "flee_from_source",
	"joins_caster_side", "joins_party_after_combat", "karma_sight", "knocked_back", "focus_save_on_damage",
	"forced_movement_toward_target", "grants_extra_action", "grants_flight",
	"grants_stealth", "hp_cannot_drop_below_1", "hp_shield", "ignores_allegiance",
	"immune_to_ground_effects", "immune_to_melee_unless_flyer", "immune_to_ranged",
	"immune_to_terrain_hazards", "immune_to_water_terrain",
	"increase_burning_damage_dealt", "lifesteals_on_hit", "loses_flight",
	"must_attack_taunter", "next_attack_misses", "next_ranged_guaranteed_hit",
	"pierces_all_resistance", "pierces_magic_resistance",
	"prevents_teleportation", "prone_chance_on_movement", "random_movement",
	"random_spells", "random_target", "ranged_damage_reduction", "remove_all_debuffs",
	"return_on_death_next_turn", "reveals", "riposte_next_sword_attack", "rooted",
	"see_through_stealth", "share_healing_75_percent", "skip_next_action", "skip_turn",
	"spell_damage_reduction",
	"stealth_bonus", "stun_chance_on_hit",
	"treats_caster_as_ally", "walks_on_water", "warms_relationships", "will_not_attack",
	"will_not_attack_caster",
	# Perks P3: difficult ground costs the carrier what open ground does; the
	# carrier is never flanked.
	"ignores_difficult_terrain", "cannot_be_flanked",
]
const IMMUNE_FLAG_PREFIX: String = "immune:"

## When a status's `triggers` may fire.
##   expire              the status ran out (its duration, or its upkeep), not
##                       when it was cleansed, dispelled or removed
##   turn_start/turn_end the carrier's own turn
##   struck              a weapon attack hit the carrier (after it landed)
##   hit                 the carrier's weapon attack hit someone (after)
##   attacked_in_melee   a melee blow is about to land on the carrier
##   incoming_attack     any weapon attack is about to land on the carrier
##   incoming_spell      an offensive spell is about to land on the carrier
##   enemy_enters_reach  an enemy moved into the carrier's reach
##   ally_threatened     an enemy moved next to an ally within the carrier's reach
##   damaged             the carrier took damage of any kind (after it landed);
##                       `source` is whoever dealt it, if anyone
##   crit                the carrier's weapon blow was a critical hit; `source`
##                       is the unit it hit
##   kills               the carrier brought a unit down; `source` is the slain
##   enemy_damaged       (leftovers) a unit hostile to the carrier took damage
##                       (after it landed); `source` is the unit hurt and
##                       event.damage how much (a `reach` limits how far)
##   dodged              (perks P1) a melee blow aimed at the carrier missed;
##                       `source` is the attacker (an arrow's miss is not one)
##   misses              (perks P1) the carrier's weapon attack missed
##   enemy_leaves_reach  (perks P1) an enemy stepped out of the carrier's reach
##   spell_lands         (perks P1) the carrier's spell landed on one unit
##   hides / unhides     (perks P1) the carrier entered / left stealth
##   casts               the carrier cast a spell (after it resolved); the spell's
##                       schools are what a `spell_school` condition reads. A
##                       `casts` has no other unit, so `source` names nobody.
## In a trigger that answers something another unit did (all but expire,
## turn_start and turn_end) the carrier acts: it is the effects' caster, and
## `to: "source"` names the other unit (the attacker, the mover, or for `hit`
## the unit that was hit).
const STATUS_TRIGGERS: Array[String] = [
	"expire", "turn_start", "turn_end", "struck", "hit",
	"attacked_in_melee", "incoming_attack", "incoming_spell",
	"enemy_enters_reach", "ally_threatened", "casts", "damaged", "crit", "kills",
	# Stage 4: the moment the status comes on (a mantra's Deity Yoga burst).
	"applied",
	"enemy_damaged",
	# Perks P1: a melee blow aimed at the carrier missed (Borrowed Opening).
	"dodged",
	# Perks P1: the carrier's weapon attack missed (`source`: its target);
	# an enemy moved out of the carrier's reach (`source`: the mover).
	"misses", "enemy_leaves_reach",
	# Perks P1: the carrier's spell landed on one unit (`source`: that unit);
	# its event: schools, damage, damage_type, heal, did (what it did there),
	# mana_cost, statuses (the ones it put on), area (true for an area spell).
	"spell_lands",
	# Perks P1: the carrier went into stealth / came out of it.
	"hides", "unhides",
	# Perks P3: a unit on the carrier's side fell (began bleeding out);
	# `source` is the fallen unit.
	"ally_downed",
]

## What `upkeep` may charge, and how often. A status with an upkeep costs its
## carrier this much at the start of every turn, before `periodic` runs; one
## that cannot pay ends (reason `upkeep`) and its `expire` triggers fire, which
## is how a comedown is written. HP upkeep never takes a unit below 1.
const UPKEEP_RESOURCES: Array[String] = ["mana", "stamina", "hp"]
const UPKEEP_PER: Array[String] = ["turn"]

## Triggers that run BEFORE the attack or spell resolves. Only these may use
## INTERCEPT_OPS. Their other effects (a counter-attack, a step away) wait
## until the attack is over, so they answer it rather than pre-empt it.
const INTERCEPT_TRIGGERS: Array[String] = ["attacked_in_melee", "incoming_attack", "incoming_spell"]

## Triggers that answer a unit near the carrier. REACTION_TRIGGERS are limited
## to DEFAULT_TRIGGER_LIMIT firings a turn when they do not say otherwise, so
## that a stance cannot end a fight on its own. REACH_TRIGGERS may take a
## `reach` (tiles, or "weapon" for the carrier's own attack range; a `struck`
## with reach 1 answers melee attackers only).
const REACTION_TRIGGERS: Array[String] = ["attacked_in_melee", "enemy_enters_reach", "enemy_leaves_reach", "ally_threatened"]
const REACH_TRIGGERS: Array[String] = ["struck", "attacked_in_melee", "enemy_enters_reach", "enemy_leaves_reach", "ally_threatened",
	"enemy_damaged"]
const DEFAULT_TRIGGER_LIMIT: int = 3

## Fields a trigger may carry. `limit` is {per: "turn", count, once_per_source?}:
## at most `count` firings until the carrier's next turn begins, and with
## once_per_source at most one for each other unit.
## `consume`: the status ends the moment the trigger fires (Glass_Globe
## shatters). `radius`: the trigger's area, the units within that many tiles
## of the carrier, for its `*_in_area` effects.
## `line_of_sight` (stage 4): with `radius`, only the units round the carrier
## it can see are the trigger's area.
## `ritual` (perks P1): the trigger's `chance` is raised by its carrier's
## Ritual, as an on-hit proc's is (CombatManager.ritual_chance).
const TRIGGER_FIELDS: Array[String] = ["on", "if", "chance", "effects", "reach", "limit",
	"consume", "radius", "line_of_sight", "ritual", "around"]
## `around` (perks P1): "source" — the trigger's `radius` is measured from its
## source, not its carrier (Nothing Burns Alone spreads round the fallen).
const TRIGGER_AROUND: Array[String] = ["carrier", "source"]
## `combat` (stage 4): once a fight (a Second Wind); the count is never reset
## within it, and a fight's statuses are new.
const LIMIT_PER: Array[String] = ["turn", "combat"]

## When a status's `periodic` effects run: the start or the end of the
## carrier's turn. Left out, `when` means turn_start.
const PERIODIC_WHEN: Array[String] = ["turn_start", "turn_end"]

## Top-level fields of a status definition, in the new shape.
## A dispel takes `magical` statuses and a cleanse the negative `magical` ones.
## The old `dispel_methods` words live on as the categories `cleansable`
## (informational: nothing reads it) and `breaks_on_damage`.
const STATUS_FIELDS: Array[String] = [
	"name", "icon", "polarity", "categories", "scope", "duration", "stacking",
	"flags", "while_active", "periodic", "triggers", "save", "aura", "spread",
	"cleared_by", "upkeep", "link", "description", "notes", "cured_by",
	# The level the summons its flag makes come at (commands_the_dead).
	"summon_level",
]

## A status's `cured_by`: what ends it in the fight (stage 3b, the old
## dispel_methods words). {"damage": <type>}: taking that damage type (fire
## thaws Frozen, water puts out Burning); {"status": <name>}: being given
## that status (Hasted ends Slowed, Encouraged ends Feared).
const CURED_BY_KINDS: Array[String] = ["damage", "status"]

## Old fields a few statuses still carry, outside stage 2b's scope: each is
## read by its own code (Glass_Globe's `special`, the map's movement and
## travel keys) and moves with the stage that owns it
## (stage 3 for `special`, stage 5 for the world keys). Nothing new should be
## added here. The fields stage 2b removed (effects, damage_per_turn,
## retaliation, reaction, save_type, the *_on_expire keys ...) are NOT here,
## so validate_status rejects them; nor is `aura_value`, which Task 8 turned
## into a {"from": "status.value"} on the aura's own effects.
const LEGACY_STATUS_FIELDS: Array[String] = [
	"affliction", "special", "default_duration_range",
	"grants_movement_ability", "_comment", "_note",
]

## A status's own `save` {stat, dc, when}: at `when` the carrier rolls d20 +
## its effective `stat` against `dc`, and the status ends on a success.
## (A tier needs a caster attribute to build the DC from; a status save uses a
## fixed `dc`, which is what Stunned has always rolled against.)
const SAVE_WHEN: Array[String] = ["turn_start"]

## A status's `spread` {to, reach?, chance, when}: at `when`, with `chance`
## percent, it jumps to one unit within `reach` tiles (default 1) that does
## not have it yet. `to: adjacent` is the one target rule built.
## `adjacent_allies`: only the carrier's own side (Plague: the disease goes
## through the enemy ranks, not into the healer who came to look). A spread
## may also `need` a status tag on the one it jumps to (Witchfire only takes
## the already afflicted).
const SPREAD_TO: Array[String] = ["adjacent", "adjacent_allies"]
const SPREAD_WHEN: Array[String] = ["turn_start"]

## Values of {"rest": ...}.
const REST_KINDS: Array[String] = ["quick", "camp", "full"]

## Fields each op may carry besides SHARED_FIELDS. `required` ones are listed
## separately in _validate_op().
const OP_FIELDS: Dictionary = {
	# `drain`: the caster regains this % of the damage dealt as HP (Life Drain).
	"damage": ["amount", "type", "plain", "drain"],
	"heal": ["amount"],
	# `overflow_to` (perks P2, a resource drain): what the pool lacks comes
	# out of this resource instead ("hp": as damage, the Chöd offering).
	"modify": ["value", "mode", "amount", "applies_to", "overflow_to"],
	# `value` (leftovers): a magnitude put on the applied entry, what its
	# effects borrow as status.value (a shield's pool, a burn's tick).
	"status": ["action", "status", "duration", "stacks", "select", "count", "value",
		"from", "onto", "into", "per_status", "damage_type", "radius",
	# Perks P2: share (copies the caster's selected statuses onto the
	# recipient, each lasting at most `max_duration`), amplify (multiplies the
	# selected statuses' stacks by `factor`).
	"max_duration", "factor"],
	"move": ["mode", "tiles", "blocked_damage", "variance", "direction", "per_spellpower"],
	"kill": ["immune"],
	# `duration`: the creature's lifetime in rounds (a number, or "spellpower"
	# clamped 2..12 as a zone's is); without one it stays. `count` may grow
	# with the cast: {base, per_spellpower}, at most MAX_SUMMON_COUNT.
	# `max_owned` (stage 4): no more than this many of `as` serving the owner
	# at once; the summon makes up the difference (the Four Guardian Kings).
	# `acts_now` (leftovers, true): each creature takes a turn at once (the
	# Roaring One's Rudras).
	"summon": ["as", "count", "owner", "from", "duration", "max_owned", "acts_now", "level", "budget_pct"],
	# `sinks`: a heavy cloud keeps to the low ground (Miasma): it leaves the
	# tiles above the aimed one and pours into the lower tiles round its edge.
	"zone": ["zone", "aoe", "duration", "gate", "sinks"],
	"resurrect": ["tier", "hp_pct", "scope", "cleanse"],
	"attack": ["target", "power_pct"],
	"negate": [],
	"reflect": [],
	"pick_one": ["of"],
	# Perks P2: `aoe` (its own footprint, like a zone's; an obstacle otherwise
	# stands on the aimed tile alone), `hp` (an obstacle's, a magnitude),
	# `value` (the terrain's strength, Prepared Ground's blessed 5) and
	# `topple` (the obstacle on the aimed tile comes down).
	"terrain": ["place", "clear", "clouds", "obstacle", "break_obstacles", "turns",
		"aoe", "hp", "value", "topple"],
	"corpse": ["action"],
	# `raise`: the recipient's body gets up on the caster's side as a copy of
	# itself at `hp_pct` of its max HP (Hungry Ghost Binding's slain enemies).
	"raise": ["hp_pct"],
	"stealth": [],
	"unmark": [],
	"action": ["amount", "beyond_max"],
	# A strike's own fields: % of the weapon's damage, + to hit, how sure the
	# hit is (STRIKE_HITS), % of armor and of resistance ignored, and a push
	# made before the damage (a spell's push block; blocked_damage_bonus_pct
	# adds to the blow when the target has nowhere to go).
	"strike": ["power_pct", "accuracy", "hit", "armor_ignore_pct", "resist_ignore_pct", "push"],
	"imbue": ["spell"],
	"examine": [],
	"choose": ["of", "default"],
	"attune": ["school", "adds"],
	"recruit": [],
	"steal_item": [],
	"mark": [],
	"chant": ["advance"],
	"travel": ["how", "range", "steps"],
	"reveal": ["what", "radius", "nearest", "shape"],
	"first_of": ["of"],
	"calm": ["amount"],
	"purify_karma": ["skill", "tier"],
	"purge_trait": ["by", "ease"],
	"count": ["name", "by"],
	"repair": [],
	"teach_spell": [],
	"improve_item": ["pct", "slots"],
	"cure": ["kind", "skill", "all"],
	"camp_event": [],
	"forage": ["skill", "per"],
	"affect_mob": ["what", "radius", "steps", "distance", "variance"],
	"grant": ["what", "amount", "spend", "id", "school", "kind", "pct", "up_to", "per_member", "name", "value",
		"realm", "remove", "body_location", "part", "cap", "hp_pct", "quest", "own", "one_of", "count",
		"add", "schools", "skill", "min", "middling_at"],
}

## Who a status operation takes statuses `from` and puts them `onto`
## (CombatManager._units_for_role). "target" is the effect's recipient.
const STATUS_ROLES: Array[String] = [
	"caster", "target", "all_allies", "all_enemies", "nearest_enemy",
]

## What a `convert` turns the statuses it spends into.
const STATUS_INTO: Array[String] = ["damage"]

## The fields that only one kind of status operation reads.
##   steal, transfer: from, onto
##   convert:         into, per_status, damage_type, radius
const STATUS_TRANSFER_FIELDS: Array[String] = ["from", "onto"]
const STATUS_CONVERT_FIELDS: Array[String] = ["into", "per_status", "damage_type", "radius"]

## Shared fields a member of a `pick_one` group may not carry: who, whether
## and on which save branch belong to the group as a whole.
const PICK_ONE_MEMBER_REFUSED: Array[String] = ["to", "if", "chance", "save", "on_save"]

## Creature tags can't be a const: they come from enemy and race data. Cached
## on first use by creature_tags().
static var _creature_tags: Array[String] = []
static var _creature_tags_loaded: bool = false

## Creature tags that mean something to the rules without appearing in data.
## "diseased" (perks P1): a creature that carries disease (CombatManager's
## disease procs and Undead Hunter read it).
const BUILT_IN_CREATURE_TAGS: Array[String] = ["boss", "living", "summon", "illusion", "diseased"]

## The most creatures one summon effect may make when its count grows.
const MAX_SUMMON_COUNT: int = 5

const ENEMY_DATA_DIR: String = "res://resources/data/enemies"
const RACES_PATH: String = "res://resources/data/races.json"


## Where an effect sits, for `validate`'s `spell_ctx`.
const NOT_SPELL: int = 0
const SPELL_NO_SAVE: int = 1
const SPELL_SAVE: int = 2


# ── Public API ───────────────────────────────────────────────────────────────

## Validate one effect. `where` names its location ("fireball.effects[2]") and
## prefixes every message. Returns human-readable errors; empty means valid.
## `intercepting` is true only for the effects of a trigger in
## INTERCEPT_TRIGGERS, the one place INTERCEPT_OPS may appear.
## `spell_ctx` says the effect sits in a spell: SPELL_NO_SAVE or SPELL_SAVE.
## A spell's save lives on the spell, so there `on_save` is allowed only when
## the spell has one, and an effect carries no `save` of its own.
static func validate(effect: Dictionary, where: String, intercepting: bool = false,
		spell_ctx: int = NOT_SPELL) -> Array[String]:
	var errs: Array[String] = []
	var op = effect.get("op", null)
	if typeof(op) != TYPE_STRING or not op in OPS:
		errs.append("%s: unknown op '%s' (approved: %s)" % [where, op, ", ".join(OPS)])
		return errs
	if op in INTERCEPT_OPS and not intercepting:
		errs.append("%s: '%s' only works in a status trigger that runs before the attack "
			% [where, op] + "or spell lands (on: %s)" % ", ".join(INTERCEPT_TRIGGERS))
		return errs

	# Unknown field names are almost always typos ("chanse"), so they fail.
	var allowed: Array = SHARED_FIELDS + OP_FIELDS[op]
	for key in effect:
		if not key in allowed:
			errs.append("%s: unknown field '%s' on a %s effect" % [where, key, op])

	_validate_shared(effect, where, errs, spell_ctx)
	_validate_op(String(op), effect, where, errs, spell_ctx)
	return errs


## Validate one status definition. Returns human-readable errors; empty means
## valid. The few LEGACY_STATUS_FIELDS are tolerated; any other key fails.
static func validate_status(def: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in def:
		if not key in STATUS_FIELDS and not key in LEGACY_STATUS_FIELDS:
			errs.append("%s: unknown status field '%s'" % [where, key])

	if def.has("polarity") and not def["polarity"] in POLARITIES:
		errs.append("%s: polarity '%s' unknown (%s)" % [where, def["polarity"], ", ".join(POLARITIES)])
	if typeof(def.get("categories", [])) == TYPE_ARRAY and "innate" in def.get("categories", []) \
			and "magical" in def.get("categories", []):
		errs.append("%s: an innate status is a creature's nature, not magic: not both 'innate' and 'magical'" % where)
	if def.has("scope") and not def["scope"] in SCOPES:
		errs.append("%s: scope '%s' unknown (%s)" % [where, def["scope"], ", ".join(SCOPES)])

	if def.has("categories"):
		if typeof(def["categories"]) != TYPE_ARRAY:
			errs.append("%s: 'categories' must be a list" % where)
		else:
			for c in def["categories"]:
				if not is_status_category(c):
					errs.append("%s: unknown category '%s' (approved: %s, or elemental.<element>)"
						% [where, c, ", ".join(STATUS_CATEGORIES)])

	if def.has("duration"):
		var d = def["duration"]
		if typeof(d) != TYPE_DICTIONARY:
			errs.append("%s: 'duration' must be {kind, base?}" % where)
		else:
			for k in d:
				if not k in ["kind", "base"]:
					errs.append("%s: duration has unknown key '%s'" % [where, k])
			if not d.get("kind", null) in DURATION_KINDS:
				errs.append("%s: duration kind '%s' unknown (%s)"
					% [where, d.get("kind", null), ", ".join(DURATION_KINDS)])
			if d.has("base") and not _is_number(d["base"]):
				errs.append("%s: duration base must be a number" % where)

	if def.has("stacking"):
		var st = def["stacking"]
		if typeof(st) != TYPE_DICTIONARY:
			errs.append("%s: 'stacking' must be {mode, max?}" % where)
		else:
			for k in st:
				if not k in ["mode", "max", "grow"]:
					errs.append("%s: stacking has unknown key '%s'" % [where, k])
			if not st.get("mode", null) in STACKING_MODES:
				errs.append("%s: stacking mode '%s' unknown (%s)"
					% [where, st.get("mode", null), ", ".join(STACKING_MODES)])
			if st.has("max") and not _is_number(st["max"]):
				errs.append("%s: stacking max must be a number" % where)
			if st.has("grow"):
				_validate_grow(st, where, errs)

	if def.has("upkeep"):
		_validate_upkeep(def["upkeep"], where, errs)

	if def.has("flags"):
		if typeof(def["flags"]) != TYPE_ARRAY:
			errs.append("%s: 'flags' must be a list" % where)
		else:
			for f in def["flags"]:
				if typeof(f) != TYPE_STRING:
					errs.append("%s: a flag must be a string" % where)
				elif f.begins_with(IMMUNE_FLAG_PREFIX):
					if f.length() == IMMUNE_FLAG_PREFIX.length():
						errs.append("%s: flag 'immune:' names nothing" % where)
				elif not f in FLAGS:
					errs.append("%s: unknown flag '%s' (approved: %s, or immune:<...>)"
						% [where, f, ", ".join(FLAGS)])

	if def.has("while_active"):
		if typeof(def["while_active"]) != TYPE_ARRAY:
			errs.append("%s: 'while_active' must be a list of effects" % where)
		else:
			errs.append_array(validate_list(def["while_active"], where + ".while_active"))
			_validate_while_active(def["while_active"], where, errs)

	if def.has("periodic"):
		var per = def["periodic"]
		if typeof(per) != TYPE_DICTIONARY or typeof(per.get("effects", null)) != TYPE_ARRAY:
			errs.append("%s: 'periodic' must be an object with an 'effects' list" % where)
		else:
			if per.has("when") and not per["when"] in PERIODIC_WHEN:
				errs.append("%s: periodic when '%s' unknown (%s)"
					% [where, per["when"], ", ".join(PERIODIC_WHEN)])
			errs.append_array(validate_list(per["effects"], where + ".periodic.effects"))

	if def.has("triggers"):
		if typeof(def["triggers"]) != TYPE_ARRAY:
			errs.append("%s: 'triggers' must be a list" % where)
		else:
			for i in def["triggers"].size():
				var t = def["triggers"][i]
				var label := "%s.triggers[%d]" % [where, i]
				if typeof(t) != TYPE_DICTIONARY:
					errs.append("%s: a trigger must be an object" % label)
					continue
				_validate_trigger(t, label, errs)

	if def.has("save"):
		var sv = def["save"]
		if typeof(sv) != TYPE_DICTIONARY:
			errs.append("%s: 'save' must be {stat, dc, when}" % where)
		else:
			for k in sv:
				if not k in ["stat", "dc", "when"]:
					errs.append("%s: save has unknown key '%s'" % [where, k])
			if not String(sv.get("stat", "")).to_lower() in SaveSystem.ATTRIBUTES:
				errs.append("%s: save stat '%s' is not an attribute" % [where, sv.get("stat", "")])
			if not _is_number(sv.get("dc", null)):
				errs.append("%s: save needs a number 'dc'" % where)
			if not sv.get("when", null) in SAVE_WHEN:
				errs.append("%s: save when '%s' unknown (%s)"
					% [where, sv.get("when", null), ", ".join(SAVE_WHEN)])

	if def.has("spread"):
		var sp = def["spread"]
		if typeof(sp) != TYPE_DICTIONARY:
			errs.append("%s: 'spread' must be {to, reach?, chance, when}" % where)
		else:
			for k in sp:
				if not k in ["to", "reach", "chance", "when", "needs"]:
					errs.append("%s: spread has unknown key '%s'" % [where, k])
			if sp.has("needs") and not StatusOps.is_tag(str(sp["needs"])):
				errs.append("%s: spread needs '%s', which is not a status tag" % [where, sp["needs"]])
			if not sp.get("to", null) in SPREAD_TO:
				errs.append("%s: spread to '%s' unknown (%s)" % [where, sp.get("to", null), ", ".join(SPREAD_TO)])
			if not sp.get("when", null) in SPREAD_WHEN:
				errs.append("%s: spread when '%s' unknown (%s)"
					% [where, sp.get("when", null), ", ".join(SPREAD_WHEN)])
			var c = sp.get("chance", null)
			if not _is_number(c) or c < 0 or c > 100:
				errs.append("%s: spread chance must be a number from 0 to 100" % where)
			if sp.has("reach") and not (_is_number(sp["reach"]) and sp["reach"] >= 1):
				errs.append("%s: spread reach must be a number of tiles, 1 or more" % where)

	if def.has("cleared_by"):
		_validate_cleared_by(def["cleared_by"], where, errs)

	if def.has("cured_by"):
		var cures = def["cured_by"]
		if typeof(cures) != TYPE_ARRAY or cures.is_empty():
			errs.append("%s: 'cured_by' must be a non-empty list" % where)
		else:
			for cure in cures:
				if typeof(cure) != TYPE_DICTIONARY or cure.size() != 1 or not cure.keys()[0] in CURED_BY_KINDS:
					errs.append("%s: each cured_by entry is {\"damage\": type} or {\"status\": name}" % where)
				elif cure.has("damage"):
					_validate_damage_type(cure["damage"], where + ".cured_by", errs)
				elif not _status_error(str(cure["status"])).is_empty():
					errs.append("%s: cured_by status '%s' is not a status" % [where, cure["status"]])

	return errs


## The rules only `while_active` has. Its effects are held for as long as the
## status lasts and released by the status's id from the CARRIER when it ends
## (CombatManager._end_status), so each one must be something that can be
## released from there:
##   * a `modify` (any other op would fire once, at application, and then
##     never again: put it in a trigger or `periodic` instead);
##   * on the carrier: no `to`, or `to: "target"` (a hold put on anyone else
##     would stay until the end of the fight);
##   * in a lasting mode, and not on a resource or pressure (those act once);
##   * no two holds on the same value, counting group members: they would
##     share the status's id, and the second would silently replace the first.
static func _validate_while_active(list: Array, where: String, errs: Array[String]) -> void:
	var held: Dictionary = {}   # expanded value -> index of the effect holding it
	for i in list.size():
		var e = list[i]
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var label := "%s.while_active[%d]" % [where, i]
		var op: String = str(e.get("op", ""))
		if op != "modify":
			errs.append("%s: while_active holds modify effects only; a '%s' fires once (use a trigger or periodic)"
				% [label, op])
			continue
		if e.has("to") and e["to"] != "target":
			errs.append("%s: a while_active effect holds on the carrier; 'to' must be \"target\" or left out, not '%s'"
				% [label, e["to"]])
		var mode: String = str(e.get("mode", ""))
		if not mode in LASTING_MODES:
			errs.append("%s: mode '%s' is instant, not lasting (%s)"
				% [label, mode, ", ".join(LASTING_MODES)])
		var value: String = str(e.get("value", ""))
		if value.get_slice(".", 0) in INSTANT_NAMESPACES:
			errs.append("%s: %s acts once and cannot be held; put it in a trigger or periodic"
				% [label, value])
			continue
		if not mode in HOLD_MODES or not is_value_path(value):
			continue
		# Two holds on one value with different `if`s both stand (Backstab's
		# crit from behind and from the flank); the same `if` would replace.
		for member in ValuePaths.expand(value):
			var key: String = member + "|" + str(e.get("if", []))
			if held.has(key):
				errs.append("%s: %s is already held by while_active[%d]; two holds of one status on one value replace each other"
					% [label, member, held[key]])
			else:
				held[key] = i


## `stacking.grow`: {on, by, if?}. Each time the owner's trigger `on` fires,
## the status gains `by` stacks (up to `max`). Only a `stack` status has stacks.
static func _validate_grow(st: Dictionary, where: String, errs: Array[String]) -> void:
	var g = st["grow"]
	if typeof(g) != TYPE_DICTIONARY:
		errs.append("%s: stacking grow must be {on, by, if?}" % where)
		return
	for k in g:
		if not k in ["on", "by", "if"]:
			errs.append("%s: stacking grow has unknown key '%s'" % [where, k])
	if st.get("mode", null) != "stack":
		errs.append("%s: only a stacking mode 'stack' can grow" % where)
	if not g.get("on", null) in STATUS_TRIGGERS or g.get("on", null) == "expire":
		errs.append("%s: stacking grow on '%s' unknown (%s, not expire)"
			% [where, g.get("on", null), ", ".join(STATUS_TRIGGERS)])
	if not (_is_number(g.get("by", null)) and g["by"] >= 1):
		errs.append("%s: stacking grow by must be a number, 1 or more" % where)
	if g.has("if"):
		if typeof(g["if"]) != TYPE_ARRAY:
			errs.append("%s: stacking grow 'if' must be a list of conditions" % where)
		else:
			for cond in g["if"]:
				var msg := _condition_error(cond)
				if not msg.is_empty():
					errs.append("%s: grow %s" % [where, msg])


## `upkeep`: {mana|stamina|hp: n, per: "turn"}, at least one cost.
static func _validate_upkeep(u, where: String, errs: Array[String]) -> void:
	if typeof(u) != TYPE_DICTIONARY:
		errs.append("%s: 'upkeep' must be {mana|stamina|hp: n, per: \"turn\"}" % where)
		return
	var costs := 0
	for k in u:
		if k == "per":
			if not u[k] in UPKEEP_PER:
				errs.append("%s: upkeep per '%s' unknown (%s)" % [where, u[k], ", ".join(UPKEEP_PER)])
		elif k in UPKEEP_RESOURCES:
			costs += 1
			if not (_is_number(u[k]) and u[k] > 0):
				errs.append("%s: upkeep %s must be a number above 0" % [where, k])
		else:
			errs.append("%s: upkeep has unknown key '%s' (%s, per)" % [where, k, ", ".join(UPKEEP_RESOURCES)])
	if costs == 0:
		errs.append("%s: upkeep names no cost (%s)" % [where, ", ".join(UPKEEP_RESOURCES)])
	if not u.has("per"):
		errs.append("%s: upkeep needs per: \"turn\"" % where)


## One entry of a status's `triggers`.
static func _validate_trigger(t: Dictionary, label: String, errs: Array[String]) -> void:
	for k in t:
		if not k in TRIGGER_FIELDS:
			errs.append("%s: unknown trigger field '%s' (approved: %s)" % [label, k, ", ".join(TRIGGER_FIELDS)])
	var on = t.get("on", null)
	if not on in STATUS_TRIGGERS:
		errs.append("%s: unknown trigger '%s' (approved: %s)"
			% [label, on, ", ".join(STATUS_TRIGGERS)])
	if t.has("chance") and (not _is_number(t["chance"]) or t["chance"] < 0 or t["chance"] > 100):
		errs.append("%s: trigger chance must be a number from 0 to 100" % label)
	if t.has("consume") and typeof(t["consume"]) != TYPE_BOOL:
		errs.append("%s: trigger consume must be true or false" % label)
	if t.has("radius") and not (_is_number(t["radius"]) and t["radius"] >= 1):
		errs.append("%s: trigger radius must be a number of tiles, 1 or more" % label)
	if t.has("if"):
		if typeof(t["if"]) != TYPE_ARRAY:
			errs.append("%s: 'if' must be a list of conditions" % label)
		else:
			for cond in t["if"]:
				var msg := _condition_error(cond)
				if not msg.is_empty():
					errs.append("%s: %s" % [label, msg])
	if t.has("reach"):
		if not on in REACH_TRIGGERS:
			errs.append("%s: a '%s' trigger takes no reach (%s do)" % [label, on, ", ".join(REACH_TRIGGERS)])
		var r = t["reach"]
		if not (typeof(r) == TYPE_STRING and r == "weapon") and not (_is_number(r) and r >= 1):
			errs.append("%s: reach must be a number of tiles or \"weapon\"" % label)
	if t.has("limit"):
		var lim = t["limit"]
		if typeof(lim) != TYPE_DICTIONARY:
			errs.append("%s: 'limit' must be {per, count, once_per_source?}" % label)
		else:
			for k in lim:
				if not k in ["per", "count", "once_per_source"]:
					errs.append("%s: limit has unknown key '%s'" % [label, k])
			if not lim.get("per", null) in LIMIT_PER:
				errs.append("%s: limit per '%s' unknown (%s)" % [label, lim.get("per", null), ", ".join(LIMIT_PER)])
			if not (_is_number(lim.get("count", null)) and lim["count"] >= 1):
				errs.append("%s: limit count must be a number, 1 or more" % label)
			if lim.has("once_per_source") and typeof(lim["once_per_source"]) != TYPE_BOOL:
				errs.append("%s: limit once_per_source must be true or false" % label)
	if t.has("effects"):
		if typeof(t["effects"]) != TYPE_ARRAY:
			errs.append("%s: 'effects' must be a list" % label)
		else:
			errs.append_array(validate_list(t["effects"], label + ".effects", on in INTERCEPT_TRIGGERS))


## True when `c` is a status category: a STATUS_CATEGORIES name, or
## "elemental.<element>".
static func is_status_category(c) -> bool:
	if typeof(c) != TYPE_STRING:
		return false
	if c in STATUS_CATEGORIES:
		return true
	return c.begins_with(ELEMENTAL_CATEGORY_PREFIX) \
		and c.trim_prefix(ELEMENTAL_CATEGORY_PREFIX) in ELEMENTS


## Validate a list of effects, labelling each by index. `intercepting`: see
## validate().
static func validate_list(effects: Array, where: String, intercepting: bool = false) -> Array[String]:
	var errs: Array[String] = []
	for i in effects.size():
		var label := "%s[%d]" % [where, i]
		if typeof(effects[i]) != TYPE_DICTIONARY:
			errs.append("%s: an effect must be an object, got %s" % [label, type_string(typeof(effects[i]))])
			continue
		errs.append_array(validate(effects[i], label, intercepting))
	return errs


# ── Auras and zones ──────────────────────────────────────────────────────────
#
# An aura (auras.json) or a zone (zones.json) holds effects in lists named for
# WHEN they happen. In `while_inside`, a `modify` is READ-TIME: it is never
# applied, it is added up wherever the number is used (AuraSystem.contributions,
# from ValuePaths and Resistance), so walking out ends it with nothing to undo.
# That is why a read-time modify cannot roll (no chance, save or if: a number
# read fifty times a turn cannot roll fifty times) and reads only numbers that
# cannot loop back into the getter asking (a plain number, status.value or
# status.stacks, or a pct_of the recipient's own SHEET value).

## The keys an aura definition may have ("_" keys are comments).
## `scales_with_stacks` (stage 4): the aura's numbers multiply by its carrier
## status's stack count, as a status's own do (a mantra's field grows each
## turn of the chant). `line_of_sight`: it reaches only units the emitter can
## see.
## `one_source` (perks P1): a unit counts this aura once however many units
## around it emit it (No One Left Behind's leaders). An aura's modify may
## carry an `if`, judged on the unit inside it.
## Plain condition words an aura's or zone's `while_inside` `if` may hold: each
## is about the EMITTER's own equipment (AuraSystem._inside_if_met judges it
## there), as Phalanx Fighter's "with spear and shield" (perks P3 Task 7).
const EMITTER_CONDITIONS: Array[String] = ["wielding_sword", "wielding_axe", "wielding_mace",
	"wielding_spear", "wielding_dagger", "wielding_staff", "wielding_ranged", "wielding_shield",
	"unarmed"]

const AURA_FIELDS: Array[String] = [
	"name", "radius", "affects", "self_included", "invert_for_enemies", "while_inside",
	"scales_with_stacks", "line_of_sight", "one_source",
	# Perks P3 Task 7: "summons" — carried by each of the holder's summons
	# instead of the holder (AuraSystem.emitted_by), of `summon_school` only
	# when given.
	"worn_by", "summon_school",
]

## The keys a zone definition may have. The effect lists are on the second
## line. `cloud: true` marks a zone that Clear Air blows away.
const ZONE_FIELDS: Array[String] = [
	"name", "affects", "trap", "pair", "drift", "cloud", "hides_traps",
	"while_inside", "on_enter", "turn_start_inside", "turn_end_inside", "on_death_inside",
	"area", "duration",
]

## What a read-time modify may change, and how.
const READ_TIME_NAMESPACES: Array[String] = ["stat", "resist"]
const READ_TIME_MODES: Array[String] = ["fortify", "drain", "multiply"]

## Ops a `while_inside` list may fire each turn (aura) or each round (zone).
const PER_TURN_OPS: Array[String] = ["status", "heal", "damage"]

## The `to` a zone effect may carry, judged by the zone owner's team. An aura's
## effects carry none: whom they reach is the aura's `affects` and radius.
const ZONE_SELECTORS: Array[String] = ["allies_in_area", "enemies_in_area", "all_in_area"]

## The borrowed values a read-time modify may use.
const READ_TIME_BORROWS: Array[String] = ["status.value", "status.stacks", "kin_count", "allies.count"]


## Validate one spells.json entry in the migrated shape (spec 4.3). Empty
## means valid. A spell's map side is its `world_effects` (stage 5); an
## old block (LEGACY_SPELL_FIELDS) fails, since nothing reads it any more, and
## so does any other unknown key.
## A spell may carry a `save` that none of its effects read (23 do today).
static func validate_spell(spell: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in spell:
		if String(key).begins_with("_"):
			continue
		if key in LEGACY_SPELL_FIELDS:
			errs.append("%s: '%s' is an old spell block that nothing reads any more "
				% [where, key] + "(tools/migrate_spells.py turns it into effects)")
		elif not key in SPELL_FIELDS:
			errs.append("%s: unknown spell field '%s' (approved: %s)"
				% [where, key, ", ".join(SPELL_FIELDS)])

	if spell.has("cost"):
		var cost = spell["cost"]
		if typeof(cost) != TYPE_DICTIONARY:
			errs.append("%s: 'cost' must be an object like {\"mana\": 40}" % where)
		else:
			for k in cost:
				if not k in COST_FIELDS:
					errs.append("%s: unknown cost '%s' (approved: %s)" % [where, k, ", ".join(COST_FIELDS)])
			if cost.has("mana") and (not _is_number(cost["mana"]) or cost["mana"] < 0):
				errs.append("%s: cost.mana must be a number, 0 or more" % where)

	if spell.has("target"):
		_validate_target(spell["target"], where + ".target", errs)
	if spell.has("area"):
		_validate_area(spell["area"], where + ".area", errs)
	if spell.has("delivery"):
		_validate_delivery(spell["delivery"], where + ".delivery", errs)
		# What each kind needs of the spell's aim.
		var kind: String = str(spell["delivery"].get("kind", "instant")) if typeof(spell["delivery"]) == TYPE_DICTIONARY else ""
		var aim: String = str(spell.get("target", {}).get("type", ""))
		if kind in ["bolt", "touch"] and aim != "single":
			errs.append("%s.delivery: a %s needs a single target, not '%s'" % [where, kind, aim])
		if kind == "beam" and str(spell.get("area", {}).get("shape", "")) != "line":
			errs.append("%s.delivery: a beam needs a line area" % where)
	if spell.has("duration"):
		_validate_spell_duration(spell["duration"], where + ".duration", errs)

	var has_save: bool = spell.has("save")
	if has_save:
		_validate_spell_save(spell["save"], where + ".save", errs)

	if spell.has("world_effects"):
		if typeof(spell["world_effects"]) != TYPE_ARRAY:
			errs.append("%s: 'world_effects' must be a list" % where)
		else:
			for i in spell["world_effects"].size():
				errs.append_array(validate(spell["world_effects"][i], "%s.world_effects[%d]" % [where, i]))

	if spell.has("effects"):
		var effects = spell["effects"]
		if typeof(effects) != TYPE_ARRAY:
			errs.append("%s: 'effects' must be a list" % where)
		else:
			var ctx: int = SPELL_SAVE if has_save else SPELL_NO_SAVE
			for i in effects.size():
				var label := "%s.effects[%d]" % [where, i]
				if typeof(effects[i]) != TYPE_DICTIONARY:
					errs.append("%s: an effect must be an object" % label)
				else:
					errs.append_array(validate(effects[i], label, false, ctx))
					# The cast adds the spellpower bonus to a spell's damage
					# (SpellPipeline.damage), so its amount is the bare base.
					var amount = effects[i].get("amount", null)
					if effects[i].get("op") == "damage" and typeof(amount) == TYPE_DICTIONARY \
							and amount.has("per_spellpower"):
						errs.append("%s: a spell's damage amount is the bare base; the cast " % label
							+ "adds the spellpower bonus itself, so per_spellpower would count it twice")
	return errs


## A spell's `target` block: type, eligible and range, plus the UI hints.
static func _validate_target(t, where: String, errs: Array[String]) -> void:
	if typeof(t) != TYPE_DICTIONARY:
		errs.append("%s: must be an object" % where)
		return
	for k in t:
		if not k in TARGET_FIELDS:
			errs.append("%s: unknown target field '%s' (approved: %s)" % [where, k, ", ".join(TARGET_FIELDS)])
	if not t.has("type"):
		errs.append("%s: needs a 'type'" % where)
	elif not t["type"] in TARGET_TYPES:
		errs.append("%s: unknown target type '%s' (approved: %s)" % [where, t["type"], ", ".join(TARGET_TYPES)])
	if t.has("eligible") and not t["eligible"] in TARGET_ELIGIBLE:
		errs.append("%s: unknown eligible '%s' (approved: %s)" % [where, t["eligible"], ", ".join(TARGET_ELIGIBLE)])
	if t.has("range"):
		var r = t["range"]
		if not (_is_number(r) and r >= 0) and not (typeof(r) == TYPE_STRING and r in TARGET_RANGE_WORDS):
			errs.append("%s: range must be a number of tiles or one of %s" % [where, ", ".join(TARGET_RANGE_WORDS)])
	if t.has("aim_holds") and not t["aim_holds"] in TARGET_AIM_HOLDS:
		errs.append("%s: aim_holds must be one of %s" % [where, ", ".join(TARGET_AIM_HOLDS)])
	if t.has("map"):
		var m = t["map"]
		if typeof(m) != TYPE_DICTIONARY or not str(m.get("aim", "")) in MAP_AIMS:
			errs.append("%s: map must be {aim: %s, range?}" % [where, "|".join(MAP_AIMS)])


## An `area` block (a spell's, or a zone's): shape, size, origin, width.
## Used for zones too, so it reports only; the caller says where.
static func _validate_area(a, where: String, errs: Array[String]) -> void:
	if typeof(a) != TYPE_DICTIONARY:
		errs.append("%s: must be an object" % where)
		return
	for k in a:
		if not k in AREA_FIELDS:
			errs.append("%s: unknown area field '%s' (approved: %s)" % [where, k, ", ".join(AREA_FIELDS)])
	if not a.has("shape"):
		errs.append("%s: needs a 'shape'" % where)
	elif not a["shape"] in AREA_SHAPES:
		errs.append("%s: unknown area shape '%s' (approved: %s)" % [where, a["shape"], ", ".join(AREA_SHAPES)])
	if a.has("size"):
		var sz = a["size"]
		if not _is_number(sz) and not (typeof(sz) == TYPE_STRING and sz in AREA_SIZE_WORDS):
			errs.append("%s: size must be a number or %s" % [where, ", ".join(AREA_SIZE_WORDS)])
	if a.has("origin") and not a["origin"] in AREA_ORIGINS:
		errs.append("%s: unknown origin '%s' (approved: %s)" % [where, a["origin"], ", ".join(AREA_ORIGINS)])
	if a.has("width") and not _is_number(a["width"]):
		errs.append("%s: width must be a number" % where)
	if a.has("safe_center") and typeof(a["safe_center"]) != TYPE_BOOL:
		errs.append("%s: safe_center must be true or false" % where)


## A spell's (or zone's) `duration`: turns, or one of DURATION_WORDS.
## A spell's `delivery` (spec 4.5, stage 3c): its `kind` and its `propagation`.
##   instant  (the default) it simply happens to its target(s)
##   bolt     it flies from the caster toward the aimed tile: the first unit
##            on the way takes it, friend or foe, and a wall or a standing
##            obstacle stops it (single-target spells)
##   beam     a line spell that stops at the first wall or standing obstacle
##   touch    single target, in reach of the caster's hand (range 1)
## A projectile that stays on the field is a summon with a `mover` (Ball
## Lightning), not a delivery kind.
const DELIVERY_FIELDS: Array[String] = ["kind", "propagation"]
const DELIVERY_KINDS: Array[String] = ["instant", "bolt", "beam", "touch"]
##   chain    {count, range, falloff}: after the first target, it jumps to the
##            nearest other enemy within `range` of the last one hit, `count`
##            times (a number or {base, per_spellpower}), each jump `falloff`
##            weaker (0.15: 15% less damage per jump)
##   cascade  {on: "kill", max, range}: each target it kills sends the whole
##            spell on to the nearest enemy within `range`, `max` times
##   pierce   {count}: a bolt passes through its first unit and strikes up to
##            `count` more further along its line
##   bounce   {count, range}: from where it lands it ricochets `count` times,
##            each to the nearest unit (either side) within `range` that it can
##            see and has not struck
##   split    {count, spread, power}: where it lands, `count` shards strike
##            units within `spread` tiles at `power` (0.5: half damage)
##   linger   {zone, turns}: where it lands (a beam: its whole path) is left
##            a zone for `turns` rounds
##   return   true: it comes back to the caster, striking every unit on the
##            way back
## `cleave` (stage 5): up to `count` more units beside the one first struck,
## on its side, at `power` (a spell's splash of steel, an axe's sweep).
const PROPAGATIONS: Array[String] = ["chain", "cascade", "pierce", "bounce", "split",
	"linger", "return", "cleave"]
## The kinds a weapon blow can carry (an `applies_to` naming `attack` or a
## `weapon_type`): the others need a spell (a cascade re-casts it, a linger
## leaves its zone, a return flies back).
const ATTACK_PROPAGATIONS: Array[String] = ["chain", "pierce", "bounce", "split", "cleave"]
const PROPAGATION_FIELDS: Dictionary = {
	"chain": ["count", "range", "falloff"],
	"cascade": ["on", "max", "range"],
	"pierce": ["count"],
	"bounce": ["count", "range"],
	"split": ["count", "spread", "power"],
	"linger": ["zone", "turns"],
	"cleave": ["count", "power"],
}
## The numbers a `propagation.<kind>.<field>` value path may name, so a status
## or item can change them (a modify with `applies_to`: "+1 chain to
## lightning spells").
const PROPAGATION_NUMBERS: Dictionary = {
	"chain": ["count", "range", "falloff"],
	"cascade": ["max", "range"],
	"pierce": ["count"],
	"bounce": ["count", "range"],
	"split": ["count", "spread", "power"],
	"linger": ["turns"],
	"cleave": ["count", "power"],
}
## What a propagation starts from when a hold grants one the spell lacks.
const PROPAGATION_DEFAULTS: Dictionary = {
	"chain": {"count": 0, "range": 3, "falloff": 0.15},
	"cascade": {"on": "kill", "max": 0, "range": 3},
	"pierce": {"count": 0},
	"bounce": {"count": 0, "range": 3},
	"split": {"count": 0, "spread": 1, "power": 0.5},
	"cleave": {"count": 0, "power": 0.5},
}
const CASCADE_ON: Array[String] = ["kill"]
## What a modify's `applies_to` may filter on: a spell school, a spell tag,
## or its delivery kind. It is read where a spell is in play, so it may narrow
## only a value read there: a propagation number, or one of APPLIES_TO_STATS.
## `attack` (true) and `weapon_type` (stage 5) narrow a propagation number to
## weapon blows instead (every blow, or with that weapon type); a hold with
## neither reaches spells only.
## Perks P1: `damage_type` (the spell's), and `status` / `polarity`, which
## narrow a stat.status_turns hold to the statuses it lengthens.
const APPLIES_TO_KEYS: Array[String] = ["school", "tag", "delivery", "attack", "weapon_type",
	"damage_type", "status", "polarity",
	# Perks P3: a status category (control, mental ...), for status_turns(_taken).
	"category"]
const APPLIES_TO_STATS: Array[String] = ["stat.mana_cost_pct", "stat.spellpower_pct",
	"stat.spell_damage", "stat.spell_healing", "stat.status_turns", "stat.status_turns_taken",
	"stat.spell_range", "stat.spell_area", "stat.spell_dc", "stat.push_tiles",
	"stat.spell_splash", "stat.spell_splash_pct"]


static func _validate_delivery(d, where: String, errs: Array[String]) -> void:
	if typeof(d) != TYPE_DICTIONARY:
		errs.append("%s: must be an object {kind?, propagation?}" % where)
		return
	for k in d:
		if not k in DELIVERY_FIELDS:
			errs.append("%s: unknown key '%s' (approved: %s)" % [where, k, ", ".join(DELIVERY_FIELDS)])
	if d.has("kind") and not d["kind"] in DELIVERY_KINDS:
		errs.append("%s: kind '%s' is not built (%s)" % [where, d["kind"], ", ".join(DELIVERY_KINDS)])
	var prop = d.get("propagation", {})
	if typeof(prop) != TYPE_DICTIONARY:
		errs.append("%s: propagation must be an object" % where)
		return
	for k in prop:
		if not k in PROPAGATIONS:
			errs.append("%s: propagation '%s' is not built (%s)" % [where, k, ", ".join(PROPAGATIONS)])
	for kind in prop:
		if not kind in PROPAGATIONS:
			continue
		var p = prop[kind]
		if kind == "return":
			if typeof(p) != TYPE_BOOL:
				errs.append("%s: return must be true or false" % where)
			continue
		if typeof(p) != TYPE_DICTIONARY:
			errs.append("%s: %s must be an object (%s)" % [where, kind, ", ".join(PROPAGATION_FIELDS[kind])])
			continue
		for k in p:
			if not k in PROPAGATION_FIELDS[kind]:
				errs.append("%s: %s has unknown key '%s'" % [where, kind, k])
		for k in PROPAGATION_NUMBERS.get(kind, []):
			if not p.has(k):
				continue
			var n = p[k]
			var grows: bool = typeof(n) == TYPE_DICTIONARY and n.has("base") and _is_number(n["base"]) \
				and _is_number(n.get("per_spellpower", 0))
			if not (_is_number(n) or (grows and k == "count")):
				errs.append("%s: %s.%s must be a number%s" % [where, kind, k,
					" or {base, per_spellpower}" if k == "count" else ""])
		if kind == "cascade" and not p.get("on", null) in CASCADE_ON:
			errs.append("%s: cascade on '%s' unknown (%s)" % [where, p.get("on", null), ", ".join(CASCADE_ON)])
		if kind == "linger":
			if not Zone.exists(str(p.get("zone", ""))):
				errs.append("%s: linger zone '%s' is not in zones.json" % [where, p.get("zone", "")])
		if p.has("falloff") and _is_number(p["falloff"]) and (p["falloff"] < 0 or p["falloff"] >= 1):
			errs.append("%s: chain falloff must be a number from 0 to below 1" % where)


# ── Upgrades and sheet modifies (stage 4) ───────────────────────────────────

## An upgrade (upgrades.json), a lasting gain a character owns:
##   effects       modifies the character sheet sums (validate_sheet_modifies):
##                 counted everywhere, in a fight or out of one
##   while_active, triggers   what it does in a fight, as an `upgrade:<id>`
##                 status built at its start (CombatManager.prepare_unit_for_combat)
##   unlocks       what it opens up (UNLOCKS)
const UPGRADE_FIELDS: Array[String] = ["name", "description", "category", "requirements",
	"rarity", "effects", "while_active", "triggers", "unlocks", "notes"]
const UNLOCKS: Array[String] = ["manual_deployment",
	# Perks P1: a camp activity or a shop option only the owner may use.
	"camp:scout_ahead", "camp:guided_practice", "camp:reinforce", "camp:inspiring_sermon",
	"shop:investment",
	# Perks P1: the examine window shows a foe's resistances.
	"examine:resistances",
	# Perks P1: brewing weapon coatings at camp; field surgery that treats
	# every wound; a camp nobody disturbs; a full rest that leaves the party
	# primed for the next fight (Well Rested's boons).
	"camp:brew_coatings", "camp:surgery_all", "camp:safe_campsite", "rest:well_rested"]
## An unlock may also name a map movement ability: "movement:<ability>"
## (MapManager.refresh_movement_abilities; surefoot_<ground>, flight,
## water_walking ...).
const UNLOCK_PREFIXES: Array[String] = ["movement:"]


static func is_unlock(what: String) -> bool:
	if what in UNLOCKS:
		return true
	for prefix in UNLOCK_PREFIXES:
		if what.begins_with(prefix) and what.length() > prefix.length():
			return true
	return false


## Conditions a sheet modify's `if` may carry: the ones the character sheet
## alone answers (what is worn), so a lasting modify can depend on them.
## CharacterSystem.sheet_condition_met judges them. Any live condition (moved
## this turn, a target's state) belongs in a fight hold instead.
const SHEET_CONDITIONS: Array[String] = ["wearing_heavy_armor"]


## A list of modifies a character sheet sums (an upgrade's or a trait's
## `effects`): CharacterSystem.update_derived_stats reads them. Each is a
## modify of an attribute, a skill, a resistance or a derived stat
## (CombatStats.DERIVED), fortify or drain; a derived stat may also multiply.
## `allow_pressure`: a trait's `pressure.` modifies, which move the emotional
## baseline when it is gained and back when it is lost.
static func validate_sheet_modifies(list, where: String, errs: Array[String],
		allow_pressure: bool = false) -> void:
	if typeof(list) != TYPE_ARRAY:
		errs.append("%s: 'effects' must be a list of modifies" % where)
		return
	for i in list.size():
		var e = list[i]
		var at := "%s.effects[%d]" % [where, i]
		if typeof(e) != TYPE_DICTIONARY or str(e.get("op", "")) != "modify":
			errs.append("%s: a sheet effect must be a modify" % at)
			continue
		var value: String = str(e.get("value", ""))
		var ns: String = value.get_slice(".", 0)
		var name: String = value.get_slice(".", 1)
		var mode: String = str(e.get("mode", ""))
		# A sheet `if`: conditions the sheet alone answers (SHEET_CONDITIONS).
		if e.has("if"):
			if typeof(e["if"]) != TYPE_ARRAY:
				errs.append("%s: a sheet modify's 'if' is a list" % at)
			else:
				for c in e["if"]:
					if not str(c) in SHEET_CONDITIONS:
						errs.append("%s: '%s' is not a sheet condition (%s); a live condition belongs in while_active"
							% [at, c, ", ".join(SHEET_CONDITIONS)])
		if not _is_number(e.get("amount", null)):
			errs.append("%s: a sheet modify's amount is a number" % at)
		if ns == "stat":
			if not name in CombatStats.DERIVED:
				errs.append("%s: '%s' is not a derived stat (CombatStats.DERIVED)" % [at, name])
			if not mode in ["fortify", "drain", "multiply"]:
				errs.append("%s: mode '%s' on a sheet stat (fortify, drain, multiply)" % [at, mode])
		elif ns in ["attribute", "skill", "resist"] or (allow_pressure and ns == "pressure"):
			var msg := _value_path_error(value)
			if not msg.is_empty():
				errs.append("%s: %s" % [at, msg])
			if not mode in ["fortify", "drain"]:
				errs.append("%s: mode '%s' on a sheet %s (fortify, drain)" % [at, mode, ns])
		elif ns == "world":
			# Stage 5: a member's world numbers (CharacterSystem.world_value).
			var wmsg := _value_path_error(value)
			if not wmsg.is_empty():
				errs.append("%s: %s" % [at, wmsg])
			if not mode in MODES_BY_NAMESPACE["world"]:
				errs.append("%s: mode '%s' on a world value (%s)" % [at, mode, ", ".join(MODES_BY_NAMESPACE["world"])])
		else:
			errs.append("%s: '%s' is not something a sheet sums" % [at, value])


static func validate_upgrade(up: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in up:
		if not key in UPGRADE_FIELDS:
			errs.append("%s: unknown upgrade field '%s'" % [where, key])
	if up.has("effects"):
		validate_sheet_modifies(up["effects"], where, errs)
	var fight: Dictionary = {"name": "upgrade"}
	for k in ["while_active", "triggers"]:
		if up.has(k):
			fight[k] = up[k]
	if fight.size() > 1:
		errs.append_array(validate_status(fight, where))
	for u in up.get("unlocks", []):
		if not is_unlock(str(u)):
			errs.append("%s: unknown unlock '%s' (%s)" % [where, u, ", ".join(UNLOCKS)])
	return errs


## A perk (perks.json `skill_perks` / `cross_perks`, perk normalization P1)
## is an effect container, as an upgrade is:
##   effects       sheet modifies (validate_sheet_modifies), summed everywhere
##   while_active, triggers, flags, aura   its fight side, the `perk:<id>`
##                 status CombatManager.prepare_unit_for_combat puts on every
##                 unit owning it, party and enemies alike
##   unlocks       what it opens up (UNLOCKS)
## The rest is what the perk screen reads (requirements, text).
const PERK_FIELDS: Array[String] = ["name", "description", "flavor", "is_mantra", "skill",
	"required_level", "requires_perks", "category", "requirements", "special_requirement",
	"required_attributes", "also_requires", "or_skill_requirements", "status",
	"effects", "while_active", "triggers", "flags", "aura", "unlocks", "notes",
	# Perks P2: an active perk's technique (validate_technique).
	"technique"]


## What a perk's fight status holds: the perk's own fight fields.
const PERK_FIGHT_FIELDS: Array[String] = ["while_active", "triggers", "flags", "aura"]


## A technique (perk normalization P2): an active perk's `technique`, cast
## through the spell pipeline (CombatManager.use_technique).
##   cost             {stamina, mana, hp}: paid when it goes off
##   target, area, save, effects, delivery   as a spell's
##   uses             {cooldown: turns | once_per_combat | once_per_turn}
##   action           standard (one action), free, or ends_turn
##   requires_weapon  true: a weapon of the perk's skill's type in hand
##   requires         conditions its user must meet to use it (a condition
##                    word or object, judged on the user): ["wielding_ranged"]
##   statuses         {key: a status definition}: the technique's own
##                    statuses, registered as "technique:<id>.<key>"
const TECHNIQUE_FIELDS: Array[String] = ["cost", "target", "area", "save", "effects", "delivery",
	"uses", "action", "requires_weapon", "statuses", "requires"]
const TECHNIQUE_COSTS: Array[String] = ["stamina", "mana", "hp"]
const TECHNIQUE_USES: Array[String] = ["cooldown", "once_per_combat", "once_per_turn"]
const TECHNIQUE_ACTIONS: Array[String] = ["standard", "free", "ends_turn"]


static func validate_technique(t: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in t:
		if not key in TECHNIQUE_FIELDS:
			errs.append("%s: unknown technique field '%s' (%s)" % [where, key, ", ".join(TECHNIQUE_FIELDS)])
	for k in t.get("cost", {}):
		if not k in TECHNIQUE_COSTS or not _is_number(t["cost"][k]) or t["cost"][k] < 0:
			errs.append("%s: technique cost '%s' must be one of %s, a number 0 or more" % [where, k, ", ".join(TECHNIQUE_COSTS)])
	for k in t.get("uses", {}):
		if not k in TECHNIQUE_USES:
			errs.append("%s: technique uses '%s' unknown (%s)" % [where, k, ", ".join(TECHNIQUE_USES)])
	if t.has("action") and not str(t["action"]) in TECHNIQUE_ACTIONS:
		errs.append("%s: technique action '%s' unknown (%s)" % [where, t["action"], ", ".join(TECHNIQUE_ACTIONS)])
	if t.has("requires_weapon") and typeof(t["requires_weapon"]) != TYPE_BOOL:
		errs.append("%s: requires_weapon is true or false" % where)
	if t.has("requires"):
		if typeof(t["requires"]) != TYPE_ARRAY:
			errs.append("%s: requires must be a list of conditions" % where)
		else:
			for cond in t["requires"]:
				var bad: String = _condition_error(cond)
				if bad != "":
					errs.append("%s: requires: %s" % [where, bad])
	for key in t.get("statuses", {}):
		var def = t["statuses"][key]
		if typeof(def) != TYPE_DICTIONARY:
			errs.append("%s: statuses.%s must be a status definition" % [where, key])
			continue
		var full: Dictionary = def.duplicate()
		full["name"] = "technique:%s.%s" % [where, key]
		errs.append_array(validate_status(full, "%s.statuses.%s" % [where, key]))
	# The rest is a spell's: checked as one.
	var as_spell: Dictionary = {}
	for k in ["target", "area", "save", "effects", "delivery"]:
		if t.has(k):
			as_spell[k] = t[k]
	errs.append_array(validate_spell(as_spell, where))
	return errs


static func validate_perk(perk: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	if perk.has("technique"):
		if typeof(perk["technique"]) != TYPE_DICTIONARY:
			errs.append("%s: 'technique' must be an object" % where)
		else:
			errs.append_array(validate_technique(perk["technique"], where + ".technique"))
	for key in perk:
		if not key in PERK_FIELDS:
			errs.append("%s: unknown perk field '%s'" % [where, key])
	if perk.has("effects"):
		validate_sheet_modifies(perk["effects"], where, errs)
	var fight: Dictionary = {"name": "perk"}
	for k in PERK_FIGHT_FIELDS:
		if perk.has(k):
			fight[k] = perk[k]
	if fight.size() > 1:
		errs.append_array(validate_status(fight, where))
	for u in perk.get("unlocks", []):
		if not is_unlock(str(u)):
			errs.append("%s: unknown unlock '%s' (%s)" % [where, u, ", ".join(UNLOCKS)])
	return errs


## A trait (traits.json): its `effects` are sheet modifies, `pressure.`
## allowed. The old keys are LEGACY_TRAIT_FIELDS.
const LEGACY_TRAIT_FIELDS: Array[String] = ["stat_modifiers", "skill_modifiers",
	"resistances", "pressure_modifiers",
	# Stage 5: world.food_use / world.rest_recovery modifies in `effects`.
	"food_multiplier", "rest_recovery_multiplier"]


static func validate_trait(t: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in LEGACY_TRAIT_FIELDS:
		if t.has(key):
			errs.append("%s: '%s' is retired (use effects)" % [where, key])
	if t.has("effects"):
		validate_sheet_modifies(t["effects"], where, errs, true)
	return errs


# ── Items (stage 4) ──────────────────────────────────────────────────────────

## What an item is and says about itself: its kind, its slot, its numbers
## (`stats`, `skill_bonuses`, the requirements and the generated-weapon
## fields), and the named handlers a few items keep (active_ability). Not
## effects. (A Damaru's rhythm, an Urumi's sweep and a Chakram's pass-through
## are triggers and propagation holds since the normalization loose ends.)
const ITEM_BASE_FIELDS: Array[String] = [
	"name", "type", "slot", "rarity", "weight", "value", "description", "material",
	"quality", "enchantment", "stats", "two_handed", "requirements", "abilities",
	"skill_bonuses", "element", "weapon_class", "durability", "max_durability",
	"set_pair", "supply_type", "supply_amount",
	"chod_cost_pct", "active_ability", "throw_mana_cost",
	"throw_base_damage", "throw_save_dc", "spell_id", "spell_bonus",
	"prosthetic_region", "prosthetic_mitigation", "damage", "accuracy", "skill",
	"gilding", "random_generate", "armor_pierce", "notes", "aura_value",
]
## What an item DOES, in the effect language:
##   targeting   who a consumable is used on (ITEM_TARGETINGS)
##   effects     what using it does (a consumable), resolved as a spell's are
##   area, range a thrown item's blast and reach (a bomb)
##   status      an inline status definition (no `name`): the item's own
##               lasting effect, registered as the anonymous status "item:<id>"
##   while_equipped, flags, triggers, aura   what wearing it does: the worn
##               item is a status for the fight ("worn:<slot>")
##   grants_statuses   named statuses worn equipment puts on its wearer
const ITEM_FIELDS: Array[String] = [
	"targeting", "effects", "area", "range", "status", "while_equipped", "flags",
	"triggers", "periodic", "aura", "grants_statuses",
	# Perks P2: what using it in a fight does, as an active perk's (a
	# Kangling's Chöd offering, a Phurba's throw): validate_technique.
	"technique",
]
## The old fields each stage 4 task retires, still read until it does.
const ITEM_PENDING_FIELDS: Array[String] = []
## Retired: nothing reads them, so an item carrying one fails.
const LEGACY_ITEM_FIELDS: Array[String] = ["effect", "passive", "resistances", "grants_status",
	"on_crit_status", "on_crit_duration", "passive_aura"]
const ITEM_TARGETINGS: Array[String] = ["self", "ally", "enemy", "ground"]


## Validate one items.json entry: its fields, its consumable effects, its
## inline status, and what wearing it does (checked as a status would be).
static func validate_item(item: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in item:
		if String(key).begins_with("_"):
			continue
		if key in LEGACY_ITEM_FIELDS:
			errs.append("%s: '%s' is an old item field nothing reads any more" % [where, key])
		elif not (key in ITEM_BASE_FIELDS or key in ITEM_FIELDS or key in ITEM_PENDING_FIELDS):
			errs.append("%s: unknown item field '%s'" % [where, key])
	if item.has("targeting") and not item["targeting"] in ITEM_TARGETINGS:
		errs.append("%s: targeting '%s' unknown (%s)" % [where, item["targeting"], ", ".join(ITEM_TARGETINGS)])
	if item.has("effects"):
		if typeof(item["effects"]) != TYPE_ARRAY:
			errs.append("%s: 'effects' must be a list" % where)
		else:
			errs.append_array(validate_list(item["effects"], where + ".effects"))
	if item.has("area"):
		_validate_area(item["area"], where + ".area", errs)
	if item.has("technique"):
		if typeof(item["technique"]) != TYPE_DICTIONARY:
			errs.append("%s: 'technique' must be an object" % where)
		else:
			errs.append_array(validate_technique(item["technique"], where + ".technique"))
	if item.has("range") and not (_is_number(item["range"]) and item["range"] >= 0):
		errs.append("%s: range must be a number of tiles" % where)
	if item.has("status"):
		if typeof(item["status"]) != TYPE_DICTIONARY or item["status"].has("name"):
			errs.append("%s: 'status' must be a status definition without a name" % where)
		else:
			var inline: Dictionary = item["status"].duplicate()
			inline["name"] = "item_status"
			errs.append_array(validate_status(inline, where + ".status"))
	var worn: Dictionary = {"name": "worn"}
	for k in ["flags", "triggers", "periodic", "aura"]:
		if item.has(k):
			worn[k] = item[k]
	if item.has("while_equipped"):
		worn["while_active"] = item["while_equipped"]
		# Wearing holds a value while worn; it never harms one for good.
		if typeof(item["while_equipped"]) == TYPE_ARRAY:
			for e in item["while_equipped"]:
				if typeof(e) == TYPE_DICTIONARY and str(e.get("op", "")) == "modify" \
						and not e.get("mode", "") in HOLD_MODES:
					errs.append("%s.while_equipped: mode '%s' is not a hold (%s)"
						% [where, e.get("mode", ""), ", ".join(HOLD_MODES)])
	if worn.size() > 1:
		errs.append_array(validate_status(worn, where))
	if item.has("grants_statuses"):
		if typeof(item["grants_statuses"]) != TYPE_ARRAY:
			errs.append("%s: grants_statuses must be a list of status names" % where)
		else:
			for s in item["grants_statuses"]:
				var msg := _status_error(str(s))
				if not msg.is_empty():
					errs.append("%s: grants_statuses: %s" % [where, msg])
	return errs


static func _validate_spell_duration(d, where: String, errs: Array[String]) -> void:
	if _is_number(d):
		if d < 0:
			errs.append("%s: duration cannot be negative" % where)
	elif not (typeof(d) == TYPE_STRING and d in DURATION_WORDS):
		errs.append("%s: duration must be a number or one of %s" % [where, ", ".join(DURATION_WORDS)])


## A spell's own `save`: {stat, tier, dc_stat}. The DC is built from the
## caster's `dc_stat`, Focus when it is left out (SpellPipeline.save).
## `dc` (perks P2): a fixed DC instead (a technique's number as the code had
## it, Crumbling Avalanche's 13), still raised by Ritual when it gates a status.
## `rolls`: how many times the recipient rolls it (Magnetism's two Charm saves).
const SPELL_SAVE_FIELDS: Array[String] = ["stat", "tier", "dc_stat", "dc", "rolls"]
static func _validate_spell_save(s, where: String, errs: Array[String]) -> void:
	if typeof(s) != TYPE_DICTIONARY:
		errs.append("%s: must be {stat, tier}" % where)
		return
	for k in s:
		if not k in SPELL_SAVE_FIELDS:
			errs.append("%s: unknown save field '%s' (approved: %s)" % [where, k, ", ".join(SPELL_SAVE_FIELDS)])
	if s.has("dc_stat") and not String(s["dc_stat"]).to_lower() in SAVE_STATS:
		errs.append("%s: save dc_stat '%s' is not an attribute (approved: %s)" % [where, s["dc_stat"], ", ".join(SAVE_STATS)])
	if not String(s.get("stat", "")).to_lower() in SAVE_STATS:
		errs.append("%s: save stat '%s' is not an attribute (approved: %s)" % [where, s.get("stat", ""), ", ".join(SAVE_STATS)])
	if s.has("tier") and not s["tier"] in SAVE_TIERS:
		errs.append("%s: save tier '%s' unknown (approved: %s)" % [where, s["tier"], ", ".join(SAVE_TIERS)])
	if s.has("dc") and (not _is_number(s["dc"]) or s.has("tier") or s.has("dc_stat")):
		errs.append("%s: save dc is a fixed number, instead of tier and dc_stat" % where)
	if s.has("rolls") and not (_is_number(s["rolls"]) and s["rolls"] >= 1):
		errs.append("%s: save rolls must be a number, 1 or more" % where)


## Validate one auras.json definition. Empty means valid.
static func validate_aura(def: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	for key in def:
		if not String(key).begins_with("_") and not key in AURA_FIELDS:
			errs.append("%s: unknown aura field '%s' (approved: %s)" % [where, key, ", ".join(AURA_FIELDS)])
	if def.has("affects") and not def["affects"] in AuraSystem.AFFECTS:
		errs.append("%s: aura affects '%s' unknown (%s)" % [where, def["affects"], ", ".join(AuraSystem.AFFECTS)])
	if def.has("radius") and not _is_number(def["radius"]):
		errs.append("%s: aura radius must be a number" % where)
	var effects = def.get("while_inside", [])
	if typeof(effects) != TYPE_ARRAY or effects.is_empty():
		errs.append("%s: an aura needs a non-empty 'while_inside' list of effects" % where)
		return errs
	for i in effects.size():
		var label := "%s.while_inside[%d]" % [where, i]
		var e = effects[i]
		if typeof(e) == TYPE_DICTIONARY and e.has("to"):
			errs.append("%s: an aura's effect has no 'to'; the aura's affects and radius decide" % label)
		_validate_inside_effect(e, label, errs)
	return errs


## Validate one zones.json definition. Empty means valid.
static func validate_zone(def: Dictionary, where: String) -> Array[String]:
	var errs: Array[String] = []
	var lists: int = 0
	for key in def:
		if not String(key).begins_with("_") and not key in ZONE_FIELDS:
			errs.append("%s: unknown zone field '%s' (approved: %s)" % [where, key, ", ".join(ZONE_FIELDS)])
	if def.has("affects") and not def["affects"] in Zone.AFFECTS:
		errs.append("%s: zone affects '%s' unknown (%s)" % [where, def["affects"], ", ".join(Zone.AFFECTS)])
	if def.has("drift") and not def["drift"] in Zone.DRIFTS:
		errs.append("%s: zone drift '%s' unknown" % [where, def["drift"]])
	if def.has("pair") and not def["pair"] in Zone.PAIR_ROLES:
		errs.append("%s: zone pair '%s' unknown" % [where, def["pair"]])
	if def.has("area"):
		_validate_area(def["area"], where + ".area", errs)
	if def.has("duration"):
		_validate_spell_duration(def["duration"], where + ".duration", errs)
	for trigger in Zone.TRIGGERS:
		if not def.has(trigger):
			continue
		var effects = def[trigger]
		if typeof(effects) != TYPE_ARRAY:
			errs.append("%s.%s must be a list of effects" % [where, trigger])
			continue
		lists += effects.size()
		for i in effects.size():
			var label := "%s.%s[%d]" % [where, trigger, i]
			var e = effects[i]
			if typeof(e) != TYPE_DICTIONARY:
				errs.append("%s: an effect must be an object" % label)
				continue
			var op: String = str(e.get("op", ""))
			if e.has("to") and not e["to"] in ZONE_SELECTORS:
				errs.append("%s: a zone effect's 'to' is one of %s" % [label, ", ".join(ZONE_SELECTORS)])
			if op in EffectResolver.POSITION_OPS and e.has("to"):
				errs.append("%s: a %s happens once at the tile; give the zone an 'affects' instead of a 'to'" % [label, op])
			if op == "summon" and e.get("from", "") == "corpse" and trigger != "on_death_inside":
				errs.append("%s: summon from 'corpse' only means something in on_death_inside" % label)
			if str(e.get("value", "")) == "stat.max_hp":
				# Max HP is pushed onto units by _refresh_aura_max_hp, which a
				# zone's placing, drifting and ending does not call, so a zone's
				# max HP would arrive and leave a move late. Refused until it does.
				errs.append("%s: a zone cannot change stat.max_hp (nothing refreshes it when the zone moves or ends)" % label)
			if trigger == "while_inside":
				_validate_inside_effect(e, label, errs)
				continue
			errs.append_array(validate(e, label))
			# Outside while_inside nobody would release a hold.
			if op == "modify" and str(e.get("mode", "")) in ["fortify", "drain", "set", "multiply"]:
				errs.append("%s: a lasting modify in %s would never be released; put it in while_inside" % [label, trigger])
	# A gate end does its work by being stepped on (pair: gate), so it may
	# carry no effects of its own.
	if lists == 0 and str(def.get("pair", "")) != "gate" and not bool(def.get("hides_traps", false)):
		errs.append("%s: a zone with no effects under any trigger does nothing" % where)
	return errs


## One effect of a `while_inside` list: a read-time modify, or a per-turn op.
static func _validate_inside_effect(e, label: String, errs: Array[String]) -> void:
	if typeof(e) != TYPE_DICTIONARY:
		errs.append("%s: an effect must be an object" % label)
		return
	var op: String = str(e.get("op", ""))
	if op != "modify":
		if not op in PER_TURN_OPS:
			errs.append("%s: while_inside fires %s each turn; '%s' is not one of them"
				% [label, ", ".join(PER_TURN_OPS), op])
			return
		errs.append_array(validate(e, label))
		return
	errs.append_array(validate(e, label))
	var ns: String = String(e.get("value", "")).get_slice(".", 0)
	if not ns in READ_TIME_NAMESPACES:
		errs.append("%s: a while_inside modify is read where the number is used, so it changes %s. values only"
			% [label, "/".join(READ_TIME_NAMESPACES)])
	if not str(e.get("mode", "")) in READ_TIME_MODES:
		errs.append("%s: a while_inside modify adds or multiplies (%s)" % [label, ", ".join(READ_TIME_MODES)])
	for k in ["chance", "save", "on_save", "scale", "bonus_vs", "cleared_by"]:
		if e.has(k):
			errs.append("%s: '%s' cannot work on a number that is read, not applied" % [label, k])
	# An `if` (perks P1) is judged on the unit inside, where the number is read:
	# object conditions only (a word about "the attack" has no attack there),
	# and the words about the emitter's own kit (EMITTER_CONDITIONS, perks P3).
	if e.has("if"):
		for c in (e["if"] if typeof(e["if"]) == TYPE_ARRAY else [e["if"]]):
			if typeof(c) != TYPE_DICTIONARY and not str(c) in EMITTER_CONDITIONS:
				errs.append("%s: a while_inside 'if' takes object conditions only, not '%s'" % [label, c])
	var m = e.get("amount", 0)
	if typeof(m) == TYPE_DICTIONARY:
		if m.has("from") and not str(m["from"]) in READ_TIME_BORROWS:
			errs.append("%s: a while_inside modify may borrow only %s" % [label, ", ".join(READ_TIME_BORROWS)])
		elif m.has("pct_of") and not str(m["pct_of"]).begins_with("target."):
			errs.append("%s: a while_inside pct_of reads the recipient's own sheet (target.<stat>)" % label)
		elif not m.has("from") and not m.has("pct_of"):
			errs.append("%s: a while_inside modify's amount is a number, a status borrow or a pct_of" % label)


## True when `path` is "<namespace>.<name>" with both parts approved.
static func is_value_path(path: String) -> bool:
	return _value_path_error(path).is_empty()


## Every creature tag the data uses, plus "boss" and "living". Read from the
## `tags` arrays anywhere in enemies/*.json and races.json, once, then cached.
static func creature_tags() -> Array[String]:
	if _creature_tags_loaded:
		return _creature_tags
	_creature_tags_loaded = true
	_creature_tags = BUILT_IN_CREATURE_TAGS.duplicate()
	var dir := DirAccess.open(ENEMY_DATA_DIR)
	if dir == null:
		push_error("EffectVocab: cannot open %s" % ENEMY_DATA_DIR)
	else:
		for file_name in dir.get_files():
			if file_name.ends_with(".json"):
				_collect_tags(_read_json(ENEMY_DATA_DIR + "/" + file_name))
	_collect_tags(_read_json(RACES_PATH))
	# A summon is a creature too (stage 4: a Lord of Death tends black summons).
	_collect_tags(_read_json("res://resources/data/summon_templates.json"))
	_creature_tags.sort()
	return _creature_tags


# ── Shared fields ────────────────────────────────────────────────────────────

static func _validate_shared(effect: Dictionary, where: String, errs: Array[String],
		spell_ctx: int = NOT_SPELL) -> void:
	if spell_ctx != NOT_SPELL and effect.has("save"):
		errs.append("%s: a spell's save is the spell's own 'save', not an effect's" % where)
	if effect.has("to") and not effect["to"] in SELECTORS:
		errs.append("%s: unknown 'to' '%s' (approved: %s)" % [where, effect["to"], ", ".join(SELECTORS)])

	if effect.has("nearest") and not (_is_number(effect["nearest"]) and effect["nearest"] >= 1):
		errs.append("%s: 'nearest' must be a number, 1 or more" % where)
	if effect.has("chance"):
		var c = effect["chance"]
		if not _is_number(c) or c < 0 or c > 100:
			errs.append("%s: 'chance' must be a number from 0 to 100, got %s" % [where, c])

	if effect.has("save"):
		var s = effect["save"]
		if typeof(s) != TYPE_DICTIONARY:
			errs.append("%s: 'save' must be {stat, tier} or {stat, dc}" % where)
		else:
			for k in s:
				if not k in SAVE_FIELDS:
					errs.append("%s: unknown save field '%s' (approved: %s)" % [where, k, ", ".join(SAVE_FIELDS)])
			if not String(s.get("stat", "")).to_lower() in SaveSystem.ATTRIBUTES:
				errs.append("%s: save stat '%s' is not an attribute" % [where, s.get("stat", "")])
			if s.has("dc_stat") and not String(s["dc_stat"]).to_lower() in SaveSystem.ATTRIBUTES:
				errs.append("%s: save dc_stat '%s' is not an attribute" % [where, s["dc_stat"]])
			if s.has("dc"):
				if s.has("tier"):
					errs.append("%s: a save has a 'tier' or a 'dc', not both" % where)
				if s.has("dc_stat"):
					errs.append("%s: a fixed 'dc' is not built on a dc_stat" % where)
				if not _is_number(s["dc"]):
					errs.append("%s: save dc must be a number" % where)
				if s.has("dc_drop_per_pass") and not _is_number(s["dc_drop_per_pass"]):
					errs.append("%s: save dc_drop_per_pass must be a number" % where)
			else:
				if s.has("dc_drop_per_pass"):
					errs.append("%s: dc_drop_per_pass needs a fixed 'dc'" % where)
				if not SaveSystem.TIERS.has(s.get("tier", "")):
					errs.append("%s: save tier '%s' unknown (known: %s)"
						% [where, s.get("tier", ""), ", ".join(SaveSystem.TIERS.keys())])
	if effect.has("on_save"):
		if not effect["on_save"] in ON_SAVE:
			errs.append("%s: 'on_save' must be one of %s" % [where, ", ".join(ON_SAVE)])
		if not effect.has("save") and spell_ctx != SPELL_SAVE:
			errs.append("%s: 'on_save' without a 'save'" % where)

	if effect.has("if"):
		if typeof(effect["if"]) != TYPE_ARRAY:
			errs.append("%s: 'if' must be a list of conditions" % where)
		else:
			for cond in effect["if"]:
				var msg := _condition_error(cond)
				if not msg.is_empty():
					errs.append("%s: %s" % [where, msg])

	if effect.has("scale"):
		_validate_scale(effect["scale"], where, errs)

	if effect.has("splash"):
		var sp = effect["splash"]
		if not _is_number(sp) or int(sp) < 1 or float(sp) != float(int(sp)):
			errs.append("%s: 'splash' is a whole number of tiles, 1 or more" % where)

	if effect.has("bonus_vs"):
		if typeof(effect["bonus_vs"]) != TYPE_DICTIONARY:
			errs.append("%s: 'bonus_vs' must map creature tag to multiplier" % where)
		else:
			for tag in effect["bonus_vs"]:
				if not tag in creature_tags():
					errs.append("%s: bonus_vs names unknown creature tag '%s'" % [where, tag])
				if not _is_number(effect["bonus_vs"][tag]):
					errs.append("%s: bonus_vs['%s'] must be a number" % [where, tag])

	if effect.has("cleared_by"):
		if effect.get("op") != "modify" or effect.get("mode") != "damage":
			errs.append("%s: 'cleared_by' is only valid on a modify with mode \"damage\"" % where)
		_validate_cleared_by(effect["cleared_by"], where, errs)


static func _validate_scale(scale, where: String, errs: Array[String]) -> void:
	if typeof(scale) != TYPE_DICTIONARY:
		errs.append("%s: 'scale' must be {per, amount, cap}" % where)
		return
	var per = scale.get("per", "")
	var per_ok: bool = per in SCALE_PER
	if not per_ok and typeof(per) == TYPE_STRING and per.begins_with(SCALE_STATUS_STACK_PREFIX):
		var status_name: String = per.trim_prefix(SCALE_STATUS_STACK_PREFIX)
		per_ok = _status_error(status_name).is_empty()
	if not per_ok:
		errs.append("%s: scale.per '%s' is not approved (%s, or %s<status>)"
			% [where, per, ", ".join(SCALE_PER), SCALE_STATUS_STACK_PREFIX])
	# A number, or any magnitude (10% of the recipient's max HP per stack).
	if typeof(scale.get("amount", null)) == TYPE_DICTIONARY:
		_validate_magnitude(scale, "amount", false, where + " scale", errs)
	elif not _is_number(scale.get("amount", null)):
		errs.append("%s: scale.amount must be a number or a magnitude" % where)
	if scale.has("cap") and not _is_number(scale["cap"]):
		errs.append("%s: scale.cap must be a number" % where)


static func _validate_cleared_by(list, where: String, errs: Array[String]) -> void:
	if typeof(list) != TYPE_ARRAY or list.is_empty():
		errs.append("%s: 'cleared_by' must be a non-empty list" % where)
		return
	for entry in list:
		if typeof(entry) != TYPE_DICTIONARY or entry.size() != 1:
			errs.append("%s: each cleared_by entry is a one-key object like {\"rest\": \"full\"}" % where)
			continue
		var kind: String = String(entry.keys()[0])
		var arg = entry[kind]
		match kind:
			"rest":
				if not arg in REST_KINDS:
					errs.append("%s: cleared_by rest '%s' unknown (%s)" % [where, arg, ", ".join(REST_KINDS)])
			"heal":
				if typeof(arg) != TYPE_DICTIONARY:
					errs.append("%s: cleared_by heal takes {school?, min_level?}" % where)
					continue
				for k in arg:
					if not k in ["school", "min_level"]:
						errs.append("%s: cleared_by heal has unknown key '%s'" % [where, k])
				if arg.has("school") and not (String(arg["school"]) + "_magic" in PerkSystem.MAGIC_SCHOOLS
						or String(arg["school"]) in PerkSystem.MAGIC_SCHOOLS):
					errs.append("%s: cleared_by heal school '%s' is not a magic school" % [where, arg["school"]])
				if arg.has("min_level") and not _is_number(arg["min_level"]):
					errs.append("%s: cleared_by heal min_level must be a number" % where)
			"restore":
				if typeof(arg) != TYPE_STRING:
					errs.append("%s: cleared_by restore takes a value path string" % where)
				else:
					var msg := _value_path_error(arg)
					if not msg.is_empty():
						errs.append("%s: cleared_by restore: %s" % [where, msg])
			"cleanse":
				if typeof(arg) != TYPE_DICTIONARY or arg.size() != 1 or not arg.has("category"):
					errs.append("%s: cleared_by cleanse takes {\"category\": <status category>}" % where)
				elif not is_status_category(arg["category"]):
					errs.append("%s: cleared_by cleanse category '%s' unknown" % [where, arg["category"]])
			_:
				errs.append("%s: unknown cleared_by kind '%s' (approved: %s)"
					% [where, kind, ", ".join(CLEARED_BY)])


# ── Ops ──────────────────────────────────────────────────────────────────────

static func _validate_op(op: String, effect: Dictionary, where: String, errs: Array[String],
		spell_ctx: int = NOT_SPELL) -> void:
	match op:
		"damage":
			_require(effect, ["amount", "type"], where, errs)
			_validate_magnitude(effect, "amount", false, where, errs)
			if effect.has("type"):
				_validate_damage_type(effect["type"], where, errs)
			if effect.has("plain") and typeof(effect["plain"]) != TYPE_BOOL:
				errs.append("%s: damage 'plain' must be true or false" % where)
			if effect.has("drain") and not (_is_number(effect["drain"]) and effect["drain"] > 0):
				errs.append("%s: damage 'drain' must be a percent above 0" % where)
		"heal":
			_require(effect, ["amount"], where, errs)
			_validate_magnitude(effect, "amount", true, where, errs)
		"modify":
			_require(effect, ["value", "mode", "amount"], where, errs)
			_validate_modify(effect, where, errs)
			if effect.has("overflow_to") and not (str(effect.get("value", "")).begins_with("resource.")
					and str(effect.get("mode", "")) == "drain" and str(effect["overflow_to"]) in ["hp", "mana", "stamina"]):
				errs.append("%s: overflow_to is a resource drain's: hp, mana or stamina" % where)
		"status":
			_validate_status(effect, where, errs)
			_validate_magnitude(effect, "value", false, where, errs)
		"move":
			_require(effect, ["mode"], where, errs)
			if effect.has("mode") and not (typeof(effect["mode"]) == TYPE_STRING
					and Repositioning.is_mode(effect["mode"])):
				errs.append("%s: move mode '%s' unknown (%s)" % [where, effect["mode"], ", ".join(Repositioning.MODES)])
			if effect.has("per_spellpower") and not _is_number(effect["per_spellpower"]):
				errs.append("%s: move per_spellpower must be a number" % where)
		"kill":
			if effect.has("immune"):
				if typeof(effect["immune"]) != TYPE_ARRAY:
					errs.append("%s: kill 'immune' must be a list of creature tags" % where)
				else:
					for tag in effect["immune"]:
						if not tag in creature_tags():
							errs.append("%s: kill immune names unknown creature tag '%s'" % [where, tag])
		"grant":
			_validate_grant(effect, where, errs)
		"travel":
			if not str(effect.get("how", "")) in TRAVEL_HOW:
				errs.append("%s: travel how '%s' unknown (%s)" % [where, effect.get("how", ""), ", ".join(TRAVEL_HOW)])
		"reveal":
			if not str(effect.get("what", "")) in REVEAL_WHAT:
				errs.append("%s: reveal what '%s' unknown (%s)" % [where, effect.get("what", ""), ", ".join(REVEAL_WHAT)])
			_validate_magnitude(effect, "radius", false, where, errs)
			if effect.has("shape") and not effect["shape"] in REVEAL_SHAPES:
				errs.append("%s: reveal shape '%s' unknown (%s)" % [where, effect["shape"], ", ".join(REVEAL_SHAPES)])
		"first_of":
			# Done once (ONCE_WORLD_OPS): its branches name their own recipients.
			if effect.has("to"):
				errs.append("%s: first_of takes no 'to' (each branch's effects name theirs)" % where)
			var branches = effect.get("of", null)
			if typeof(branches) != TYPE_ARRAY or branches.is_empty():
				errs.append("%s: first_of needs 'of', a non-empty list of {if?, effects}" % where)
			else:
				for i in branches.size():
					var b = branches[i]
					if typeof(b) != TYPE_DICTIONARY or typeof(b.get("effects", null)) != TYPE_ARRAY:
						errs.append("%s.of[%d]: a branch is {if?, effects}" % [where, i])
						continue
					for k in b:
						if not k in ["if", "effects"]:
							errs.append("%s.of[%d]: unknown branch field '%s'" % [where, i, k])
					if b.has("if"):
						_validate_conditions(b["if"], "%s.of[%d]" % [where, i], errs)
					for j in b["effects"].size():
						var e = b["effects"][j]
						if typeof(e) != TYPE_DICTIONARY:
							errs.append("%s.of[%d].effects[%d]: must be an effect object" % [where, i, j])
						else:
							errs.append_array(validate(e, "%s.of[%d].effects[%d]" % [where, i, j], false, spell_ctx))
		"calm":
			_require(effect, ["amount"], where, errs)
			_validate_magnitude(effect, "amount", false, where, errs)
		"purify_karma":
			_require(effect, ["skill", "tier"], where, errs)
			if effect.has("skill") and not _is_skill(str(effect["skill"])):
				errs.append("%s: purify_karma skill '%s' unknown" % [where, effect["skill"]])
			if effect.has("tier") and not (_is_number(effect["tier"]) and int(effect["tier"]) >= 0 and int(effect["tier"]) <= 3):
				errs.append("%s: purify_karma tier is 0-3" % where)
		"purge_trait":
			_require(effect, ["by"], where, errs)
			if typeof(effect.get("by", null)) != TYPE_ARRAY or effect["by"].is_empty():
				errs.append("%s: purge_trait by is a list of {skill, min?}" % where)
			else:
				for b in effect["by"]:
					if typeof(b) != TYPE_DICTIONARY or not _is_skill(str(b.get("skill", ""))) \
							or not b.keys().all(func(k): return k in ["skill", "min"]) \
							or (b.has("min") and not _is_number(b["min"])):
						errs.append("%s: purge_trait by entry %s must be {skill, min?}" % [where, str(b)])
			if effect.has("ease") and not _is_number(effect["ease"]):
				errs.append("%s: purge_trait ease must be a number" % where)
		"count":
			_require(effect, ["name", "by"], where, errs)
			# A counter is its own sheet key, never one the game reads for
			# something else (a typo of "xp" would overwrite it).
			if effect.has("name") and not str(effect["name"]).ends_with("_count"):
				errs.append("%s: a count's name ends in _count ('%s')" % [where, effect["name"]])
			_validate_magnitude(effect, "by", false, where, errs)
		"repair", "teach_spell", "camp_event":
			pass
		"improve_item":
			_require(effect, ["pct", "slots"], where, errs)
			if effect.has("pct") and not (_is_number(effect["pct"]) and effect["pct"] > 0):
				errs.append("%s: improve_item pct must be a number above 0" % where)
			if typeof(effect.get("slots", null)) != TYPE_ARRAY or effect["slots"].is_empty():
				errs.append("%s: improve_item slots is a non-empty list of equipment slots" % where)
		"cure":
			_require(effect, ["kind", "skill"], where, errs)
			if effect.has("kind") and not effect["kind"] in CURE_KINDS:
				errs.append("%s: cure kind '%s' unknown (%s)" % [where, effect["kind"], ", ".join(CURE_KINDS)])
			if effect.has("skill") and not _is_skill(str(effect["skill"])):
				errs.append("%s: cure skill '%s' unknown" % [where, effect["skill"]])
			if effect.has("all") and typeof(effect["all"]) != TYPE_BOOL:
				errs.append("%s: cure all must be true or false" % where)
		"forage":
			_require(effect, ["skill"], where, errs)
			if effect.has("skill") and not _is_skill(str(effect["skill"])):
				errs.append("%s: forage skill '%s' unknown" % [where, effect["skill"]])
			if effect.has("per") and not (_is_number(effect["per"]) and effect["per"] >= 1):
				errs.append("%s: forage per must be a number, 1 or more" % where)
		"affect_mob":
			if not str(effect.get("what", "")) in AFFECT_MOB_WHAT:
				errs.append("%s: affect_mob what '%s' unknown (%s)" % [where, effect.get("what", ""), ", ".join(AFFECT_MOB_WHAT)])
		"summon":
			_require(effect, ["as"], where, errs)
			if effect.has("as") and not CombatManager.has_summon_template(String(effect["as"])):
				errs.append("%s: summon template '%s' is not in summon_templates.json" % [where, effect["as"]])
			if effect.has("count") and not (_is_number(effect["count"]) or (typeof(effect["count"]) == TYPE_DICTIONARY
					and ((effect["count"].has("base") and _is_number(effect["count"]["base"])
					and _is_number(effect["count"].get("per_spellpower", 0)))
					or (_is_number(effect["count"].get("min")) and _is_number(effect["count"].get("max")))))):
				errs.append("%s: summon count must be a number, {base, per_spellpower} or {min, max}" % where)
			if effect.has("duration") and not (_is_number(effect["duration"]) or str(effect["duration"]) == "spellpower"):
				errs.append("%s: summon duration must be a number or \"spellpower\"" % where)
			if effect.has("owner") and not effect["owner"] in SUMMON_OWNERS:
				errs.append("%s: summon owner '%s' unknown (%s)" % [where, effect["owner"], ", ".join(SUMMON_OWNERS)])
			if effect.has("from") and not effect["from"] in SUMMON_FROM:
				errs.append("%s: summon from '%s' unknown (%s)" % [where, effect["from"], ", ".join(SUMMON_FROM)])
			# A summon's budget follows a level (CombatManager.summon_budget): a
			# spell's own, else one the effect names (loose ends, Task 3).
			if effect.has("level") and not (_is_number(effect["level"]) and int(effect["level"]) >= 1
					and int(effect["level"]) <= 9):
				errs.append("%s: summon level must be 1-9" % where)
			elif not effect.has("level") and spell_ctx == NOT_SPELL:
				errs.append("%s: a summon outside a spell names its level (1-9)" % where)
			if effect.has("budget_pct") and not (_is_number(effect["budget_pct"]) and float(effect["budget_pct"]) > 0):
				errs.append("%s: summon budget_pct must be a number above 0" % where)
		"attack":
			if not effect.get("target", "source") in ATTACK_TARGETS:
				errs.append("%s: attack target '%s' unknown (%s)"
					% [where, effect.get("target", ""), ", ".join(ATTACK_TARGETS)])
			if effect.has("power_pct") and not (_is_number(effect["power_pct"]) and effect["power_pct"] > 0):
				errs.append("%s: attack power_pct must be a number above 0" % where)
		"negate", "reflect":
			pass   # no fields: the hook that fired the trigger does the work
		"zone":
			_require(effect, ["zone"], where, errs)
			if effect.has("zone") and not Zone.exists(String(effect["zone"])):
				errs.append("%s: zone '%s' is not in zones.json" % [where, effect["zone"]])
			if effect.has("sinks") and typeof(effect["sinks"]) != TYPE_BOOL:
				errs.append("%s: zone 'sinks' must be true or false" % where)
		"resurrect":
			_require(effect, ["tier"], where, errs)
			if effect.has("tier") and not Resurrection.is_tier(String(effect["tier"])):
				errs.append("%s: %s" % [where, Resurrection.explain_unknown_tier(String(effect["tier"]))])
			if effect.has("scope") and not Resurrection.is_scope(String(effect["scope"])):
				errs.append("%s: resurrect scope '%s' unknown (%s)"
					% [where, effect["scope"], ", ".join(Resurrection.SCOPES)])
			if effect.has("hp_pct") and not _is_number(effect["hp_pct"]):
				errs.append("%s: resurrect hp_pct must be a number" % where)
			if effect.has("cleanse") and typeof(effect["cleanse"]) != TYPE_BOOL:
				errs.append("%s: resurrect cleanse must be true or false" % where)
		"pick_one":
			_validate_pick_one(effect, where, errs)
		"choose":
			var options = effect.get("of", null)
			if typeof(options) != TYPE_ARRAY or options.is_empty():
				errs.append("%s: choose needs 'of', a non-empty list of {label, effects}" % where)
			else:
				for i in options.size():
					var o = options[i]
					if typeof(o) != TYPE_DICTIONARY or typeof(o.get("label", null)) != TYPE_STRING \
							or typeof(o.get("effects", null)) != TYPE_ARRAY:
						errs.append("%s.of[%d]: an option is {label, effects}" % [where, i])
						continue
					for k in o:
						if not k in ["label", "effects"]:
							errs.append("%s.of[%d]: unknown option field '%s'" % [where, i, k])
					# Each option sits where the choose does (a cast's save reaches it).
					for j in o["effects"].size():
						var e = o["effects"][j]
						if typeof(e) != TYPE_DICTIONARY:
							errs.append("%s.of[%d].effects[%d]: must be an effect object" % [where, i, j])
						elif str(e.get("to", "target")) != "target":
							# (an option reaches whoever the choose reaches)
							errs.append("%s.of[%d].effects[%d]: an option's effect reaches the choose's target ('to' may only be target)" % [where, i, j])
						else:
							errs.append_array(validate(e, "%s.of[%d].effects[%d]" % [where, i, j], false, spell_ctx))
				if effect.has("default") and not (_is_number(effect["default"]) and effect["default"] >= 0
						and effect["default"] < options.size()):
					errs.append("%s: choose default must be the index of an option" % where)
		"attune":
			var adds = effect.get("adds", [])
			if typeof(adds) != TYPE_ARRAY:
				errs.append("%s: attune adds must be a list of modify effects" % where)
			else:
				for i in adds.size():
					if typeof(adds[i]) != TYPE_DICTIONARY or str(adds[i].get("op", "")) != "modify":
						errs.append("%s.adds[%d]: attune adds only modify effects" % [where, i])
					else:
						errs.append_array(validate(adds[i], "%s.adds[%d]" % [where, i]))
			if effect.has("school") and typeof(effect["school"]) != TYPE_STRING:
				errs.append("%s: attune school must be a school name" % where)
		"terrain":
			# One of four: lay a terrain, lift some (and the clouds), leave an
			# obstacle, or break some.
			var modes: int = int(effect.has("place")) + int(effect.has("clear") or effect.has("clouds")) \
				+ int(effect.has("obstacle")) + int(effect.has("break_obstacles")) + int(effect.has("topple"))
			if modes != 1:
				errs.append("%s: terrain needs one of 'place', 'clear'/'clouds', 'obstacle', 'break_obstacles', 'topple'" % where)
			if effect.has("topple") and not (typeof(effect["topple"]) == TYPE_BOOL and effect["topple"]):
				errs.append("%s: terrain 'topple' must be true" % where)
			if effect.has("hp") and (not effect.has("obstacle") or not ((_is_number(effect["hp"]) and effect["hp"] >= 1) \
					or typeof(effect["hp"]) == TYPE_DICTIONARY)):
				errs.append("%s: terrain 'hp' is an obstacle's: a number of 1 or more, or a magnitude" % where)
			if effect.has("value") and (not effect.has("place") or not _is_number(effect["value"])):
				errs.append("%s: terrain 'value' is a laid terrain's strength: a number" % where)
			if effect.has("aoe"):
				_validate_area(effect["aoe"], where + ".aoe", errs)
			if effect.has("obstacle") and not effect["obstacle"] in OBSTACLE_NAMES:
				errs.append("%s: obstacle '%s' unknown (%s)" % [where, effect["obstacle"], ", ".join(OBSTACLE_NAMES)])
			if effect.has("break_obstacles") and not (_is_number(effect["break_obstacles"]) and effect["break_obstacles"] >= 1):
				errs.append("%s: terrain 'break_obstacles' must be a number of 1 or more" % where)
			if effect.has("place") and not effect["place"] in TERRAIN_NAMES:
				errs.append("%s: terrain '%s' unknown (%s)" % [where, effect["place"], ", ".join(TERRAIN_NAMES)])
			if effect.has("clear"):
				if typeof(effect["clear"]) != TYPE_ARRAY:
					errs.append("%s: terrain 'clear' must be a list of terrain names" % where)
				else:
					for t in effect["clear"]:
						if not t in TERRAIN_NAMES:
							errs.append("%s: terrain '%s' unknown (%s)" % [where, t, ", ".join(TERRAIN_NAMES)])
			if effect.has("clouds") and typeof(effect["clouds"]) != TYPE_BOOL:
				errs.append("%s: terrain 'clouds' must be true or false" % where)
		"raise":
			if effect.has("hp_pct") and not (_is_number(effect["hp_pct"]) and effect["hp_pct"] > 0):
				errs.append("%s: raise hp_pct must be a number above 0" % where)
		"action":
			if not (_is_number(effect.get("amount", null)) and effect["amount"] >= 1):
				errs.append("%s: action amount must be a number, 1 or more" % where)
			if effect.has("beyond_max") and typeof(effect["beyond_max"]) != TYPE_BOOL:
				errs.append("%s: action beyond_max must be true or false" % where)
		"strike":
			# 0 is a touch that has to land and hurts nothing (a grapple).
			if effect.has("power_pct") and not (_is_number(effect["power_pct"]) and effect["power_pct"] >= 0):
				errs.append("%s: strike power_pct must be a number, 0 or more" % where)
			for k in ["accuracy", "armor_ignore_pct", "resist_ignore_pct"]:
				if effect.has(k) and not _is_number(effect[k]):
					errs.append("%s: strike %s must be a number" % [where, k])
			if effect.has("hit") and not effect["hit"] in STRIKE_HITS:
				errs.append("%s: strike hit '%s' unknown (%s)" % [where, effect["hit"], ", ".join(STRIKE_HITS)])
			if effect.has("push"):
				var push = effect["push"]
				if typeof(push) != TYPE_DICTIONARY or not _is_number(push.get("tiles", null)):
					errs.append("%s: strike push needs a number of tiles" % where)
				else:
					for k in push:
						if not k in ["tiles", "blocked_damage_bonus_pct", "blocked_damage"]:
							errs.append("%s: strike push field '%s' unknown" % [where, k])
		"imbue":
			if effect.has("spell") and typeof(effect["spell"]) != TYPE_STRING:
				errs.append("%s: imbue spell must be a spell id" % where)
		"chant":
			if not (_is_number(effect.get("advance", null)) and effect["advance"] >= 1):
				errs.append("%s: chant advance must be a number, 1 or more" % where)
		"corpse":
			_require(effect, ["action"], where, errs)
			if effect.has("action") and not effect["action"] in CORPSE_ACTIONS:
				errs.append("%s: corpse action '%s' unknown (%s)" % [where, effect["action"], ", ".join(CORPSE_ACTIONS)])


static func _validate_modify(effect: Dictionary, where: String, errs: Array[String]) -> void:
	var mode = effect.get("mode", null)
	if effect.has("mode") and not mode in MODES:
		errs.append("%s: unknown mode '%s' (approved: %s)" % [where, mode, ", ".join(MODES)])
	if effect.has("value"):
		var msg := _value_path_error(String(effect["value"]))
		if not msg.is_empty():
			errs.append("%s: %s" % [where, msg])
		elif mode in MODES:
			var path: String = String(effect["value"])
			if path.begins_with(SUMMONS_PREFIX):
				path = path.substr(SUMMONS_PREFIX.length())
				if not mode in SUMMONS_MODES:
					errs.append("%s: a summons. value is held: mode '%s' is not one of %s"
						% [where, mode, ", ".join(SUMMONS_MODES)])
			var ns: String = path.get_slice(".", 0)
			if not mode in MODES_BY_NAMESPACE[ns]:
				errs.append("%s: mode '%s' is not allowed on %s. values (allowed: %s)"
					% [where, mode, ns, ", ".join(MODES_BY_NAMESPACE[ns])])
			elif ns == "stat" and path.get_slice(".", 1) in FLAT_ONLY_STATS \
					and not mode in ["fortify", "drain"]:
				errs.append("%s: %s is a number of points; only fortify and drain change it"
					% [where, effect["value"]])
			elif ns == "stat" and String(effect["value"]).get_slice(".", 1) in MULTIPLY_ONLY_STATS \
					and mode != "multiply":
				errs.append("%s: %s is a multiplier; only multiply changes it"
					% [where, effect["value"]])
			elif ns == "affinity" and _reads_value(effect.get("amount", null), String(effect["value"])):
				# Reading an affinity runs its holds and auras, which would read
				# the amount again, which reads the affinity ... without end.
				errs.append("%s: a modify of %s cannot read its amount from %s itself"
					% [where, effect["value"], effect["value"]])
	if effect.has("applies_to"):
		var at = effect["applies_to"]
		var narrowed: String = String(effect.get("value", ""))
		if not (narrowed.begins_with("propagation.") or narrowed in APPLIES_TO_STATS):
			errs.append("%s: 'applies_to' is read only on a propagation. value or %s"
				% [where, ", ".join(APPLIES_TO_STATS)])
		if typeof(at) != TYPE_DICTIONARY or at.is_empty():
			errs.append("%s: 'applies_to' must be an object like {\"school\": \"air\"}" % where)
		else:
			for k in at:
				if not k in APPLIES_TO_KEYS:
					errs.append("%s: applies_to has unknown key '%s' (approved: %s)" % [where, k, ", ".join(APPLIES_TO_KEYS)])
			if at.has("delivery") and not at["delivery"] in DELIVERY_KINDS:
				errs.append("%s: applies_to delivery '%s' unknown (%s)" % [where, at["delivery"], ", ".join(DELIVERY_KINDS)])
			var for_blows: bool = at.has("attack") or at.has("weapon_type")
			if for_blows and (at.has("school") or at.has("tag") or at.has("delivery")):
				errs.append("%s: applies_to names a blow (attack, weapon_type) or a spell (school, tag, delivery), not both" % where)
			if for_blows and not narrowed.get_slice(".", 1) in ATTACK_PROPAGATIONS:
				errs.append("%s: a weapon blow carries only %s" % [where, ", ".join(ATTACK_PROPAGATIONS)])
	_validate_magnitude(effect, "amount", false, where, errs)


## True when the magnitude `m` reads the value path `value` (a borrow
## "<unit>.<value>" or a pct_of "<value>" / "<unit>.<value>").
static func _reads_value(m, value: String) -> bool:
	if typeof(m) != TYPE_DICTIONARY:
		return false
	for key in ["from", "pct_of"]:
		if not m.has(key):
			continue
		var src: String = str(m[key])
		if src == value:
			return true
		var prefix: String = src.get_slice(".", 0)
		if prefix in BORROW_UNIT_PREFIXES and src.substr(prefix.length() + 1) == value:
			return true
	return false


static func _validate_status(effect: Dictionary, where: String, errs: Array[String]) -> void:
	_require(effect, ["action"], where, errs)
	var action = effect.get("action", "")
	if effect.has("action") and not (action == "apply" or action in StatusOps.OPS):
		errs.append("%s: status action '%s' unknown (apply, %s)" % [where, action, ", ".join(StatusOps.OPS)])
		return
	if action == "apply":
		_require(effect, ["status"], where, errs)
		# "event.statuses" (perks P1): each status the triggering spell put on.
		if effect.has("status") and str(effect["status"]) != "event.statuses":
			var msg := _status_error(String(effect["status"]))
			if not msg.is_empty():
				errs.append("%s: %s" % [where, msg])
	elif effect.has("action"):
		_require(effect, ["select"], where, errs)
		var sel = effect.get("select", {})
		if typeof(sel) != TYPE_DICTIONARY:
			errs.append("%s: 'select' must be {names} or {tag} plus optional count" % where)
		else:
			for n in sel.get("names", []):
				var msg := _status_error(String(n))
				if not msg.is_empty():
					errs.append("%s: select: %s" % [where, msg])
			if sel.has("tag") and not StatusOps.is_tag(String(sel["tag"])):
				errs.append("%s: select: %s" % [where, StatusOps.explain_unknown_tag(String(sel["tag"]))])
	# The fields one kind of status operation reads (see STATUS_TRANSFER_FIELDS
	# and STATUS_CONVERT_FIELDS); on any other action they would be ignored.
	for k in STATUS_TRANSFER_FIELDS:
		if effect.has(k):
			# A share reads `from` too: whose statuses it copies (perks P2).
			if not action in ["steal", "transfer"] and not (action == "share" and k == "from"):
				errs.append("%s: '%s' is read only by a steal, transfer or share" % [where, k])
			elif not effect[k] in STATUS_ROLES:
				errs.append("%s: %s '%s' unknown (%s)" % [where, k, effect[k], ", ".join(STATUS_ROLES)])
	# A share's cap and an amplify's factor (perks P2).
	if effect.has("max_duration") and (action != "share" \
			or not (_is_number(effect["max_duration"]) and effect["max_duration"] >= 1)):
		errs.append("%s: 'max_duration' is a share's, a number 1 or more" % where)
	if effect.has("factor") and (action != "amplify" \
			or not (_is_number(effect["factor"]) and effect["factor"] >= 2)):
		errs.append("%s: 'factor' is an amplify's, a number 2 or more" % where)
	for k in STATUS_CONVERT_FIELDS:
		if k in ["max_duration", "factor"]:
			continue
		if effect.has(k) and action != "convert":
			errs.append("%s: '%s' is read only by a convert" % [where, k])
	if action == "transfer" and not effect.has("onto"):
		errs.append("%s: a transfer needs 'onto' (who receives the statuses)" % where)
	if action == "convert":
		if not effect.get("into", "") in STATUS_INTO:
			errs.append("%s: convert 'into' must be one of %s" % [where, ", ".join(STATUS_INTO)])
		if not _is_number(effect.get("per_status", null)):
			errs.append("%s: convert needs a number 'per_status'" % where)
		if effect.has("radius") and not _is_number(effect["radius"]):
			errs.append("%s: convert radius must be a number" % where)
		if effect.has("damage_type"):
			_validate_damage_type(effect["damage_type"], where, errs)


## A `pick_one` group: {"op": "pick_one", "of": [effect, effect ...]}. Each
## member is a whole effect, checked like any other; the group's own `to`,
## `if`, `chance` and `on_save` decide whether and on whom it lands, so a
## member may not carry those. A member may not be a placed op (summon, zone)
## or another group.
static func _validate_pick_one(effect: Dictionary, where: String, errs: Array[String]) -> void:
	var members = effect.get("of", null)
	if typeof(members) != TYPE_ARRAY or members.is_empty():
		errs.append("%s: pick_one needs 'of', a non-empty list of effects" % where)
		return
	for i in members.size():
		var label := "%s.of[%d]" % [where, i]
		var m = members[i]
		if typeof(m) != TYPE_DICTIONARY:
			errs.append("%s: a pick_one member must be an effect object" % label)
			continue
		for k in PICK_ONE_MEMBER_REFUSED:
			if m.has(k):
				errs.append("%s: '%s' belongs on the pick_one group, not on a member" % [label, k])
		var op = m.get("op", "")
		if op == "pick_one" or op in ["summon", "zone"]:
			errs.append("%s: a pick_one member cannot be a '%s'" % [label, op])
			continue
		errs.append_array(validate(m, label))


## A `grant`: its `what`, only that what's fields, the ones it needs, and
## an amount that is a number (or, for gold and supply, a GRANT_TOKENS word).
static func _validate_grant(effect: Dictionary, where: String, errs: Array[String]) -> void:
	var what: String = str(effect.get("what", ""))
	if not GRANT_FIELDS.has(what):
		errs.append("%s: grant what '%s' unknown (%s)" % [where, what, ", ".join(PackedStringArray(GRANT_FIELDS.keys()))])
		return
	for k in effect:
		if k in OP_FIELDS["grant"] and k != "what" and not k in GRANT_FIELDS[what]:
			errs.append("%s: a grant of %s has no '%s'" % [where, what, k])
	for k in GRANT_REQUIRED.get(what, []):
		if not effect.has(k):
			errs.append("%s: a grant of %s needs '%s'" % [where, what, k])
	if what == "item" and effect.has("id") == effect.has("one_of"):
		errs.append("%s: a grant of item names its 'id' or a 'one_of' list, one of the two" % where)
	if effect.has("one_of") and (typeof(effect["one_of"]) != TYPE_ARRAY or effect["one_of"].is_empty()):
		errs.append("%s: grant one_of is a non-empty list of item ids" % where)
	if effect.has("count"):
		if not effect.has("one_of"):
			errs.append("%s: grant count goes with one_of" % where)
		_validate_magnitude(effect, "count", false, where, errs)
	if what == "charm":
		if typeof(effect.get("schools", null)) != TYPE_ARRAY or effect["schools"].is_empty():
			errs.append("%s: a grant of charm names its 'schools'" % where)
		for k in ["min", "middling_at"]:
			if effect.has(k) and not _is_number(effect[k]):
				errs.append("%s: grant charm %s must be a number" % [where, k])
	if effect.has("add") and not _is_number(effect["add"]):
		errs.append("%s: grant flag add must be a number" % where)
	if effect.has("own") and typeof(effect["own"]) != TYPE_BOOL:
		errs.append("%s: grant own must be true or false" % where)
	if effect.has("amount"):
		var a = effect["amount"]
		var tokens_ok: bool = what in ["gold", "supply"] and typeof(a) == TYPE_STRING and a in GRANT_TOKENS
		if typeof(a) == TYPE_DICTIONARY and what in ["xp", "supply"]:
			_validate_magnitude(effect, "amount", false, where, errs)
		elif not (_is_number(a) or tokens_ok):
			errs.append("%s: grant amount must be a number%s" % [where,
				" or one of " + ", ".join(GRANT_TOKENS) if what in ["gold", "supply"] else ""])
	if what == "supply" and effect.has("kind") and not effect["kind"] in SUPPLY_KINDS:
		errs.append("%s: supply kind '%s' unknown (%s)" % [where, effect["kind"], ", ".join(SUPPLY_KINDS)])
	if what == "karma" and effect.has("realm") and not str(effect["realm"]) in GameState.WORLDS:
		errs.append("%s: karma realm '%s' unknown" % [where, effect["realm"]])
	if what == "quest" and typeof(effect.get("quest", null)) != TYPE_DICTIONARY:
		errs.append("%s: a quest grant's 'quest' is the quest definition (an object)" % where)


## A magnitude is a number, "full" (heal only), {base, per_spellpower},
## {pct_of, value} or {min, max}.
static func _validate_magnitude(effect: Dictionary, field: String, allow_full: bool,
		where: String, errs: Array[String]) -> void:
	if not effect.has(field):
		return
	var m = effect[field]
	if _is_number(m):
		return
	if typeof(m) == TYPE_STRING:
		if not (allow_full and m == "full"):
			errs.append("%s: '%s' string '%s' not allowed%s" % [where, field, m,
				"" if allow_full else " (\"full\" is for heal only)"])
		return
	if typeof(m) != TYPE_DICTIONARY:
		errs.append("%s: '%s' must be a number or a magnitude object" % [where, field])
		return
	var keys: Array = m.keys()
	keys.sort()
	# `live` (perks P1): a pct_of worked out each time its hold is read.
	if m.has("live"):
		if typeof(m["live"]) != TYPE_BOOL or not m.has("pct_of"):
			errs.append("%s: %s 'live' is true or false, on a pct_of" % [where, field])
		keys.erase("live")
	if keys == ["base", "per_spellpower"] or keys == ["base"]:
		if not (_is_number(m["base"]) and _is_number(m.get("per_spellpower", 0))):
			errs.append("%s: %s base/per_spellpower must be numbers" % [where, field])
	elif keys == ["max", "min"]:
		if not (_is_number(m["min"]) and _is_number(m["max"])) or m["min"] > m["max"]:
			errs.append("%s: %s {min, max} must be numbers with min <= max" % [where, field])
	elif keys.has("pct_of") and keys.has("value") and keys.all(func(k): return k in ["pct_of", "value", "round", "min"]):
		if m.has("min") and not _is_number(m["min"]):
			errs.append("%s: %s pct_of min must be a number" % [where, field])
		if m.has("round") and not m["round"] in ROUNDINGS:
			errs.append("%s: %s pct_of round '%s' unknown (%s)" % [where, field, m["round"], ", ".join(ROUNDINGS)])
		var msg := _pct_of_error(String(m["pct_of"]))
		if not msg.is_empty():
			errs.append("%s: %s" % [where, msg])
		# The share may itself be borrowed (the Curse Devourer's average loss).
		if typeof(m["value"]) == TYPE_DICTIONARY and m["value"].has("from"):
			_validate_borrow(m["value"], field + " pct_of value", where, errs)
		elif not _is_number(m["value"]):
			errs.append("%s: %s pct_of value must be a number or a borrowed value" % [where, field])
	elif m.has("from"):
		_validate_borrow(m, field, where, errs)
	else:
		errs.append("%s: '%s' object has keys %s; expected {base, per_spellpower}, {pct_of, value}, {min, max} or {from, ...}"
			% [where, field, keys])


## A borrowed magnitude {from, pct?, default?, add?, round?, min?}.
static func _validate_borrow(m: Dictionary, field: String, where: String, errs: Array[String]) -> void:
	for k in m:
		if not k in BORROW_FIELDS:
			errs.append("%s: %s borrowed value has unknown key '%s' (approved: %s)"
				% [where, field, k, ", ".join(BORROW_FIELDS)])
	var msg := borrow_source_error(str(m["from"]))
	if not msg.is_empty():
		errs.append("%s: %s" % [where, msg])
	if m.has("or_from"):
		if typeof(m["or_from"]) != TYPE_ARRAY:
			errs.append("%s: %s borrowed or_from is a list of sources" % [where, field])
		else:
			for src in m["or_from"]:
				var other := borrow_source_error(str(src))
				if not other.is_empty():
					errs.append("%s: %s" % [where, other])
	if m.has("per") and not (_is_number(m["per"]) and m["per"] > 0):
		errs.append("%s: %s borrowed per must be a number above 0" % [where, field])
	if m.has("chance_rest") and typeof(m["chance_rest"]) != TYPE_BOOL:
		errs.append("%s: %s borrowed chance_rest is true or false" % [where, field])
	for k in ["pct", "default", "add", "min", "cap"]:
		if m.has(k) and not _is_number(m[k]):
			errs.append("%s: %s borrowed '%s' must be a number" % [where, field, k])
	if m.has("round") and not m["round"] in ROUNDINGS:
		errs.append("%s: %s borrowed round '%s' unknown (%s)" % [where, field, m["round"], ", ".join(ROUNDINGS)])


## Empty when a magnitude may borrow from `source`, otherwise the reason.
static func borrow_source_error(source: String) -> String:
	if source in BORROW_SOURCES:
		return ""
	var prefix: String = source.get_slice(".", 0)
	if prefix in BORROW_UNIT_PREFIXES and source.count(".") == 2:
		var inner: String = source.substr(prefix.length() + 1)
		# A sheet's derived number (CombatStats.DERIVED): crafting yield ...
		if inner.get_slice(".", 0) == "derived":
			return "" if inner.get_slice(".", 1) in CombatStats.DERIVED \
				else "cannot borrow from '%s': not a derived stat" % source
		if inner.get_slice(".", 0) in UNREADABLE_NAMESPACES:
			return "cannot borrow from '%s': a number cannot be read from a group or from pressure" % source
		var msg := _value_path_error(inner)
		return "" if msg.is_empty() else "borrowed from '%s': %s" % [source, msg]
	return "cannot borrow from '%s' (%s, or %s.<value path>)" % [source,
		", ".join(BORROW_SOURCES), "/".join(BORROW_UNIT_PREFIXES)]


## `type` is one damage type, or a split {type: share} whose shares sum to 1.
static func _validate_damage_type(t, where: String, errs: Array[String]) -> void:
	if typeof(t) == TYPE_STRING:
		if not DamageType.exists(t):
			errs.append("%s: %s" % [where, DamageType.explain_unknown(t)])
	elif typeof(t) == TYPE_DICTIONARY:
		var total := 0.0
		for name in t:
			if not DamageType.exists(String(name)):
				errs.append("%s: %s" % [where, DamageType.explain_unknown(String(name))])
			if not _is_number(t[name]):
				errs.append("%s: damage split share for '%s' must be a number" % [where, name])
			else:
				total += float(t[name])
		if t.is_empty() or absf(total - 1.0) > 0.001:
			errs.append("%s: damage split shares sum to %s, must be 1" % [where, total])
	else:
		errs.append("%s: damage 'type' must be a name or a {type: share} split" % where)


# ── Names ────────────────────────────────────────────────────────────────────

## Empty string when `path` is a valid value path, otherwise the reason.
static func _value_path_error(path: String) -> String:
	if path.begins_with(SUMMONS_PREFIX):
		var inner: String = path.substr(SUMMONS_PREFIX.length())
		if not inner.get_slice(".", 0) in SUMMONS_NAMESPACES:
			return "'%s': summons. takes a %s value" % [path, ", ".join(SUMMONS_NAMESPACES)]
		return _value_path_error(inner)
	var parts := path.split(".")
	# The one 3-word path: skills.element.<element>.
	if parts.size() == 3 and parts[0] == "skills" and parts[1] == "element":
		return "" if parts[2] in ELEMENTS \
			else "unknown element '%s' in '%s' (approved: %s)" % [parts[2], path, ", ".join(ELEMENTS)]
	# The other 3-word path: propagation.<kind>.<number>.
	if parts.size() == 3 and parts[0] == "propagation":
		if not PROPAGATION_NUMBERS.has(parts[1]):
			return "unknown propagation '%s' in '%s' (approved: %s)" % [parts[1], path,
				", ".join(PackedStringArray(PROPAGATION_NUMBERS.keys()))]
		if not parts[2] in PROPAGATION_NUMBERS[parts[1]]:
			return "'%s' is not a number of %s (approved: %s)" % [parts[2], parts[1],
				", ".join(PROPAGATION_NUMBERS[parts[1]])]
		return ""
	if parts[0] == "propagation":
		return "value path '%s' must look like propagation.<kind>.<number>" % path
	if parts.size() != 2:
		return "value path '%s' must look like namespace.name" % path
	var ns := parts[0]
	var name := parts[1]
	if not ns in NAMESPACES:
		return "unknown namespace '%s' in '%s' (approved: %s)" % [ns, path, ", ".join(NAMESPACES)]
	match ns:
		"attribute":
			if not name in ATTRIBUTES:
				return "unknown attribute '%s' in '%s'" % [name, path]
		"resource":
			if not name in RESOURCES:
				return "unknown resource '%s' in '%s' (approved: %s)" % [name, path, ", ".join(RESOURCES)]
		"stat":
			if not name in STATS:
				return "unknown stat '%s' in '%s' (approved: %s)" % [name, path, ", ".join(STATS)]
		"world":
			if not name in WORLD_VALUES:
				return "unknown world value '%s' in '%s' (approved: %s)" % [name, path, ", ".join(WORLD_VALUES)]
		"skill":
			var skills := PerkSystem.get_all_skill_ids()
			if skills.is_empty():
				push_error("EffectVocab: PerkSystem has loaded no skills; cannot check '%s'" % path)
				return "skills.json is not loaded, so '%s' cannot be checked" % path
			if not name in skills:
				return "unknown skill '%s' in '%s'" % [name, path]
		"skills":
			if not name in SKILL_GROUP_CATEGORIES:
				return "unknown skill group '%s' in '%s' (approved: skills.element.<element>, %s)" \
					% [name, path, ", ".join(SKILL_GROUP_CATEGORIES)]
		"attributes":
			if name != "all":
				return "unknown attribute group '%s' in '%s' (approved: attributes.all)" % [name, path]
		"affinity", "pressure":
			if not name in ELEMENTS:
				return "unknown element '%s' in '%s' (approved: %s)" % [name, path, ", ".join(ELEMENTS)]
		"resist":
			# resist.<Status name> (stage 4): the % chance a status is shrugged off.
			if not (name in RESIST_GROUPS or DamageType.exists(name) or name in Resistance.AFFLICTIONS
					or name in STATUS_RESIST_GROUPS or _status_error(name).is_empty()):
				return "unknown resist '%s' in '%s' (a damage type, an affliction, a status, or %s)" % [name, path, ", ".join(RESIST_GROUPS)]
	return ""


## pct_of names a value path, or target./caster. plus a CombatStats.DERIVED key.
static func _pct_of_error(source: String) -> String:
	for prefix in ["target.", "caster."]:
		if source.begins_with(prefix):
			var key := source.trim_prefix(prefix)
			if key in CombatStats.DERIVED:
				return ""
			# `<unit>.sheet.<stat>` (perks P1): the sheet's number, not the getter's.
			if key.begins_with("sheet.") and key.trim_prefix("sheet.") in CombatStats.DERIVED:
				return ""
			return "pct_of '%s': '%s' is not a derived stat" % [source, key]
	if source.get_slice(".", 0) in UNREADABLE_NAMESPACES:
		return "pct_of '%s': a number cannot be read from a group or from pressure" % source
	return _value_path_error(source)


## Empty string when the status exists in statuses.json, otherwise the reason.
static func _status_error(status_name: String) -> String:
	var defs: Dictionary = CombatManager.get_all_status_definitions()
	if defs.is_empty():
		push_error("EffectVocab: CombatManager has loaded no statuses; cannot check '%s'" % status_name)
		return "statuses.json is not loaded, so '%s' cannot be checked" % status_name
	if not defs.has(status_name) and not is_anonymous_status(status_name):
		return "status '%s' is not in statuses.json" % status_name
	return ""


## An anonymous status: defined inline by its owner and registered under one
## of these prefixes (CombatManager.register_anonymous_status), never in
## statuses.json.
const ANONYMOUS_STATUS_PREFIXES: Array[String] = ["item:", "worn:", "upgrade:", "ammo:", "perk:",
	"technique:"]


static func is_anonymous_status(status_name: String) -> bool:
	for prefix in ANONYMOUS_STATUS_PREFIXES:
		if status_name.begins_with(prefix) and status_name.length() > prefix.length():
			return true
	return false


## One entry of an `if` list: a plain condition string, {"target_has": status
## or status tag}, or {"target_is": creature tag}. Empty string means valid.
## Is `id` a skill (skills.json)?
static func _is_skill(id: String) -> bool:
	return id in PerkSystem.get_all_skill_ids()


## A list of conditions (an `if`), each checked by _condition_error.
static func _validate_conditions(conds, where: String, errs: Array[String]) -> void:
	if typeof(conds) != TYPE_ARRAY:
		errs.append("%s: 'if' must be a list of conditions" % where)
		return
	for cond in conds:
		var msg := _condition_error(cond)
		if not msg.is_empty():
			errs.append("%s: %s" % [where, msg])


static func _condition_error(cond) -> String:
	if typeof(cond) == TYPE_STRING:
		if CombatStats.is_perk_condition(cond):
			return ""
		return "unknown condition '%s'" % cond
	if typeof(cond) == TYPE_DICTIONARY and cond.size() == 1:
		var key: String = String(cond.keys()[0])
		var arg := str(cond[key])
		match key:
			"target_has":
				if StatusOps.is_tag(arg) or _status_error(arg).is_empty():
					return ""
				return "target_has '%s' is neither a status nor a status tag" % arg
			"target_is":
				if arg in creature_tags():
					return ""
				return "target_is '%s' is not a creature tag" % arg
			"target_lacks":
				if StatusOps.is_tag(arg) or _status_error(arg).is_empty():
					return ""
				return "target_lacks '%s' is neither a status nor a status tag" % arg
			"spell_school":
				if arg.to_lower() in SPELL_SCHOOLS:
					return ""
				return "spell_school '%s' is not a school (%s)" % [arg, ", ".join(SPELL_SCHOOLS)]
			"target_has_status":
				if _status_error(arg).is_empty():
					return ""
				return "target_has_status '%s' is not a status" % arg
			"target_side":
				if arg in TARGET_SIDES:
					return ""
				return "target_side '%s' must be one of %s" % [arg, ", ".join(TARGET_SIDES)]
			"target_hp_at_most", "target_hp_above":
				var m = cond[key]
				if _is_number(m) or (typeof(m) == TYPE_DICTIONARY and m.has("base")
						and _is_number(m["base"]) and _is_number(m.get("per_spellpower", 0))):
					return ""
				return "%s needs a number or {base, per_spellpower}" % key
			"target_hp_pct_at_most", "target_hp_pct_above":
				if _is_number(cond[key]) and cond[key] >= 0:
					return ""
				return "%s needs a percentage" % key
			"stacks_at_least":
				if _is_number(cond[key]) and cond[key] >= 1:
					return ""
				return "stacks_at_least needs a number, 1 or more"
			"skill_at_least", "supply_at_least", "flag_at_least", "count_at_least":
				var m = cond[key]
				if typeof(m) != TYPE_DICTIONARY or m.is_empty() or not m.values().all(func(v): return _is_number(v)):
					return "%s needs {name: number, ...}" % key
				for name in m:
					if key == "skill_at_least" and not _is_skill(str(name)):
						return "skill_at_least: unknown skill '%s'" % name
					if key == "supply_at_least" and not str(name) in SUPPLY_KINDS:
						return "supply_at_least: unknown supply '%s' (%s)" % [name, ", ".join(SUPPLY_KINDS)]
				return ""
			"has_unlock":
				if is_unlock(arg):
					return ""
				return "has_unlock '%s' is not an unlock" % arg
			"target_summoned_by_caster", "target_attacked_recently":
				if typeof(cond[key]) == TYPE_BOOL:
					return ""
				return "%s needs true or false" % key
			"caster_has_status":
				if _status_error(arg).is_empty():
					return ""
				return "caster_has_status '%s' is not a status" % arg
			"target_within":
				if _is_number(cond[key]) and cond[key] >= 0:
					return ""
				return "target_within needs a number of tiles, 0 or more"
			"every_n_turns":
				if _is_number(cond[key]) and cond[key] >= 1:
					return ""
				return "every_n_turns needs a number of turns, 1 or more"
			"target_had_recently":
				if _status_error(arg).is_empty():
					return ""
				return "target_had_recently '%s' is not a status" % arg
			"target_in_terrain":
				if arg in TERRAIN_NAMES:
					return ""
				return "target_in_terrain '%s' is not a terrain (%s)" % [arg, ", ".join(TERRAIN_NAMES)]
			"units_near":
				var u = cond[key]
				if typeof(u) != TYPE_DICTIONARY or not str(u.get("side", "")) in TARGET_SIDES \
						or not _is_number(u.get("range", null)):
					return "units_near needs {side: ally|enemy, range, at_least?, at_most?, tag?}"
				for k in u:
					if not k in ["side", "range", "at_least", "at_most", "tag", "status"]:
						return "units_near: unknown key '%s'" % k
				if u.has("status") and not _status_error(str(u["status"])).is_empty():
					return "units_near: '%s' is not a status" % u["status"]
				for k in ["at_least", "at_most"]:
					if u.has(k) and not _is_number(u[k]):
						return "units_near %s needs a number" % k
				return ""
			"source_fell", "spell_area", "blow_landed", "removed_any", "target_is_self", "blow_killed":
				if typeof(cond[key]) == TYPE_BOOL:
					return ""
				return "%s needs true or false" % key
			"target_has_flag":
				if arg in FLAGS:
					return ""
				return "target_has_flag '%s' is not a flag" % arg
			"stat_at_most":
				var sm = cond[key]
				if typeof(sm) != TYPE_DICTIONARY or sm.size() != 1 or not str(sm.keys()[0]) in STATS \
						or not _is_number(sm.values()[0]):
					return "stat_at_most needs {stat: amount}"
				return ""
			"spell_did":
				if arg in SPELL_DID:
					return ""
				return "spell_did '%s' is not one of %s" % [arg, ", ".join(SPELL_DID)]
			"spell_damage_type":
				if DamageType.exists(arg):
					return ""
				return "spell_damage_type '%s' is not a damage type" % arg
			"spell_tag":
				if typeof(cond[key]) == TYPE_STRING and str(cond[key]) != "":
					return ""
				return "spell_tag needs a tag name"
			"summon_school":
				if typeof(cond[key]) == TYPE_STRING and str(cond[key]) != "":
					return ""
				return "summon_school needs a school name"
			"examined":
				return "" if typeof(cond[key]) == TYPE_BOOL else "examined is true or false"
			"round_at_most":
				if _is_number(cond[key]) and cond[key] >= 1:
					return ""
				return "round_at_most needs a round, 1 or more"
			"damage_at_least_pct_of_hp", "hits_on_target_at_least":
				if _is_number(cond[key]) and cond[key] > 0:
					return ""
				return "%s needs a number above 0" % key
			"source_has":
				if _status_error(arg).is_empty():
					return ""
				return "source_has '%s' is not a status" % arg
			"has_resource":
				var h = cond[key]
				if typeof(h) != TYPE_DICTIONARY or h.size() != 1 or not str(h.keys()[0]) in ["mana", "stamina", "hp"] \
						or not _is_number(h.values()[0]):
					return "has_resource needs {mana|stamina|hp: amount}"
				return ""
			"any_of", "against", "none_of":
				if typeof(cond[key]) != TYPE_ARRAY or (cond[key] as Array).is_empty():
					return "%s needs a list of conditions" % key
				for c in cond[key]:
					var inner: String = _condition_error(c)
					if inner != "":
						return "%s: %s" % [key, inner]
				return ""
			"offhand_wielding":
				if arg in WEAPON_KINDS:
					return ""
				return "offhand_wielding '%s' is not a weapon kind (%s)" % [arg, ", ".join(WEAPON_KINDS)]
			"target_status_count":
				var t = cond[key]
				if typeof(t) != TYPE_DICTIONARY or typeof(t.get("names", [])) != TYPE_ARRAY \
						or not _is_number(t.get("at_least", null)):
					return "target_status_count needs {names?: [statuses], at_least} (no names: any status)"
				for n in t.get("names", []):
					if not _status_error(str(n)).is_empty():
						return "target_status_count: '%s' is not a status" % n
				return ""
		return "unknown condition form '%s' (approved: %s)" % [key, ", ".join(CONDITION_KEYS)]
	return "a condition is a name or a one-key object, got %s" % [cond]


# ── Small helpers ────────────────────────────────────────────────────────────

static func _require(effect: Dictionary, fields: Array, where: String, errs: Array[String]) -> void:
	for f in fields:
		if not effect.has(f):
			errs.append("%s: %s effect needs '%s'" % [where, effect.get("op", "?"), f])


static func _is_number(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


static func _read_json(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("EffectVocab: cannot open %s" % path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed


## Walk any parsed JSON and gather every string in a "tags" array.
static func _collect_tags(node) -> void:
	if typeof(node) == TYPE_DICTIONARY:
		for key in node:
			if key == "tags" and typeof(node[key]) == TYPE_ARRAY:
				for tag in node[key]:
					if typeof(tag) == TYPE_STRING and not tag in _creature_tags:
						_creature_tags.append(tag)
			else:
				_collect_tags(node[key])
	elif typeof(node) == TYPE_ARRAY:
		for item in node:
			_collect_tags(item)
