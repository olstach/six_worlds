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
##   (-- --add-missing measures only items not yet in it)
##       measure everything now and write the baseline (once, before stage 4)
##   godot --headless --path . tools/verify_items.tscn -- --all-diffs
##       compare, and print every difference rather than the first 25

const ItemMeasure = preload("res://tools/item_measure.gd")
const SpellMeasure = preload("res://tools/spell_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/item_baseline.json"
const CHANGES_PATH: String = "res://tools/fixtures/item_changes_4.json"

const EXPECTED_CHECKS: int = 14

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
	if "--add-missing" in OS.get_cmdline_user_args():
		_write_baseline(true)
		get_tree().quit(0)
		return

	_check_an_anonymous_status_counts_attacks()
	_check_consumables_are_effects()
	_check_oils_are_statuses()
	_check_charms_are_statuses()
	_check_worn_equipment_is_a_container()
	_check_ammo_carries_triggers()
	_check_upgrades_are_effects()
	_check_traits_are_effects()
	_check_mantras_are_statuses()
	_check_every_mantra_is_a_status()
	_check_leftover_vocabulary()
	_check_leftover_mantras()
	_check_review_fixes()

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


## Task 4: an oil is a status counted in landed blows: Flame Oil adds 5 fire
## to each of three blows and is gone; a second oil replaces the first;
## Poisoner doubles the count; Warding and Sovereign oils pierce resistance.
func _check_oils_are_statuses() -> void:
	var saved: Dictionary = SpellMeasure._hold_still(0)   # every blow lands
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	var foe: CombatUnit = roles["enemy"]
	var use := func(id: String) -> void:
		u.actions_remaining = 2
		CombatManager.turn_order = [u]
		CombatManager.current_unit_index = 0
		ItemSystem.add_to_inventory(id, 1, true)
		CombatManager.use_combat_item(u, id, u.grid_position)
	use.call("flame_oil")
	if not u.has_status("item:flame_oil"):
		_fail("Flame Oil left no item:flame_oil status")
	for i in 2:
		ItemMeasure._strike(u, foe)
	if not u.has_status("item:flame_oil"):
		_fail("Flame Oil ended before its third landed blow")
	ItemMeasure._strike(u, foe)
	if u.has_status("item:flame_oil"):
		_fail("Flame Oil outlived its three landed blows")
	use.call("flame_oil")
	use.call("frost_oil")
	if u.has_status("item:flame_oil") or not u.has_status("item:frost_oil"):
		_fail("a second oil did not replace the first")
	CombatManager._remove_status_by_name(u, "item:frost_oil")
	u.character_data["perks"] = ["poisoner"]
	# A perk's fight side is its perk:<id> status, put on at a fight's start.
	CombatManager.prepare_unit_for_combat(u)
	use.call("flame_oil")
	var left: int = 0
	for e in u.status_effects:
		if str(e.get("status", "")) == "item:flame_oil":
			left = int(e.get("duration", 0))
	if left != 6:
		_fail("Poisoner gave Flame Oil %d blows, wanted 6" % left)
	u.character_data["perks"] = []
	CombatManager._remove_status_by_name(u, "item:flame_oil")
	# Sovereign Oil: its wielder's damage ignores resistance.
	foe.resistances["fire"] = 100
	use.call("sovereign_oil")
	var hp: int = foe.current_hp
	CombatManager.apply_damage(foe, 10, "fire", u)
	if foe.current_hp >= hp:
		_fail("Sovereign Oil did not let fire through 100% fire resistance")
	foe.resistances.erase("fire")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(saved)
	_done()


## Task 5: a charm is a status: a White charm makes a White spell cheaper and
## leaves a Fire spell's cost alone; the White cast spends it, the Fire one
## does not.
func _check_charms_are_statuses() -> void:
	var saved: Dictionary = SpellMeasure._hold_still(0)
	# The 60% charm: a 15% one rounds away on a strong caster's 2-mana spell.
	var charm: Dictionary = ItemSystem.get_item("white_charm_unique")
	var white: String = ItemMeasure._charm_spell(charm)
	var fire: String = ItemMeasure._charm_spell(ItemSystem.get_item("fire_charm_common"))
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "strong", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	var foe: CombatUnit = roles["enemy"]
	var turn := func() -> void:
		u.actions_remaining = 2
		CombatManager.turn_order = [u]
		CombatManager.current_unit_index = 0
	var cost := func(spell_id: String) -> int:
		turn.call()
		var before: int = u.current_mana
		CombatManager.cast_spell(u, spell_id, foe.grid_position)
		return before - u.current_mana
	var plain_white: int = cost.call(white)
	var plain_fire: int = cost.call(fire)
	turn.call()
	ItemSystem.add_to_inventory("white_charm_unique", 1, true)
	CombatManager.use_combat_item(u, "white_charm_unique", u.grid_position)
	var charmed_fire: int = cost.call(fire)
	if charmed_fire != plain_fire:
		_fail("a White charm changed a Fire spell's cost (%d, was %d)" % [charmed_fire, plain_fire])
	if not u.has_status("item:white_charm_unique"):
		_fail("a Fire cast spent the White charm (or the charm left no status)")
	# The discount itself: a strong caster's skill discount floors both casts
	# at the same mana, so the cost percentage is read directly.
	var white_pct: int = CombatManager.mana_cost_pct_of(u, CombatManager.get_spell(white))
	var fire_pct: int = CombatManager.mana_cost_pct_of(u, CombatManager.get_spell(fire))
	if white_pct != -60 or fire_pct != 0:
		_fail("a 60%% White charm gave White %d%% and Fire %d%%, wanted -60 and 0" % [white_pct, fire_pct])
	cost.call(white)
	if u.has_status("item:white_charm_unique"):
		_fail("the White cast did not spend the White charm")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(saved)
	_done()


## Task 6: worn equipment is a container. An old-shape generated item (a
## save's) is migrated on registration; a Magic-Mirror talisman grants Magic
## Mirror to party members and enemies alike; two of the same ring both
## count; gear changed between fights leaves nothing stale; a bleed-immune
## talisman refuses Bleeding; a venomous blade poisons.
func _check_worn_equipment_is_a_container() -> void:
	var saved: Dictionary = SpellMeasure._hold_still(0)
	# Review Focus 1: an old save's generated weapon, in the old shape.
	var old_blade: String = ItemSystem.register_runtime_item({"name": "Old blade", "type": "sword",
		"slot": "weapon_main", "stats": {"damage": 10}, "passive": {"poison_chance": 100}})
	var migrated: Dictionary = ItemSystem.get_item(old_blade)
	if migrated.has("passive") or migrated.get("triggers", []).is_empty():
		_fail("an old-shape generated weapon was not migrated (%s)" % [migrated.keys()])
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	var foe: CombatUnit = roles["enemy"]
	ItemMeasure._wear(u, old_blade, migrated)
	CombatManager._remove_status_by_name(foe, "Poisoned")
	ItemMeasure._strike(u, foe)
	if not foe.has_status("Poisoned"):
		_fail("a venomous blade did not poison")
	# Review Focus 4: an enemy wearing a Magic-Mirror talisman.
	var mirror_id: String = ""
	for id in ItemSystem.get_all_item_ids():
		if "Magic_Mirror" in ItemSystem.get_item(id).get("grants_statuses", []):
			mirror_id = id
			break
	if mirror_id == "":
		_fail("no item grants Magic_Mirror through grants_statuses")
	else:
		ItemMeasure._wear(foe, mirror_id, ItemSystem.get_item(mirror_id))
		if not foe.has_status("Magic_Mirror"):
			_fail("an enemy wearing %s did not get Magic_Mirror" % mirror_id)
	# Review Focus 3: the same ring in both ring slots counts twice.
	var ring: String = ItemSystem.register_runtime_item({"name": "Ember ring", "type": "ring",
		"slot": "ring1", "stats": {}, "while_equipped": [
			{"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 7}]})
	var dodge_before: int = u.get_dodge()
	ItemSystem._set_equipped_item(u.character_data, "ring1", ring)
	ItemSystem._set_equipped_item(u.character_data, "ring2", ring)
	CombatManager.prepare_unit_for_combat(u)
	if u.get_dodge() - dodge_before != 14:
		_fail("two of the same ring gave %d dodge, wanted 14" % (u.get_dodge() - dodge_before))
	# Review Focus 2: take a ring off between fights; its hold goes.
	ItemSystem._set_equipped_item(u.character_data, "ring2", "")
	CombatManager.prepare_unit_for_combat(u)
	if u.get_dodge() - dodge_before != 7:
		_fail("a ring taken off still counted (dodge +%d, wanted 7)" % (u.get_dodge() - dodge_before))
	# A bleed-immune talisman.
	var amulet: String = ItemSystem.register_runtime_item({"name": "Old talisman", "type": "talisman",
		"slot": "trinket2", "stats": {}, "passive": {"perk": "bleed_immune"}})
	ItemMeasure._wear(u, amulet, ItemSystem.get_item(amulet))
	CombatManager._apply_status_effect(u, "Bleeding", 3, 0, foe)
	if u.has_status("Bleeding"):
		_fail("a bleed-immune talisman did not refuse Bleeding")
	# A regeneration talisman's perk is its worn status's `periodic`: 7% of
	# max HP, rounded up, at the start of the wearer's turn.
	var regen: String = ItemSystem.register_runtime_item({"name": "Old regen talisman",
		"type": "talisman", "slot": "trinket1", "stats": {}, "passive": {"perk": "regen_greater"}})
	ItemMeasure._wear(u, regen, ItemSystem.get_item(regen))
	CombatManager._remove_status_by_name(u, "Poisoned")   # the field's preload ticks too
	u.current_hp = u.max_hp - 100000
	var hp: int = u.current_hp
	CombatManager._tick_status_effects_at(u, "turn_start")
	if u.current_hp - hp != ceili(u.max_hp * 0.07):
		_fail("a Greater Regeneration talisman healed %d at turn start, wanted %d"
			% [u.current_hp - hp, ceili(u.max_hp * 0.07)])
	for id in [old_blade, ring, amulet, regen]:
		ItemSystem.remove_runtime_item(id)
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(saved)
	_done()


## Task 7: ammo is `triggers`: a Silencing Arrow's hit silences (held dice:
## its 80% lands), a Fire Arrow's bursts on whoever stands next to the target.
func _check_ammo_carries_triggers() -> void:
	var saved: Dictionary = SpellMeasure._hold_still(0)
	if ItemSystem.get_ammo("silencing_arrow").has("special_effect"):
		_fail("silencing_arrow still carries special_effect")
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	var foe: CombatUnit = roles["enemy"]
	CombatManager._fire_ammo_triggers(u, foe, ItemSystem.get_ammo("silencing_arrow"),
		{"hit": true, "damage": 5})
	if not foe.has_status("Silenced"):
		_fail("a Silencing Arrow's hit did not silence")
	var neighbour: CombatUnit = null
	for other in CombatManager.all_units:
		if other != foe and other != u and other.is_alive() \
				and absi(other.grid_position.x - foe.grid_position.x) + absi(other.grid_position.y - foe.grid_position.y) == 1:
			neighbour = other
	if neighbour == null:
		_fail("no unit stands next to the first enemy, so the Fire Arrow check proves nothing")
	else:
		var hp: int = neighbour.current_hp
		CombatManager._fire_ammo_triggers(u, foe, ItemSystem.get_ammo("fire_arrow"),
			{"hit": true, "damage": 5})
		if neighbour.current_hp >= hp:
			_fail("a Fire Arrow's burst missed the unit next to its target")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(saved)
	_done()


## Task 8: upgrades are effects (the sheet's), triggers and while_active (the
## fight's, an upgrade:<id> status) and unlocks. Battle Hardened gives 10% more
## max HP; Second Wind heals once, below 25% HP; Tactician still unlocks
## deployment. (Nine of the ten upgrades did nothing before: nothing read them.)
func _check_upgrades_are_effects() -> void:
	var c: Dictionary = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(c)
	var plain_hp: int = int(c["derived"]["max_hp"])
	c["upgrades"] = ["battle_hardened", "second_wind", "tactician"]
	CharacterSystem.update_derived_stats(c)
	if int(c["derived"]["max_hp"]) != int(plain_hp * 1.1):
		_fail("Battle Hardened gave %d max HP, wanted %d" % [int(c["derived"]["max_hp"]), int(plain_hp * 1.1)])
	if not CharacterSystem.has_unlock(c, "manual_deployment"):
		_fail("Tactician no longer unlocks manual deployment")
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	u.character_data["upgrades"] = ["second_wind"]
	CombatManager.prepare_unit_for_combat(u)
	CombatManager._remove_status_by_name(u, "Poisoned")
	u.current_hp = int(u.max_hp * 0.30)
	var heals: int = 0
	for i in 3:
		var before: int = u.current_hp
		CombatManager.apply_damage(u, int(u.max_hp * 0.1), "true")
		if u.current_hp > before - int(u.max_hp * 0.1):
			heals += 1
	if heals != 1:
		_fail("Second Wind healed %d times in three blows below 25%%, wanted once" % heals)
	SpellMeasure._clear_field(grid)
	_done()


## Task 9: a trait is `effects` the sheet sums: Strong +1 Strength, Venom Ward
## 50 poison resistance; a pressure modify moves the emotional baseline when
## the trait is gained and back when it is lost.
func _check_traits_are_effects() -> void:
	for id in ["strong", "venom_ward", "sharp_eyed"]:
		var t: Dictionary = TraitSystem.get_trait(id)
		if t.has("stat_modifiers") or t.has("resistances") or t.has("pressure_modifiers") \
				or not t.has("effects"):
			_fail("trait %s is not in the effects shape" % id)
	var c: Dictionary = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(c)
	var str0: int = CharacterSystem.get_effective_attribute(c, "strength")
	c["traits"] = ["strong", "venom_ward"]
	CharacterSystem.update_derived_stats(c)
	if CharacterSystem.get_effective_attribute(c, "strength") != str0 + 1:
		_fail("Strong did not give +1 Strength")
	if int(c["derived"]["resistances"].get("poison", 0)) != 50:
		_fail("Venom Ward gave %d poison resistance, wanted 50" % int(c["derived"]["resistances"].get("poison", 0)))
	var base_before: Dictionary = c.get("emotional_baseline", {}).duplicate()
	TraitSystem.add_trait(c, "sharp_eyed")
	if is_equal_approx(float(c["emotional_baseline"].get("air", 0)), float(base_before.get("air", 0))):
		_fail("gaining Sharp-Eyed did not move the air baseline")
	TraitSystem.remove_trait(c, "sharp_eyed")
	if c["emotional_baseline"] != base_before:
		_fail("gaining and losing Sharp-Eyed left the baseline at %s, was %s"
			% [c["emotional_baseline"], base_before])
	_done()


## Task 10: a mantra is a stacking status (one stack when the chant begins,
## one more at each of the chanter's turn starts, up to 5) with its field as an
## aura that grows with those stacks; at 5 stacks its Deity Yoga form, a second
## status, comes on. Interrupting the chant ends both.
func _check_mantras_are_statuses() -> void:
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	var ally: CombatUnit = roles["ally"]
	CombatManager._remove_status_by_name(u, "Poisoned")
	var dodge0: int = u.get_dodge()
	CombatManager.start_chant(u, "lady_of_the_turquoise_mirror_mantra")
	for i in 2:
		CombatManager._tick_status_effects_at(u, "turn_start")
	if u.get_dodge() != dodge0 + 15:
		_fail("three stacks of the Turquoise Mirror gave %+d dodge, wanted +15" % (u.get_dodge() - dodge0))
	for i in 3:
		CombatManager._tick_status_effects_at(u, "turn_start")
	if not u.has_status("Mantra_Turquoise_Mirror_Deity"):
		_fail("five stacks of the Turquoise Mirror did not bring on its Deity Yoga")
	CombatManager._interrupt_mantras(u, "test")
	for entry in u.status_effects:
		if str(entry.get("status", "")).begins_with("Mantra_"):
			_fail("interrupting left %s on the chanter" % entry["status"])
	if u.get_dodge() != dodge0:
		_fail("the Turquoise Mirror's dodge outlived the interrupted chant")

	# Lotus Refuge: allies within 3 heal 3% of their max HP per stack.
	CombatManager.start_chant(u, "lotus_refuge_mantra")
	CombatManager._tick_status_effects_at(u, "turn_start")   # 2 stacks
	if CombatManager._grid_distance(u.grid_position, ally.grid_position) > 3:
		_fail("the ally stands beyond 3 tiles, so the Lotus Refuge check proves nothing")
	ally.current_hp = int(ally.max_hp / 2)
	var hp: int = ally.current_hp
	CombatManager._process_auras(u)
	var want: int = ceili(ally.max_hp * 0.03) * 2
	if ally.current_hp - hp != want:
		_fail("Lotus Refuge at 2 stacks healed an ally %d, wanted %d" % [ally.current_hp - hp, want])
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)
	_done()


## Task 11: every mantra perk names its status, and chanting each to five
## stacks brings on its Deity Yoga without an error. Then the pieces built for
## them: a burst is not multiplied by the stacks (Diamond Nail: 50% of the
## spellpower, once), a resource drain (the Great Black One), the weakest-ally
## heal (Medicine Buddha), max_owned (no more than 4 spirit guardians) and the
## two Deity flags.
func _check_every_mantra_is_a_status() -> void:
	var mantras: Array[String] = []
	for perk_id in PerkSystem.get_all_perk_ids():
		if PerkSystem.get_perk_data(perk_id).get("is_mantra", false):
			mantras.append(perk_id)
	if mantras.size() != 26:
		_fail("found %d mantra perks, wanted 26" % mantras.size())
	for perk_id in mantras:
		var status: String = CombatManager.mantra_status_of(perk_id)
		if status == "" or CombatManager.get_status_definition(status).is_empty() \
				or CombatManager.get_status_definition(status + "_Deity").is_empty():
			_fail("mantra %s has no status and Deity form" % perk_id)
			continue
		var roles: Dictionary = _mantra_field()
		var u: CombatUnit = roles["caster"]
		CombatManager.start_chant(u, perk_id)
		for i in 5:
			CombatManager._tick_status_effects_at(u, "turn_start")
			CombatManager._process_auras(u)
		if u.is_alive() and not u.has_status(status + "_Deity"):
			_fail("five turns of %s did not bring on its Deity Yoga" % perk_id)
		CombatManager._interrupt_mantras(u, "test")
		SpellMeasure._clear_field(grid)

	# The Diamond Nail's burst: 50% of the spellpower, rounded up, once.
	var roles: Dictionary = _mantra_field()
	var u: CombatUnit = roles["caster"]
	var foe: CombatUnit = roles["enemy"]
	CombatManager.start_chant(u, "diamond_nail_mantra")
	for i in 3:
		CombatManager._tick_status_effects_at(u, "turn_start")
	var hp: int = foe.current_hp
	CombatManager._tick_status_effects_at(u, "turn_start")   # the 5th stack: Deity Yoga
	var lost: int = hp - foe.current_hp
	var once: int = ceili(u.get_spellpower() * 0.5)
	if CombatManager._grid_distance(u.grid_position, foe.grid_position) > 4:
		_fail("the enemy stands beyond 4 tiles, so the Diamond Nail check proves nothing")
	elif lost < once or lost >= once * 2:
		_fail("the Diamond Nail's Deity Yoga took %d, wanted about %d (not multiplied by stacks)" % [lost, once])
	# ... and strikes again at each turn of the Deity form (leftovers).
	hp = foe.current_hp
	CombatManager._tick_status_effects_at(u, "turn_start")
	if foe.is_alive() and hp - foe.current_hp < once:
		_fail("the Diamond Nail's Deity form took %d at its next turn, wanted about %d" % [hp - foe.current_hp, once])
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# The Great Black One drains 3% of an enemy's mana per stack.
	roles = _mantra_field()
	u = roles["caster"]
	foe = roles["enemy"]
	foe.max_mana = 200
	foe.current_mana = 200
	CombatManager.start_chant(u, "mantra_of_the_great_black_one")
	CombatManager._tick_status_effects_at(u, "turn_start")   # 2 stacks
	if CombatManager._grid_distance(u.grid_position, foe.grid_position) > 3:
		_fail("the enemy stands beyond 3 tiles, so the Great Black One check proves nothing")
	elif foe.current_mana != 200 - 12:
		_fail("the Great Black One at 2 stacks left %d mana of 200, wanted %d" % [foe.current_mana, 200 - 12])
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# Medicine Buddha heals the weakest ally in reach, not the chanter.
	roles = _mantra_field()
	u = roles["caster"]
	var ally: CombatUnit = roles["ally"]
	ally.current_hp = int(ally.max_hp / 4)
	u.current_hp = u.max_hp - 1
	var ally_hp: int = ally.current_hp
	CombatManager.start_chant(u, "mantra_of_the_medicine_buddha")
	CombatManager._tick_status_effects_at(u, "turn_start")
	if ally.current_hp <= ally_hp:
		_fail("Medicine Buddha did not heal the weakest ally")
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# The Four Guardian Kings keep at most 4 spirit guardians.
	roles = _mantra_field()
	u = roles["caster"]
	CombatManager.start_chant(u, "mantra_of_the_four_guardian_kings")
	for i in 3:
		CombatManager._tick_status_effects_at(u, "turn_start")
	var guardians: int = CombatManager._get_owned_summons(u).filter(
		func(s): return str(s.get_meta("summon_template", "")) == "spirit_guardian").size()
	if guardians != 3:
		_fail("three turns of the Four Guardian Kings called %d spirit guardians, wanted 3" % guardians)
	for i in 3:
		CombatManager._tick_status_effects_at(u, "turn_start")
	guardians = CombatManager._get_owned_summons(u).filter(
		func(s): return str(s.get_meta("summon_template", "")) == "spirit_guardian").size()
	if guardians != 4:
		_fail("six turns of the Four Guardian Kings left %d spirit guardians, wanted at most 4" % guardians)
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# The Jeweled Pagoda's Deity form empowers the next summon, and is spent.
	roles = _mantra_field()
	u = roles["caster"]
	CombatManager._apply_status_effect(u, "Mantra_Jeweled_Pagoda_Deity", 999, 0, u)
	var made: Dictionary = CombatManager._spawn_summoned_unit(u, "spirit_guardian", u.grid_position + Vector2i(0, 2), 3, 0)
	if u.has_status("Mantra_Jeweled_Pagoda_Deity"):
		_fail("the Jeweled Pagoda's Deity form outlived the summon it empowered")
	# +200% budget (loose ends Task 3): built from three times what it would be.
	var plain: int = CombatManager.summon_budget(u, 3, 0)
	if not made.get("success", false):
		_fail("the empowered summon was not made, so the check proves nothing")
	elif int(made["unit"].get_meta("summon_budget", 0)) < int(plain * 2.5):
		_fail("the Jeweled Pagoda's empowered summon was built from %d, wanted about 3 x %d"
			% [int(made["unit"].get_meta("summon_budget", 0)), plain])
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)
	_done()


## The leftovers' universal vocabulary, each piece on its own (stage 4
## leftovers: the mantra descriptions' unbuilt parts). Measure mode holds the
## dice: chances land, and forced_save picks the die (0 a natural 1, 1 a 20).
func _check_leftover_vocabulary() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)

	# on_save crit_fail: a natural 1, or failing by 10 or more.
	if not EffectResolver.save_outcome_wanted("crit_fail", {"success": false, "roll": 5, "margin": -10}) \
			or EffectResolver.save_outcome_wanted("crit_fail", {"success": false, "roll": 5, "margin": -9}) \
			or not EffectResolver.save_outcome_wanted("crit_fail", {"success": false, "roll": 1, "margin": 3}) \
			or not EffectResolver.save_outcome_wanted("fail", {"success": false, "roll": 1, "margin": -12}) \
			or EffectResolver.save_outcome_wanted("crit_fail", {"success": true, "roll": 20, "margin": -15}):
		_fail("on_save crit_fail does not mean a natural 1 or failing by 10")

	var roles: Dictionary = _mantra_field()
	var u: CombatUnit = roles["caster"]
	var ally: CombatUnit = roles["ally"]
	var foe: CombatUnit = roles["enemy"]

	# stat.roll_bonus and no_critical_fail: a natural 1 at DC 5 fails, then
	# passes with +10 and no automatic fumble (the Green Saviouress's form).
	if SaveSystem.roll(u, "focus", 5).success:
		_fail("a natural 1 passed a save with nothing to help it")
	CombatManager._apply_status_effect(u, "Mantra_Green_Saviouress_Deity", 999, 0, u)
	if not SaveSystem.roll(u, "focus", 5).success:
		_fail("roll_bonus 10 and no_critical_fail did not pass a natural 1 at DC 5")
	CombatManager._remove_status_by_name(u, "Mantra_Green_Saviouress_Deity")

	# stat.healing_taken: Boundless Healing triples a heal.
	ally.current_hp = 1
	ally.heal(10)
	var plain: int = ally.current_hp - 1
	CombatManager._apply_status_effect(ally, "Boundless_Healing", 2, 0, u)
	ally.current_hp = 1
	ally.heal(10)
	if ally.current_hp - 1 != int(plain * 3.0):
		_fail("Boundless Healing healed %d, wanted %d (x3)" % [ally.current_hp - 1, int(plain * 3.0)])
	ally.current_hp = ally.max_hp

	# statuses_unresistable: a sure resistance to debuffs, beaten.
	ValuePaths.add_hold(ally, "resist.debuffs", "fortify", 100.0, "test:resist")
	if CombatManager._apply_status_effect(ally, "Weakened", 2, 0, foe):
		_fail("resist.debuffs 100 did not shrug off Weakened, so the next check proves nothing")
	CombatManager._apply_status_effect(foe, "Law_Unresisted", 1, 0, foe)
	if not CombatManager._apply_status_effect(ally, "Weakened", 2, 0, foe):
		_fail("an applier with statuses_unresistable was still resisted")
	ValuePaths.release(ally, "test:resist")
	CombatManager._remove_status_by_name(ally, "Weakened")

	# buffs_undispellable / debuffs_uncleansable.
	CombatManager._apply_status_effect(ally, "Fortified", 3, 0, u)
	CombatManager._apply_status_effect(ally, "Jewel_Sealed", 2, 0, u)
	CombatManager._remove_selected_statuses(ally, {"tag": "positive"})
	if not ally.has_status("Fortified"):
		_fail("a sealed buff (buffs_undispellable) was removed")
	CombatManager._apply_status_effect(foe, "Weakened", 3, 0, u)
	CombatManager._apply_status_effect(foe, "Word_Bound", 2, 0, u)
	CombatManager._cleanse_status_effects(foe, 99)
	CombatManager._remove_selected_statuses(foe, {"tag": "all_negative"})
	if not foe.has_status("Weakened"):
		_fail("a bound debuff (debuffs_uncleansable) was cleansed")

	# buffs_suppressed: Fortified's +10 armor counts for nothing.
	CombatManager._remove_status_by_name(ally, "Jewel_Sealed")
	var armored: int = ally.get_armor()
	CombatManager._apply_status_effect(ally, "Word_Bound", 2, 0, foe)
	if ally.get_armor() != armored - 10:
		_fail("buffs_suppressed left armor %d, wanted %d" % [ally.get_armor(), armored - 10])
	CombatManager._remove_status_by_name(ally, "Word_Bound")
	CombatManager._remove_status_by_name(ally, "Fortified")

	# raise_to: magic skills at least 5 while it lasts, and back after.
	var c: Dictionary = u.character_data
	var fire0: int = CharacterSystem.get_effective_skill_level(c, "fire_magic")
	CombatManager._apply_status_effect(u, "Mantra_Multiplying_Deity", 999, 0, u)
	if CharacterSystem.get_effective_skill_level(c, "fire_magic") != maxi(5, fire0):
		_fail("raise_to left Fire magic at %d, wanted %d" % [
			CharacterSystem.get_effective_skill_level(c, "fire_magic"), maxi(5, fire0)])
	CombatManager._remove_status_by_name(u, "Mantra_Multiplying_Deity")
	if CharacterSystem.get_effective_skill_level(c, "fire_magic") != fire0:
		_fail("raise_to outlived its status (Fire magic %d, was %d)" % [
			CharacterSystem.get_effective_skill_level(c, "fire_magic"), fire0])

	# stat.teleport_block: a sure block stops a placed move, not a shove.
	ValuePaths.add_hold(foe, "stat.teleport_block", "fortify", 100.0, "test:block")
	var at: Vector2i = foe.grid_position
	CombatManager.reposition(foe, {"mode": "teleport", "range": 3}, u, at + Vector2i(0, 3))
	if foe.grid_position != at:
		_fail("teleport_block 100 let a teleport through")
	ValuePaths.release(foe, "test:block")

	# target_attacked_recently: an attack stamps the round.
	var ctx := EffectContext.new()
	ctx.caster = u
	if EffectResolver._condition_met({"target_attacked_recently": true}, ctx, foe):
		_fail("a unit that never attacked counts as having attacked")
	CombatManager.attack_unit(foe, ally, true)
	if not EffectResolver._condition_met({"target_attacked_recently": true}, ctx, foe):
		_fail("a unit that just attacked does not count as having attacked")

	# target_within, caster_has_status, allies.hp_lost_pct.
	if not EffectResolver._condition_met({"target_within": 1}, ctx, ally) \
			or EffectResolver._condition_met({"target_within": 1}, ctx, roles["enemy_3"]):
		_fail("target_within does not measure from the caster")
	CombatManager._apply_status_effect(u, "Reflect", 2, 0, u)
	if not EffectResolver._condition_met({"caster_has_status": "Reflect"}, ctx, foe) \
			or EffectResolver._condition_met({"caster_has_status": "Burning"}, ctx, foe):
		_fail("caster_has_status does not read the caster's statuses")
	CombatManager._remove_status_by_name(u, "Reflect")
	u.current_hp = u.max_hp
	ally.current_hp = ally.max_hp
	var lost_pct: float = EffectResolver.allies_hp_lost_pct(u)
	ally.current_hp = int(ally.max_hp / 2.0)
	var half: float = EffectResolver.allies_hp_lost_pct(u)
	if lost_pct > 0.01 or half <= 0.0:
		_fail("allies.hp_lost_pct read %.1f whole and %.1f with an ally at half" % [lost_pct, half])
	ally.current_hp = ally.max_hp

	# trigger.damage_dealt and splash, through resolve() itself.
	var e_hp: int = foe.current_hp
	var e2: CombatUnit = roles["enemy_2"]
	var e3: CombatUnit = roles["enemy_3"]
	var e2_hp: int = e2.current_hp
	var e3_hp: int = e3.current_hp
	u.current_hp = 1
	ctx = EffectContext.new()
	ctx.caster = u
	ctx.target = foe
	ctx.container_kind = "status"
	ctx.container_id = "test"
	ctx.anonymous_damage = true
	EffectResolver.resolve([
		{"op": "damage", "amount": 8, "type": "true", "splash": 1},
		{"op": "heal", "amount": {"from": "trigger.damage_dealt", "pct": 50, "round": "down"}, "to": "caster"},
	], ctx)
	var dealt: int = (e_hp - foe.current_hp) + (e2_hp - e2.current_hp)
	if e2_hp - e2.current_hp <= 0:
		_fail("splash 1 did not reach the enemy beside the target")
	if e3_hp != e3.current_hp:
		_fail("splash 1 reached an enemy 3 tiles away")
	if u.current_hp - 1 != int(dealt * 0.5):
		_fail("a heal of 50%% of trigger.damage_dealt gave %d, wanted %d (of %d dealt)"
			% [u.current_hp - 1, int(dealt * 0.5), dealt])
	u.current_hp = u.max_hp

	# A gated intercept: a negate with a save stops only a failed save.
	var trig_ctx := EffectContext.new()
	trig_ctx.caster = u
	if not EffectResolver.gate({"op": "negate", "save": {"stat": "focus", "dc": 15}}, trig_ctx, foe):
		_fail("a natural 1 passed the negate's save")
	CombatManager.forced_save = 1
	trig_ctx = EffectContext.new()
	trig_ctx.caster = u
	if EffectResolver.gate({"op": "negate", "save": {"stat": "focus", "dc": 15}}, trig_ctx, foe):
		_fail("a natural 20 failed the negate's save")
	CombatManager.forced_save = 0

	# aura nearest_ally: a spirit guardian's ward is +3 armor on ONE ally.
	var armor_before: int = u.get_armor() + ally.get_armor()
	var made: Dictionary = CombatManager._spawn_summoned_unit(u, "spirit_guardian", u.grid_position + Vector2i(-1, 0), 3, 0)
	if not made.get("success", false):
		_fail("no spirit guardian was made, so the nearest_ally check proves nothing")
	elif u.get_armor() + ally.get_armor() != armor_before + 3:
		_fail("a spirit guardian's ward gave %+d armor between chanter and ally, wanted +3"
			% (u.get_armor() + ally.get_armor() - armor_before))

	# summon acts_now: the creature is given a turn at once.
	var rudra: Dictionary = {}
	var acts: Array = EffectResolver.resolve([{"op": "summon", "as": "rudra", "count": 1, "level": 3,
		"acts_now": true, "to": "caster"}], ctx)
	for spawned in acts[0].get("detail", {}).get("spawned", []):
		rudra = spawned
	if rudra.is_empty() or not rudra.get("unit", null) \
			or int(rudra["unit"].get_meta("bonus_turns_granted", 0)) != 1:
		_fail("a summon with acts_now was not given its turn")

	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## The leftovers' mantras, end to end: Blood Drinkers gives back what it
## drew, its Deity form drinks every enemy's hurt, Lotus Blaze's burning foes
## explode by their stacks, Red Lotus Lady dominates a critical failure only
## in Deity Yoga, Field of Refuge takes 30% of an ally's hurt, Tranquil Flow
## refuses a mind's status, and a chant's gifts end with it.
func _check_leftover_mantras() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)

	# Blood Drinkers: the chanter heals 50% of what the tick drew.
	var roles: Dictionary = _mantra_field()
	var u: CombatUnit = roles["caster"]
	var before: Dictionary = {}
	for role in SpellMeasure.ENEMY_ROLES:
		before[role] = roles[role].current_hp
	u.current_hp = 1
	CombatManager.start_chant(u, "mantra_of_the_blood_drinkers")
	CombatManager._tick_status_effects_at(u, "turn_start")
	var drawn: int = 0
	for role in SpellMeasure.ENEMY_ROLES:
		drawn += int(before[role]) - roles[role].current_hp
	if drawn <= 0:
		_fail("Blood Drinkers drew nothing, so its heal proves nothing")
	elif u.current_hp - 1 != int(drawn * 0.5):
		_fail("Blood Drinkers healed its chanter %d of %d drawn, wanted %d" % [u.current_hp - 1, drawn, int(drawn * 0.5)])
	# Its Deity form: an enemy's hurt heals the chanter by half.
	CombatManager._apply_status_effect(u, "Mantra_Blood_Drinkers_Deity", 999, 0, u)
	u.current_hp = 1
	var foe: CombatUnit = roles["enemy"]
	var fhp: int = foe.current_hp
	CombatManager.apply_damage(foe, 20, "true", null)
	var hurt: int = fhp - foe.current_hp
	if u.current_hp - 1 != int(hurt * 0.5):
		_fail("Wrathful Dance healed %d when an enemy took %d, wanted %d" % [u.current_hp - 1, hurt, int(hurt * 0.5)])
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# Lotus Blaze's Deity form: 10% of max HP per Burning stack, and splash.
	roles = _mantra_field()
	u = roles["caster"]
	foe = roles["enemy"]
	var e2: CombatUnit = roles["enemy_2"]
	var e3: CombatUnit = roles["enemy_3"]
	CombatManager._apply_status_effect(foe, "Burning", 3, 0, u)
	CombatManager._apply_status_effect(foe, "Burning", 3, 0, u)
	var stacks: int = 0
	for entry in foe.status_effects:
		if str(entry.get("status", "")) == "Burning":
			stacks += int(entry.get("stacks", 1))
	var hp1: int = foe.current_hp
	var hp2: int = e2.current_hp
	var hp3: int = e3.current_hp
	CombatManager._apply_status_effect(u, "Mantra_Lotus_Blaze_Deity", 999, 0, u)
	var want: int = ceili(foe.max_hp * 0.10) * stacks
	if hp1 - foe.current_hp <= 0 or hp2 - e2.current_hp <= 0:
		_fail("Lotus Blaze's explosion missed the burning foe or its neighbour (%d, %d)"
			% [hp1 - foe.current_hp, hp2 - e2.current_hp])
	elif DamageType.is_magic("fire") and foe.get_resistance("fire") == 0 and hp1 - foe.current_hp != want:
		_fail("Lotus Blaze's explosion took %d from a %d-stack burning foe, wanted %d" % [hp1 - foe.current_hp, stacks, want])
	if hp3 != e3.current_hp and not e3.has_status("Burning"):
		_fail("Lotus Blaze's splash reached an enemy beyond 1 tile")
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# Red Lotus Lady: a natural 1 charms; in Deity Yoga it dominates instead.
	roles = _mantra_field()
	u = roles["caster"]
	foe = roles["enemy"]
	CombatManager.start_chant(u, "mantra_of_the_red_lotus_lady")
	CombatManager._tick_status_effects_at(u, "turn_start")
	if not foe.has_status("Charmed") or foe.has_status("Dominated"):
		_fail("Red Lotus Lady without Deity Yoga did not charm (only) on a natural 1")
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)
	roles = _mantra_field()
	u = roles["caster"]
	foe = roles["enemy_2"]   # beyond the first enemy, still within 3
	CombatManager.start_chant(u, "mantra_of_the_red_lotus_lady")
	CombatManager._apply_status_effect(u, "Mantra_Red_Lotus_Lady_Deity", 999, 0, u)
	CombatManager._remove_status_by_name(foe, "Charmed")   # its burst's, not the tick's
	CombatManager._tick_status_effects_at(u, "turn_start")
	if not foe.has_status("Dominated") or foe.has_status("Charmed"):
		_fail("Red Lotus Lady in Deity Yoga did not dominate (only) a critical failure")
	CombatManager._interrupt_mantras(u, "test")
	SpellMeasure._clear_field(grid)

	# Field of Refuge: 30% of an ally's hurt goes to the chanter.
	roles = _mantra_field()
	u = roles["caster"]
	var ally: CombatUnit = roles["ally"]
	CombatManager._apply_status_effect(u, "Mantra_Lotus_Refuge_Deity", 999, 0, u)
	u.current_hp = u.max_hp
	ally.current_hp = ally.max_hp
	CombatManager.apply_damage(ally, 20, "true", null)
	if ally.max_hp - ally.current_hp != 14 or u.max_hp - u.current_hp != 6:
		_fail("Field of Refuge split 20 damage %d to the ally and %d to the chanter, wanted 14 and 6"
			% [ally.max_hp - ally.current_hp, u.max_hp - u.current_hp])
	SpellMeasure._clear_field(grid)

	# Tranquil Flow: resist.mental 100 refuses Feared.
	roles = _mantra_field()
	u = roles["caster"]
	ally = roles["ally"]
	CombatManager._apply_status_effect(u, "Mantra_White_Saviouress_Deity", 999, 0, u)
	CombatManager._remove_status_by_name(ally, "Resolute")   # its burst; the aura is the test
	if CombatManager._apply_status_effect(ally, "Feared", 2, 0, roles["enemy"]):
		_fail("Tranquil Flow (resist.mental 100) let Feared land")
	SpellMeasure._clear_field(grid)

	# The Wishfulfilling Jewel's boons stack and end with the chant.
	roles = _mantra_field()
	u = roles["caster"]
	ally = roles["ally"]
	CombatManager.start_chant(u, "mantra_of_the_wishfulfilling_jewel")
	for i in 3:
		CombatManager._tick_status_effects_at(u, "turn_start")
	var boons: int = 0
	for entry in ally.status_effects:
		if str(entry.get("status", "")).begins_with("Jewel_Boon_"):
			boons += int(entry.get("stacks", 1))
	if boons != 3:
		_fail("three turns of the Wishfulfilling Jewel left %d boons on an ally, wanted 3" % boons)
	CombatManager._interrupt_mantras(u, "test")
	for entry in ally.status_effects:
		if str(entry.get("status", "")).begins_with("Jewel_Boon_"):
			_fail("a Jewel boon outlived the chant")
			break
	SpellMeasure._clear_field(grid)

	SpellMeasure._let_go(held)
	_done()


## The final review's findings, each pinned (stage 4 leftovers).
func _check_review_fixes() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var roles: Dictionary = _mantra_field()
	var u: CombatUnit = roles["caster"]
	var ally: CombatUnit = roles["ally"]
	var foe: CombatUnit = roles["enemy"]
	var c: Dictionary = u.character_data

	# I-1: a weapon swap in a fight rebuilds what is worn.
	var blade: String = ItemSystem.register_runtime_item(ItemMeasure.synthetic_item("synthetic:weapon:stun_chance"))
	c["active_weapon_set"] = 1
	ItemSystem._set_equipped_item(c, "weapon_main", blade)
	c["equipment"]["weapon_set_2"] = {"main": "", "off": ""}
	CombatManager.prepare_unit_for_combat(u)
	var worn: String = "worn:weapon_main:" + blade
	if not u.has_status(worn):
		_fail("the stun blade's worn status was not put on, so the swap check proves nothing")
	var was_active: bool = CombatManager.combat_active
	CombatManager.combat_active = true
	ItemSystem.swap_weapon_set(c)
	CombatManager.weapons_changed(u)
	CombatManager.combat_active = was_active
	if u.has_status(worn):
		_fail("the swapped-away blade's procs stayed on")
	if not CombatManager.is_idle_hand({"status": "worn:weapon_off:x"}) \
			or CombatManager.is_idle_hand({"status": worn}):
		_fail("is_idle_hand does not tell the off hand from the main hand")
	ItemSystem.swap_weapon_set(c)
	ItemSystem._set_equipped_item(c, "weapon_main", "")
	ItemSystem.remove_runtime_item(blade)

	# I-2: recomputing a wounded sheet with an HP upgrade heals nothing.
	var ups: Array = c.get("upgrades", [])
	c["upgrades"] = ups + ["battle_hardened"]
	CharacterSystem.update_derived_stats(c)
	c["derived"]["current_hp"] = int(c["derived"]["max_hp"] / 2)
	var hurt: int = int(c["derived"]["current_hp"])
	for i in 3:
		CharacterSystem.update_derived_stats(c)
	if int(c["derived"]["current_hp"]) != hurt:
		_fail("three recomputes of a hurt sheet with Battle Hardened moved HP %d -> %d" % [hurt, c["derived"]["current_hp"]])
	c["upgrades"] = ups
	CharacterSystem.update_derived_stats(c)
	if int(c["derived"]["current_hp"]) > int(c["derived"]["max_hp"]):
		_fail("losing an HP upgrade left HP above the maximum")
	u.init_from_character(c, CombatManager.Team.PLAYER)
	CombatManager._remove_status_by_name(u, "Poisoned")

	# I-3: stopping a chant ends the chanter's own gifts too.
	CombatManager.start_chant(u, "mantra_of_the_wishfulfilling_jewel")
	CombatManager._tick_status_effects_at(u, "turn_start")
	CombatManager.end_chant(u, "mantra_of_the_wishfulfilling_jewel")
	for who in [u, ally]:
		for entry in who.status_effects:
			if str(entry.get("status", "")).begins_with("Jewel_Boon_"):
				_fail("a Jewel boon on %s outlived end_chant" % who.unit_name)
				break

	# I-4: an interrupted chanter keeps another chanter's bane.
	CombatManager._apply_status_effect(u, "Binding_Bane_Dodge", 999, 0, foe)
	CombatManager.start_chant(u, "lotus_refuge_mantra")
	CombatManager._interrupt_mantras(u, "test")
	if not u.has_status("Binding_Bane_Dodge"):
		_fail("interrupting a chant cleansed an enemy's Binding bane")
	CombatManager._remove_status_by_name(u, "Binding_Bane_Dodge")

	# I-5: a chanter who falls ends the chant and its gifts.
	CombatManager.start_chant(u, "mantra_of_the_wishfulfilling_jewel")
	CombatManager._tick_status_effects_at(u, "turn_start")
	CombatManager._start_bleed_out(u)
	if not u.active_mantras.is_empty():
		_fail("a chanter bleeding out is still chanting")
	for entry in ally.status_effects:
		if str(entry.get("status", "")).begins_with("Jewel_Boon_"):
			_fail("a Jewel boon outlived its fallen chanter")
			break
	SpellMeasure._clear_field(grid)
	roles = _mantra_field()
	u = roles["caster"]
	ally = roles["ally"]
	foe = roles["enemy"]

	# I-6: suppression spares gear (a non-magical buff).
	CombatManager.register_anonymous_status("worn:test:plate", {"polarity": "positive",
		"categories": ["physical"], "scope": "combat", "duration": {"kind": "permanent"},
		"while_active": [{"op": "modify", "value": "stat.armor", "mode": "fortify", "amount": 7}]})
	var bare: int = ally.get_armor()
	CombatManager._apply_status_effect(ally, "worn:test:plate", 999, 0, ally)
	CombatManager._apply_status_effect(ally, "Word_Bound", 2, 0, foe)
	if ally.get_armor() != bare + 7:
		_fail("buffs_suppressed switched off a worn item (armor %d, wanted %d)" % [ally.get_armor(), bare + 7])
	CombatManager._remove_status_by_name(ally, "Word_Bound")
	CombatManager._remove_status_by_name(ally, "worn:test:plate")

	# I-7: a pick_one in a trigger is worded.
	var lines: String = "\n".join(TooltipText.describe_triggers(
		CombatManager.get_status_definition("Mantra_Binding_Word").get("triggers", [])))
	if not "picked at random" in lines:
		_fail("the Binding Word's random bane is not in its tooltip")

	# I-8: one mental group: Lured is mental, and resist.mental refuses it.
	if not "mental" in CombatManager.get_status_definition("Lured").get("categories", []):
		_fail("Lured is not in the mental group")
	ValuePaths.add_hold(ally, "resist.mental", "fortify", 100.0, "test:mind")
	if CombatManager._apply_status_effect(ally, "Lured", 2, 0, foe):
		_fail("resist.mental 100 let Lured land")
	ValuePaths.release(ally, "test:mind")

	# I-9: an enemy_damaged trigger that deals damage does not recurse.
	CombatManager.register_anonymous_status("worn:test:echo", {"polarity": "positive",
		"categories": ["physical"], "scope": "combat", "duration": {"kind": "permanent"},
		"triggers": [{"on": "enemy_damaged", "effects": [
			{"op": "damage", "amount": 1, "type": "true", "to": "source"}]}]})
	CombatManager._apply_status_effect(u, "worn:test:echo", 999, 0, u)
	var fhp: int = foe.current_hp
	CombatManager.apply_damage(foe, 5, "true", null)
	if fhp - foe.current_hp != 6:
		_fail("an echoing enemy_damaged trigger took %d, wanted 6 (5 and one echo)" % (fhp - foe.current_hp))
	CombatManager._remove_status_by_name(u, "worn:test:echo")

	# I-10: splash from a stacked status is not multiplied twice.
	var e2: CombatUnit = roles["enemy_2"]
	var hp1: int = foe.current_hp
	var hp2: int = e2.current_hp
	var ctx := EffectContext.new()
	ctx.caster = u
	ctx.target = foe
	ctx.container_kind = "status"
	ctx.container_id = "test"
	ctx.anonymous_damage = true
	ctx.status_entry = {"stacks": 3}
	EffectResolver.resolve([{"op": "damage", "amount": 2, "type": "true", "splash": 1}], ctx)
	if hp1 - foe.current_hp != 6 or hp2 - e2.current_hp != 6:
		_fail("a 3-stack splash of 2 took %d and %d, wanted 6 and 6" % [hp1 - foe.current_hp, hp2 - e2.current_hp])

	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## A field for a mantra check: the reference layout, the field's preloaded
## Poisoned lifted from the chanter.
func _mantra_field() -> Dictionary:
	var roles: Dictionary = SpellMeasure._build_field(self, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	CombatManager._remove_status_by_name(roles["caster"], "Poisoned")
	return roles


## only_missing (-- --add-missing): keep every entry already captured and
## measure only the items that became measurable since (an item that gained
## a worn container: the Damarus' rhythm trigger, normalization loose ends).
func _write_baseline(only_missing: bool = false) -> void:
	var entries: Dictionary = {}
	if only_missing:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASELINE_PATH))
		entries = parsed.get("entries", {}) if parsed is Dictionary else {}
	for key in ItemMeasure.item_keys():
		for caster in ItemMeasure.CASTERS:
			if entries.has("%s|%s" % [key, caster]):
				continue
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
