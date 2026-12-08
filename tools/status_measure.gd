extends RefCounted
## Measures what one status does to the numbers of a unit that carries it.
##
## Shared by tools/capture_status_baseline.gd (which ran ONCE, before the
## statuses were migrated to the effect shape, and wrote the answers to
## tools/fixtures/status_baseline.json) and by verify_effects.gd's
## `status_numbers_match_baseline` check, which asks the same questions of the
## migrated data and compares. Both must measure the same way, so the way lives
## here, in one place. Loaded with preload(); it has no class_name on purpose,
## because it is a test tool, not part of the game.
##
## What is measured, for each status, on two reference units:
##   the eight stat getters a `stat.` hold reaches (EffectVocab.STATS), and
##   Resistance.total() for every damage type in damage_types.json.
## The answer is the CHANGE the status causes (after minus before), with zero
## changes left out, so the fixture lists only what a status really does.
##
## The status is applied the real way, through CombatManager._apply_status_effect
## at duration 3, value 0, no source, one application (default stacks).

## The numbers looked at. The keys of a snapshot are these, then "resist.<type>".
const GETTERS: Array[String] = [
	"initiative", "movement", "accuracy", "dodge",
	"damage", "armor", "crit_chance", "spellpower",
]

## Where the old-name -> new-name table is kept (written by
## tools/rename_statuses.py). The fixtures stay as they were captured, with the
## old names in them; every comparison maps them through this table first.
const RENAMES_PATH: String = "res://tools/fixtures/status_renames.json"

## The two reference units. Both are rebuilt fresh for every status, so one
## status can never leak into the next one's measurement.
const KINDS: Array[String] = ["party", "enemy"]

## The archetype the reference enemy is built from, its XP budget and the seed
## its build rolls under (the same one verify_effects' enemy-sheet check uses).
const ENEMY_ARCHETYPE: String = "hell_demon_warrior"
const ENEMY_XP: int = 900
const ENEMY_SEED: int = 2611


## A party unit: a blank character holding a plain sword, so its attack damage
## is a fixed number rather than a fist's roll.
static func make_party_unit(host: Node, grid: CombatGrid, at: Vector2i) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "RefParty"
	unit.team = CombatManager.Team.PLAYER
	unit.character_data = CharacterSystem.create_blank_character()
	unit.character_data["equipped_weapon"] = {
		"name": "Reference Sword", "type": "sword", "stats": {"damage": 6}}
	CharacterSystem.update_derived_stats(unit.character_data)
	host.add_child(unit)
	unit.max_hp = int(unit.character_data.derived.get("max_hp", 100))
	unit.current_hp = unit.max_hp
	_place(unit, grid, at)
	return unit


## The reference enemy, kept: the sheet the build gave (and the items it
## generated). A random build moves whenever the data it draws from moves (two
## spells gone and the same seed rolls another enemy), and the status baseline
## must measure against the same enemy, so it is built once and kept
## (verify_loose_ends -- --write-reference-enemy).
const ENEMY_FIXTURE: String = "res://tools/fixtures/reference_enemy.json"


## The reference enemy freshly built: {sheet, items} for ENEMY_FIXTURE.
static func capture_enemy() -> Dictionary:
	seed(ENEMY_SEED)
	var enemy: Dictionary = EnemySystem._build_enemy(ENEMY_ARCHETYPE, ENEMY_XP, "hell")
	randomize()
	var items: Dictionary = {}
	for id in _equipped_ids(enemy.get("equipment", {})):
		if str(id).begins_with("gen_"):
			items[id] = ItemSystem.get_item(str(id))
	return {"sheet": enemy, "items": items}


static func _equipped_ids(equipment) -> Array:
	var out: Array = []
	if equipment is Dictionary:
		for slot in equipment:
			out.append_array(_equipped_ids(equipment[slot]))
	elif equipment is String and equipment != "":
		out.append(equipment)
	return out


## JSON gives every number back as a float; a whole one becomes an int again
## (skill levels and attributes are ints on a sheet).
static func _ints(v):
	if v is Dictionary:
		var d: Dictionary = {}
		for k in v:
			d[k] = _ints(v[k])
		return d
	if v is Array:
		return v.map(func(x): return _ints(x))
	if v is float and v == floorf(v) and absf(v) < 1e12:
		return int(v)
	return v


## The kept reference enemy, its items registered afresh (new gen_ ids).
static func _kept_enemy() -> Dictionary:
	if not FileAccess.file_exists(ENEMY_FIXTURE):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(ENEMY_FIXTURE))
	if not parsed is Dictionary:
		return {}
	var sheet: Dictionary = _ints(parsed.get("sheet", {}))
	var text: String = JSON.stringify(sheet)
	for old_id in parsed.get("items", {}):
		var new_id: String = ItemSystem.register_runtime_item(_ints(parsed["items"][old_id]))
		text = text.replace('"%s"' % old_id, '"%s"' % new_id)
	return _ints(JSON.parse_string(text))


## An enemy unit: the kept reference enemy (built from its archetype the way
## an encounter builds one, ENEMY_FIXTURE), or a fresh build without it.
static func make_enemy_unit(host: Node, grid: CombatGrid, at: Vector2i) -> CombatUnit:
	var enemy: Dictionary = _kept_enemy()
	if enemy.is_empty():
		seed(ENEMY_SEED)
		enemy = EnemySystem._build_enemy(ENEMY_ARCHETYPE, ENEMY_XP, "hell")
		randomize()
	var unit := CombatUnit.new()
	host.add_child(unit)
	unit.init_as_enemy(enemy)
	_place(unit, grid, at)
	return unit


static func _place(unit: CombatUnit, grid: CombatGrid, at: Vector2i) -> void:
	unit.grid_position = at
	grid.unit_positions[at] = unit
	CombatManager.all_units.append(unit)


static func remove_unit(unit: CombatUnit, grid: CombatGrid) -> void:
	grid.remove_unit(unit)
	CombatManager.all_units.erase(unit)
	unit.queue_free()


## Every damage type a resistance can be asked about, sorted so the fixture
## is stable.
static func damage_types() -> Array[String]:
	var out: Array[String] = []
	for t in DamageType.all():
		out.append(str(t))
	out.sort()
	return out


## The numbers of `unit` right now. get_attack_damage() may roll a range, so
## the roll is seeded the same way every time.
static func snapshot(unit: CombatUnit) -> Dictionary:
	seed(4242)
	var snap: Dictionary = {
		"initiative": float(unit.get_initiative()),
		"movement": float(unit.get_movement()),
		"accuracy": float(unit.get_accuracy()),
		"dodge": float(unit.get_dodge()),
		"damage": float(unit.get_attack_damage()),
		"armor": float(unit.get_armor()),
		"crit_chance": float(unit.get_crit_chance()),
		"spellpower": float(unit.get_spellpower()),
	}
	for t in damage_types():
		snap["resist." + t] = float(Resistance.total(unit, t))
	randomize()
	return snap


## after - before, keeping only the keys that moved.
static func changes(before: Dictionary, after: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in before:
		var d: float = snappedf(float(after.get(key, 0.0)) - float(before[key]), 0.001)
		if d != 0.0:
			out[key] = d
	return out


## What `status_name` changes on a fresh unit of `kind` ("party" / "enemy").
static func measure_one(host: Node, grid: CombatGrid, status_name: String, kind: String) -> Dictionary:
	var at := Vector2i(4, 4)
	var unit: CombatUnit = make_party_unit(host, grid, at) if kind == "party" \
		else make_enemy_unit(host, grid, at)
	var before: Dictionary = snapshot(unit)
	CombatManager._apply_status_effect(unit, status_name, 3, 0, null)
	var after: Dictionary = snapshot(unit)
	remove_unit(unit, grid)
	return changes(before, after)


## The reference units' own numbers with no status, for the record (and so a
## reader of the fixture can see what "halved" was halving).
static func reference_numbers(host: Node, grid: CombatGrid) -> Dictionary:
	var out: Dictionary = {}
	for kind in KINDS:
		var unit: CombatUnit = make_party_unit(host, grid, Vector2i(4, 4)) if kind == "party" \
			else make_enemy_unit(host, grid, Vector2i(4, 4))
		var snap: Dictionary = snapshot(unit)
		snap["damage_pct"] = float(unit.character_data.get("derived", {}).get("damage_pct", 0.0))
		out[kind] = snap
		remove_unit(unit, grid)
	return out


## Which statuses each StatusOps.TAGS selector picks, given one entry per
## status definition. Sorted names per tag. Names beginning with "_" are a
## verifier's own probe statuses and are left out.
static func tag_selections(defs: Dictionary) -> Dictionary:
	var entries: Array = []
	for name in defs:
		if not str(name).begins_with("_"):
			entries.append({"status": str(name)})
	var out: Dictionary = {}
	for tag in StatusOps.TAGS:
		var names: Array[String] = []
		for entry in StatusOps.select_from(entries, {"tag": tag}, defs):
			names.append(str(entry.status))
		names.sort()
		out[tag] = names
	return out


## The rename table as {old name: new name}, from tools/fixtures/status_renames.json.
static func renames() -> Dictionary:
	var f := FileAccess.open(RENAMES_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		return {}
	var table: Dictionary = {}
	for old in parsed.get("renames", {}):
		table[str(old)] = str(parsed["renames"][old])
	return table


## `value` with every old status name swapped for its new one, all the way
## down: dictionary keys and values, array items, and names inside longer
## strings ("__damage:<old name>"). The fixtures were captured before the
## rename and are never rewritten, so a check reads them through this.
static func rename_deep(value: Variant) -> Variant:
	var table: Dictionary = renames()
	if table.is_empty():
		return value
	return _rename_in(value, table)


static func _rename_in(value: Variant, table: Dictionary) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for key in value:
			var new_key = _rename_in(key, table)
			var new_value = _rename_in(value[key], table)
			# Two old names merging into one must have said the same thing
			if out.has(new_key) and str(out[new_key]) != str(new_value):
				push_error("StatusMeasure.rename_deep: '%s' collides with another key after renaming, with a different value" % str(new_key))
			out[new_key] = new_value
		return out
	if value is Array:
		var out_list: Array = []
		for item in value:
			out_list.append(_rename_in(item, table))
		return out_list
	if value is String:
		if table.has(value):
			return table[value]
		var text: String = value
		for old in table:
			if text.contains(old):
				text = _swap_word(text, old, table[old])
		return text
	return value


## Replace `old` with `new` in `text` where `old` is a whole name (not the
## front of a longer one such as Foo_25 inside Foo_250).
static func _swap_word(text: String, old: String, new: String) -> String:
	var out: String = ""
	var at: int = 0
	while true:
		var hit: int = text.find(old, at)
		if hit < 0:
			break
		var end: int = hit + old.length()
		var before_ok: bool = hit == 0 or not _is_name_char(text[hit - 1])
		var after_ok: bool = end >= text.length() or not _is_name_char(text[end])
		out += text.substr(at, hit - at) + (new if before_ok and after_ok else old)
		at = end
	return out + text.substr(at)


static func _is_name_char(c: String) -> bool:
	return c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")
