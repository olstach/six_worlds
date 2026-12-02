extends RefCounted
## Measures what one perk does, as a "trace", for the perk normalization's
## baseline (tools/fixtures/perk_baseline.json, written once before P1 moved
## the hard-coded perk checks into data, compared by verify_perks.gd ever
## after). Loaded with preload(); no class_name, as it is a test tool.
##
## A reference unit (SpellMeasure's caster, on its standard field) is given
## the perk's skill(s) at the perk's required level and a weapon of that
## skill's type, and runs a fixed set of probes twice: once owning the perk,
## once not. The trace is every number that differs — what the perk does
## within these probes. Measure mode holds the dice; the RNG is seeded the
## same before each probe of both runs.
##
## Probes: the sheet and the getters; a blow struck and a blow taken; a kill;
## a cast of the cheapest spell of each magic school the perk needs; a turn
## start; six statuses tried on the unit and a push.

const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")

const SEED: int = 20261201
const SHEET_KEYS: Array[String] = ["dodge", "accuracy", "armor", "initiative", "damage",
	"spellpower", "crit_chance", "movement", "max_hp", "max_mana", "max_stamina",
	"mental_resistance_pct", "healing_pct", "damage_reduction_pct", "magic_resistance_pct",
	"resistances"]
const GETTERS: Array[String] = ["get_dodge", "get_accuracy", "get_armor", "get_initiative",
	"get_attack_damage", "get_spellpower", "get_movement", "get_crit_chance"]
const PROBE_STATUSES: Array[String] = ["Feared", "Charmed", "Stunned", "Poisoned", "Slowed", "Bleeding"]
## A weapon for each weapon skill (the first item of that type).
const WEAPON_FOR: Dictionary = {"swords": "iron_sword", "axes": "iron_axe", "maces": "iron_mace",
	"spears": "wooden_spear", "daggers": "iron_dagger", "ranged": "hunting_bow",
	"martial_arts": "wooden_staff"}
const SCHOOL_OF: Dictionary = {"fire_magic": "fire", "water_magic": "water", "air_magic": "air",
	"earth_magic": "earth", "space_magic": "space", "white_magic": "white", "black_magic": "black",
	"sorcery": "sorcery", "enchantment": "enchantment", "summoning": "summoning"}


## Every perk id: skill perks and cross perks, sorted.
static func perk_ids() -> Array[String]:
	var out: Array[String] = []
	for id in PerkSystem._skill_perks:
		out.append(str(id))
	for id in PerkSystem._cross_perks:
		out.append(str(id))
	out.sort()
	return out


## The skills (id -> level) a perk asks for.
static func skills_for(perk_id: String) -> Dictionary:
	var data: Dictionary = PerkSystem.get_perk_data(perk_id)
	if data.has("requirements"):
		var out: Dictionary = {}
		for k in data["requirements"]:
			out[str(k)] = int(data["requirements"][k])
		return out
	return {str(data.get("skill", "")): maxi(1, int(data.get("required_level", 1)))}


## The trace of `perk_id`: {probe.path: value} where owning it differs.
static func measure(host: Node, grid: CombatGrid, perk_id: String) -> Dictionary:
	var with_perk: Dictionary = _run(host, grid, perk_id, true)
	var without: Dictionary = _run(host, grid, perk_id, false)
	var out: Dictionary = {}
	for k in with_perk:
		if not without.has(k) or str(without[k]) != str(with_perk[k]):
			out[k] = with_perk[k]
	for k in without:
		if not with_perk.has(k):
			out[k] = "<absent>"
	return out


static func _run(host: Node, grid: CombatGrid, perk_id: String, owned: bool) -> Dictionary:
	var trace: Dictionary = {}
	var skills: Dictionary = skills_for(perk_id)
	for probe in ["sheet", "strike", "struck", "kill", "cast", "turn", "statuses",
			"strike_crit", "strike_stealth", "strike_low", "strike_hurt", "strike_behind",
			"strike_twice", "struck_crit", "struck_ranged", "strike_ambush", "strike_many",
			"withdraw", "approach"]:
		var saved: Dictionary = SpellMeasure._hold_still(0)
		SpellMeasure._clear_field(grid)
		var roles: Dictionary = SpellMeasure._build_field(host, grid,
			{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
			SpellMeasure.STANDARD_LAYOUT)
		var u: CombatUnit = roles["caster"]
		var foe: CombatUnit = roles["enemy"]
		# What the field put on before the fight's start (the clean slate
		# below takes only these).
		var preloaded: Array = []
		for role in ["caster", "enemy", "ally"]:
			preloaded.append_array((roles[role] as CombatUnit).status_effects.duplicate())
		_outfit(u, skills, perk_id if owned else "")
		# A clean slate: no preloaded statuses (they would hide a perk's own),
		# and pools deep enough that no blow ends a probe early.
		for role in ["caster", "enemy", "ally"]:
			var x: CombatUnit = roles[role]
			for e in x.status_effects.duplicate():
				# (What the fight's start put on stays: the sheet's own statuses,
				# an aura's.)
				if not str(e.get("status", "")).contains(":") and e in preloaded:
					CombatManager._end_status(x, e, "removed")
			x.max_hp = 10000
			x.current_hp = 5000
			x.character_data["derived"]["max_hp"] = 10000
			x.character_data["derived"]["current_hp"] = 5000
			x.character_data["derived"]["armor"] = 50   # so armor cuts (5% ...) show
		seed(SEED)
		match probe:
			"sheet":
				var d: Dictionary = u.character_data.get("derived", {})
				for k in SHEET_KEYS:
					trace["sheet." + k] = d.get(k, null)
				for g in GETTERS:
					if u.has_method(g):
						trace["get." + g] = u.call(g)
			"strike":
				_blow(u, foe, "strike", roles, trace)
			"struck":
				_blow(foe, u, "struck", roles, trace)
			"kill":
				foe.current_hp = 1
				_blow(u, foe, "kill", roles, trace)
			"cast":
				for skill in skills:
					if SCHOOL_OF.has(skill):
						_cast(u, roles, SCHOOL_OF[skill], "cast." + skill, trace)
			"turn":
				var before: Dictionary = _pools(roles)
				CombatManager.turn_order = [u]
				CombatManager.current_unit_index = 0
				CombatManager._process_turn_start_perks(u)
				CombatManager._process_status_effects(u)
				_deltas(roles, before, "turn", trace)
				trace["turn.actions"] = u.actions_remaining
			"statuses":
				var landed: Array = []
				for st in PROBE_STATUSES:
					if CombatManager._apply_status_effect(u, st, 2, 0, foe):
						landed.append(st)
				trace["statuses.landed"] = landed
				var at: Vector2i = u.grid_position
				CombatManager.reposition(u, {"mode": "push", "tiles": 1}, foe, at)
				trace["statuses.pushed"] = u.grid_position != at
			"strike_crit":
				ValuePaths.add_hold(u, "stat.crit_chance", "fortify", 1000.0, "probe:crit")
				_blow(u, foe, probe, roles, trace)
			"strike_stealth":
				u.is_stealthed = true
				_blow(u, foe, probe, roles, trace)
			"strike_low":
				foe.current_hp = int(foe.max_hp * 0.2)
				_blow(u, foe, probe, roles, trace)
			"strike_hurt":
				u.current_hp = int(u.max_hp * 0.2)
				_blow(u, foe, probe, roles, trace)
			"strike_behind":
				# The defender faces away from the attacker.
				foe.facing = foe.grid_position - u.grid_position
				_blow(u, foe, probe, roles, trace)
			"strike_twice":
				_blow(u, foe, "strike_twice.first", roles, trace)
				_blow(u, foe, "strike_twice.second", roles, trace)
			"strike_ambush":
				u.is_stealthed = true
				foe.facing = foe.grid_position - u.grid_position
				_blow(u, foe, probe, roles, trace)
			"strike_many":
				# Twenty blows, the crits counted: a crit chance shows here.
				var crits: int = 0
				for i in 20:
					seed(SEED + i)
					# Every blow a first blow (a "first hit on this foe" bonus).
					if "enemies_hit_this_combat" in u:
						u.enemies_hit_this_combat.clear()
					u.actions_remaining = 2
					CombatManager.turn_order = [u]
					CombatManager.current_unit_index = 0
					if bool(CombatManager.attack_unit(u, foe).get("crit", false)):
						crits += 1
				trace["strike_many.crits"] = crits
			"withdraw":
				# Step away from the adjacent enemy (its reactions answer).
				var before_w: Dictionary = _pools(roles)
				u.actions_remaining = 2
				CombatManager.turn_order = [u]
				CombatManager.current_unit_index = 0
				CombatManager.move_unit(u, u.grid_position + Vector2i(-1, -1))
				_deltas(roles, before_w, probe, trace)
			"approach":
				# An enemy steps next to the unit (the unit's reactions answer).
				var walker: CombatUnit = roles["enemy_3"]
				var before_a: Dictionary = _pools(roles)
				walker.actions_remaining = 2
				CombatManager.turn_order = [walker]
				CombatManager.current_unit_index = 0
				CombatManager.move_unit(walker, u.grid_position + Vector2i(0, -1))
				_deltas(roles, before_a, probe, trace)
				trace["approach.walker.hp"] = walker.current_hp
			"struck_crit":
				ValuePaths.add_hold(foe, "stat.crit_chance", "fortify", 1000.0, "probe:crit")
				_blow(foe, u, probe, roles, trace)
			"struck_ranged":
				# A blow from two tiles off: an archer's.
				var archer: CombatUnit = roles["enemy_3"]
				ItemSystem._set_equipped_item(archer.character_data, "weapon_main", "hunting_bow")
				CharacterSystem.update_derived_stats(archer.character_data)
				_blow(archer, u, probe, roles, trace)
		SpellMeasure._clear_field(grid)
		SpellMeasure._let_go(saved)
	return trace


## Give the unit the skills, a weapon of the first weapon skill, and the perk.
static func _outfit(u: CombatUnit, skills: Dictionary, perk_id: String) -> void:
	var c: Dictionary = u.character_data
	for s in skills:
		c["skills"][s] = maxi(int(c["skills"].get(s, 0)), int(skills[s]))
	for s in skills:
		if WEAPON_FOR.has(s):
			ItemSystem._set_equipped_item(c, "weapon_main", WEAPON_FOR[s])
			break
	c["perks"] = [perk_id] if perk_id != "" else []
	CharacterSystem.update_derived_stats(c)
	# The sheet's armour, before the fight starts (a perk's hold may take a
	# share of it then; the old code read it live, so its numbers are the same).
	c["derived"]["armor"] = 50
	var hp: int = u.current_hp
	var max_mana: int = u.max_mana
	var mana: int = u.current_mana
	u.init_from_character(c, CombatManager.Team.PLAYER)
	SpellMeasure._set_pools(u, hp, max_mana, mana)
	u.current_stamina = 100
	u.max_stamina = maxi(u.max_stamina, 100)
	CombatManager.prepare_unit_for_combat(u)


static func _blow(attacker: CombatUnit, defender: CombatUnit, key: String, roles: Dictionary,
		trace: Dictionary) -> void:
	var before: Dictionary = _pools(roles)
	attacker.actions_remaining = 2
	CombatManager.turn_order = [attacker]
	CombatManager.current_unit_index = 0
	var r: Dictionary = CombatManager.attack_unit(attacker, defender)
	trace[key + ".hit"] = bool(r.get("hit", false))
	trace[key + ".damage"] = int(r.get("damage", 0))
	trace[key + ".crit"] = bool(r.get("crit", false))
	trace[key + ".actions_left"] = attacker.actions_remaining
	trace[key + ".defender.armor"] = defender.get_armor()
	trace[key + ".defender.dodge"] = defender.get_dodge()
	trace[key + ".attacker.accuracy"] = attacker.get_accuracy()
	_deltas(roles, before, key, trace)


static func _cast(u: CombatUnit, roles: Dictionary, school: String, key: String, trace: Dictionary) -> void:
	# The cheapest single-target spell of the school that deals damage, the
	# cheapest that applies a status, the cheapest that heals: a spell perk
	# answers one of the three.
	var picks: Dictionary = {}
	var ids: Array = CombatManager.get_all_spell_ids()
	ids.sort()
	for id in ids:
		var spell: Dictionary = CombatManager.get_spell(id)
		var schools: Array = spell.get("schools", []).map(func(x): return str(x).to_lower())
		if schools.is_empty() or schools[0] != school or str(spell.get("targeting", "")) != "single":
			continue
		var level: int = int(spell.get("level", 1))
		for e in spell.get("effects", []):
			var kind: String = ""
			match str(e.get("op", "")):
				"damage": kind = "damage"
				"heal": kind = "heal"
				"status":
					if str(e.get("action", "")) == "apply":
						kind = "status"
			if kind != "" and (not picks.has(kind) or level < int(picks[kind][1])):
				picks[kind] = [str(id), level]
	for kind in picks:
		var sid: String = picks[kind][0]
		var spell: Dictionary = CombatManager.get_spell(sid)
		var eligible: String = str(spell.get("target", {}).get("eligible", "enemy"))
		var target: CombatUnit = roles["enemy"] if eligible == "enemy" else roles["ally"]
		var aim: Vector2i = u.grid_position if eligible == "self" else target.grid_position
		var c: Dictionary = u.character_data
		if not sid in c.get("known_spells", []):
			c["known_spells"] = c.get("known_spells", []) + [sid]
		var before: Dictionary = _pools(roles)
		u.actions_remaining = 2
		u.current_mana = u.max_mana
		CombatManager.turn_order = [u]
		CombatManager.current_unit_index = 0
		var r: Dictionary = CombatManager.cast_spell(u, sid, aim)
		var k: String = "%s.%s" % [key, kind]
		trace[k + ".spell"] = sid
		trace[k + ".success"] = bool(r.get("success", false))
		for g in ["get_movement", "get_initiative", "get_armor", "get_dodge", "get_accuracy"]:
			trace["%s.target.%s" % [k, g]] = target.call(g)
		_deltas(roles, before, k, trace)


static func _pools(roles: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for role in ["caster", "enemy", "ally"]:
		var x: CombatUnit = roles[role]
		out[role] = [x.current_hp, x.current_mana, x.current_stamina]
	return out


static func _deltas(roles: Dictionary, before: Dictionary, key: String, trace: Dictionary) -> void:
	for role in ["caster", "enemy", "ally"]:
		var x: CombatUnit = roles[role]
		if not is_instance_valid(x):
			continue
		trace["%s.%s.hp" % [key, role]] = x.current_hp - int(before[role][0])
		trace["%s.%s.mana" % [key, role]] = x.current_mana - int(before[role][1])
		trace["%s.%s.stamina" % [key, role]] = x.current_stamina - int(before[role][2])
		trace["%s.%s.statuses" % [key, role]] = SpellMeasure.status_list(x.status_effects).filter(
			func(s): return not str(s[0]).contains(":"))
