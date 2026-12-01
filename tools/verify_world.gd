extends Node
## Stage 5b's checks (docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md):
## effects off the battlefield. A character on the map is wrapped as a
## SheetUnit so EffectResolver runs the same ops on it; its statuses live in
## one `statuses` list that crosses into a fight and back.
##
##   godot --headless --path . tools/verify_world.tscn

const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")

const EXPECTED_CHECKS: int = 5

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	seed(20261201)
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	_check_sheet_unit_wraps()
	_check_world_damage_floors_at_1()
	_check_world_dot_ticks()
	_check_persistent_crosses_a_fight()
	_check_old_save_statuses_migrate()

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


func _sheet(name: String = "Walker") -> Dictionary:
	var c: Dictionary = CharacterSystem.create_blank_character()
	c["name"] = name
	c["perks"] = []
	CharacterSystem.update_derived_stats(c)
	return c


## The wrapper reads and writes the very dictionary, and holds put on it live
## in the sheet's `holds`, so a second wrap (or a save) still has them.
func _check_sheet_unit_wraps() -> void:
	var c: Dictionary = _sheet()
	var su: SheetUnit = SheetUnit.of(c)
	su.current_hp = 7
	if int(c["derived"]["current_hp"]) != 7:
		_fail("SheetUnit.current_hp did not write the sheet (%s)" % c["derived"]["current_hp"])
	ValuePaths.add_hold(su, "stat.dodge", "fortify", 3.0, "test:wrap")
	var again: SheetUnit = SheetUnit.of(c)
	if ValuePaths.flat_sum(again, "stat.dodge") != 3.0 or c.get("holds", []).size() != 1:
		_fail("a hold on a SheetUnit did not live on the sheet")
	if not again.is_alive() or again.unit_name != "Walker":
		_fail("a SheetUnit is not a standing unit named for its sheet")
	_done()


## Off the battlefield nothing dies: HP stops at 1. Resistance answers.
func _check_world_damage_floors_at_1() -> void:
	var c: Dictionary = _sheet()
	c["derived"]["current_hp"] = 20
	EffectResolver.resolve_world([{"op": "damage", "amount": 999, "type": "fire", "to": "caster"}], c)
	if int(c["derived"]["current_hp"]) != 1:
		_fail("999 fire off the battlefield left %d HP, wanted 1" % c["derived"]["current_hp"])
	var r: Dictionary = _sheet("Warded")
	r["base_resistances"] = {"fire": 50}
	CharacterSystem.update_derived_stats(r)
	r["derived"]["current_hp"] = 40
	EffectResolver.resolve_world([{"op": "damage", "amount": 10, "type": "fire", "to": "caster"}], r)
	if int(r["derived"]["current_hp"]) != 35:
		_fail("10 fire on a 50%%-fire-resistant walker left %d of 40 HP, wanted 35" % r["derived"]["current_hp"])
	_done()


## A world status's own periodic ticks on a map step (Poisoned, at its value),
## and its turns run down by one.
func _check_world_dot_ticks() -> void:
	var c: Dictionary = _sheet()
	c["derived"]["current_hp"] = 30
	CombatManager._apply_status_effect(SheetUnit.of(c), "Poisoned", 3, 4, null)
	StatusOps.tick_overworld([c], CombatManager.get_all_status_definitions())
	if int(c["derived"]["current_hp"]) != 26:
		_fail("a map step of Poisoned (value 4) left %d of 30 HP, wanted 26" % c["derived"]["current_hp"])
	var left: int = -1
	for e in c.get("statuses", []):
		if str(e.get("status", "")) == "Poisoned":
			left = int(e.get("duration", 0))
	if left != 2:
		_fail("Poisoned has %d steps left after one, wanted 2" % left)
	_done()


## A status that counts fights is on the unit in a fight, back on the sheet
## after it with one fight fewer, and gone after the last.
func _check_persistent_crosses_a_fight() -> void:
	CombatManager.register_anonymous_status("item:test_boon", {"polarity": "positive",
		"categories": ["blessing"], "scope": "world", "duration": {"kind": "combats", "base": 2},
		"while_active": [{"op": "modify", "value": "attribute.awareness", "mode": "fortify", "amount": 2}]})
	var c: Dictionary = _sheet()
	var aw0: int = CharacterSystem.get_effective_attribute(c, "awareness")
	CombatManager._apply_status_effect(SheetUnit.of(c), "item:test_boon", 2, 0, null)
	if CharacterSystem.get_effective_attribute(c, "awareness") != aw0 + 2:
		_fail("a boon on the sheet did not raise Awareness by 2")
	for fight in 2:
		var unit := CombatUnit.new()
		add_child(unit)
		unit.init_from_character(c, CombatManager.Team.PLAYER)
		StatusMeasure._place(unit, grid, Vector2i(5, 5))
		CombatManager.prepare_unit_for_combat(unit)
		if not unit.has_status("item:test_boon"):
			_fail("fight %d: the boon did not come into the fight" % (fight + 1))
		if CharacterSystem.get_effective_attribute(c, "awareness") != aw0 + 2:
			_fail("fight %d: Awareness is %d in the fight, wanted %d (counted once)"
				% [fight + 1, CharacterSystem.get_effective_attribute(c, "awareness"), aw0 + 2])
		CombatManager.carry_statuses_out(unit)
		SpellMeasure._clear_field(grid)
		var on_sheet: Array = c.get("statuses", []).filter(
			func(e): return str(e.get("status", "")) == "item:test_boon")
		if fight == 0 and (on_sheet.size() != 1 or int(on_sheet[0].get("duration", 0)) != 1):
			_fail("after one fight the boon is %s on the sheet, wanted 1 fight left" % [on_sheet])
		if fight == 1 and not on_sheet.is_empty():
			_fail("after its second fight the boon is still on the sheet")
	if CharacterSystem.get_effective_attribute(c, "awareness") != aw0:
		_fail("Awareness is %d after the boon ran out, wanted %d"
			% [CharacterSystem.get_effective_attribute(c, "awareness"), aw0])
	_done()


## An old save's `overworld_statuses` (with damage_per_step) load into
## `statuses`, the step damage as the entry's value.
func _check_old_save_statuses_migrate() -> void:
	var c: Dictionary = _sheet()
	c["overworld_statuses"] = [{"status": "Poisoned", "duration": 4, "damage_per_step": 5}]
	SaveManager.migrate_character_statuses(c)
	if c.has("overworld_statuses"):
		_fail("overworld_statuses survived the migration")
	var got: Array = c.get("statuses", [])
	if got.size() != 1 or int(got[0].get("value", 0)) != 5 or int(got[0].get("duration", 0)) != 4 \
			or str(got[0].get("id", "")) == "":
		_fail("an old map status migrated as %s" % [got])
	_done()
