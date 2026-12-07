extends Node
## Headless verification for active perks (perks P2: every one is a technique).
##
## Run: godot --headless res://tools/verify_active_perks.tscn
##
## Runs as a scene rather than via --script so the autoloads exist — every check
## here reads PerkSystem and ItemSystem at runtime, which is the point: a green
## tools/validate_data.py only proves the JSON parses in Python, not that the
## game's own loaders agree with it. What a technique DOES is measured by
## tools/verify_techniques.tscn; this file checks the shape of the whole set.
##
## Exits non-zero if any assertion fails.

var failures: int = 0


func _ready() -> void:
	_check_no_old_shape_left()
	_check_costs_match_descriptions()
	_check_non_combat_perks()
	_check_modifiable_stats_are_read()
	_check_no_orphan_actives()
	if failures > 0:
		printerr("VERIFY FAILED: %d problem(s)" % failures)
		get_tree().quit(1)
	else:
		print("VERIFY OK")
		get_tree().quit(0)


func _fail(message: String) -> void:
	printerr("  FAIL: ", message)
	failures += 1


## No perk and no item still carries the shapes techniques replaced:
## combat_data on a perk, special_mechanic / active_ability on an item.
func _check_no_old_shape_left() -> void:
	var techniques: int = 0
	for perk_id in PerkSystem.get_all_perk_ids():
		var data: Dictionary = PerkSystem.get_perk_data(perk_id)
		if data.has("combat_data"):
			_fail("%s: still carries combat_data, not a technique" % perk_id)
		if data.has("technique"):
			techniques += 1
	for item_id in ItemSystem.get_all_item_ids():
		var item: Dictionary = ItemSystem.get_item(item_id)
		# (A Damaru's rhythm_charge is a special_mechanic of its own, not one
		# a technique replaced.)
		if str(item.get("special_mechanic", "")) == "chod_offering":
			_fail("%s: still carries special_mechanic chod_offering, not a technique" % item_id)
		for old in ["active_ability", "throw_mana_cost", "chod_cost_pct"]:
			if item.has(old):
				_fail("%s: still carries %s, not a technique" % [item_id, old])
	print("Perks with a technique: %d" % techniques)
	if techniques == 0:
		_fail("no perk carries a technique")


## The cost the description states and the cost the technique charges must be
## the same number, or a skill looks free and then drains stamina.
func _check_costs_match_descriptions() -> void:
	# The cost can sit anywhere in the opening parenthetical: "(3 Stamina)",
	# "(10 Stamina, once per combat)", "(4 Stamina + 8 Mana)". Match the first
	# "<number> Stamina" in the text — a later "restore 30% of max Stamina" has
	# no digits directly in front of the word, so it cannot be picked up.
	var regex := RegEx.new()
	regex.compile("(\\d+)\\s*Stamina")
	for perk_id in PerkSystem.get_all_perk_ids():
		var data: Dictionary = PerkSystem.get_perk_data(perk_id)
		var t: Dictionary = data.get("technique", {})
		if t.is_empty():
			continue
		var declared: int = int(t.get("cost", {}).get("stamina", 0))
		var found := regex.search(str(data.get("description", "")))
		if found and int(found.get_string(1)) != declared:
			_fail("%s: description says %d Stamina, the technique charges %d"
				% [perk_id, int(found.get_string(1)), declared])
		elif not found and declared > 0:
			_fail("%s: the technique charges %d Stamina the description never mentions"
				% [perk_id, declared])


## Every stat in CombatStats.MODIFIABLE must have a consumer — some getter that
## calls _get_stat_modifier_bonus("<stat>") and folds the result into a number
## the game uses. This is the pairing that kept breaking: save_bonus was written
## by Booster Shot from the day it shipped and nothing on the other end read it.
##
## Calling _get_stat_modifier_bonus() directly would prove nothing — it sums by
## name for any string at all, so it answers for a stat with no consumer exactly
## as it does for a real one. The consumer is what must be checked, so this
## greps the sources for the call.
func _check_modifiable_stats_are_read() -> void:
	var sources := ""
	for path in ["res://scripts/combat/combat_unit.gd",
			"res://scripts/autoload/combat_manager.gd",
			"res://scripts/combat/save_system.gd"]:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			_fail("cannot read %s to check stat consumers" % path)
			return
		sources += f.get_as_text()
		f.close()

	for stat in CombatStats.MODIFIABLE:
		if not sources.contains('_get_stat_modifier_bonus("%s")' % stat):
			_fail(("%s is in CombatStats.MODIFIABLE but nothing calls "
				+ "_get_stat_modifier_bonus(\"%s\") — a modifier on it would be "
				+ "stored and never applied") % [stat, stat])


## Overworld and out-of-combat abilities (a perk that `unlocks` something)
## have no technique: there is no fight to use it in.
func _check_non_combat_perks() -> void:
	for perk_id in PerkSystem.get_all_perk_ids():
		var data: Dictionary = PerkSystem.get_perk_data(perk_id)
		if _out_of_combat(data) and data.has("technique"):
			_fail("%s: an out-of-combat perk carries a technique" % perk_id)


## An overworld or camp ability: it unlocks something, or says it is used
## out of a fight (Forage, Supply and Demand: no unlock of their own).
func _out_of_combat(data: Dictionary) -> bool:
	for u in data.get("unlocks", []):
		# (An `examine:` unlock is about reading a fight, not leaving it.)
		if str(u).get_slice(":", 0) in ["camp", "shop", "movement"]:
			return true
	var desc: String = str(data.get("description", ""))
	return desc.contains("(overworld)") or desc.contains("out of combat") or desc.contains("non-combat")


## Report — but do not fail on — perks whose description reads "Active" in a
## fight but that have no technique yet: the skill panel does not list them.
func _check_no_orphan_actives() -> void:
	var orphans: Array[String] = []
	for perk_id in PerkSystem.get_all_perk_ids():
		var data: Dictionary = PerkSystem.get_perk_data(perk_id)
		if not str(data.get("description", "")).begins_with("Active"):
			continue
		if _out_of_combat(data) or data.get("is_mantra", false):
			continue
		if not data.has("technique"):
			orphans.append(perk_id)
	orphans.sort()
	print("Active perks with no technique yet: %d" % orphans.size())
	for perk_id in orphans:
		print("  - ", perk_id)
