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
##   1. A fresh scratch field is laid out (see LAYOUT): the reference caster,
##      an enemy probe, an ally probe, a corpse and an empty tile, all one step
##      from the caster so even a touch spell reaches.
##   2. CombatManager.measure_mode is switched on, so the dice hold still: no
##      ±15% variance, every percentage chance succeeds, every random pick takes
##      the first option, and every save goes the way `branch` says (0 = fails,
##      1 = passes). The calendar is pinned to one day, because the moon and
##      the weekday change spellpower.
##   3. The RNG is seeded and the spell is cast the real way, through
##      CombatManager.cast_spell (or _use_scroll, or the overworld resolver).
##   4. What changed is written down — the trace — and the field is cleared.
##
## The trace (every key is always present):
##   mana_spent  what the cast charged
##   units       per reference unit: hp_delta, mana_delta, and `statuses`, the
##               list it carries afterwards as [status, duration, value, stacks]
##   spawned     units that were not there before, as [name, team, count, max_hp]
##   zones       zones on the ground afterwards, as [id, tiles, turns]
##   moved       reference units that changed tile, as [unit, from, to]
##   killed      reference units that died (or went down bleeding) in the cast
##   gold        gold the cast paid out
##   success, reason   what cast_spell answered
##   log         the ordered list of what happened, "<unit>:<kind>", read from
##               the cast's results (each result's effects_applied types)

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

## Where each reference unit stands. Spell distance is Manhattan, so every one
## of them is exactly one step from the caster.
const LAYOUT: Dictionary = {
	"caster": Vector2i(20, 15),
	"enemy": Vector2i(21, 15),
	"ally": Vector2i(20, 16),
	"corpse": Vector2i(19, 15),
	"ground": Vector2i(20, 14),   # left empty: the tile a summon or a blink aims at
}

## Every reference unit has this much health and starts at 90% of it, so a
## heal has room to show and no hit is cut short by running out of health.
## It has to be this large: the reference caster's spellpower is in the
## thousands (Focus 20 and eleven skills at 10, through the skill curves), so
## a capstone hits for tens of thousands, and a spell measured as "took all
## the health there was" would hide whatever its real number became.
## Probes carry mana in the same spirit, half full, for drains and transfers.
const PROBE_MAX_HP: int = 1000000
const PROBE_HP_START: int = 900000
const PROBE_MAX_MANA: int = 100000
const CASTER_MANA: int = 9999

## The reference caster: a party sheet with every magic skill and Ritual at 10
## and Focus 20. No perks, no talisman, so a perk hook never fires here; perk
## hooks are measured on their own in Task 3.
const CASTER_SKILLS: Array[String] = [
	"space_magic", "air_magic", "fire_magic", "water_magic", "earth_magic",
	"sorcery", "enchantment", "summoning", "white_magic", "black_magic", "ritual",
]
const CASTER_SKILL_LEVEL: int = 10
const CASTER_FOCUS: int = 20

## Statuses each unit carries before the cast, so a cleanse, a dispel, a steal
## or a spell that feeds on Burning has something to work on. Applied the real
## way, duration 5, value 0, no source.
const PRELOAD: Dictionary = {
	"caster": ["Poisoned"],
	"enemy": ["Burning", "Hasted"],
	"ally": ["Poisoned", "Burning", "Slowed", "Confused"],
	"corpse": [],
}
const PRELOAD_DURATION: int = 5

## The roles, in the order the trace lists them.
const ROLES: Array[String] = ["caster", "enemy", "ally", "corpse"]

## The three spells whose scroll path is recorded (damage, buff, heal).
const SCROLL_SPELLS: Array[String] = ["firebolt", "bark_skin", "lesser_heal"]

## Kept between overworld measurements: the character sheet the map resolver
## lives on (scenes/ui/main_menu.tscn), instanced once.
static var _menu: Node = null


# ── The measurement ──────────────────────────────────────────────────────────

## Measure `spell_id` (or "scroll:<id>", "overworld:<id>") with every save
## going `branch` (0 fails, 1 passes). `aim` names the reference tile to cast
## at — "caster", "enemy", "ally", "corpse" or "ground"; empty works it out
## from the spell's target (aim_for). The fixture stores the aim it used, so a
## later change to how a spell describes its target cannot move the aim.
static func measure(host: Node, grid: CombatGrid, spell_id: String, branch: int,
		aim: String = "") -> Dictionary:
	if spell_id.begins_with(OVERWORLD_PREFIX):
		return _measure_overworld(host, spell_id.trim_prefix(OVERWORLD_PREFIX))

	var by_scroll: bool = spell_id.begins_with(SCROLL_PREFIX)
	var id: String = spell_id.trim_prefix(SCROLL_PREFIX)

	var saved: Dictionary = _hold_still(branch)
	_clear_field(grid)
	var roles: Dictionary = _build_field(host, grid)
	var caster: CombatUnit = roles["caster"]
	var before: Dictionary = _snapshot(roles)
	var gold_before: int = GameState.gold

	var spell: Dictionary = CombatManager.get_spell(id)
	if aim == "":
		aim = aim_for(spell)
	var at: Vector2i = LAYOUT.get(aim, LAYOUT["enemy"])

	seed(SEED)
	var result: Dictionary
	if by_scroll:
		var scroll: Dictionary = {"name": "Measured scroll", "type": "scroll",
			"spell_id": id, "spell_bonus": 0}
		result = CombatManager._use_scroll(caster, scroll, at)
	else:
		result = CombatManager.cast_spell(caster, id, at)

	var trace: Dictionary = _trace(result, roles, before, GameState.gold - gold_before)
	_clear_field(grid)
	_let_go(saved)
	return trace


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
static func _build_field(host: Node, grid: CombatGrid) -> Dictionary:
	var roles: Dictionary = {}
	roles["caster"] = _make_caster(host, grid)
	roles["enemy"] = _make_probe(host, grid, "enemy", CombatManager.Team.ENEMY)
	roles["ally"] = _make_probe(host, grid, "ally", CombatManager.Team.PLAYER)
	var corpse: CombatUnit = _make_probe(host, grid, "corpse", CombatManager.Team.PLAYER)
	corpse.is_dead = true
	corpse.is_bleeding_out = false
	corpse.current_hp = 0
	corpse.character_data["derived"]["current_hp"] = 0
	roles["corpse"] = corpse

	for role in ROLES:
		for status in PRELOAD[role]:
			CombatManager._apply_status_effect(roles[role], status, PRELOAD_DURATION, 0, null)

	var caster: CombatUnit = roles["caster"]
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0
	return roles


## The reference caster's character sheet, on its own so the overworld party
## can use the same one.
static func caster_sheet() -> Dictionary:
	var c: Dictionary = CharacterSystem.create_blank_character()
	c["name"] = "RefCaster"
	c["attributes"]["focus"] = CASTER_FOCUS
	var skills: Dictionary = {}
	for skill in CASTER_SKILLS:
		skills[skill] = CASTER_SKILL_LEVEL
	c["skills"] = skills
	c["perks"] = []
	CharacterSystem.update_derived_stats(c)
	return c


static func _make_caster(host: Node, grid: CombatGrid) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "RefCaster"
	unit.team = CombatManager.Team.PLAYER
	unit.character_data = caster_sheet()
	host.add_child(unit)
	_set_pools(unit, CASTER_MANA, CASTER_MANA)
	StatusMeasure._place(unit, grid, LAYOUT["caster"])
	return unit


static func _make_probe(host: Node, grid: CombatGrid, role: String, team: int) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "Ref" + role.capitalize()
	unit.team = team
	unit.character_data = CharacterSystem.create_blank_character()
	unit.character_data["name"] = unit.unit_name
	unit.character_data["perks"] = []
	CharacterSystem.update_derived_stats(unit.character_data)
	host.add_child(unit)
	_set_pools(unit, PROBE_MAX_MANA, PROBE_MAX_MANA / 2)
	StatusMeasure._place(unit, grid, LAYOUT[role])
	return unit


## PROBE_MAX_HP health at PROBE_HP_START, mana as given, on the unit and its
## sheet alike.
static func _set_pools(unit: CombatUnit, max_mana: int, mana: int) -> void:
	unit.max_hp = PROBE_MAX_HP
	unit.current_hp = PROBE_HP_START
	unit.max_mana = max_mana
	unit.current_mana = mana
	var d: Dictionary = unit.character_data["derived"]
	d["max_hp"] = PROBE_MAX_HP
	d["current_hp"] = unit.current_hp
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
	CombatManager._guarded.clear()
	CombatManager._lord_of_death_casters.clear()
	CombatManager._ignoring_resistance = false
	grid.unit_positions.clear()
	grid._initialize_grid()


# ── Reading what happened ────────────────────────────────────────────────────

static func _snapshot(roles: Dictionary) -> Dictionary:
	var snap: Dictionary = {}
	for role in ROLES:
		var u: CombatUnit = roles[role]
		snap[role] = {"hp": u.current_hp, "mana": u.current_mana,
			"pos": u.grid_position, "dead": u.is_dead, "down": u.is_bleeding_out}
	return snap


static func _trace(result: Dictionary, roles: Dictionary, before: Dictionary,
		gold: int) -> Dictionary:
	var units: Dictionary = {}
	var moved: Array = []
	var killed: Array = []
	for role in ROLES:
		var u: CombatUnit = roles[role]
		var was: Dictionary = before[role]
		units[role] = {
			"hp_delta": u.current_hp - int(was.hp),
			"mana_delta": u.current_mana - int(was.mana),
			"statuses": status_list(u.status_effects),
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
			groups[key] = [unit.unit_name, unit.team, 0, unit.max_hp]
			order.append(key)
		groups[key][2] += 1
	var spawned: Array = []
	for key in order:
		spawned.append(groups[key])

	var zones: Array = []
	for zone in CombatManager.active_zones:
		zones.append([str(zone.get("id", "")), zone.get("tiles", {}).size(),
			int(zone.get("turns_left", 0))])

	return {
		"mana_spent": int(result.get("mana_cost", 0)),
		"units": units,
		"spawned": spawned,
		"zones": zones,
		"moved": moved,
		"killed": killed,
		"gold": gold,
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

## Cast `id` on the map, through the character sheet's own resolver
## (main_menu.gd _apply_overworld_spell, the function the Cast button calls
## after it has charged the mana). The party is two: the reference caster and
## an ally probe, both at half health and stamina, carrying the PRELOAD
## statuses as overworld statuses at duration 3. Only units (with a
## stamina_delta besides), gold, success and reason carry anything; the other
## keys are present and empty, so every trace has one shape.
static func _measure_overworld(host: Node, id: String) -> Dictionary:
	if _menu == null or not is_instance_valid(_menu):
		_menu = load("res://scenes/ui/main_menu.tscn").instantiate()
		host.add_child(_menu)

	var saved_party: Array = CharacterSystem.party.duplicate()
	var saved_fallen: Array = CharacterSystem.fallen.duplicate()
	var saved_gold: int = GameState.gold
	CharacterSystem.party.clear()
	var sheets: Dictionary = {"caster": caster_sheet(),
		"ally": CharacterSystem.create_blank_character()}
	sheets["ally"]["name"] = "RefAlly"
	CharacterSystem.update_derived_stats(sheets["ally"])
	var before: Dictionary = {}
	for role in ["caster", "ally"]:
		var c: Dictionary = sheets[role]
		var d: Dictionary = c["derived"]
		d["current_hp"] = int(d.get("max_hp", 100) / 2)
		d["current_stamina"] = int(d.get("max_stamina", 50) / 2)
		var ow: Array = []
		for status in PRELOAD[role]:
			ow.append({"status": status, "duration": 3})
		c["overworld_statuses"] = ow
		before[role] = {"hp": int(d.current_hp), "mana": int(d.get("current_mana", 0)),
			"stamina": int(d.current_stamina)}
		CharacterSystem.party.append(c)

	var spell: Dictionary = CombatManager.get_spell(id)
	# The toast text it returns is wording, not numbers, and is not recorded.
	_menu._apply_overworld_spell(id, spell, CharacterSystem.party[0])

	var units: Dictionary = {}
	for role in ["caster", "ally"]:
		var c: Dictionary = sheets[role]
		var d: Dictionary = c["derived"]
		var statuses: Array = []
		for e in c.get("overworld_statuses", []):
			statuses.append([str(e.get("status", "")), int(e.get("duration", 0))])
		units[role] = {
			"hp_delta": int(d.get("current_hp", 0)) - int(before[role].hp),
			"mana_delta": int(d.get("current_mana", 0)) - int(before[role].mana),
			"stamina_delta": int(d.get("current_stamina", 0)) - int(before[role].stamina),
			"statuses": statuses,
		}
	var gold: int = GameState.gold - saved_gold

	CharacterSystem.party.assign(saved_party)
	CharacterSystem.fallen.assign(saved_fallen)
	GameState.gold = saved_gold
	return {
		"mana_spent": 0, "units": units, "spawned": [], "zones": [], "moved": [],
		"killed": [], "gold": gold, "success": not spell.is_empty(),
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
