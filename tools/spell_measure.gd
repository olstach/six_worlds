extends RefCounted
## Measures everything one spell does when it is cast, as a "trace".
##
## Shared by tools/capture_spell_baseline.gd (which ran ONCE, before stage 3a
## moved the spells onto the effect language, and wrote the answers to
## tools/fixtures/spell_baseline.json) and by verify_spells.gd's
## `spell_numbers_match_baseline` check, which casts every spell again and
## compares. Both must measure the same way, so the way lives here, in one
## place. Loaded with preload(); it has no class_name on purpose, because it
## is a test tool, not part of the game. Same pattern as tools/status_measure.gd
## (stage 2b), whose unit helpers it borrows.
##
## How one measurement goes:
##   1. A fresh scratch field is laid out (see STANDARD_LAYOUT / PUSH_LAYOUT):
##      the reference caster, five enemy probes, an ally probe, a corpse and an
##      empty tile. The first enemy, the ally, the corpse and the empty tile
##      are one step from the caster, so even a touch spell reaches; the other
##      enemies are spread so that the size, shape and origin of an area decide
##      which of them it catches.
##   2. CombatManager.measure_mode is switched on, so the dice hold still: no
##      ±15% variance, every percentage chance succeeds, every random pick takes
##      the first option, and every save goes the way `branch` says (0 = fails,
##      1 = passes). Every roll the cast ASKS for is still written down (the
##      `rolls` key), so a changed chance, DC or pool shows. The calendar is
##      pinned to one day, because the moon and the weekday change spellpower.
##   3. The RNG is seeded and the spell is cast the real way, through
##      CombatManager.cast_spell (or _use_scroll, or the overworld resolver).
##   4. What changed is written down — the trace — and the field is cleared.
##
## Two reference casters (`setup.caster`):
##   strong   every magic skill and Ritual at 10, Focus 20: everything a spell
##            can scale with is switched on, so nothing that scales is zero
##   normal   only the spell's own school skill, at the spell's level, Focus
##            12: typical play, where the clamps and ceilings (zone turns,
##            cost discounts) are not reached
##
## The trace (every key is always present):
##   mana_spent  what the cast charged
##   units       per reference unit: hp_delta, mana_delta, `statuses` (the list
##               it carries afterwards as [status, duration, value, stacks]) and
##               `flags` (unit flags, stat modifiers, holds and metas the cast
##               changed, as name -> value afterwards)
##   spawned     units that were not there before, as
##               [name, team, count, max_hp, [tiles]]
##   zones       zones on the ground afterwards, as [id, tiles, turns]
##   terrain     tiles the cast changed, as [x, y, type, walkable, effect,
##               effect_duration, effect_value, obstacle, obstacle_hp]
##   obstacles   timed obstacles afterwards, as [[x, y], turns_left]
##   guarded     guard redirections afterwards, as [ward, guard, chance, turns]
##   moved       reference units that changed tile, as [unit, from, to]
##   killed      reference units that died (or went down bleeding) in the cast
##   gold        gold the cast paid out
##   rolls       every roll request, in order (CombatManager.measure_rolls)
##   success, reason   what cast_spell answered
##   log         the ordered list of what happened, "<unit>:<kind>", read from
##               the cast's results (each result's effects_applied types). The
##               unit names which probe each effect reached.

const StatusMeasure = preload("res://tools/status_measure.gd")

## Prefixes of a measurement name that is not a plain combat cast.
const SCROLL_PREFIX: String = "scroll:"
const OVERWORLD_PREFIX: String = "overworld:"

## The seed set immediately before each cast. Rolls measure mode does not
## hold still (there should be none in a spell cast) still come up the same.
const SEED: int = 20261127

## The day the calendar is pinned to while measuring. Day 0 is lunar day 1
## (neither full nor new moon) and weekday 0, whose favoured school is Fire,
## so every Fire spell is measured with the +20% weekday bonus.
const REFERENCE_HOUR: int = 0

## Where each reference unit stands. Spell distance counts a diagonal as one
## step (it was Manhattan until 2026-12-10); either way the first
## enemy, the ally, the corpse and the ground tile are one step from the
## caster. Aimed at `enemy`, the areas catch, for example:
##   circle 2   enemy, enemy_2, enemy_5        circle 3   all five
##   line 3     enemy_2, enemy_3 (a line starts one tile past where it is
##              aimed, so it runs along the row behind `enemy`)
##   line 2     enemy_2 only                   cone 3     enemy_2..enemy_4
##   nova 2     enemy_5 (the ring misses the centre and enemy_2)
const STANDARD_LAYOUT: Dictionary = {
	"caster": Vector2i(20, 15),
	"enemy": Vector2i(21, 15),
	"enemy_2": Vector2i(22, 15),
	"enemy_3": Vector2i(24, 15),
	"enemy_4": Vector2i(23, 16),
	"enemy_5": Vector2i(21, 13),
	"ally": Vector2i(20, 16),
	"corpse": Vector2i(19, 15),
	"ground": Vector2i(20, 14),   # left empty: the tile a summon or a blink aims at
}

## The layout for a spell that pushes. The field is moved left, and every
## enemy stands on its own row with its push direction (AoEResolver._dir4,
## straight away from the caster) pointing along that row (+x), so each lane
## is clear for 30+ tiles and the normal caster's pushes travel their full
## distance. For the strong caster, whose pushes would run to the edge of the
## grid, a wall stands PUSH_WALL_STEP tiles down each lane (PUSH_WALLS): every
## push is stopped at once and its slam is measured.
const PUSH_LAYOUT: Dictionary = {
	"caster": Vector2i(8, 15),
	"enemy": Vector2i(9, 15),
	"enemy_2": Vector2i(11, 14),
	"enemy_3": Vector2i(12, 16),
	"enemy_4": Vector2i(13, 17),
	"enemy_5": Vector2i(13, 13),
	"ally": Vector2i(8, 16),
	"corpse": Vector2i(7, 15),
	"ground": Vector2i(8, 14),
}
const PUSH_WALL_STEP: int = 1
const PUSH_WALLS: Array[Vector2i] = [
	Vector2i(10, 15), Vector2i(12, 14), Vector2i(13, 16), Vector2i(14, 17),
	Vector2i(14, 13),
]

## Health. Every probe has PROBE_MAX_HP; the enemies, the caster and the
## corpse's revival maximum sit at PROBE_HP_START, the ally at half, so a heal
## never meets the max-HP cap. The strong caster's spellpower is in the
## thousands (Focus 20 and eleven skills at 10, through the skill curves), so
## a capstone hits for tens of thousands; a spell measured as "took all the
## health there was" would hide whatever its real number became.
const PROBE_MAX_HP: int = 1000000
const PROBE_HP_START: int = 900000
const ALLY_HP_START: int = 500000
## Mana: probes half full, for drains and transfers; casters half full of a
## pool far larger than any drain, so mana a spell gives the caster is visible
## in full.
const PROBE_MAX_MANA: int = 100000
const STRONG_MAX_MANA: int = 1000000
const NORMAL_MAX_MANA: int = 1000000

## The strong caster: a party sheet with every magic skill and Ritual at 10
## and Focus 20. No perks, no talisman, so a perk hook never fires here; perk
## hooks are measured on their own in Task 3.
const CASTER_SKILLS: Array[String] = [
	"space_magic", "air_magic", "fire_magic", "water_magic", "earth_magic",
	"sorcery", "enchantment", "summoning", "white_magic", "black_magic", "ritual",
]
const CASTER_SKILL_LEVEL: int = 10
const CASTER_FOCUS: int = 20
## The normal caster: Focus 12 and the spell's first school's skill at the
## spell's level (setup.skill / setup.level), nothing else.
const NORMAL_FOCUS: int = 12

## The two casters, in the order the fixture lists them.
const CASTERS: Array[String] = ["strong", "normal"]

## Statuses each unit carries before the cast, so a cleanse, a dispel, a steal
## or a spell that feeds on Burning has something to work on. Applied the real
## way, duration 5, value 0, no source.
const PRELOAD: Dictionary = {
	"caster": ["Poisoned"],
	"enemy": ["Burning", "Hasted"],
	"ally": ["Poisoned", "Burning", "Slowed", "Confused"],
}
const PRELOAD_DURATION: int = 5

## The roles, in the order the trace lists them.
const ROLES: Array[String] = [
	"caster", "enemy", "enemy_2", "enemy_3", "enemy_4", "enemy_5", "ally", "corpse",
]
const ENEMY_ROLES: Array[String] = ["enemy", "enemy_2", "enemy_3", "enemy_4", "enemy_5"]

## The three spells whose scroll path is recorded (damage, buff, heal).
const SCROLL_SPELLS: Array[String] = ["firebolt", "bark_skin", "lesser_heal"]

## The unit fields a cast may change that are not health, mana or statuses.
const UNIT_FLAGS: Array[String] = [
	"is_stealthed", "see_through_stealth", "corpse_destroyed",
	"is_marked", "facing", "team",
	"stat_modifiers", "temp_hp", "actions_remaining",
	"intrinsic_auras", "active_mantras",
]

## Kept between overworld measurements: the character sheet the map resolver
## lives on (scenes/ui/main_menu.tscn), instanced once.
static var _menu: Node = null


# ── Set-up ───────────────────────────────────────────────────────────────────

## How a spell is measured with caster `kind`: which caster, which of its
## skills, where it is aimed and on which layout. Worked out from the spell's
## data at capture and STORED in the fixture, so a later change to how a spell
## describes itself cannot move the measurement.
static func setup_for(spell: Dictionary, kind: String) -> Dictionary:
	var schools: Array = spell.get("schools", [])
	var school: String = str(schools[0]).to_lower() if not schools.is_empty() else ""
	return {
		"caster": kind,
		"skill": str(CharacterSystem.SCHOOL_SKILLS.get(school, school)),
		"level": mini(int(spell.get("level", 1)), 10),
		"aim": aim_for(spell),
		"layout": "push" if spell.has("push") else "standard",
	}


## Which reference tile a spell is cast at, from its target block.
static func aim_for(spell: Dictionary) -> String:
	var target: Dictionary = spell.get("target", {})
	var type: String = str(target.get("type", "single"))
	var eligible: String = str(target.get("eligible", ""))
	if type == "self" or eligible == "self":
		return "caster"
	if type == "corpse" or eligible in ["corpse", "dead_ally"]:
		return "corpse"
	if type == "ground" and not spell.has("aoe"):
		return "ground"
	if eligible in ["ally", "ally_or_self", "party"] or type in ["party", "two_allies"]:
		return "ally"
	return "enemy"


## Does the spell carry a save in its data? Such a spell is measured on both
## branches whether or not the two come out different.
static func has_save(spell: Dictionary) -> bool:
	if spell.has("save_type") or spell.has("on_failed_save") or spell.has("on_passed_save"):
		return true
	for side in ["on_enemies", "on_allies"]:
		if spell.get(side, {}).has("save_type"):
			return true
	return false


# ── The zone duration formula ────────────────────────────────────────────────

## The spellpower bonuses zone_turns_for asks about. Every zone spell's
## duration is "spellpower", and both reference casters' bonuses are far over
## the 12-turn ceiling, so a cast alone always records 12; these points sit
## below, at and above the 2..12 clamp and pin the formula itself.
const ZONE_TURN_BONUSES: Array[int] = [0, 5, 10, 20]


## For a spell that places a zone: CombatManager.zone_turns at each of
## ZONE_TURN_BONUSES, as {"0": turns, "5": turns, ...}, asked with the same
## container the cast hands it. Since stage 3a Task 4 that is the spell's
## `zone` effect (EffectResolver._do_zone passes the effect, whose `duration`
## the migration copied from the spell); before, it was the spell itself.
## {} for a spell that places no zone.
static func zone_turns_for(spell_id: String) -> Dictionary:
	var spell: Dictionary = CombatManager.get_spell(spell_id)
	var container: Dictionary = {}
	for effect in spell.get("effects", []):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "zone":
			container = effect
			break
	if container.is_empty():
		return {}
	var out: Dictionary = {}
	for bonus in ZONE_TURN_BONUSES:
		out[str(bonus)] = CombatManager.zone_turns(container, bonus)
	return out


# ── The measurement ──────────────────────────────────────────────────────────

## Measure `spell_id` (or "scroll:<id>", "overworld:<id>") with every save
## going `branch` (0 fails, 1 passes), set up as `setup` says (setup_for; an
## empty setup is the strong caster's default for that spell).
static func measure(host: Node, grid: CombatGrid, spell_id: String, branch: int,
		setup: Dictionary = {}) -> Dictionary:
	var id: String = spell_id.trim_prefix(OVERWORLD_PREFIX).trim_prefix(SCROLL_PREFIX)
	var spell: Dictionary = CombatManager.get_spell(id)
	if setup.is_empty():
		setup = setup_for(spell, "strong")
	if spell_id.begins_with(OVERWORLD_PREFIX):
		return _measure_overworld(host, id, setup)

	var saved: Dictionary = _hold_still(branch)
	_clear_field(grid)
	var layout: Dictionary = PUSH_LAYOUT if str(setup.get("layout", "")) == "push" \
		else STANDARD_LAYOUT
	var roles: Dictionary = _build_field(host, grid, setup, layout)
	var caster: CombatUnit = roles["caster"]
	var before: Dictionary = _snapshot(roles)
	var ground_before: Dictionary = _terrain(grid)
	var gold_before: int = GameState.gold
	var at: Vector2i = layout.get(str(setup.get("aim", "enemy")), layout["enemy"])

	CombatManager.measure_rolls.clear()
	seed(SEED)
	var result: Dictionary
	if spell_id.begins_with(SCROLL_PREFIX):
		var scroll: Dictionary = {"name": "Measured scroll", "type": "scroll",
			"spell_id": id, "spell_bonus": 0}
		result = CombatManager._use_scroll(caster, scroll, at)
	else:
		result = CombatManager.cast_spell(caster, id, at)

	var trace: Dictionary = _trace(result, roles, before, ground_before, grid,
		GameState.gold - gold_before)
	CombatManager.measure_rolls.clear()
	_clear_field(grid)
	_let_go(saved)
	return trace


# ── Holding the dice and the calendar still ─────────────────────────────────

static func _hold_still(branch: int) -> Dictionary:
	var saved: Dictionary = {
		"mode": CombatManager.measure_mode,
		"forced": CombatManager.forced_save,
		"hours": GameState.hours_elapsed,
		"gold": GameState.gold,
		"terrain": CombatManager.battlefield_overworld_terrain,
	}
	CombatManager.measure_mode = true
	CombatManager.forced_save = branch
	GameState.hours_elapsed = REFERENCE_HOUR
	CombatManager.battlefield_overworld_terrain = -1
	return saved


static func _let_go(saved: Dictionary) -> void:
	CombatManager.measure_mode = saved.mode
	CombatManager.forced_save = saved.forced
	GameState.hours_elapsed = saved.hours
	GameState.gold = saved.gold
	CombatManager.battlefield_overworld_terrain = saved.terrain


# ── The scratch field ────────────────────────────────────────────────────────

## Lay out the reference units and make the caster the unit whose turn it is.
static func _build_field(host: Node, grid: CombatGrid, setup: Dictionary,
		layout: Dictionary) -> Dictionary:
	var roles: Dictionary = {}
	roles["caster"] = _make_caster(host, grid, setup, layout["caster"])
	for role in ENEMY_ROLES:
		roles[role] = _make_probe(host, grid, role, CombatManager.Team.ENEMY, layout[role])
	roles["ally"] = _make_probe(host, grid, "ally", CombatManager.Team.PLAYER, layout["ally"])
	var ally: CombatUnit = roles["ally"]
	ally.current_hp = ALLY_HP_START
	ally.character_data["derived"]["current_hp"] = ALLY_HP_START
	var corpse: CombatUnit = _make_probe(host, grid, "corpse", CombatManager.Team.PLAYER,
		layout["corpse"])
	corpse.is_dead = true
	corpse.is_bleeding_out = false
	corpse.current_hp = 0
	corpse.character_data["derived"]["current_hp"] = 0
	roles["corpse"] = corpse

	if str(setup.get("layout", "")) == "push" and str(setup.get("caster", "")) == "strong":
		for wall in PUSH_WALLS:
			grid.tiles[wall].walkable = false

	for role in PRELOAD:
		for status in PRELOAD[role]:
			CombatManager._apply_status_effect(roles[role], status, PRELOAD_DURATION, 0, null)

	var caster: CombatUnit = roles["caster"]
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0
	return roles


## The reference caster's character sheet (the overworld party uses it too).
static func caster_sheet(setup: Dictionary) -> Dictionary:
	var c: Dictionary = CharacterSystem.create_blank_character()
	c["name"] = "RefCaster"
	var skills: Dictionary = {}
	if str(setup.get("caster", "strong")) == "normal":
		c["attributes"]["focus"] = NORMAL_FOCUS
		if str(setup.get("skill", "")) != "":
			skills[str(setup.skill)] = int(setup.get("level", 1))
	else:
		c["attributes"]["focus"] = CASTER_FOCUS
		for skill in CASTER_SKILLS:
			skills[skill] = CASTER_SKILL_LEVEL
	c["skills"] = skills
	c["perks"] = []
	CharacterSystem.update_derived_stats(c)
	return c


static func _make_caster(host: Node, grid: CombatGrid, setup: Dictionary,
		at: Vector2i) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "RefCaster"
	unit.team = CombatManager.Team.PLAYER
	unit.character_data = caster_sheet(setup)
	host.add_child(unit)
	var max_mana: int = NORMAL_MAX_MANA if str(setup.get("caster", "")) == "normal" \
		else STRONG_MAX_MANA
	_set_pools(unit, PROBE_HP_START, max_mana, max_mana / 2)
	StatusMeasure._place(unit, grid, at)
	return unit


static func _make_probe(host: Node, grid: CombatGrid, role: String, team: int,
		at: Vector2i) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "Ref" + role.capitalize().replace(" ", "")
	unit.team = team
	unit.character_data = CharacterSystem.create_blank_character()
	unit.character_data["name"] = unit.unit_name
	unit.character_data["perks"] = []
	CharacterSystem.update_derived_stats(unit.character_data)
	host.add_child(unit)
	_set_pools(unit, PROBE_HP_START, PROBE_MAX_MANA, PROBE_MAX_MANA / 2)
	StatusMeasure._place(unit, grid, at)
	return unit


## PROBE_MAX_HP health at `hp`, mana as given, on the unit and its sheet alike.
static func _set_pools(unit: CombatUnit, hp: int, max_mana: int, mana: int) -> void:
	unit.max_hp = PROBE_MAX_HP
	unit.current_hp = hp
	unit.max_mana = max_mana
	unit.current_mana = mana
	var d: Dictionary = unit.character_data["derived"]
	d["max_hp"] = PROBE_MAX_HP
	d["current_hp"] = hp
	d["max_mana"] = max_mana
	d["current_mana"] = mana


## Take every unit, zone and mark off the field, so one measurement can never
## leak into the next.
static func _clear_field(grid: CombatGrid) -> void:
	for unit in CombatManager.all_units.duplicate():
		if is_instance_valid(unit):
			StatusMeasure.remove_unit(unit, grid)
	CombatManager.all_units.clear()
	CombatManager.turn_order.clear()
	CombatManager.current_unit_index = 0
	CombatManager.active_zones.clear()
	CombatManager._timed_obstacles.clear()
	CombatManager._ignoring_resistance = false
	grid.unit_positions.clear()
	grid._initialize_grid()


# ── Reading what happened ────────────────────────────────────────────────────

static func _snapshot(roles: Dictionary) -> Dictionary:
	var snap: Dictionary = {}
	for role in ROLES:
		var u: CombatUnit = roles[role]
		snap[role] = {"hp": u.current_hp, "mana": u.current_mana,
			"pos": u.grid_position, "dead": u.is_dead, "down": u.is_bleeding_out,
			"flags": _flags(u, roles)}
	return snap


## A unit's UNIT_FLAGS, holds and metas, made JSON-safe.
static func _flags(u: CombatUnit, roles: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for name in UNIT_FLAGS:
		if name in u:
			out[name] = _safe(u.get(name), roles)
	var holds: Array = []
	for h in u.effect_holds:
		# source_id is a status instance id, a counter; left out on purpose.
		holds.append([str(h.get("value", "")), str(h.get("mode", "")),
			_safe(h.get("amount", 0), roles)])
	out["effect_holds"] = holds
	var metas: Array = []
	for m in u.get_meta_list():
		# When each status ended (target_had_recently's memory, 3b): every
		# cleanse writes it, and what it remembers the statuses already show.
		# The round of its last attack (target_attacked_recently, leftovers):
		# bookkeeping, as above.
		if str(m) in ["ended_statuses", "last_attack_round"]:
			continue
		metas.append([str(m), _safe(u.get_meta(m), roles)])
	metas.sort()
	out["metas"] = metas
	return out


## A value as JSON can hold it: a reference unit by its role, any other node
## as "unit:<name>", a tile as [x, y].
static func _safe(v: Variant, roles: Dictionary) -> Variant:
	if v is Node:
		for role in roles:
			if roles[role] == v:
				return role
		return "unit:" + str(v.get("unit_name")) if is_instance_valid(v) else "freed"
	if v is Vector2i or v is Vector2:
		return [int(v.x), int(v.y)]
	if v is Dictionary:
		var d: Dictionary = {}
		for k in v:
			d[str(k)] = _safe(v[k], roles)
		return d
	if v is Array:
		var a: Array = []
		for item in v:
			a.append(_safe(item, roles))
		return a
	if v is Object:
		return str(v.get_class())
	return v


## Every tile's terrain state, keyed by tile.
static func _terrain(grid: CombatGrid) -> Dictionary:
	var out: Dictionary = {}
	for pos in grid.tiles:
		var t = grid.tiles[pos]
		out[pos] = [pos.x, pos.y, t.type, t.walkable, t.effect, t.effect_duration,
			t.effect_value, t.obstacle, t.obstacle_hp]
	return out


static func _trace(result: Dictionary, roles: Dictionary, before: Dictionary,
		ground_before: Dictionary, grid: CombatGrid, gold: int) -> Dictionary:
	var units: Dictionary = {}
	var moved: Array = []
	var killed: Array = []
	for role in ROLES:
		var u: CombatUnit = roles[role]
		var was: Dictionary = before[role]
		var flags_now: Dictionary = _flags(u, roles)
		var changed: Dictionary = {}
		for name in flags_now:
			if JSON.stringify(flags_now[name]) != JSON.stringify(was.flags.get(name)):
				changed[name] = flags_now[name]
		units[role] = {
			"hp_delta": u.current_hp - int(was.hp),
			"mana_delta": u.current_mana - int(was.mana),
			"statuses": status_list(u.status_effects),
			"flags": changed,
		}
		if u.grid_position != was.pos:
			moved.append([role, _xy(was.pos), _xy(u.grid_position)])
		if u.is_dead and not was.dead:
			killed.append(role)
		elif u.is_bleeding_out and not was.down:
			killed.append(role + " (bleeding out)")

	# Anyone on the field now who was not laid out by _build_field.
	var known: Array = roles.values()
	var groups: Dictionary = {}
	var order: Array[String] = []
	for unit in CombatManager.all_units:
		if not is_instance_valid(unit) or unit in known:
			continue
		var key: String = "%s|%d" % [unit.unit_name, unit.team]
		if not groups.has(key):
			groups[key] = [unit.unit_name, unit.team, 0, unit.max_hp, []]
			order.append(key)
		groups[key][2] += 1
		groups[key][4].append(_xy(unit.grid_position))
	var spawned: Array = []
	for key in order:
		spawned.append(groups[key])

	var zones: Array = []
	for zone in CombatManager.active_zones:
		zones.append([str(zone.get("id", "")), zone.get("tiles", {}).size(),
			int(zone.get("turns_left", 0))])

	var terrain: Array = []
	var ground_now: Dictionary = _terrain(grid)
	var tiles: Array = ground_now.keys()
	tiles.sort()
	for pos in tiles:
		if ground_now[pos] != ground_before.get(pos):
			terrain.append(ground_now[pos])

	var obstacles: Array = []
	for o in CombatManager._timed_obstacles:
		obstacles.append([_safe(o.get("pos", Vector2i.ZERO), roles), int(o.get("turns_left", 0))])

	# Who guards whom: a `guarded` status's carrier and its applier (perks P2).
	var guarded: Array = []
	for u in CombatManager.all_units:
		if not is_instance_valid(u):
			continue
		for g in StatusRules.entries_with_flag(u, "guarded"):
			var chance: int = int(g.get("value", 0))
			guarded.append([_safe(u, roles), _safe(g.get("source"), roles),
				snappedf(float(chance if chance > 0 else 50) / 100.0, 0.001), int(g.get("duration", 0))])

	return {
		"mana_spent": int(result.get("mana_cost", 0)),
		"units": units,
		"spawned": spawned,
		"zones": zones,
		"terrain": terrain,
		"obstacles": obstacles,
		"guarded": guarded,
		"moved": moved,
		"killed": killed,
		"gold": gold,
		"rolls": _safe(CombatManager.measure_rolls, roles),
		"success": bool(result.get("success", false)),
		"reason": str(result.get("reason", "")),
		"log": _log(result, roles),
	}


## A unit's statuses as [status, duration, value, stacks], in the order they
## sit on the unit.
static func status_list(entries: Array) -> Array:
	var out: Array = []
	for e in entries:
		var value: Variant = e.get("value", 0)
		out.append([str(e.get("status", "")), int(e.get("duration", 0)),
			int(value) if (value is int or value is float) else str(value),
			int(e.get("stacks", 1))])
	return out


## The ordered list of what the cast reports it did, "<unit>:<kind>". A result
## names its target; a summon, decoy or cloud result has no target and is the
## caster's doing.
static func _log(result: Dictionary, roles: Dictionary) -> Array:
	var names: Dictionary = {}
	for role in ROLES:
		names[roles[role]] = role
	var out: Array = []
	for r in result.get("results", []):
		if not r is Dictionary:
			continue
		var who: String = "caster"
		var target: Variant = r.get("target", null)
		if target is Node:
			who = names.get(target, "other")
		if r.has("effects_applied"):
			for e in r.effects_applied:
				out.append("%s:%s" % [who, str(e.get("type", "?"))])
		elif r.has("type"):
			out.append("%s:%s" % [who, str(r.type)])
		elif r.has("effect"):
			out.append("%s:%s" % [who, str(r.effect)])
	return out


static func _xy(v: Vector2i) -> Array:
	return [v.x, v.y]


# ── The overworld cast ───────────────────────────────────────────────────────

## Cast `id` on the map, through the character sheet's own path: the cast is
## left pending and finished with main_menu.gd resolve_pending_map_cast, which
## charges the mana and calls _apply_overworld_spell, as the map does once a
## target is chosen. The party is two: the reference caster (setup.caster)
## and an ally probe. Both have 10000 max HP at 1000 and 1000 max stamina at
## 100, so no heal meets a cap, and carry the PRELOAD statuses as overworld
## statuses at duration 3. units carry a stamina_delta besides; spawned,
## zones and the other field keys are present and empty, so every trace has
## one shape.
static func _measure_overworld(host: Node, id: String, setup: Dictionary) -> Dictionary:
	if _menu == null or not is_instance_valid(_menu):
		_menu = load("res://scenes/ui/main_menu.tscn").instantiate()
		host.add_child(_menu)

	var saved_party: Array = CharacterSystem.party.duplicate()
	var saved_fallen: Array = CharacterSystem.fallen.duplicate()
	var saved_gold: int = GameState.gold
	CharacterSystem.party.clear()
	var sheets: Dictionary = {"caster": caster_sheet(setup),
		"ally": CharacterSystem.create_blank_character()}
	sheets["ally"]["name"] = "RefAlly"
	CharacterSystem.update_derived_stats(sheets["ally"])
	var before: Dictionary = {}
	var props: Array[String] = []
	for role in ["caster", "ally"]:
		var c: Dictionary = sheets[role]
		var d: Dictionary = c["derived"]
		# The pools (10000 HP, 1000 mana, 1000 stamina) come from a measuring
		# amulet rather than written over `derived`, so a recompute of the
		# sheet mid-cast (a cleanse on a party sheet does one, stage 5) finds
		# the same maxima.
		var prop: String = ItemSystem.register_runtime_item({"name": "Measuring amulet",
			"type": "amulet", "slot": "amulet", "rarity": "common", "weight": 0, "value": 0,
			"requirements": {}, "abilities": [], "description": "",
			"stats": {"max_hp": 10000 - int(d.get("max_hp", 0)),
				"max_mana": 1000 - int(d.get("max_mana", 0)),
				"max_stamina": 1000 - int(d.get("max_stamina", 0))}})
		props.append(prop)
		c["equipment"]["amulet"] = prop
		CharacterSystem.update_derived_stats(c)
		d["current_hp"] = 1000
		d["current_stamina"] = 100
		d["current_mana"] = 1000
		var ow: Array = []
		for status in PRELOAD[role]:
			ow.append({"status": status, "duration": 3})
		c["statuses"] = ow
		StatusRules.ensure_ids(ow)
		before[role] = {"hp": 1000, "mana": 1000, "stamina": 100}
		CharacterSystem.party.append(c)

	var spell: Dictionary = CombatManager.get_spell(id)
	CombatManager.measure_rolls.clear()
	var was_mode: bool = CombatManager.measure_mode
	CombatManager.measure_mode = true
	# The toast text it returns is wording, not numbers, and is not recorded.
	_menu._pending_map_cast = {"spell_id": id, "spell_data": spell,
		"caster": CharacterSystem.party[0]}
	_menu.resolve_pending_map_cast(Vector2i(-1, -1))
	CombatManager.measure_mode = was_mode

	var units: Dictionary = {}
	for role in ["caster", "ally"]:
		var c: Dictionary = sheets[role]
		var d: Dictionary = c["derived"]
		var statuses: Array = []
		for e in c.get("statuses", []):
			statuses.append([str(e.get("status", "")), int(e.get("duration", 0))])
		units[role] = {
			"hp_delta": int(d.get("current_hp", 0)) - int(before[role].hp),
			"mana_delta": int(d.get("current_mana", 0)) - int(before[role].mana),
			"stamina_delta": int(d.get("current_stamina", 0)) - int(before[role].stamina),
			"statuses": statuses,
		}
	var gold: int = GameState.gold - saved_gold
	var rolls: Array = CombatManager.measure_rolls.duplicate()
	CombatManager.measure_rolls.clear()

	CharacterSystem.party.assign(saved_party)
	for prop in props:
		ItemSystem.remove_runtime_item(prop)
	CharacterSystem.fallen.assign(saved_fallen)
	GameState.gold = saved_gold
	return {
		"mana_spent": -int(units.caster.mana_delta), "units": units, "spawned": [],
		"zones": [], "terrain": [], "obstacles": [], "guarded": [], "moved": [],
		"killed": [], "gold": gold, "rolls": rolls, "success": not spell.is_empty(),
		"reason": "" if not spell.is_empty() else "Unknown spell",
		"log": [],
	}


# ── Comparing two traces ─────────────────────────────────────────────────────

## Every difference between the trace wanted and the trace got, one line each,
## "path: wanted X, got Y". Both are passed through JSON first, so a trace
## read back from the fixture (whose numbers are floats) and one fresh from a
## cast (whose numbers are ints) compare equal when they say the same thing.
static func compare(want: Variant, got: Variant) -> Array[String]:
	var out: Array[String] = []
	_diff("", _plain(want), _plain(got), out)
	return out


static func _plain(v: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(v))


static func _diff(path: String, want: Variant, got: Variant, out: Array[String]) -> void:
	if want is Dictionary and got is Dictionary:
		var keys: Array = want.keys()
		for k in got.keys():
			if not k in keys:
				keys.append(k)
		keys.sort()
		for k in keys:
			var sub: String = str(k) if path == "" else path + "." + str(k)
			if not want.has(k):
				out.append("%s: not in the baseline, got %s" % [sub, JSON.stringify(got[k])])
			elif not got.has(k):
				out.append("%s: missing, wanted %s" % [sub, JSON.stringify(want[k])])
			else:
				_diff(sub, want[k], got[k], out)
		return
	if want != got:
		out.append("%s: wanted %s, got %s" % [path, JSON.stringify(want), JSON.stringify(got)])
