extends Node
## Stage 5b's checks (docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md):
## effects off the battlefield. A character on the map is wrapped as a
## SheetUnit so EffectResolver runs the same ops on it; its statuses live in
## one `statuses` list that crosses into a fight and back.
##
##   godot --headless --path . tools/verify_world.tscn

const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")

const EXPECTED_CHECKS: int = 14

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
	_check_old_save_flavor_text_migrates()
	_check_map_buff_is_a_status()
	_check_shrine_effects()
	_check_world_values()
	_check_outcome_effects()
	_check_quest_and_shrine_effects()
	_check_constitution_boon_crosses_cleanly()
	_check_carry_keeps_the_entry()
	_check_xp_boon_pays()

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


## An old save's companion kept its flavour as `flavor_text`; it loads as
## `flavor` (content editor phase 1).
func _check_old_save_flavor_text_migrates() -> void:
	var c: Dictionary = _sheet()
	c["flavor_text"] = "A red devil cast out of the Infernal Guard."
	SaveManager.migrate_character_fields(c)
	if c.has("flavor_text") or str(c.get("flavor", "")) != "A red devil cast out of the Infernal Guard.":
		_fail("flavor_text migrated as flavor=%s, flavor_text kept: %s"
			% [c.get("flavor", "<none>"), c.has("flavor_text")])
	_done()


## A party of `n` fresh sheets, in CharacterSystem.party (the caller's party
## is put back by _restore_party).
var _saved_party: Array = []


func _party(n: int) -> Array:
	if _saved_party.is_empty():
		_saved_party = CharacterSystem.party.duplicate()
	CharacterSystem.party.clear()
	for i in n:
		CharacterSystem.party.append(_sheet("Member%d" % i))
	return CharacterSystem.party


func _restore_party() -> void:
	CharacterSystem.party.assign(_saved_party)
	_saved_party = []


func _boon_value(c: Dictionary, status: String) -> int:
	for e in c.get("statuses", []):
		if str(e.get("status", "")) == status:
			return int(e.get("value", 0))
	return -1


## Task 5: a camp's weapon work is a 1-fight +4 accuracy boon on every member,
## on the unit in the fight and gone after it.
func _check_map_buff_is_a_status() -> void:
	var party: Array = _party(2)
	GameState.add_supply("scrap", 4)
	CampSystem.execute_activity("weapon_work", party[0], party)
	for c in party:
		if _boon_value(c, "Map_Boon_Accuracy") != 4:
			_fail("%s has no +4 Map_Boon_Accuracy after weapon work (%s)" % [c["name"], c.get("statuses", [])])
	var c0: Dictionary = party[0]
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_from_character(c0, CombatManager.Team.PLAYER)
	StatusMeasure._place(unit, grid, Vector2i(5, 5))
	var acc_before: int = unit.get_accuracy()
	CombatManager.prepare_unit_for_combat(unit)
	if unit.get_accuracy() != acc_before + 4:
		_fail("the boon gave %+d accuracy in the fight, wanted +4" % (unit.get_accuracy() - acc_before))
	CombatManager.carry_statuses_out(unit)
	SpellMeasure._clear_field(grid)
	if _boon_value(c0, "Map_Boon_Accuracy") != -1:
		_fail("a 1-fight boon outlived its fight")
	_restore_party()
	_done()


## Task 5: a heal shrine heals 25% of max HP; a buff shrine is a boon.
func _check_shrine_effects() -> void:
	var party: Array = _party(2)
	for c in party:
		c["derived"]["current_hp"] = 10
	MapManager._apply_reward({"type": "heal", "value": 25})
	for c in party:
		var want: int = mini(int(c["derived"]["max_hp"]), 10 + int(c["derived"]["max_hp"] * 25 / 100.0))
		if int(c["derived"]["current_hp"]) != want:
			_fail("a heal shrine left %s at %d HP, wanted %d" % [c["name"], c["derived"]["current_hp"], want])
	var aw: int = CharacterSystem.get_effective_attribute(party[1], "awareness")
	MapManager._apply_reward({"type": "buff", "value": {"stat": "awareness", "amount": 2, "combats_remaining": 1}})
	if _boon_value(party[1], "Map_Boon_Awareness") != 2 \
			or CharacterSystem.get_effective_attribute(party[1], "awareness") != aw + 2:
		_fail("a buff shrine did not give +2 Awareness as a boon")
	_restore_party()
	_done()


## Task 5: the traits' world numbers and a status's travel speed are `world.`
## values; the party travels at its best member's speed.
func _check_world_values() -> void:
	var party: Array = _party(2)
	TraitSystem.add_trait(party[0], "insatiable")
	if not is_equal_approx(CharacterSystem.world_value(party[0], "food_use", 1.0), 1.5) \
			or not is_equal_approx(CharacterSystem.world_value(party[0], "rest_recovery", 1.0), 0.5):
		_fail("an insatiable member eats x%.2f and rests x%.2f, wanted x1.5 and x0.5" % [
			CharacterSystem.world_value(party[0], "food_use", 1.0),
			CharacterSystem.world_value(party[0], "rest_recovery", 1.0)])
	if not is_equal_approx(CharacterSystem.world_value(party[1], "food_use", 1.0), 1.0):
		_fail("a member without the trait eats x%.2f" % CharacterSystem.world_value(party[1], "food_use", 1.0))
	for c in party:
		CombatManager._apply_status_effect(SheetUnit.of(c), "Following_Wind", 5, 0, null)
	MapManager.refresh_movement_abilities(party, CombatManager.get_all_status_definitions())
	if not is_equal_approx(MapManager.travel_speed_bonus_pct, 40.0):
		_fail("two members under Following Wind travel +%.0f%%, wanted +40%%" % MapManager.travel_speed_bonus_pct)
	CombatManager._apply_status_effect(SheetUnit.of(party[1]), "Rahulas_Cloak", 5, 0, null)
	MapManager.refresh_movement_abilities(party, CombatManager.get_all_status_definitions())
	if not MapManager.party_concealed:
		_fail("Rahula's Cloak on one member did not conceal the party")
	_restore_party()
	_done()


## The outcome of choice `ci` of event `eid`, as loaded.
func _outcome(eid: String, ci: int) -> Dictionary:
	var ev: Dictionary = EventManager.event_database.get(eid, {})
	return (ev.get("choices", [])[ci] as Dictionary).get("outcome", {}).duplicate(true) \
		if ev.get("choices", []).size() > ci else {}


## Task 6: three real events, migrated, do what their old `rewards` did:
## XP and a trait (naga_palace), XP, 60 gold and a flag (the warden's
## strongroom), "moderate" gold (100), an item and a light hp_loss (10% of
## one member's max HP, never below 1) in the sunken ship; karma too.
func _check_outcome_effects() -> void:
	var party: Array = _party(2)
	for eid in ["naga_palace", "hell_warden_strongroom", "animal_ocean_sunken_ship"]:
		var ci: int = 3 if eid == "animal_ocean_sunken_ship" else 1
		var o: Dictionary = _outcome(eid, ci)
		if o.has("rewards") or o.has("karma") or o.has("cost") or not o.has("effects"):
			_fail("%s choice %d is not an effects outcome: %s" % [eid, ci, o.keys()])
	var xp0: int = int(party[0].get("xp", 0))
	EventManager.apply_outcome(_outcome("naga_palace", 1))
	if not "beauty_struck" in party[0].get("traits", []):
		_fail("naga_palace did not give the leader beauty_struck")
	if int(party[0].get("xp", 0)) <= xp0:
		_fail("naga_palace gave no XP")
	var gold0: int = GameState.gold
	GameState.flags.erase("cold_warden_seal_found")
	EventManager.apply_outcome(_outcome("hell_warden_strongroom", 1))
	if GameState.gold - gold0 != 60:
		_fail("the strongroom paid %d gold, wanted 60" % (GameState.gold - gold0))
	if GameState.flags.get("cold_warden_seal_found", false) != true:
		_fail("the strongroom did not set cold_warden_seal_found")
	gold0 = GameState.gold
	var hp: Array = [int(party[0]["derived"]["current_hp"]), int(party[1]["derived"]["current_hp"])]
	var inv0: int = ItemSystem.inventory.size() if "inventory" in ItemSystem else 0
	EventManager.apply_outcome(_outcome("animal_ocean_sunken_ship", 3))
	if GameState.gold - gold0 != 100:
		_fail("the sunken ship paid %d gold, wanted 100 (moderate)" % (GameState.gold - gold0))
	var lost: int = (hp[0] - int(party[0]["derived"]["current_hp"])) + (hp[1] - int(party[1]["derived"]["current_hp"]))
	var tenth: int = maxi(1, int(party[0]["derived"]["max_hp"] * 0.10))
	if lost != tenth:
		_fail("the sunken ship's light hp_loss took %d in all, wanted %d from one member" % [lost, tenth])
	if "inventory" in ItemSystem and ItemSystem.inventory.size() <= inv0:
		_fail("the sunken ship gave no item")
	# The result panel words what happened from the same effects.
	var lines: PackedStringArray = TooltipText.describe_effects(_outcome("hell_warden_strongroom", 1).get("effects", []))
	if not "60 gold" in " ".join(lines):
		_fail("the strongroom's result lines do not say 60 gold: %s" % [lines])
	_restore_party()
	_done()


## Task 6: a quest's reward and a shrine's are effects too.
func _check_quest_and_shrine_effects() -> void:
	var party: Array = _party(1)
	var quest: Dictionary = {}
	for q in GameState._quest_pool.values():
		if str(q.get("id", "")) == "ember_debt":
			quest = q
	if quest.is_empty() or quest.has("reward") or not quest.has("effects"):
		_fail("quest ember_debt is not an effects quest: %s" % [quest.keys()])
	var gold0: int = GameState.gold
	EffectResolver.resolve_world(quest.get("effects", []), party[0], {"id": "quest:ember_debt"})
	if GameState.gold - gold0 != 80:
		_fail("ember_debt paid %d gold, wanted 80" % (GameState.gold - gold0))
	party[0]["derived"]["current_hp"] = 10
	MapManager._apply_reward({"effects": [{"op": "modify", "value": "resource.hp", "mode": "restore",
		"amount": {"pct_of": "target.max_hp", "value": 25}, "to": "party"}]})
	var want: int = mini(int(party[0]["derived"]["max_hp"]), 10 + int(party[0]["derived"]["max_hp"] * 0.25))
	if int(party[0]["derived"]["current_hp"]) != want:
		_fail("an effects shrine healed to %d, wanted %d" % [party[0]["derived"]["current_hp"], want])
	_restore_party()
	_done()


func _fight_unit(c: Dictionary, at: Vector2i = Vector2i(5, 5)) -> CombatUnit:
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_from_character(c, CombatManager.Team.PLAYER)
	StatusMeasure._place(unit, grid, at)
	CombatManager.prepare_unit_for_combat(unit)
	return unit


## Final review: a Constitution boon on the sheet changes max HP once, and
## crossing into a fight and back neither loses HP nor counts it twice.
func _check_constitution_boon_crosses_cleanly() -> void:
	var party: Array = _party(1)
	var c: Dictionary = party[0]
	var h: int = int(c["derived"]["max_hp"])
	c["derived"]["current_hp"] = h
	CharacterSystem.give_party_boon("constitution", 2, 1)
	var boosted: int = int(c["derived"]["max_hp"])
	if boosted - h != 20:
		_fail("+2 Constitution raised max HP by %d on the sheet, wanted 20" % (boosted - h))
	var unit: CombatUnit = _fight_unit(c)
	if unit.max_hp != boosted or unit.current_hp != h:
		_fail("in the fight max HP is %d (wanted %d) and HP %d (wanted %d)" % [unit.max_hp, boosted, unit.current_hp, h])
	ValuePaths.release_all_combat(unit)
	CombatManager.carry_statuses_out(unit)
	SpellMeasure._clear_field(grid)
	CharacterSystem.update_derived_stats(c)
	if int(c["derived"]["max_hp"]) != h:
		_fail("after the boon's fight max HP is %d, wanted %d" % [c["derived"]["max_hp"], h])
	# A two-fight boon, the member hurt but above the unboosted maximum: no
	# HP is lost crossing in or out (the release clamps, the hold comes back).
	c["derived"]["current_hp"] = h
	CharacterSystem.give_party_boon("constitution", 2, 2)
	c["derived"]["current_hp"] = h + 15
	var u2: CombatUnit = _fight_unit(c)
	if u2.current_hp != h + 15:
		_fail("crossing in with a 2-fight boon left HP %d, wanted %d" % [u2.current_hp, h + 15])
	CombatManager._stash_pools(u2)
	ValuePaths.release_all_combat(u2)
	CombatManager._sync_combat_state_to_characters()
	SpellMeasure._clear_field(grid)
	if int(c["derived"]["current_hp"]) != h + 15 or int(c["derived"]["max_hp"]) != h + 20:
		_fail("after the first of two fights HP is %d/%d, wanted %d/%d" % [
			c["derived"]["current_hp"], c["derived"]["max_hp"], h + 15, h + 20])
	_restore_party()
	_done()


## Final review: a carried status MOVES as it is: not rolled against
## resistance again, its value, turns and stacks kept, a freed source dropped.
func _check_carry_keeps_the_entry() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)   # measure mode: any chance lands
	CombatManager.register_anonymous_status("item:test_ward", {"polarity": "positive",
		"categories": ["blessing"], "scope": "world", "duration": {"kind": "permanent"},
		"while_active": [{"op": "modify", "value": "resist.debuffs", "mode": "fortify", "amount": 100}]})
	var party: Array = _party(1)
	var c: Dictionary = party[0]
	var gone := Node.new()
	CombatManager._apply_status_effect(SheetUnit.of(c), "Poisoned", 4, 6, null)
	for e in c["statuses"]:
		if str(e.get("status", "")) == "Poisoned":
			e["turns_active"] = 3
			e["source"] = gone
	gone.free()
	CombatManager._apply_status_effect(SheetUnit.of(c), "item:test_ward", 999, 0, null)
	# The ward goes first on the way in: under the old rule it shrugged the poison off.
	c["statuses"].push_front(c["statuses"].pop_back())
	var unit: CombatUnit = _fight_unit(c)
	var poison: Dictionary = {}
	for e in unit.status_effects:
		if str(e.get("status", "")) == "Poisoned":
			poison = e
	if poison.is_empty():
		_fail("a carried Poisoned did not reach the fight (resisted again, or lost to a freed source)")
	elif int(poison.get("value", 0)) != 6 or int(poison.get("turns_active", 0)) != 3 \
			or int(poison.get("duration", 0)) != 4:
		_fail("the carried Poisoned changed: %s" % [poison])
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_restore_party()
	_done()


## Final review: a one-fight XP boon pays out on that fight's XP, though the
## boon is spent when the fight ends, before the rewards are given.
func _check_xp_boon_pays() -> void:
	var party: Array = _party(1)
	var c: Dictionary = party[0]
	CharacterSystem.give_party_boon("xp_gain_pct", 20, 1)
	var unit: CombatUnit = _fight_unit(c)
	var boosts: Array = CombatManager.fight_xp_boosts()
	ValuePaths.release_all_combat(unit)
	CombatManager.carry_statuses_out(unit)
	SpellMeasure._clear_field(grid)
	var xp0: int = int(c.get("xp", 0))
	CompanionSystem.apply_party_xp(100, boosts)
	var plain: int = maxi(1, int(100.0 * (1.0 + float(c.get("derived", {}).get("xp_gain_pct", 0.0)) / 100.0
		+ (PartyBonuses.best("party_xp_gain_pct") / 100.0 if PartyBonuses else 0.0))))
	if int(c.get("xp", 0)) - xp0 <= plain:
		_fail("a +20%% XP boon paid %d XP of 100, no more than without it (%d)" % [int(c.get("xp", 0)) - xp0, plain])
	_restore_party()
	_done()
