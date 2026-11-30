extends Node
## Stage 4's item checks (docs/superpowers/plans/2026-11-30-effect-normalization-stage4.md).
##
## The item baseline: every consumable, every piece of equipment that does
## something, and the shapes generation writes for weapon traits and talisman
## perks, measured by tools/item_measure.gd for both reference casters and
## compared with tools/fixtures/item_baseline.json, as changed by
## tools/fixtures/item_changes_4.json.
##
##   godot --headless --path . tools/verify_items.tscn -- --write-baseline
##       measure everything now and write the baseline (once, before stage 4)
##   godot --headless --path . tools/verify_items.tscn -- --all-diffs
##       compare, and print every difference rather than the first 25

const ItemMeasure = preload("res://tools/item_measure.gd")
const SpellMeasure = preload("res://tools/spell_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/item_baseline.json"
const CHANGES_PATH: String = "res://tools/fixtures/item_changes_4.json"

const EXPECTED_CHECKS: int = 3

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	seed(20261130)
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	if "--write-baseline" in OS.get_cmdline_user_args():
		_write_baseline()
		get_tree().quit(0)
		return

	_check_an_anonymous_status_counts_attacks()
	_check_consumables_are_effects()

	# Last, on purpose: it seeds the RNG before every measurement.
	_check_items_match_baseline()

	if checks_run != EXPECTED_CHECKS:
		printerr("  FAIL: %d of %d checks completed — one aborted partway, "
			% [checks_run, EXPECTED_CHECKS] + "so its assertions never ran")
		failures += 1
	if failures > 0:
		printerr("VERIFY FAILED: %d problem(s)" % failures)
		get_tree().quit(1)
	else:
		print("VERIFY OK (%d checks)" % checks_run)
		get_tree().quit(0)


func _done() -> void:
	checks_run += 1


func _fail(message: String) -> void:
	printerr("  FAIL: ", message)
	failures += 1


## Task 2: an anonymous status registers and applies like a named one, and a
## duration of kind `attacks` counts landed blows, not turns.
func _check_an_anonymous_status_counts_attacks() -> void:
	CombatManager.register_anonymous_status("item:verify_attacks", {
		"polarity": "positive", "categories": ["magical"], "scope": "combat",
		"duration": {"kind": "attacks", "base": 2},
		"while_active": [{"op": "modify", "value": "stat.accuracy", "mode": "fortify", "amount": 1000}]})
	if CombatManager.get_status_definition("item:verify_attacks").is_empty():
		_fail("register_anonymous_status did not register item:verify_attacks")
		_done()
		return
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	CombatManager._apply_status_effect(u, "item:verify_attacks", 2, 0, u)
	CombatManager._tick_durations_only(u)
	if not u.has_status("item:verify_attacks"):
		_fail("a turn passing ended an `attacks` status")
	for i in 2:
		ItemMeasure._strike(u, roles["enemy"])
	if u.has_status("item:verify_attacks"):
		_fail("an `attacks` status of 2 outlived two landed blows")
	SpellMeasure._clear_field(grid)
	_done()


## Task 3: a consumable is `targeting` + `effects`, read through ItemInfo;
## Panacea, Stamina Tonic and the two elixirs do what they say (in combat
## Panacea and Stamina Tonic failed as "Unknown potion effect", and the
## elixirs' bonuses were never applied).
func _check_consumables_are_effects() -> void:
	if ItemInfo.heal_of(ItemSystem.get_item("health_potion")) != 30:
		_fail("ItemInfo.heal_of(health_potion) is %d, wanted 30"
			% ItemInfo.heal_of(ItemSystem.get_item("health_potion")))
	if ItemSystem.get_item("health_potion").has("effect"):
		_fail("health_potion still carries the old `effect` block")
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	for id in ["panacea", "stamina_tonic", "elixir_of_vitality", "elixir_of_power"]:
		u.actions_remaining = 2
		CombatManager.turn_order = [u]
		CombatManager.current_unit_index = 0
		u.current_hp = 100
		u.current_stamina = 0
		ItemSystem.add_to_inventory(id, 1, true)
		var r: Dictionary = CombatManager.use_combat_item(u, id, u.grid_position)
		if not r.get("success", false):
			_fail("%s failed in combat: %s" % [id, r.get("reason", "")])
		if id == "panacea" and u.has_status("Poisoned"):
			_fail("Panacea left its drinker Poisoned")
		if id == "stamina_tonic" and u.current_stamina <= 0:
			_fail("Stamina Tonic restored no stamina")
	if not u.has_status("item:elixir_of_vitality") or not u.has_status("item:elixir_of_power"):
		_fail("the elixirs' lasting bonuses did not land (%s)"
			% [u.status_effects.map(func(e): return e.status)])
	SpellMeasure._clear_field(grid)
	_done()


func _write_baseline() -> void:
	var entries: Dictionary = {}
	for key in ItemMeasure.item_keys():
		for caster in ItemMeasure.CASTERS:
			entries["%s|%s" % [key, caster]] = {"item": key, "caster": caster,
				"trace": ItemMeasure.measure(self, grid, key, caster)}
	var f := FileAccess.open(BASELINE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"entries": entries}, "\t", true) + "\n")
	f.close()
	print("  wrote %s (%d entries)" % [BASELINE_PATH, entries.size()])


## Every {path: value} change of item_changes_4.json, by baseline key.
func _changes() -> Dictionary:
	var out: Dictionary = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CHANGES_PATH))
	for group in (parsed.get("groups", {}) if parsed is Dictionary else {}).values():
		for key in group.get("entries", {}):
			if not out.has(key):
				out[key] = {}
			out[key].merge(group["entries"][key], true)
	return out


func _expected(key: String, trace: Dictionary, changes: Dictionary) -> Dictionary:
	var want: Dictionary = trace.duplicate(true)
	for path in changes.get(key, {}):
		var parts: PackedStringArray = str(path).split(".")
		var node: Dictionary = want
		for i in parts.size() - 1:
			if not node.has(parts[i]):
				node[parts[i]] = {}
			node = node[parts[i]]
		if changes[key][path] == null:
			node.erase(parts[parts.size() - 1])
		else:
			node[parts[parts.size() - 1]] = changes[key][path]
	return want


func _check_items_match_baseline() -> void:
	var text: String = FileAccess.get_file_as_string(BASELINE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	var entries: Dictionary = parsed.get("entries", {}) if parsed is Dictionary else {}
	if entries.is_empty():
		_fail("%s is missing or empty: run with -- --write-baseline once" % BASELINE_PATH)
		_done()
		return
	var changes: Dictionary = _changes()
	# Coverage: everything measurable today is in the baseline.
	for key in ItemMeasure.item_keys():
		for caster in ItemMeasure.CASTERS:
			if not entries.has("%s|%s" % [key, caster]):
				_fail("item %s (%s caster) is not in the baseline" % [key, caster])
	var cap: int = 1000000 if "--all-diffs" in OS.get_cmdline_user_args() else 25
	var shown: int = 0
	var keys: Array = entries.keys()
	keys.sort()
	for key in keys:
		var e: Dictionary = entries[key]
		if not ItemSystem.item_exists(str(e.item)) and not str(e.item).begins_with(ItemMeasure.SYNTHETIC_PREFIX):
			_fail("baseline entry %s names %s, which is gone from items.json" % [key, e.item])
			continue
		var got: Dictionary = ItemMeasure.measure(self, grid, str(e.item), str(e.caster))
		for diff in SpellMeasure.compare(_expected(str(key), e.trace, changes), got):
			shown += 1
			if shown <= cap:
				_fail("%s: %s" % [key, diff])
	if shown > cap:
		_fail("... and %d more item differences (pass -- --all-diffs to see them)" % (shown - cap))
	_done()
