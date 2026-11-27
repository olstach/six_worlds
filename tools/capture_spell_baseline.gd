extends Node
## Captures what every spell does when cast, BEFORE stage 3a moved the spells
## onto the effect language. Run once:
##
##     godot --headless --path . tools/capture_spell_baseline.tscn
##
## Writes tools/fixtures/spell_baseline.json, which is committed and then never
## rewritten. It holds one entry per measurement, each a trace as
## tools/spell_measure.gd describes. Every key ends in "|strong" or "|normal",
## the reference caster it was cast by, and every entry stores the `setup` it
## was measured with (caster, skill, level, aim, layout):
##   "<id>|…"           a spell whose save (if any) makes no difference
##   "<id>@fail|…", "<id>@pass|…"   a spell with a save, once with every save
##                      failing and once with every save passing. A spell is
##                      measured both ways when its data carries a save, or
##                      when the two branches come out different anyway.
##   "scroll:<id>|…"    the scroll path (CombatManager._use_scroll) for one
##                      damage, one buff and one heal spell
##   "overworld:<id>|…" the map cast (main_menu resolve_pending_map_cast) of
##                      every out_of_combat spell with `heal` or
##                      `statuses_caused`; the other out_of_combat spells are
##                      listed in `map_only_unmeasured`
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
	var map_only: Array[String] = []

	var ids: Array[String] = CombatManager.get_all_spell_ids()
	ids.sort()
	for id in ids:
		var spell: Dictionary = CombatManager.get_spell(id)
		var runs: Dictionary = {}
		var differs: bool = SpellMeasure.has_save(spell)
		for kind in SpellMeasure.CASTERS:
			var setup: Dictionary = SpellMeasure.setup_for(spell, kind)
			var on_fail: Dictionary = SpellMeasure.measure(self, grid, id, 0, setup)
			var on_pass: Dictionary = SpellMeasure.measure(self, grid, id, 1, setup)
			runs[kind] = [setup, on_fail, on_pass]
			if not SpellMeasure.compare(on_fail, on_pass).is_empty():
				differs = true
			if not bool(on_fail.success):
				failed.append("%s|%s (%s)" % [id, kind, on_fail.reason])
		if differs:
			both_ways.append(id)
		# Let the frame end now and then: every measurement frees its units
		# with queue_free, and thousands of casts in one frame overflow the
		# engine's message queue.
		await get_tree().process_frame
		for kind in SpellMeasure.CASTERS:
			var run: Array = runs[kind]
			if differs:
				_add(entries, "%s@fail|%s" % [id, kind], id, 0, run[0], run[1], unstable)
				_add(entries, "%s@pass|%s" % [id, kind], id, 1, run[0], run[2], unstable)
			else:
				_add(entries, "%s|%s" % [id, kind], id, 0, run[0], run[1], unstable)

	for id in SpellMeasure.SCROLL_SPELLS:
		var spell: Dictionary = CombatManager.get_spell(id)
		var name: String = SpellMeasure.SCROLL_PREFIX + id
		for kind in SpellMeasure.CASTERS:
			var setup: Dictionary = SpellMeasure.setup_for(spell, kind)
			_add(entries, "%s|%s" % [name, kind], name, 0, setup,
				SpellMeasure.measure(self, grid, name, 0, setup), unstable)

	# Every spell with a map use: measured on the map when it heals or grants
	# statuses, otherwise listed as `map_only_unmeasured` (teleports, reveals,
	# mob effects need a live map) so the verifier can tell a new one apart.
	for id in ids:
		var spell: Dictionary = CombatManager.get_spell(id)
		if not "out_of_combat" in spell.get("tags", []):
			continue
		if spell.get("heal", null) == null and spell.get("statuses_caused", []).is_empty():
			map_only.append(id)
			continue
		var name: String = SpellMeasure.OVERWORLD_PREFIX + id
		for kind in SpellMeasure.CASTERS:
			var setup: Dictionary = SpellMeasure.setup_for(spell, kind)
			_add(entries, "%s|%s" % [name, kind], name, 0, setup,
				SpellMeasure.measure(self, grid, name, 0, setup), unstable)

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
			"standard_layout": _layout_text(SpellMeasure.STANDARD_LAYOUT),
			"push_layout": _layout_text(SpellMeasure.PUSH_LAYOUT),
			"strong_caster": "party sheet, Focus %d, %s at %d, %d of %d mana, no perks"
				% [SpellMeasure.CASTER_FOCUS, ", ".join(SpellMeasure.CASTER_SKILLS),
					SpellMeasure.CASTER_SKILL_LEVEL, SpellMeasure.STRONG_MAX_MANA / 2,
					SpellMeasure.STRONG_MAX_MANA],
			"normal_caster": "party sheet, Focus %d, the spell's first school at the "
				% SpellMeasure.NORMAL_FOCUS + "spell's level (setup.skill/level), %d of %d mana"
				% [SpellMeasure.NORMAL_MAX_MANA / 2, SpellMeasure.NORMAL_MAX_MANA],
			"probes": "blank sheets, %d max HP starting at %d (the ally at %d), "
				% [SpellMeasure.PROBE_MAX_HP, SpellMeasure.PROBE_HP_START,
					SpellMeasure.ALLY_HP_START]
				+ "%d max mana at half" % SpellMeasure.PROBE_MAX_MANA,
			"push_walls_for_strong_caster": _tiles_text(SpellMeasure.PUSH_WALLS),
			"preload": SpellMeasure.PRELOAD,
		},
		"map_only_unmeasured": map_only,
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
func _add(entries: Dictionary, key: String, spell: String, branch: int, setup: Dictionary,
		trace: Dictionary, unstable: Array[String]) -> void:
	var again: Dictionary = SpellMeasure.measure(self, CombatManager.combat_grid, spell, branch, setup)
	var diffs: Array[String] = SpellMeasure.compare(trace, again)
	if not diffs.is_empty():
		unstable.append("%s: %s" % [key, diffs[0]])
	entries[key] = {"spell": spell, "branch": branch, "setup": setup, "trace": trace}
	# A plain cast of a zone spell also pins the zone duration formula.
	var turns: Dictionary = SpellMeasure.zone_turns_for(spell)
	if not turns.is_empty():
		entries[key]["zone_turns"] = turns


func _layout_text(layout: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for role in layout:
		var v: Vector2i = layout[role]
		out[role] = [v.x, v.y]
	return out


func _tiles_text(tiles: Array[Vector2i]) -> Array:
	var out: Array = []
	for v in tiles:
		out.append([v.x, v.y])
	return out
