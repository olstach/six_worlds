extends Node
## Captures what every spell does when cast, BEFORE stage 3a moved the spells
## onto the effect language. Run once:
##
##     godot --headless --path . tools/capture_spell_baseline.tscn
##
## Writes tools/fixtures/spell_baseline.json, which is committed and then never
## rewritten. It holds one entry per measurement, each a trace as
## tools/spell_measure.gd describes:
##   "<id>"             a spell whose save (if any) makes no difference
##   "<id>@fail", "<id>@pass"   a spell with a save, once with every save
##                      failing and once with every save passing. A spell is
##                      measured both ways when its data carries a save, or
##                      when the two branches come out different anyway.
##   "scroll:<id>"      the scroll path (CombatManager._use_scroll) for one
##                      damage, one buff and one heal spell
##   "overworld:<id>"   the map cast (main_menu _apply_overworld_spell) of
##                      every out_of_combat spell with `heal` or `statuses_caused`
##
## verify_spells.gd spell_numbers_match_baseline casts every entry again and
## compares. Running this again after the migration would only copy the new
## behaviour over the old one, so it refuses when the fixture already exists.
##
## It also refuses to write a baseline that is not stable: every entry is
## measured a second time, and any difference between the two is an unheld
## roll that must be found before a baseline can mean anything.

const SpellMeasure = preload("res://tools/spell_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/spell_baseline.json"


func _ready() -> void:
	if FileAccess.file_exists(BASELINE_PATH):
		printerr("capture_spell_baseline: the fixture already exists; delete it first "
			+ "if you really mean to capture again (only ever before a migration)")
		get_tree().quit(1)
		return

	var grid := CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	var entries: Dictionary = {}
	var unstable: Array[String] = []
	var both_ways: Array[String] = []
	var failed: Array[String] = []

	var ids: Array[String] = CombatManager.get_all_spell_ids()
	ids.sort()
	for id in ids:
		var spell: Dictionary = CombatManager.get_spell(id)
		var aim: String = SpellMeasure.aim_for(spell)
		var on_fail: Dictionary = SpellMeasure.measure(self, grid, id, 0, aim)
		var on_pass: Dictionary = SpellMeasure.measure(self, grid, id, 1, aim)
		if SpellMeasure.has_save(spell) or not SpellMeasure.compare(on_fail, on_pass).is_empty():
			both_ways.append(id)
			_add(entries, id + "@fail", id, 0, aim, on_fail, unstable)
			_add(entries, id + "@pass", id, 1, aim, on_pass, unstable)
		else:
			_add(entries, id, id, 0, aim, on_fail, unstable)
		if not bool(on_fail.success):
			failed.append("%s (%s)" % [id, on_fail.reason])

	for id in SpellMeasure.SCROLL_SPELLS:
		var aim: String = SpellMeasure.aim_for(CombatManager.get_spell(id))
		var name: String = SpellMeasure.SCROLL_PREFIX + id
		_add(entries, name, name, 0, aim, SpellMeasure.measure(self, grid, name, 0, aim), unstable)

	for id in ids:
		var spell: Dictionary = CombatManager.get_spell(id)
		if not "out_of_combat" in spell.get("tags", []):
			continue
		if spell.get("heal", null) == null and spell.get("statuses_caused", []).is_empty():
			continue
		var name: String = SpellMeasure.OVERWORLD_PREFIX + id
		_add(entries, name, name, 0, "", SpellMeasure.measure(self, grid, name, 0), unstable)

	if not unstable.is_empty():
		printerr("capture_spell_baseline: %d measurement(s) came out different twice "
			% unstable.size() + "running — an unheld roll; nothing written:")
		for line in unstable.slice(0, 25):
			printerr("  ", line)
		get_tree().quit(1)
		return

	var baseline: Dictionary = {
		"_about": "What every spell did BEFORE stage 3a, cast by the reference "
			+ "caster in measure mode (tools/spell_measure.gd). Written by "
			+ "tools/capture_spell_baseline.gd; read by verify_spells.gd "
			+ "spell_numbers_match_baseline. Never rewritten.",
		"reference": {
			"seed": SpellMeasure.SEED,
			"hour": SpellMeasure.REFERENCE_HOUR,
			"layout": _layout_text(),
			"caster": "party sheet, Focus %d, %s at %d, %d mana, no perks"
				% [SpellMeasure.CASTER_FOCUS, ", ".join(SpellMeasure.CASTER_SKILLS),
					SpellMeasure.CASTER_SKILL_LEVEL, SpellMeasure.CASTER_MANA],
			"probes": "blank sheets, %d max HP starting at %d, %d max mana at half"
				% [SpellMeasure.PROBE_MAX_HP, SpellMeasure.PROBE_HP_START,
					SpellMeasure.PROBE_MAX_MANA],
			"preload": SpellMeasure.PRELOAD,
		},
		"entries": entries,
	}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASELINE_PATH.get_base_dir()))
	var f := FileAccess.open(BASELINE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(baseline, "\t", true) + "\n")
	f.close()

	print("captured %d entries for %d spells (%d measured on both save branches)"
		% [entries.size(), ids.size(), both_ways.size()])
	print("both branches: ", ", ".join(both_ways))
	print("cast failed at the reference set-up (%d): " % failed.size(), "; ".join(failed))
	get_tree().quit(0)


## Record one measurement, after measuring it a second time to be sure it is
## stable.
func _add(entries: Dictionary, key: String, spell: String, branch: int, aim: String,
		trace: Dictionary, unstable: Array[String]) -> void:
	var again: Dictionary = SpellMeasure.measure(self, CombatManager.combat_grid, spell, branch, aim)
	var diffs: Array[String] = SpellMeasure.compare(trace, again)
	if not diffs.is_empty():
		unstable.append("%s: %s" % [key, diffs[0]])
	entries[key] = {"spell": spell, "branch": branch, "aim": aim, "trace": trace}


func _layout_text() -> Dictionary:
	var out: Dictionary = {}
	for role in SpellMeasure.LAYOUT:
		var v: Vector2i = SpellMeasure.LAYOUT[role]
		out[role] = [v.x, v.y]
	return out
