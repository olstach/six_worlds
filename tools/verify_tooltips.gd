extends Node
## Headless verification for the hover-tooltip wording in TooltipText.
##
## Run: godot --headless res://tools/verify_tooltips.tscn
##
## Tooltips are the one part of the UI nobody can check without a screen, so
## this builds the same strings the game builds — from the real item, status
## and terrain tables — and checks they say what the data says. It also prints
## a few samples, so a run of this scene doubles as a look at the wording.
##
## The ritual check is the reason it exists: `ritual_metals` and
## `ritual_implements` were enforced by verify_item_materials.gd but never
## shown to the player. A Copper Phurba's tooltip must now say it serves Fire
## magic and is an instrument of Sorcery.

var failures: int = 0
var checks_run: int = 0
const EXPECTED_CHECKS: int = 26


func _ready() -> void:
	_check_copper_phurba_names_both_codings()
	_check_every_ritual_implement_is_explained()
	_check_non_ritual_items_say_nothing()
	_check_a_status_tooltip_reads_its_definition()
	_check_every_status_builds()
	_check_a_hazard_tile_explains_itself()
	_check_turn_order_names_the_unit()
	# The 2026-10-15 sweep's "UI and legibility" group (TODO §15).
	_check_move_mode_shows_cover_and_hazard_together()
	_check_hazard_text_and_rule_share_one_table()
	_check_status_tooltip_names_retaliation_aura_spread()
	_check_every_status_has_its_own_icon()
	_check_summon_terrain_bonus_is_shown()
	_check_set_bonus_text_matches_the_stats_added()
	_check_popups_are_centred_over_the_unit()
	_check_a_critical_main_hit_says_crit()
	# Stage 2b Task 7: every status line is worded from the new fields.
	_check_status_tooltip_from_fields()
	_check_every_flag_has_words()
	_check_party_line_lists_lasting_damage()
	_check_status_wording_matches_fixture()
	_check_a_stacked_status_says_how_many()
	# Stage 3a Task 6: every spell is worded from its effects.
	_check_spell_tooltip_from_effects()
	_check_an_unrolled_save_is_not_claimed()
	_check_every_spell_has_words()
	_check_spell_wording_matches_fixture()
	_check_perk_wording_matches_fixture()
	# Content editor phase 4: a description's tokens read as their words.
	_check_rules_text_tokens_show_their_words()

	if checks_run != EXPECTED_CHECKS:
		printerr("  FAIL: %d of %d checks completed — one aborted partway"
			% [checks_run, EXPECTED_CHECKS])
		failures += 1
	if failures > 0:
		printerr("VERIFY FAILED: %d problem(s)" % failures)
		get_tree().quit(1)
	else:
		print("VERIFY OK (%d checks)" % checks_run)
		get_tree().quit(0)


func _fail(msg: String) -> void:
	printerr("  FAIL: %s" % msg)
	failures += 1


func _done() -> void:
	checks_run += 1


func _sample(title: String, text: String) -> void:
	print("--- sample: %s ---\n%s\n" % [title, text])


func _check_copper_phurba_names_both_codings() -> void:
	var item: Dictionary = ItemSystem.get_item("plain_copper_phurba")
	if item.is_empty():
		_fail("plain_copper_phurba is not in items.json")
		_done()
		return
	var text: String = TooltipText.ritual_coding(item)
	_sample("Plain Copper Phurba (ritual section)", text)
	for want in ["Copper", "Fire magic", "phurba", "Sorcery", "Spells of both", "Consecration: Plain"]:
		if not want in text:
			_fail("the copper phurba's ritual text does not mention '%s'" % want)
	_sample("Blessed Silver Dorje (ritual section)",
		TooltipText.ritual_coding(ItemSystem.get_item("blessed_silver_dorje")))
	_sample("Plain Conch Drilbu (ritual section)",
		TooltipText.ritual_coding(ItemSystem.get_item("plain_conch_drilbu")))
	_sample("Blessed Citrine Mala (ritual section)",
		TooltipText.ritual_coding(ItemSystem.get_item("blessed_citrine_mala")))
	_done()


## Every metal-and-form implement the item verifier knows about must get a
## ritual section naming the skill its metal grants.
func _check_every_ritual_implement_is_explained() -> void:
	var metals: Dictionary = ItemSystem.get_equipment_tables().get("ritual_metals", {})
	var checked: int = 0
	var wrong: Array[String] = []
	for item_id in ItemSystem.get_all_item_ids():
		var item: Dictionary = ItemSystem.get_item(item_id)
		if str(item.get("type", "")) != "focus":
			continue
		var material: String = str(item.get("material", ""))
		if not metals.has(material):
			continue
		var grants: String = str(metals[material].get("grants", ""))
		if not item.get("skill_bonuses", {}).has(grants):
			continue
		checked += 1
		var text: String = TooltipText.ritual_coding(item)
		var skill_words: String = grants.replace("_", " ")
		if not skill_words.to_lower() in text.to_lower():
			wrong.append(item_id)
	if checked < 50:
		_fail("only %d ritual implements were found — expected well over a hundred" % checked)
	if not wrong.is_empty():
		_fail("%d implements' tooltips miss their metal's skill: %s"
			% [wrong.size(), wrong.slice(0, 4)])
	_done()


func _check_non_ritual_items_say_nothing() -> void:
	for item_id in ["plain_bronze_melong"]:
		var text: String = TooltipText.ritual_coding(ItemSystem.get_item(item_id))
		_sample("Plain Bronze Melong (ritual section)", text)
		if "serves" in text:
			_fail("the bronze melong claims a metal coding it does not carry")
	for item_id in ItemSystem.get_all_item_ids():
		var item: Dictionary = ItemSystem.get_item(item_id)
		if str(item.get("type", "")) == "focus":
			continue
		if TooltipText.ritual_coding(item) != "":
			_fail("%s is not a focus but got a ritual section" % item_id)
			break
	_done()


func _check_a_status_tooltip_reads_its_definition() -> void:
	var text: String = TooltipText.status("Burning", {"status": "Burning", "duration": 2, "value": 0})
	_sample("Burning, 2 turns left", text)
	for want in ["Burning (debuff)", "2 turns remaining", "5 fire damage at the start of each turn", "Removed by: dispel, cleanse"]:
		if not want in text:
			_fail("the Burning tooltip does not say '%s'" % want)
	# Cleanse takes negative magical statuses only: a positive one that carries
	# the informational `cleansable` category is removed by dispel alone.
	var flame: String = TooltipText.status("Inner_Flame", {"status": "Inner_Flame", "duration": 2})
	if not "Removed by: dispel" in flame or "cleanse" in flame:
		_fail("a positive status's tooltip claims a cleanse removes it:\n%s" % flame)
	var stunned: String = TooltipText.status("Stunned", {"status": "Stunned", "duration": 1})
	_sample("Stunned, 1 turn left", stunned)
	if not "Save: Constitution at end of turn" in stunned:
		_fail("the Stunned tooltip does not give its save")
	var grappled_def: Dictionary = {}
	for sname in CombatManager._status_effects:
		if str(CombatManager._status_effects[sname].get("description", "")) != "":
			grappled_def = CombatManager._status_effects[sname]
			var with_desc: String = TooltipText.status(sname, {"status": sname, "duration": 3})
			_sample("%s (has a description)" % sname, with_desc)
			if not str(grappled_def.description) in with_desc:
				_fail("%s's description is missing from its tooltip" % sname)
			break
	_done()


func _check_every_status_builds() -> void:
	var count: int = 0
	for sname in CombatManager._status_effects:
		var text: String = TooltipText.status(sname, {"status": sname, "duration": 2})
		if not text.begins_with(str(sname).replace("_", " ")):
			_fail("%s's tooltip does not start with its name" % sname)
			break
		count += 1
	if count < 150:
		_fail("only %d statuses were described — expected ~187" % count)
	_done()


func _check_a_hazard_tile_explains_itself() -> void:
	var grid := CombatGrid.new()
	add_child(grid)
	var forest_id: int = int(Ground.by_key("forest").get("id", 2))
	grid.setup_from_map({"size": Vector2i(10, 10),
		"tiles": {"3,3": CombatGrid.TileType.DIFFICULT},
		"grounds": {"3,3": forest_id},
		"obstacles": [], "effects": [], "heights": []})
	grid.add_terrain_effect(Vector2i(3, 3), CombatGrid.TerrainEffect.FIRE, 2)
	grid.tiles[Vector2i(3, 3)].height = 1
	var text: String = TooltipText.tile(grid, Vector2i(3, 3),
		[{"name": "Gravity Well", "turns_left": 3, "def": {}},
		 {"name": "Snare", "turns_left": 3, "def": {"trap": true}}])
	_sample("Burning forest tile, height 1, in a gravity well", text)
	for want in ["Forest", "Difficult ground", "Height 1", "Fire (2 turns)",
			"5 fire damage", "Fire spells cast from here", "Gravity Well (3 turns)"]:
		if not want in text:
			_fail("the hazard tile tooltip does not say '%s'" % want)
	if "Snare" in text:
		_fail("a hidden trap was named in the tile tooltip")
	if TooltipText.tile(grid, Vector2i(0, 0)) != "":
		_fail("a plain empty tile should say nothing, got: %s"
			% TooltipText.tile(grid, Vector2i(0, 0)))
	grid.queue_free()
	_done()


func _check_turn_order_names_the_unit() -> void:
	var unit := CombatUnit.new()
	unit.unit_name = "Tenzin"
	unit.character_data = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(unit.character_data)
	add_child(unit)
	unit.max_hp = 40
	unit.current_hp = 31
	unit.status_effects.append({"status": "Hasted", "duration": 2, "value": 0})
	var text: String = TooltipText.turn_order_unit(unit)
	_sample("Turn order: Tenzin", text)
	for want in ["Tenzin", "HP: 31/40", "Initiative:", "Hasted (2 turns)"]:
		if not want in text:
			_fail("the turn-order tooltip does not say '%s'" % want)
	unit.queue_free()
	_done()


# ============================================
# UI and legibility (TODO §15, 2026-10-15 sweep)
# ============================================

## Move mode used to hide the tile label and show only a cover label, so a
## fire tile said nothing while you were deciding whether to step on it. The
## two are one label now: cover on top, the tile's own facts below.
func _check_move_mode_shows_cover_and_hazard_together() -> void:
	var grid := CombatGrid.new()
	add_child(grid)
	grid.setup_from_map({"size": Vector2i(10, 10), "tiles": {}, "obstacles": [],
		"effects": [], "heights": []})
	grid.add_terrain_effect(Vector2i(4, 4), CombatGrid.TerrainEffect.FIRE, 2)
	var text: String = TooltipText.move_tile(grid, Vector2i(4, 4), [],
		{"has_cover": true, "dodge_bonus": 15, "obstacle_name": "Tree"})
	_sample("Move mode: burning tile behind a tree", text)
	for want in ["+15% dodge", "Tree", "Fire (2 turns)", "5 fire damage"]:
		if not want in text:
			_fail("the move-mode tile label does not say '%s'" % want)
	if TooltipText.move_tile(grid, Vector2i(4, 4)) != TooltipText.tile(grid, Vector2i(4, 4)):
		_fail("with no cover, the move-mode label should be the plain tile label")
	# The arena must not bail out of the tile label in move mode any more.
	var f := FileAccess.open("res://scripts/combat/combat_arena.gd", FileAccess.READ)
	var src: String = f.get_as_text() if f != null else ""
	if src.contains("_cover_tooltip") or not src.contains("TooltipText.move_tile("):
		_fail("combat_arena still keeps a separate cover label instead of TooltipText.move_tile")
	grid.queue_free()
	_done()


## The hover text and _process_terrain_effects() both read
## CombatGrid.TERRAIN_HAZARDS. Every hazard must describe itself from the
## table, and the rule must do what the words say — checked on a real unit
## standing on fire and on cursed ground.
func _check_hazard_text_and_rule_share_one_table() -> void:
	for effect in CombatGrid.TERRAIN_HAZARDS:
		var text: String = TooltipText.terrain_hazard_text(effect, 7)
		if text == "":
			_fail("terrain effect %d has a hazard entry but no tooltip text" % effect)
			continue
		for e in CombatGrid.hazard_effects(effect):
			if str(e.get("op", "")) == "status":
				var status_name: String = str(e.get("status", "")).replace("_", " ")
				if not status_name in text:
					_fail("'%s' does not name the %s it applies" % [text, status_name])
				if e.has("chance") and not "% chance" in text:
					_fail("'%s' does not give its status chance" % text)
			elif str(e.get("op", "")) == "damage":
				var dtype: String = str(e.get("type", ""))
				if not ("7 %s damage" % DamageType.display_name(dtype).to_lower()) in text:
					_fail("'%s' does not give its 7 %s damage" % [text, dtype])
	_sample("Cursed ground, value 2", TooltipText.terrain_hazard_text(CombatGrid.TerrainEffect.CURSED, 2))
	if TooltipText.terrain_hazard_text(CombatGrid.TerrainEffect.CURSED, 2) \
			!= "At turn start: 2 black damage, 30% chance of Cursed (2 turns), unless already Cursed":
		_fail("cursed ground reads '%s'" % TooltipText.terrain_hazard_text(CombatGrid.TerrainEffect.CURSED, 2))

	# The rule: a unit on fire ground takes the tile's damage and Burning.
	var grid := CombatGrid.new()
	add_child(grid)
	grid.setup_from_map({"size": Vector2i(10, 10), "tiles": {}, "obstacles": [],
		"effects": [], "heights": []})
	var old_grid = CombatManager.combat_grid
	CombatManager.combat_grid = grid
	var unit := CombatUnit.new()
	unit.unit_name = "Walker"
	unit.character_data = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(unit.character_data)
	add_child(unit)
	unit.max_hp = 1000
	unit.current_hp = 1000
	unit.grid_position = Vector2i(2, 2)
	grid.add_terrain_effect(Vector2i(2, 2), CombatGrid.TerrainEffect.FIRE, 3)
	var fire_value: int = int(grid.tiles[Vector2i(2, 2)].effect_value)
	CombatManager._process_terrain_effects(unit)
	if not unit.has_status("Burning"):
		_fail("standing on fire did not apply Burning, though the table says it does")
	if unit.current_hp >= 1000 or fire_value <= 0:
		_fail("standing on fire did no damage (HP %d, tile value %d)" % [unit.current_hp, fire_value])
	# Ice: Slowed, no damage.
	unit.status_effects.clear()
	unit.current_hp = 1000
	grid.remove_terrain_effect(Vector2i(2, 2))
	grid.add_terrain_effect(Vector2i(2, 2), CombatGrid.TerrainEffect.ICE, 3)
	CombatManager._process_terrain_effects(unit)
	if not unit.has_status("Slowed") or unit.current_hp != 1000:
		_fail("ice should slow without damage (Slowed: %s, HP %d)" % [unit.has_status("Slowed"), unit.current_hp])
	CombatManager.combat_grid = old_grid
	unit.queue_free()
	grid.queue_free()
	_done()


## retaliation, aura and spread are structured data on 17 statuses, and the
## tooltip used to say nothing about any of them.
func _check_status_tooltip_names_retaliation_aura_spread() -> void:
	var lightning: String = TooltipText.status("Lightning_Form", {"status": "Lightning_Form", "duration": 2})
	_sample("Lightning Form (retaliation)", lightning)
	for want in ["When struck in melee", "10 lightning damage", "30% chance of Stunned"]:
		if not want in lightning:
			_fail("the Lightning Form tooltip does not say '%s'" % want)
	var mirror: String = TooltipText.status("Pain_Mirror", {"status": "Pain_Mirror", "duration": 2})
	if not "When struck: reflects 50%" in mirror:
		_fail("the Pain Mirror tooltip does not explain its reflection: %s" % mirror)
	var soothing: String = TooltipText.status("Soothing_Presence", {"status": "Soothing_Presence", "duration": 2})
	_sample("Soothing Presence (aura)", soothing)
	for want in ["Aura: Soothing Presence", "allies within 2", "heals 15 each turn"]:
		if not want in soothing:
			_fail("the Soothing Presence tooltip does not say '%s'" % want)
	var burning: String = TooltipText.status("Burning", {"status": "Burning", "duration": 2})
	if not "Can spread to an adjacent unit (15% chance each turn)" in burning:
		_fail("the Burning tooltip does not say it spreads: %s" % burning)
	# Every status that declares one of the three gets a line for it.
	for sname in CombatManager._status_effects:
		var def: Dictionary = CombatManager._status_effects[sname]
		var text: String = TooltipText.status(sname, {"status": sname, "duration": 2}, def)
		if _has_trigger(def, "struck") and not "When struck" in text:
			_fail("%s declares retaliation but its tooltip does not say so" % sname)
		if def.has("aura") and not "Aura:" in text:
			_fail("%s declares an aura but its tooltip does not say so" % sname)
		if def.has("spread") and not "spread" in text:
			_fail("%s declares spread but its tooltip does not say so" % sname)
	_done()


## Icons come from statuses.json's `icon`, not a 25-name match — every status
## brings its own, and an unknown one falls back to "•".
func _check_every_status_has_its_own_icon() -> void:
	var missing: Array[String] = []
	for sname in CombatManager._status_effects:
		var icon: String = CombatUnit.status_icon(sname)
		if icon == "" or icon == CombatUnit.STATUS_ICON_FALLBACK:
			missing.append(sname)
		elif icon.length() > 3:
			_fail("%s's icon '%s' is too long to sit in a row over a head" % [sname, icon])
	if not missing.is_empty():
		_fail("%d statuses show the bare fallback icon: %s" % [missing.size(), missing.slice(0, 5)])
	if CombatUnit.status_icon("Burning") != "🔥":
		_fail("Burning's icon is '%s', expected the flame" % CombatUnit.status_icon("Burning"))
	if CombatUnit.status_icon("__no_such_status__") != CombatUnit.STATUS_ICON_FALLBACK:
		_fail("an unknown status should fall back to '%s'" % CombatUnit.STATUS_ICON_FALLBACK)
	_done()


## The summoning terrain bonus was only ever announced in the log after the
## cast. The spell tooltip now says it first, from the same rule.
func _check_summon_terrain_bonus_is_shown() -> void:
	var water_id: int = int(Ground.by_key("water").get("id", 5))
	var plains_id: int = int(Ground.by_key("plains").get("id", 0))
	var water_summon: Dictionary = {}
	var plain_spell: Dictionary = {}
	var spells: Dictionary = CharacterSystem.get_spell_database()
	for spell_id in spells:
		var spell = spells[spell_id]
		if typeof(spell) != TYPE_DICTIONARY:
			continue
		var schools: Array = spell.get("schools", []).map(func(x): return str(x).to_lower())
		if water_summon.is_empty() and "summoning" in schools and "water" in schools:
			water_summon = spell
		if plain_spell.is_empty() and not "summoning" in schools:
			plain_spell = spell
	if water_summon.is_empty():
		_fail("no Water + Summoning spell found to test the terrain bonus with")
		_done()
		return
	var line: String = TooltipText.summon_terrain_line(water_summon, water_id)
	_sample("%s on water" % water_summon.get("name", "?"), line)
	if not "the living water" in line or not "+25% spellpower" in line:
		_fail("a water summoning on water does not show its bonus: '%s'" % line)
	if TooltipText.summon_terrain_line(water_summon, plains_id) != "":
		_fail("a water summoning on plains claims a terrain bonus")
	if TooltipText.summon_terrain_line(water_summon, -1) != "":
		_fail("a water summoning with no battlefield terrain claims a bonus")
	if TooltipText.summon_terrain_line(plain_spell, water_id) != "":
		_fail("a non-summoning spell claims the summoning terrain bonus")
	var f := FileAccess.open("res://scripts/combat/combat_arena.gd", FileAccess.READ)
	var src: String = f.get_as_text() if f != null else ""
	if not src.contains("TooltipText.summon_terrain_line("):
		_fail("the arena's spell tooltip does not show the summoning terrain bonus")
	_done()


## The Vajra & Bell text was typed into item_tooltip.gd by hand. It is built
## from ItemSystem.SET_BONUSES now, and that same table is what is added.
func _check_set_bonus_text_matches_the_stats_added() -> void:
	var text: String = TooltipText.set_bonus("dorje_drilbu")
	_sample("Dorje + Drilbu set", text)
	for want in ["Vajra & Bell", "+3 Spellpower", "+3 Mana", "+2 Initiative"]:
		if not want in text:
			_fail("the set text does not say '%s'" % want)
	var dorje: String = "plain_copper_dorje"
	var drilbu: String = "plain_copper_drilbu"
	if ItemSystem.get_item(dorje).is_empty() or ItemSystem.get_item(drilbu).is_empty():
		_fail("the copper dorje/drilbu are not in items.json")
		_done()
		return
	var character: Dictionary = CharacterSystem.create_blank_character()
	character["equipment"]["weapon_set_1"] = {"main": dorje, "off": ""}
	var alone: Dictionary = ItemSystem.calculate_equipment_stats(character)
	character["equipment"]["weapon_set_1"] = {"main": dorje, "off": drilbu}
	var paired: Dictionary = ItemSystem.calculate_equipment_stats(character)
	var drilbu_stats: Dictionary = ItemSystem.get_item(drilbu).get("stats", {})
	var set_stats: Dictionary = ItemSystem.SET_BONUSES["dorje_drilbu"]["stats"]
	for key in set_stats:
		var expected: int = int(alone.get(key, 0)) + int(drilbu_stats.get(key, 0)) + int(set_stats[key])
		if int(paired.get(key, 0)) != expected:
			_fail("paired %s is %d, expected %d (dorje + drilbu + set)" % [key, int(paired.get(key, 0)), expected])
	var f := FileAccess.open("res://scripts/ui/item_tooltip.gd", FileAccess.READ)
	var src: String = f.get_as_text() if f != null else ""
	if src.contains("+3 Spellpower"):
		_fail("item_tooltip.gd still hard-codes the set's numbers")
	_done()


## The unit's origin is its centre. A popup Label with no width started there
## and ran right, so "centred" text sat to the right of the unit. Each popup
## must now be a box whose middle is the unit's middle.
func _check_popups_are_centred_over_the_unit() -> void:
	var unit := CombatUnit.new()
	unit.unit_name = "Centre"
	unit.character_data = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(unit.character_data)
	add_child(unit)
	unit.max_hp = 1000
	unit.current_hp = 1000
	var before: Array = unit.get_children()
	unit.take_damage(12)
	unit.heal(3)
	unit.show_action_name("A Rather Long Spell Name Indeed")
	unit.show_combat_text("Miss!")
	unit.show_status_applied("Burning")
	unit.show_status_expired("Burning")
	var popups: int = 0
	for child in unit.get_children():
		if child in before or not child is Control:
			continue
		popups += 1
		var c: Control = child
		var middle: float = c.position.x + c.size.x / 2.0
		if absf(middle) > 1.0 or c.size.x < 20.0:
			_fail("popup '%s' is centred at x=%.1f (width %.0f), not over the unit"
				% [c.get("text"), middle, c.size.x])
	if popups != 6:
		_fail("expected 6 popups, found %d" % popups)
	unit.queue_free()
	_done()


## Extra arms said "crit!"; the main hit said nothing. A crit through
## CombatManager.attack_unit now reads "N crit!" too.
func _check_a_critical_main_hit_says_crit() -> void:
	var grid := CombatGrid.new()
	add_child(grid)
	grid.setup_from_map({"size": Vector2i(10, 10), "tiles": {}, "obstacles": [],
		"effects": [], "heights": []})
	var old_grid = CombatManager.combat_grid
	CombatManager.combat_grid = grid
	var units: Array[CombatUnit] = []
	for team in 2:
		var u := CombatUnit.new()
		u.unit_name = "Crit%d" % team
		u.team = team
		u.character_data = CharacterSystem.create_blank_character()
		u.character_data["skills"] = {"unarmed": 5}
		CharacterSystem.update_derived_stats(u.character_data)
		u.character_data["derived"]["dodge"] = 0
		u.character_data["derived"]["accuracy"] = 999
		u.character_data["derived"]["crit_chance"] = 100
		add_child(u)
		u.max_hp = 100000
		u.current_hp = 100000
		u.grid_position = Vector2i(4 + team, 4)
		grid.unit_positions[u.grid_position] = u
		CombatManager.all_units.append(u)
		units.append(u)
	var attacker: CombatUnit = units[0]
	var defender: CombatUnit = units[1]
	var saw_crit := false
	for _try in 10:
		attacker.actions_remaining = 9
		CombatManager.turn_order = [attacker]
		CombatManager.current_unit_index = 0
		var before: Array = defender.get_children()
		var result: Dictionary = CombatManager.attack_unit(attacker, defender)
		if not (result.get("hit", false) and result.get("crit", false)):
			continue
		saw_crit = true
		var found := false
		for child in defender.get_children():
			if child is Label and not child in before and child.text.ends_with(" crit!") \
					and child.text.trim_suffix(" crit!").is_valid_int():
				found = true
		if not found:
			_fail("a critical main hit's damage number does not say 'crit!'")
		if defender.next_damage_is_crit:
			_fail("the crit flag was left set after the hit — the next damage would say crit")
		break
	if not saw_crit:
		_fail("ten swings at 100% crit and 999 accuracy, and no critical hit landed")
	# A plain hit stays a plain number.
	var plain := CombatUnit.new()
	add_child(plain)
	plain.max_hp = 100
	plain.current_hp = 100
	var kids: Array = plain.get_children()
	plain.take_damage(4)
	for child in plain.get_children():
		if child is Label and not child in kids and child.text != "4":
			_fail("a plain hit reads '%s', expected '4'" % child.text)
	plain.queue_free()
	for u in units:
		grid.remove_unit(u)
		CombatManager.all_units.erase(u)
		u.queue_free()
	CombatManager.turn_order = []
	CombatManager.combat_grid = old_grid
	grid.queue_free()
	_done()


## True when the status has a trigger on `on` (retaliation is `struck`).
func _has_trigger(def: Dictionary, on: String) -> bool:
	for t in def.get("triggers", []):
		if str(t.get("on", "")) == on:
			return true
	return false


## Stage 2b Task 7: the status tooltip is built from the status's fields
## (describe_effects / describe_flags / describe_periodic / describe_triggers),
## one example of each kind, and every status builds a non-empty tooltip.
func _check_status_tooltip_from_fields() -> void:
	var cases: Dictionary = {
		# a stat buff
		"Hasted": ["+5 initiative", "+2 movement"],
		# a control with flags
		"Stunned": ["Cannot act", "Skips next turn", "Save: Constitution"],
		# damage over time
		"Burning": ["5 fire damage at the start of each turn"],
		# a retaliation
		"Lightning_Form": ["When struck in melee", "10 lightning damage to the attacker",
			"30% chance of Stunned (1 turn) on the attacker", "Immune to lightning",
			"Physical resistance +50%"],
		# statuses named for a number (spec section 7)
		"Finesse_Up": ["+2 Finesse"],
		"Fire_Resistance": ["Fire resistance +25%"],
	}
	for sname in cases:
		var text: String = TooltipText.status(sname, {"status": sname, "duration": 2})
		_sample("%s (from fields)" % sname, text)
		for want in cases[sname]:
			if not want in text:
				_fail("the %s tooltip does not say '%s'" % [sname, want])
	# In the abstract (no live entry) a borrowed number says where it comes from.
	var abstract: String = TooltipText.status("Burning")
	if not "5 fire damage (or the spell's value) at the start of each turn" in abstract:
		_fail("an abstract Burning should say its 5 is a default: %s" % abstract)
	# Every status that has anything to say says it: at least one line beyond
	# the header, description, duration and dispel lines. That is every status
	# with effect fields, a save, a spread or an aura, and every status with no
	# description that is not an "Unbuilt" stub.
	for sname in CombatManager._status_effects:
		var def: Dictionary = CombatManager._status_effects[sname]
		var has_fields: bool = false
		for key in ["while_active", "periodic", "flags", "triggers", "save", "spread", "aura"]:
			if not def.get(key, [] if key != "periodic" else {}).is_empty():
				has_fields = true
		var stub: bool = "Unbuilt" in str(def.get("notes", ""))
		if not has_fields and (str(def.get("description", "")) != "" or stub):
			continue
		var said: int = 0
		for line in TooltipText.status(sname, {"status": sname, "duration": 2}).split("\n"):
			if line.begins_with("  \u2022 ") or line.begins_with("When ") or line.begins_with("At the ") \
					or line.begins_with("Save:") or line.begins_with("Can spread") or line.begins_with("Aura:"):
				said += 1
		if said == 0:
			_fail("%s has fields to word (or no description) but its tooltip says nothing about them" % sname)
	# The helpers are reusable on their own, for spells in stage 3.
	var lines: PackedStringArray = TooltipText.describe_effects([
		{"op": "damage", "amount": 3, "type": "piercing", "to": "source"}], {}, "struck")
	if lines.size() != 1 or lines[0] != "3 piercing damage to the attacker":
		_fail("describe_effects words a struck retaliation as %s" % [lines])
	var flags: PackedStringArray = TooltipText.describe_flags(["cannot_move", "immune:Charmed"])
	if flags != PackedStringArray(["Cannot move", "Immune to Charmed"]):
		_fail("describe_flags gave %s" % [flags])
	_done()


## Every name in EffectVocab.FLAGS has its own words in TooltipText.FLAG_LABELS,
## and the words are not empty.
func _check_every_flag_has_words() -> void:
	for flag in EffectVocab.FLAGS:
		if not TooltipText.FLAG_LABELS.has(flag):
			_fail("flag '%s' has no words in TooltipText.FLAG_LABELS" % flag)
		elif "[" in str(TooltipText.FLAG_LABELS[flag]):
			_fail("flag '%s' words keep an unfilled [number]: add it to StatusRules.FLAG_NUMBERS" % flag)
		elif str(TooltipText.FLAG_LABELS[flag]).strip_edges() == "":
			_fail("flag '%s' has empty words" % flag)
	for flag in TooltipText.FLAG_LABELS:
		if not flag in EffectVocab.FLAGS:
			_fail("FLAG_LABELS has '%s', which is not a flag" % flag)
	_done()


## The party screen's line for lasting damage, from a scratch character (never
## a save): what was lost and what clears it, and no line when nothing is lost.
func _check_party_line_lists_lasting_damage() -> void:
	var scratch: Dictionary = CharacterSystem.create_blank_character()
	if TooltipText.lasting_damage_line(scratch) != "":
		_fail("a character with no lasting damage should get no line")
	scratch["damaged_values"] = [
		{"value": "attribute.focus", "amount": 2, "source": "curse",
			"cleared_by": [{"rest": "full"}, {"heal": {"school": "white", "min_level": 5}}]},
		{"value": "skill.swords", "amount": 1, "source": "wound", "cleared_by": []}]
	var line: String = TooltipText.lasting_damage_line(scratch)
	_sample("party screen line", line)
	for want in ["Focus \u22122 (until full rest or White magic 5)", "Swords \u22121 (until full rest or a restore)"]:
		if not want in line:
			_fail("the party line '%s' does not say '%s'" % [line, want])
	_done()


## Where the wording of every status is kept so the Python side can be
## compared with it (tools/test_content_sections_rules.py). Regenerate after a
## wording change with:
##   godot --headless --path . tools/verify_tooltips.tscn -- --write-wording
const WORDING_FIXTURE: String = "res://tools/fixtures/status_wording.json"


## The effect wording of every status, name -> its lines from describe_effects
## (while_active), describe_periodic, describe_triggers and describe_flags,
## described in the abstract (no live entry) with the first letter lower-cased,
## which is how the CONTENT.md context line writes them.
func _status_wording() -> Dictionary:
	var out: Dictionary = {}
	for sname in CombatManager._status_effects:
		var def: Dictionary = CombatManager._status_effects[sname]
		var lines: Array = []
		for group in [TooltipText.describe_effects(def.get("while_active", [])),
				TooltipText.describe_periodic(def.get("periodic", {})),
				TooltipText.describe_triggers(def.get("triggers", [])),
				TooltipText.describe_flags(def.get("flags", []))]:
			for line in group:
				lines.append(TooltipText.lowercase_first(line))
		out[str(def.get("name", sname))] = lines
	return out


## The committed fixture must equal what the game words today (so a wording
## change forces a regenerate, and the Python test then checks the other side).
func _check_status_wording_matches_fixture() -> void:
	var now: Dictionary = _status_wording()
	if "--write-wording" in OS.get_cmdline_user_args():
		var file := FileAccess.open(WORDING_FIXTURE, FileAccess.WRITE)
		file.store_string(JSON.stringify(now, "\t", true) + "\n")
		file.close()
		print("  wrote %s (%d statuses)" % [WORDING_FIXTURE, now.size()])
		_done()
		return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(WORDING_FIXTURE))
	if typeof(saved) != TYPE_DICTIONARY:
		_fail("%s is missing or not JSON; regenerate it (see WORDING_FIXTURE)" % WORDING_FIXTURE)
	else:
		var differing: Array = []
		for sname in now:
			if not saved.has(sname) or str(saved[sname]) != str(now[sname]):
				differing.append(sname)
		for sname in saved:
			if not now.has(sname):
				differing.append(sname)
		if not differing.is_empty():
			_fail("status wording differs from %s for %d status(es), e.g. %s; regenerate with "
				% [WORDING_FIXTURE, differing.size(), differing.slice(0, 3)]
				+ "godot --headless --path . tools/verify_tooltips.tscn -- --write-wording")
	_done()


## The perk wording (TooltipText.perk_lines) of every perk whose data does
## something, kept for the Python side (perks.perk_parts) to be compared with;
## regenerated by -- --write-wording as the status wording is.
const PERK_WORDING_FIXTURE: String = "res://tools/fixtures/perk_wording.json"


## A perk using every part, so the two renderers are compared on all of them
## whatever the data holds; stored in the fixture with its lines.
const PROBE_PERK: Dictionary = {
	"effects": [{"op": "modify", "value": "attribute.finesse", "mode": "fortify", "amount": 2},
		{"op": "modify", "value": "stat.max_hp", "mode": "multiply", "amount": 1.1}],
	"while_active": [{"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 5,
		"if": ["wielding_sword"]}],
	"triggers": [{"on": "hit", "chance": 25, "limit": {"per": "combat", "count": 1},
		"effects": [{"op": "status", "action": "apply", "status": "Slowed", "duration": 2,
			"to": "source"}]},
		{"on": "kills", "effects": [{"op": "heal", "amount": 5}]}],
	"flags": ["see_through_smoke", "immune:Feared"], "aura": "immune_system",
	"technique": {"cost": {"stamina": 3}, "target": {"type": "single", "eligible": "enemy"},
		"effects": [{"op": "damage", "amount": 7, "type": "slashing"},
			{"op": "status", "action": "apply", "status": "Slowed", "duration": 2}],
		"uses": {"cooldown": 2}, "action": "free", "requires_weapon": true}}


func _perk_wording() -> Dictionary:
	var out: Dictionary = {"_probe": {"def": PROBE_PERK, "lines": Array(TooltipText.perk_lines(PROBE_PERK))}}
	for db in [PerkSystem._skill_perks, PerkSystem._cross_perks]:
		for id in db:
			var lines: PackedStringArray = TooltipText.perk_lines(db[id])
			if not lines.is_empty():
				out[str(id)] = Array(lines)
	return out


func _check_perk_wording_matches_fixture() -> void:
	# Through JSON, as the fixture went (its numbers come back as floats).
	var now: Dictionary = JSON.parse_string(JSON.stringify(_perk_wording()))
	if "--write-wording" in OS.get_cmdline_user_args():
		var file := FileAccess.open(PERK_WORDING_FIXTURE, FileAccess.WRITE)
		file.store_string(JSON.stringify(now, "\t", true) + "\n")
		file.close()
		print("  wrote %s (%d perks)" % [PERK_WORDING_FIXTURE, now.size()])
		_done()
		return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(PERK_WORDING_FIXTURE)) \
		if FileAccess.file_exists(PERK_WORDING_FIXTURE) else null
	if typeof(saved) != TYPE_DICTIONARY:
		_fail("%s is missing; regenerate with -- --write-wording" % PERK_WORDING_FIXTURE)
	elif str(saved) != str(now):
		var differing: Array = []
		for id in now:
			if not saved.has(id) or str(saved[id]) != str(now[id]):
				differing.append(id)
		for id in saved:
			if not now.has(id):
				differing.append(id)
		_fail("perk wording differs from %s for %s; regenerate with " % [PERK_WORDING_FIXTURE,
			differing.slice(0, 3)] + "godot --headless --path . tools/verify_tooltips.tscn -- --write-wording")
	_done()


## Stacking is the default (owner ruling 2026-11-27), so a tooltip must say
## how many stacks are on, and that its numbers are for one.
func _check_a_stacked_status_says_how_many() -> void:
	var text: String = TooltipText.status("Hasted", {"status": "Hasted", "duration": 2, "stacks": 3})
	if text.find("×3 stacks") == -1:
		_fail("a 3-stack Hasted tooltip does not say ×3 stacks:\n%s" % text)
	var one: String = TooltipText.status("Hasted", {"status": "Hasted", "duration": 2, "stacks": 1})
	if one.find("stacks") != -1:
		_fail("a single-stack tooltip talks about stacks:\n%s" % one)
	_done()


## The spells, by id, without the file's `_comment` keys.
func _all_spells() -> Dictionary:
	var out: Dictionary = {}
	var db: Dictionary = CharacterSystem.get_spell_database()
	for spell_id in db:
		if not str(spell_id).begins_with("_") and typeof(db[spell_id]) == TYPE_DICTIONARY:
			out[spell_id] = db[spell_id]
	return out


## Stage 3a Task 6: six spells, each with the phrase its effects must produce:
## a damage spell, a save with two branches, a summon, a zone, a heal and an
## area debuff.
func _check_spell_tooltip_from_effects() -> void:
	var spells: Dictionary = _all_spells()
	var cases: Array = [
		["fireball", ["45 fire damage (plus spellpower)", "Burning (the spell's duration)",
			"Area: Circle (radius 2)", "Target: enemies in the area", "Cost: 75 mana"]],
		["deathfog", ["Save (Constitution, medium): on a fail kills it outright (immune: boss); on a pass 25% of max HP as poison damage",
			"100 poison damage (plus spellpower)"]],
		["yaksha", ["Summons a Yaksha"]],
		["grave_soil", ["Lays a grave soil zone for the spell's duration"]],
		["herbal_remedy", ["Heals 15 HP (plus half of spellpower)", "Removes Bleeding, Poisoned"]],
		["rain_of_mud", ["Save (Finesse, medium): on a fail one of Blinded", "Area: Circle (radius 3)",
			"Lays a mud zone"]],
	]
	for case in cases:
		var spell_id: String = case[0]
		if not spells.has(spell_id):
			_fail("spell '%s' is missing" % spell_id)
			continue
		var text: String = TooltipText.spell(spells[spell_id])
		_sample("spell: " + spell_id, text)
		for want in case[1]:
			if text.find(want) == -1:
				_fail("the %s tooltip does not say '%s':\n%s" % [spell_id, want, text])
	_done()


## Since 3b every spell with a `save` rolls it (an effect answers with
## `on_save`), and its tooltip says so: "Save (Focus, medium): on a fail
## Berserk". A save nothing answers to is still not claimed: a made-up spell
## shows the renderer keeps that rule.
func _check_an_unrolled_save_is_not_claimed() -> void:
	var spells: Dictionary = _all_spells()
	for spell_id in spells:
		var sp: Dictionary = spells[spell_id]
		if not sp.has("save"):
			continue
		var answered: bool = false
		for e in sp.get("effects", []):
			answered = answered or (e is Dictionary and e.has("on_save"))
		if not answered:
			_fail("%s carries a save that no effect answers to" % spell_id)
	var berserk: String = TooltipText.spell(spells.get("berserk", {}))
	if berserk.find("Save (Focus, medium): on a fail Berserk") == -1:
		_fail("the berserk tooltip does not state its save:\n%s" % berserk)
	var unrolled := {"name": "Probe", "schools": ["Fire"], "level": 1, "cost": {"mana": 1},
		"target": {"type": "single", "eligible": "enemy"}, "save": {"stat": "focus"},
		"effects": [{"op": "status", "action": "apply", "status": "Berserk"}]}
	var text: String = TooltipText.spell(unrolled)
	if text.find("Save") != -1 or text.find("on a fail") != -1:
		_fail("a tooltip claims a save no effect answers to:\n%s" % text)
	_done()


## Every spell's tooltip says more than its name, cost and level: at least a
## target and one effect line.
func _check_every_spell_has_words() -> void:
	var spells: Dictionary = _all_spells()
	if spells.size() < 300:
		_fail("only %d spells loaded" % spells.size())
	for spell_id in spells:
		var body: PackedStringArray = TooltipText.spell_body(spells[spell_id])
		var effects: int = SpellInfo.effects_of(spells[spell_id]).size()
		if body.size() < 2 and effects > 0:
			_fail("spell '%s' says nothing but its target: %s" % [spell_id, body])
		for line in body:
			if line.find("?") != -1 or line.strip_edges() == "":
				_fail("spell '%s' has an unworded line '%s'" % [spell_id, line])
	_done()


const SPELL_WORDING_FIXTURE: String = "res://tools/fixtures/spell_wording.json"


## Every spell's body lines (abstract, first letter lower-cased: how the
## CONTENT.md context line writes them), by spell id.
func _spell_wording() -> Dictionary:
	var out: Dictionary = {}
	var spells: Dictionary = _all_spells()
	for spell_id in spells:
		var lines: Array = []
		for line in TooltipText.spell_body(spells[spell_id]):
			lines.append(TooltipText.lowercase_first(line))
		out[spell_id] = lines
	return out


## The committed fixture must equal what the game words today; the Python
## test (tools/test_content_sections_rules.py) compares the other side.
## Regenerate with --write-wording, as for the statuses.
func _check_spell_wording_matches_fixture() -> void:
	var now: Dictionary = _spell_wording()
	if "--write-wording" in OS.get_cmdline_user_args():
		var file := FileAccess.open(SPELL_WORDING_FIXTURE, FileAccess.WRITE)
		file.store_string(JSON.stringify(now, "\t", true) + "\n")
		file.close()
		print("  wrote %s (%d spells)" % [SPELL_WORDING_FIXTURE, now.size()])
		_done()
		return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(SPELL_WORDING_FIXTURE))
	if typeof(saved) != TYPE_DICTIONARY:
		_fail("%s is missing or not JSON; regenerate it (see SPELL_WORDING_FIXTURE)" % SPELL_WORDING_FIXTURE)
	else:
		var differing: Array = []
		for spell_id in now:
			if not saved.has(spell_id) or str(saved[spell_id]) != str(now[spell_id]):
				differing.append(spell_id)
		for spell_id in saved:
			if not now.has(spell_id):
				differing.append(spell_id)
		if not differing.is_empty():
			_fail("spell wording differs from %s for %d spell(s), e.g. %s; regenerate with "
				% [SPELL_WORDING_FIXTURE, differing.size(), differing.slice(0, 3)]
				+ "godot --headless --path . tools/verify_tooltips.tscn -- --write-wording")
	_done()


func _check_rules_text_tokens_show_their_words() -> void:
	var text := "It takes {5|periodic.effects.0.amount} fire damage and is {Burning|status:Burning} for the {spell duration|term:spell_duration}."
	var want := "It takes 5 fire damage and is Burning for the spell duration."
	var got := TooltipText.rules_text(text)
	if got != want:
		_fail("rules_text: %s" % got)
	if TooltipText.rules_text("no tokens {here}") != "no tokens {here}":
		_fail("rules_text changed a brace that is not a token")
	_done()

