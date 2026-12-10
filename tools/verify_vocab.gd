extends Node
## Headless verification for the vocabulary file (content editor phase 1,
## plan docs/superpowers/plans/2026-12-09-content-editor-phase1.md).
##
## Run: godot --headless --path . tools/verify_vocab.tscn
## Write the snapshot (Task 1, once, on the code before the move):
##      godot --headless --path . tools/verify_vocab.tscn -- --write-snapshot
##
## Two checks, for every constant tools/build_vocab.py moved into vocab.json:
##   * the value the class gives (EffectVocab.OPS ...) equals the snapshot
##     taken before the move, type included (var_to_str), so the move changed
##     nothing;
##   * the value VocabData reads from the file equals the class's value.
## Exits non-zero if any check fails.

const SNAPSHOT_PATH: String = "res://tools/fixtures/vocab_snapshot.json"
const EXPECTED_CHECKS: int = 3

var failures: int = 0
var checks_run: int = 0


func _ready() -> void:
	var pairs: Dictionary = _pairs()
	if "--write-snapshot" in OS.get_cmdline_user_args():
		var snap: Dictionary = {}
		for key in pairs:
			snap[key] = var_to_str(pairs[key][0])
		var f := FileAccess.open(SNAPSHOT_PATH, FileAccess.WRITE)
		f.store_string(JSON.stringify(snap, "\t", true) + "\n")
		f.close()
		print("  wrote %s (%d constants)" % [SNAPSHOT_PATH, snap.size()])
		get_tree().quit(0)
		return
	_check_snapshot(pairs)
	_check_file_matches_class(pairs)
	_check_aliases()
	if checks_run != EXPECTED_CHECKS:
		printerr("  FAIL: %d of %d checks completed — one aborted partway" % [checks_run, EXPECTED_CHECKS])
		failures += 1
	if failures > 0:
		printerr("VERIFY FAILED: %d problem(s)" % failures)
		get_tree().quit(1)
	else:
		print("VERIFY OK (%d constants)" % pairs.size())
		get_tree().quit(0)


func _fail(message: String) -> void:
	failures += 1
	printerr("  FAIL: ", message)


## Every class value equals the snapshot taken before the move.
func _check_snapshot(pairs: Dictionary) -> void:
	var f := FileAccess.open(SNAPSHOT_PATH, FileAccess.READ)
	if f == null:
		_fail("no snapshot at %s" % SNAPSHOT_PATH)
		checks_run += 1
		return
	var snap: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	for key in snap:
		if not pairs.has(key):
			_fail("%s is in the snapshot but no longer checked" % key)
	for key in pairs:
		if not snap.has(key):
			_fail("%s has no snapshot entry" % key)
		elif var_to_str(pairs[key][0]) != str(snap[key]):
			_fail("%s changed: was %s, is %s" % [key, snap[key], var_to_str(pairs[key][0])])
	checks_run += 1


## VocabData's reading of vocab.json equals what the class holds.
func _check_file_matches_class(pairs: Dictionary) -> void:
	for key in pairs:
		var from_class: String = var_to_str(pairs[key][0])
		var from_file: String = var_to_str(pairs[key][1])
		if from_class != from_file:
			_fail("%s: the class has %s, vocab.json gives %s" % [key, from_class, from_file])
	checks_run += 1


## A class that keeps its own name for another class's list reads vocab.json
## itself. Copying the other class's static var (`= Difficulty.WORDS`) can run
## before that class has filled it, and then holds an empty value: that is
## how CombatManager.IMMUNE_PREFIX came out "" and smoked lenses stopped
## refusing Blinded. Each alias must equal what it stands for.
func _check_aliases() -> void:
	var aliases: Dictionary = {
		"EffectVocab.SAVE_TIERS": [EffectVocab.SAVE_TIERS, Difficulty.WORDS],
		"EffectVocab.CONDITIONS": [EffectVocab.CONDITIONS, CombatStats.PERK_CONDITIONS],
		"SaveSystem.TIERS": [SaveSystem.TIERS, Difficulty.SAVE_SHIFT],
		"CombatManager.IMMUNE_PREFIX": [CombatManager.IMMUNE_PREFIX, EffectVocab.IMMUNE_FLAG_PREFIX],
		"EventManager.DC_TIER_MODIFIERS": [EventManager.DC_TIER_MODIFIERS, Difficulty.ROLL_DC],
	}
	for key in aliases:
		var a: String = var_to_str(aliases[key][0])
		var b: String = var_to_str(aliases[key][1])
		if a != b or a in ["\"\"", "[]", "{}"]:
			_fail("%s is %s, should be %s" % [key, a, b])
	checks_run += 1


## {"Owner.NAME": [value from the class, value from VocabData]}.
func _pairs() -> Dictionary:
	# BEGIN GENERATED (tools/build_vocab.py)
	var p: Dictionary = {}
	p["EffectVocab.OPS"] = [EffectVocab.OPS, VocabData.list("EffectVocab", "OPS")]
	p["EffectVocab.ONCE_WORLD_OPS"] = [EffectVocab.ONCE_WORLD_OPS, VocabData.list("EffectVocab", "ONCE_WORLD_OPS")]
	p["EffectVocab.CURE_KINDS"] = [EffectVocab.CURE_KINDS, VocabData.list("EffectVocab", "CURE_KINDS")]
	p["EffectVocab.TRAVEL_HOW"] = [EffectVocab.TRAVEL_HOW, VocabData.list("EffectVocab", "TRAVEL_HOW")]
	p["EffectVocab.REVEAL_WHAT"] = [EffectVocab.REVEAL_WHAT, VocabData.list("EffectVocab", "REVEAL_WHAT")]
	p["EffectVocab.REVEAL_SHAPES"] = [EffectVocab.REVEAL_SHAPES, VocabData.list("EffectVocab", "REVEAL_SHAPES")]
	p["EffectVocab.AFFECT_MOB_WHAT"] = [EffectVocab.AFFECT_MOB_WHAT, VocabData.list("EffectVocab", "AFFECT_MOB_WHAT")]
	p["EffectVocab.MAP_AIMS"] = [EffectVocab.MAP_AIMS, VocabData.list("EffectVocab", "MAP_AIMS")]
	p["EffectVocab.GRANT_FIELDS"] = [EffectVocab.GRANT_FIELDS, VocabData.dict("EffectVocab", "GRANT_FIELDS")]
	p["EffectVocab.GRANT_ONCE"] = [EffectVocab.GRANT_ONCE, VocabData.list("EffectVocab", "GRANT_ONCE")]
	p["EffectVocab.GRANT_REQUIRED"] = [EffectVocab.GRANT_REQUIRED, VocabData.dict("EffectVocab", "GRANT_REQUIRED")]
	p["EffectVocab.GRANT_TOKENS"] = [EffectVocab.GRANT_TOKENS, VocabData.list("EffectVocab", "GRANT_TOKENS")]
	p["EffectVocab.SUPPLY_KINDS"] = [EffectVocab.SUPPLY_KINDS, VocabData.list("EffectVocab", "SUPPLY_KINDS")]
	p["EffectVocab.TERRAIN_NAMES"] = [EffectVocab.TERRAIN_NAMES, VocabData.list("EffectVocab", "TERRAIN_NAMES")]
	p["EffectVocab.CORPSE_ACTIONS"] = [EffectVocab.CORPSE_ACTIONS, VocabData.list("EffectVocab", "CORPSE_ACTIONS")]
	p["EffectVocab.OBSTACLE_NAMES"] = [EffectVocab.OBSTACLE_NAMES, VocabData.list("EffectVocab", "OBSTACLE_NAMES")]
	p["EffectVocab.INTERCEPT_OPS"] = [EffectVocab.INTERCEPT_OPS, VocabData.list("EffectVocab", "INTERCEPT_OPS")]
	p["EffectVocab.ATTACK_TARGETS"] = [EffectVocab.ATTACK_TARGETS, VocabData.list("EffectVocab", "ATTACK_TARGETS")]
	p["EffectVocab.SUMMON_OWNERS"] = [EffectVocab.SUMMON_OWNERS, VocabData.list("EffectVocab", "SUMMON_OWNERS")]
	p["EffectVocab.MODES"] = [EffectVocab.MODES, VocabData.list("EffectVocab", "MODES")]
	p["EffectVocab.MODES_BY_NAMESPACE"] = [EffectVocab.MODES_BY_NAMESPACE, VocabData.dict("EffectVocab", "MODES_BY_NAMESPACE")]
	p["EffectVocab.SKILL_GROUP_CATEGORIES"] = [EffectVocab.SKILL_GROUP_CATEGORIES, VocabData.list("EffectVocab", "SKILL_GROUP_CATEGORIES")]
	p["EffectVocab.NAMESPACES"] = [EffectVocab.NAMESPACES, VocabData.list("EffectVocab", "NAMESPACES")]
	p["EffectVocab.SUMMONS_PREFIX"] = [EffectVocab.SUMMONS_PREFIX, VocabData.text("EffectVocab", "SUMMONS_PREFIX")]
	p["EffectVocab.SUMMONS_NAMESPACES"] = [EffectVocab.SUMMONS_NAMESPACES, VocabData.list("EffectVocab", "SUMMONS_NAMESPACES")]
	p["EffectVocab.SUMMONS_MODES"] = [EffectVocab.SUMMONS_MODES, VocabData.list("EffectVocab", "SUMMONS_MODES")]
	p["EffectVocab.WORLD_VALUES"] = [EffectVocab.WORLD_VALUES, VocabData.list("EffectVocab", "WORLD_VALUES")]
	p["EffectVocab.WORLD_MULTIPLIERS"] = [EffectVocab.WORLD_MULTIPLIERS, VocabData.list("EffectVocab", "WORLD_MULTIPLIERS")]
	p["EffectVocab.UNREADABLE_NAMESPACES"] = [EffectVocab.UNREADABLE_NAMESPACES, VocabData.list("EffectVocab", "UNREADABLE_NAMESPACES")]
	p["EffectVocab.ATTRIBUTES"] = [EffectVocab.ATTRIBUTES, VocabData.list("EffectVocab", "ATTRIBUTES")]
	p["EffectVocab.RESOURCES"] = [EffectVocab.RESOURCES, VocabData.list("EffectVocab", "RESOURCES")]
	p["EffectVocab.STATS"] = [EffectVocab.STATS, VocabData.list("EffectVocab", "STATS")]
	p["EffectVocab.FLAT_ONLY_STATS"] = [EffectVocab.FLAT_ONLY_STATS, VocabData.list("EffectVocab", "FLAT_ONLY_STATS")]
	p["EffectVocab.MULTIPLY_ONLY_STATS"] = [EffectVocab.MULTIPLY_ONLY_STATS, VocabData.list("EffectVocab", "MULTIPLY_ONLY_STATS")]
	p["EffectVocab.RESIST_GROUPS"] = [EffectVocab.RESIST_GROUPS, VocabData.list("EffectVocab", "RESIST_GROUPS")]
	p["EffectVocab.STATUS_RESIST_GROUPS"] = [EffectVocab.STATUS_RESIST_GROUPS, VocabData.list("EffectVocab", "STATUS_RESIST_GROUPS")]
	p["EffectVocab.SUMMON_FROM"] = [EffectVocab.SUMMON_FROM, VocabData.list("EffectVocab", "SUMMON_FROM")]
	p["EffectVocab.SAVE_FIELDS"] = [EffectVocab.SAVE_FIELDS, VocabData.list("EffectVocab", "SAVE_FIELDS")]
	p["EffectVocab.SPELL_FIELDS"] = [EffectVocab.SPELL_FIELDS, VocabData.list("EffectVocab", "SPELL_FIELDS")]
	p["EffectVocab.LEGACY_SPELL_FIELDS"] = [EffectVocab.LEGACY_SPELL_FIELDS, VocabData.list("EffectVocab", "LEGACY_SPELL_FIELDS")]
	p["EffectVocab.COST_FIELDS"] = [EffectVocab.COST_FIELDS, VocabData.list("EffectVocab", "COST_FIELDS")]
	p["EffectVocab.TARGET_FIELDS"] = [EffectVocab.TARGET_FIELDS, VocabData.list("EffectVocab", "TARGET_FIELDS")]
	p["EffectVocab.TARGET_AIM_HOLDS"] = [EffectVocab.TARGET_AIM_HOLDS, VocabData.list("EffectVocab", "TARGET_AIM_HOLDS")]
	p["EffectVocab.TARGET_TYPES"] = [EffectVocab.TARGET_TYPES, VocabData.list("EffectVocab", "TARGET_TYPES")]
	p["EffectVocab.TARGET_ELIGIBLE"] = [EffectVocab.TARGET_ELIGIBLE, VocabData.list("EffectVocab", "TARGET_ELIGIBLE")]
	p["EffectVocab.TARGET_RANGE_WORDS"] = [EffectVocab.TARGET_RANGE_WORDS, VocabData.list("EffectVocab", "TARGET_RANGE_WORDS")]
	p["EffectVocab.AREA_SHAPES"] = [EffectVocab.AREA_SHAPES, VocabData.list("EffectVocab", "AREA_SHAPES")]
	p["EffectVocab.AREA_FIELDS"] = [EffectVocab.AREA_FIELDS, VocabData.list("EffectVocab", "AREA_FIELDS")]
	p["EffectVocab.STRIKE_HITS"] = [EffectVocab.STRIKE_HITS, VocabData.list("EffectVocab", "STRIKE_HITS")]
	p["EffectVocab.AREA_ORIGINS"] = [EffectVocab.AREA_ORIGINS, VocabData.list("EffectVocab", "AREA_ORIGINS")]
	p["EffectVocab.AREA_SIZE_WORDS"] = [EffectVocab.AREA_SIZE_WORDS, VocabData.list("EffectVocab", "AREA_SIZE_WORDS")]
	p["EffectVocab.SAVE_STATS"] = [EffectVocab.SAVE_STATS, VocabData.list("EffectVocab", "SAVE_STATS")]
	p["EffectVocab.DURATION_WORDS"] = [EffectVocab.DURATION_WORDS, VocabData.list("EffectVocab", "DURATION_WORDS")]
	p["EffectVocab.SELECTORS"] = [EffectVocab.SELECTORS, VocabData.list("EffectVocab", "SELECTORS")]
	p["EffectVocab.ON_SAVE"] = [EffectVocab.ON_SAVE, VocabData.list("EffectVocab", "ON_SAVE")]
	p["EffectVocab.CRIT_FAIL_MARGIN"] = [EffectVocab.CRIT_FAIL_MARGIN, VocabData.integer("EffectVocab", "CRIT_FAIL_MARGIN")]
	p["EffectVocab.SHARED_FIELDS"] = [EffectVocab.SHARED_FIELDS, VocabData.list("EffectVocab", "SHARED_FIELDS")]
	p["EffectVocab.SCALE_PER"] = [EffectVocab.SCALE_PER, VocabData.list("EffectVocab", "SCALE_PER")]
	p["EffectVocab.SCALE_STATUS_STACK_PREFIX"] = [EffectVocab.SCALE_STATUS_STACK_PREFIX, VocabData.text("EffectVocab", "SCALE_STATUS_STACK_PREFIX")]
	p["EffectVocab.CONDITION_KEYS"] = [EffectVocab.CONDITION_KEYS, VocabData.list("EffectVocab", "CONDITION_KEYS")]
	p["EffectVocab.SPELL_DID"] = [EffectVocab.SPELL_DID, VocabData.list("EffectVocab", "SPELL_DID")]
	p["EffectVocab.WEAPON_KINDS"] = [EffectVocab.WEAPON_KINDS, VocabData.list("EffectVocab", "WEAPON_KINDS")]
	p["EffectVocab.RECENT_ROUNDS"] = [EffectVocab.RECENT_ROUNDS, VocabData.integer("EffectVocab", "RECENT_ROUNDS")]
	p["EffectVocab.TARGET_SIDES"] = [EffectVocab.TARGET_SIDES, VocabData.list("EffectVocab", "TARGET_SIDES")]
	p["EffectVocab.SPELL_SCHOOLS"] = [EffectVocab.SPELL_SCHOOLS, VocabData.list("EffectVocab", "SPELL_SCHOOLS")]
	p["EffectVocab.BORROW_SOURCES"] = [EffectVocab.BORROW_SOURCES, VocabData.list("EffectVocab", "BORROW_SOURCES")]
	p["EffectVocab.BORROW_UNIT_PREFIXES"] = [EffectVocab.BORROW_UNIT_PREFIXES, VocabData.list("EffectVocab", "BORROW_UNIT_PREFIXES")]
	p["EffectVocab.BORROW_FIELDS"] = [EffectVocab.BORROW_FIELDS, VocabData.list("EffectVocab", "BORROW_FIELDS")]
	p["EffectVocab.ROUNDINGS"] = [EffectVocab.ROUNDINGS, VocabData.list("EffectVocab", "ROUNDINGS")]
	p["EffectVocab.CLEARED_BY"] = [EffectVocab.CLEARED_BY, VocabData.list("EffectVocab", "CLEARED_BY")]
	p["EffectVocab.POLARITIES"] = [EffectVocab.POLARITIES, VocabData.list("EffectVocab", "POLARITIES")]
	p["EffectVocab.STATUS_CATEGORIES"] = [EffectVocab.STATUS_CATEGORIES, VocabData.list("EffectVocab", "STATUS_CATEGORIES")]
	p["EffectVocab.ELEMENTAL_CATEGORY_PREFIX"] = [EffectVocab.ELEMENTAL_CATEGORY_PREFIX, VocabData.text("EffectVocab", "ELEMENTAL_CATEGORY_PREFIX")]
	p["EffectVocab.ELEMENTS"] = [EffectVocab.ELEMENTS, VocabData.list("EffectVocab", "ELEMENTS")]
	p["EffectVocab.SCOPES"] = [EffectVocab.SCOPES, VocabData.list("EffectVocab", "SCOPES")]
	p["EffectVocab.DURATION_KINDS"] = [EffectVocab.DURATION_KINDS, VocabData.list("EffectVocab", "DURATION_KINDS")]
	p["EffectVocab.STACKING_MODES"] = [EffectVocab.STACKING_MODES, VocabData.list("EffectVocab", "STACKING_MODES")]
	p["EffectVocab.LASTING_MODES"] = [EffectVocab.LASTING_MODES, VocabData.list("EffectVocab", "LASTING_MODES")]
	p["EffectVocab.INSTANT_NAMESPACES"] = [EffectVocab.INSTANT_NAMESPACES, VocabData.list("EffectVocab", "INSTANT_NAMESPACES")]
	p["EffectVocab.HOLD_MODES"] = [EffectVocab.HOLD_MODES, VocabData.list("EffectVocab", "HOLD_MODES")]
	p["EffectVocab.FLAGS"] = [EffectVocab.FLAGS, VocabData.list("EffectVocab", "FLAGS")]
	p["EffectVocab.IMMUNE_FLAG_PREFIX"] = [EffectVocab.IMMUNE_FLAG_PREFIX, VocabData.text("EffectVocab", "IMMUNE_FLAG_PREFIX")]
	p["EffectVocab.STATUS_TRIGGERS"] = [EffectVocab.STATUS_TRIGGERS, VocabData.list("EffectVocab", "STATUS_TRIGGERS")]
	p["EffectVocab.UPKEEP_RESOURCES"] = [EffectVocab.UPKEEP_RESOURCES, VocabData.list("EffectVocab", "UPKEEP_RESOURCES")]
	p["EffectVocab.UPKEEP_PER"] = [EffectVocab.UPKEEP_PER, VocabData.list("EffectVocab", "UPKEEP_PER")]
	p["EffectVocab.INTERCEPT_TRIGGERS"] = [EffectVocab.INTERCEPT_TRIGGERS, VocabData.list("EffectVocab", "INTERCEPT_TRIGGERS")]
	p["EffectVocab.REACTION_TRIGGERS"] = [EffectVocab.REACTION_TRIGGERS, VocabData.list("EffectVocab", "REACTION_TRIGGERS")]
	p["EffectVocab.REACH_TRIGGERS"] = [EffectVocab.REACH_TRIGGERS, VocabData.list("EffectVocab", "REACH_TRIGGERS")]
	p["EffectVocab.DEFAULT_TRIGGER_LIMIT"] = [EffectVocab.DEFAULT_TRIGGER_LIMIT, VocabData.integer("EffectVocab", "DEFAULT_TRIGGER_LIMIT")]
	p["EffectVocab.TRIGGER_FIELDS"] = [EffectVocab.TRIGGER_FIELDS, VocabData.list("EffectVocab", "TRIGGER_FIELDS")]
	p["EffectVocab.TRIGGER_AROUND"] = [EffectVocab.TRIGGER_AROUND, VocabData.list("EffectVocab", "TRIGGER_AROUND")]
	p["EffectVocab.LIMIT_PER"] = [EffectVocab.LIMIT_PER, VocabData.list("EffectVocab", "LIMIT_PER")]
	p["EffectVocab.PERIODIC_WHEN"] = [EffectVocab.PERIODIC_WHEN, VocabData.list("EffectVocab", "PERIODIC_WHEN")]
	p["EffectVocab.STATUS_FIELDS"] = [EffectVocab.STATUS_FIELDS, VocabData.list("EffectVocab", "STATUS_FIELDS")]
	p["EffectVocab.CURED_BY_KINDS"] = [EffectVocab.CURED_BY_KINDS, VocabData.list("EffectVocab", "CURED_BY_KINDS")]
	p["EffectVocab.LEGACY_STATUS_FIELDS"] = [EffectVocab.LEGACY_STATUS_FIELDS, VocabData.list("EffectVocab", "LEGACY_STATUS_FIELDS")]
	p["EffectVocab.SAVE_WHEN"] = [EffectVocab.SAVE_WHEN, VocabData.list("EffectVocab", "SAVE_WHEN")]
	p["EffectVocab.SPREAD_TO"] = [EffectVocab.SPREAD_TO, VocabData.list("EffectVocab", "SPREAD_TO")]
	p["EffectVocab.SPREAD_WHEN"] = [EffectVocab.SPREAD_WHEN, VocabData.list("EffectVocab", "SPREAD_WHEN")]
	p["EffectVocab.REST_KINDS"] = [EffectVocab.REST_KINDS, VocabData.list("EffectVocab", "REST_KINDS")]
	p["EffectVocab.OP_FIELDS"] = [EffectVocab.OP_FIELDS, VocabData.dict("EffectVocab", "OP_FIELDS")]
	p["EffectVocab.STATUS_ROLES"] = [EffectVocab.STATUS_ROLES, VocabData.list("EffectVocab", "STATUS_ROLES")]
	p["EffectVocab.STATUS_INTO"] = [EffectVocab.STATUS_INTO, VocabData.list("EffectVocab", "STATUS_INTO")]
	p["EffectVocab.STATUS_TRANSFER_FIELDS"] = [EffectVocab.STATUS_TRANSFER_FIELDS, VocabData.list("EffectVocab", "STATUS_TRANSFER_FIELDS")]
	p["EffectVocab.STATUS_CONVERT_FIELDS"] = [EffectVocab.STATUS_CONVERT_FIELDS, VocabData.list("EffectVocab", "STATUS_CONVERT_FIELDS")]
	p["EffectVocab.PICK_ONE_MEMBER_REFUSED"] = [EffectVocab.PICK_ONE_MEMBER_REFUSED, VocabData.list("EffectVocab", "PICK_ONE_MEMBER_REFUSED")]
	p["EffectVocab.BUILT_IN_CREATURE_TAGS"] = [EffectVocab.BUILT_IN_CREATURE_TAGS, VocabData.list("EffectVocab", "BUILT_IN_CREATURE_TAGS")]
	p["EffectVocab.EMITTER_CONDITIONS"] = [EffectVocab.EMITTER_CONDITIONS, VocabData.list("EffectVocab", "EMITTER_CONDITIONS")]
	p["EffectVocab.AURA_FIELDS"] = [EffectVocab.AURA_FIELDS, VocabData.list("EffectVocab", "AURA_FIELDS")]
	p["EffectVocab.ZONE_FIELDS"] = [EffectVocab.ZONE_FIELDS, VocabData.list("EffectVocab", "ZONE_FIELDS")]
	p["EffectVocab.READ_TIME_NAMESPACES"] = [EffectVocab.READ_TIME_NAMESPACES, VocabData.list("EffectVocab", "READ_TIME_NAMESPACES")]
	p["EffectVocab.READ_TIME_MODES"] = [EffectVocab.READ_TIME_MODES, VocabData.list("EffectVocab", "READ_TIME_MODES")]
	p["EffectVocab.PER_TURN_OPS"] = [EffectVocab.PER_TURN_OPS, VocabData.list("EffectVocab", "PER_TURN_OPS")]
	p["EffectVocab.ZONE_SELECTORS"] = [EffectVocab.ZONE_SELECTORS, VocabData.list("EffectVocab", "ZONE_SELECTORS")]
	p["EffectVocab.READ_TIME_BORROWS"] = [EffectVocab.READ_TIME_BORROWS, VocabData.list("EffectVocab", "READ_TIME_BORROWS")]
	p["EffectVocab.DELIVERY_FIELDS"] = [EffectVocab.DELIVERY_FIELDS, VocabData.list("EffectVocab", "DELIVERY_FIELDS")]
	p["EffectVocab.DELIVERY_KINDS"] = [EffectVocab.DELIVERY_KINDS, VocabData.list("EffectVocab", "DELIVERY_KINDS")]
	p["EffectVocab.PROPAGATIONS"] = [EffectVocab.PROPAGATIONS, VocabData.list("EffectVocab", "PROPAGATIONS")]
	p["EffectVocab.ATTACK_PROPAGATIONS"] = [EffectVocab.ATTACK_PROPAGATIONS, VocabData.list("EffectVocab", "ATTACK_PROPAGATIONS")]
	p["EffectVocab.PROPAGATION_FIELDS"] = [EffectVocab.PROPAGATION_FIELDS, VocabData.dict("EffectVocab", "PROPAGATION_FIELDS")]
	p["EffectVocab.PROPAGATION_NUMBERS"] = [EffectVocab.PROPAGATION_NUMBERS, VocabData.dict("EffectVocab", "PROPAGATION_NUMBERS")]
	p["EffectVocab.PROPAGATION_DEFAULTS"] = [EffectVocab.PROPAGATION_DEFAULTS, VocabData.dict("EffectVocab", "PROPAGATION_DEFAULTS")]
	p["EffectVocab.CASCADE_ON"] = [EffectVocab.CASCADE_ON, VocabData.list("EffectVocab", "CASCADE_ON")]
	p["EffectVocab.APPLIES_TO_KEYS"] = [EffectVocab.APPLIES_TO_KEYS, VocabData.list("EffectVocab", "APPLIES_TO_KEYS")]
	p["EffectVocab.APPLIES_TO_STATS"] = [EffectVocab.APPLIES_TO_STATS, VocabData.list("EffectVocab", "APPLIES_TO_STATS")]
	p["EffectVocab.UPGRADE_FIELDS"] = [EffectVocab.UPGRADE_FIELDS, VocabData.list("EffectVocab", "UPGRADE_FIELDS")]
	p["EffectVocab.UNLOCKS"] = [EffectVocab.UNLOCKS, VocabData.list("EffectVocab", "UNLOCKS")]
	p["EffectVocab.UNLOCK_PREFIXES"] = [EffectVocab.UNLOCK_PREFIXES, VocabData.list("EffectVocab", "UNLOCK_PREFIXES")]
	p["EffectVocab.SHEET_CONDITIONS"] = [EffectVocab.SHEET_CONDITIONS, VocabData.list("EffectVocab", "SHEET_CONDITIONS")]
	p["EffectVocab.PERK_FIELDS"] = [EffectVocab.PERK_FIELDS, VocabData.list("EffectVocab", "PERK_FIELDS")]
	p["EffectVocab.PERK_FIGHT_FIELDS"] = [EffectVocab.PERK_FIGHT_FIELDS, VocabData.list("EffectVocab", "PERK_FIGHT_FIELDS")]
	p["EffectVocab.TECHNIQUE_FIELDS"] = [EffectVocab.TECHNIQUE_FIELDS, VocabData.list("EffectVocab", "TECHNIQUE_FIELDS")]
	p["EffectVocab.TECHNIQUE_COSTS"] = [EffectVocab.TECHNIQUE_COSTS, VocabData.list("EffectVocab", "TECHNIQUE_COSTS")]
	p["EffectVocab.TECHNIQUE_USES"] = [EffectVocab.TECHNIQUE_USES, VocabData.list("EffectVocab", "TECHNIQUE_USES")]
	p["EffectVocab.TECHNIQUE_ACTIONS"] = [EffectVocab.TECHNIQUE_ACTIONS, VocabData.list("EffectVocab", "TECHNIQUE_ACTIONS")]
	p["EffectVocab.LEGACY_TRAIT_FIELDS"] = [EffectVocab.LEGACY_TRAIT_FIELDS, VocabData.list("EffectVocab", "LEGACY_TRAIT_FIELDS")]
	p["EffectVocab.ITEM_BASE_FIELDS"] = [EffectVocab.ITEM_BASE_FIELDS, VocabData.list("EffectVocab", "ITEM_BASE_FIELDS")]
	p["EffectVocab.ITEM_FIELDS"] = [EffectVocab.ITEM_FIELDS, VocabData.list("EffectVocab", "ITEM_FIELDS")]
	p["EffectVocab.ITEM_PENDING_FIELDS"] = [EffectVocab.ITEM_PENDING_FIELDS, VocabData.list("EffectVocab", "ITEM_PENDING_FIELDS")]
	p["EffectVocab.LEGACY_ITEM_FIELDS"] = [EffectVocab.LEGACY_ITEM_FIELDS, VocabData.list("EffectVocab", "LEGACY_ITEM_FIELDS")]
	p["EffectVocab.ITEM_TARGETINGS"] = [EffectVocab.ITEM_TARGETINGS, VocabData.list("EffectVocab", "ITEM_TARGETINGS")]
	p["EffectVocab.SPELL_SAVE_FIELDS"] = [EffectVocab.SPELL_SAVE_FIELDS, VocabData.list("EffectVocab", "SPELL_SAVE_FIELDS")]
	p["EffectVocab.ANONYMOUS_STATUS_PREFIXES"] = [EffectVocab.ANONYMOUS_STATUS_PREFIXES, VocabData.list("EffectVocab", "ANONYMOUS_STATUS_PREFIXES")]
	p["Difficulty.WORDS"] = [Difficulty.WORDS, VocabData.list("Difficulty", "WORDS")]
	p["Difficulty.ROLL_DC"] = [Difficulty.ROLL_DC, VocabData.dict("Difficulty", "ROLL_DC")]
	p["Difficulty.SAVE_SHIFT"] = [Difficulty.SAVE_SHIFT, VocabData.dict("Difficulty", "SAVE_SHIFT")]
	p["Difficulty.OLD_WORDS"] = [Difficulty.OLD_WORDS, VocabData.dict("Difficulty", "OLD_WORDS")]
	p["CombatStats.PERK_CONDITIONS"] = [CombatStats.PERK_CONDITIONS, VocabData.list("CombatStats", "PERK_CONDITIONS")]
	p["CombatStats.TERRAIN_CONDITION_PREFIX"] = [CombatStats.TERRAIN_CONDITION_PREFIX, VocabData.text("CombatStats", "TERRAIN_CONDITION_PREFIX")]
	p["CombatStats.DERIVED"] = [CombatStats.DERIVED, VocabData.list("CombatStats", "DERIVED")]
	p["CombatStats.MODIFIABLE"] = [CombatStats.MODIFIABLE, VocabData.list("CombatStats", "MODIFIABLE")]
	p["CombatStats.DATA_KEYWORDS"] = [CombatStats.DATA_KEYWORDS, VocabData.list("CombatStats", "DATA_KEYWORDS")]
	p["SaveSystem.ATTRIBUTES"] = [SaveSystem.ATTRIBUTES, VocabData.list("SaveSystem", "ATTRIBUTES")]
	p["StatusOps.OPS"] = [StatusOps.OPS, VocabData.list("StatusOps", "OPS")]
	p["StatusOps.TAGS"] = [StatusOps.TAGS, VocabData.list("StatusOps", "TAGS")]
	p["Repositioning.MODES"] = [Repositioning.MODES, VocabData.list("Repositioning", "MODES")]
	p["Resurrection.TIERS"] = [Resurrection.TIERS, VocabData.list("Resurrection", "TIERS")]
	p["Resurrection.SCOPES"] = [Resurrection.SCOPES, VocabData.list("Resurrection", "SCOPES")]
	p["PerkSystem.MAGIC_SCHOOLS"] = [PerkSystem.MAGIC_SCHOOLS, VocabData.list("PerkSystem", "MAGIC_SCHOOLS")]
	p["Resistance.AFFLICTIONS"] = [Resistance.AFFLICTIONS, VocabData.list("Resistance", "AFFLICTIONS")]
	p["AuraSystem.AFFECTS"] = [AuraSystem.AFFECTS, VocabData.list("AuraSystem", "AFFECTS")]
	p["Zone.TRIGGERS"] = [Zone.TRIGGERS, VocabData.list("Zone", "TRIGGERS")]
	p["Zone.AFFECTS"] = [Zone.AFFECTS, VocabData.list("Zone", "AFFECTS")]
	p["Zone.DRIFTS"] = [Zone.DRIFTS, VocabData.list("Zone", "DRIFTS")]
	p["Zone.PAIR_ROLES"] = [Zone.PAIR_ROLES, VocabData.list("Zone", "PAIR_ROLES")]
	p["EffectResolver.POSITION_OPS"] = [EffectResolver.POSITION_OPS, VocabData.list("EffectResolver", "POSITION_OPS")]
	p["MapManager.MOB_EFFECTS"] = [MapManager.MOB_EFFECTS, VocabData.list("MapManager", "MOB_EFFECTS")]
	p["MapManager.REVEAL_GROUPS"] = [MapManager.REVEAL_GROUPS, VocabData.dict("MapManager", "REVEAL_GROUPS")]
	p["Ground.TILE_TYPES"] = [Ground.TILE_TYPES, VocabData.list("Ground", "TILE_TYPES")]
	p["Ground.HAZARDS"] = [Ground.HAZARDS, VocabData.list("Ground", "HAZARDS")]
	p["Ground.OBSTACLES"] = [Ground.OBSTACLES, VocabData.list("Ground", "OBSTACLES")]
	p["DamageType.CATEGORIES"] = [DamageType.CATEGORIES, VocabData.list("DamageType", "CATEGORIES")]
	p["DamageType.RESISTANCE_SCOPES"] = [DamageType.RESISTANCE_SCOPES, VocabData.list("DamageType", "RESISTANCE_SCOPES")]
	p["TooltipText.FLAG_LABELS"] = [TooltipText.FLAG_LABELS,
		StatusRules.fill_flag_numbers(VocabData.dict("TooltipText", "FLAG_LABELS"))]
	p["TooltipText.POLARITY_WORDS"] = [TooltipText.POLARITY_WORDS, VocabData.dict("TooltipText", "POLARITY_WORDS")]
	p["TooltipText.TRIGGER_WORDS"] = [TooltipText.TRIGGER_WORDS, VocabData.dict("TooltipText", "TRIGGER_WORDS")]
	p["TooltipText.SOURCE_WORDS"] = [TooltipText.SOURCE_WORDS, VocabData.dict("TooltipText", "SOURCE_WORDS")]
	p["TooltipText.PERIODIC_WORDS"] = [TooltipText.PERIODIC_WORDS, VocabData.dict("TooltipText", "PERIODIC_WORDS")]
	p["TooltipText.STAT_WORDS"] = [TooltipText.STAT_WORDS, VocabData.dict("TooltipText", "STAT_WORDS")]
	p["TooltipText.WORLD_WORDS"] = [TooltipText.WORLD_WORDS, VocabData.dict("TooltipText", "WORLD_WORDS")]
	p["TooltipText.COND_WORDS"] = [TooltipText.COND_WORDS, VocabData.dict("TooltipText", "COND_WORDS")]
	p["TooltipText.SPELL_TARGET_WORDS"] = [TooltipText.SPELL_TARGET_WORDS, VocabData.dict("TooltipText", "SPELL_TARGET_WORDS")]
	p["TooltipText.SELECT_TAG_WORDS"] = [TooltipText.SELECT_TAG_WORDS, VocabData.dict("TooltipText", "SELECT_TAG_WORDS")]
	return p
	# END GENERATED
