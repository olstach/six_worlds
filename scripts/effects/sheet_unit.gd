class_name SheetUnit
extends Node
## A character OFF the battlefield, as a unit the effect language can act on
## (stage 5). It wraps the very character dictionary (party sheet, companion,
## anyone's) and stores nothing of its own: HP, mana and stamina are read and
## written in `derived`, its statuses are the sheet's `statuses` list, its
## holds the sheet's `holds` list, so a save keeps them and a second wrap of
## the same sheet sees the same things.
##
## EffectResolver, CombatManager._apply_status_effect and ValuePaths take it as
## they take a CombatUnit. What differs off the battlefield is in the wrapper:
## it has no grid position (no area, no aura reaches it), and NOTHING DIES
## HERE: take_damage stops at 1 HP, as an event's hp_loss always did.
##
##   SheetUnit.of(character)   the wrapper for this sheet (one per sheet)

## The sheet this wraps (the same dictionary, never a copy).
var character_data: Dictionary = {}
var team: int = 0     # CombatManager.Team.PLAYER unless the sheet says otherwise
var is_dead: bool = false
var is_bleeding_out: bool = false
var active_mantras: Dictionary = {}
var aura_save_passes: Dictionary = {}
var temp_hp: int = 0  # a fight's overheal; there is none on the map

## One wrapper per sheet, found again by identity (is_same), so a hold placed
## through one wrap is the same hold the next sees. Wrappers are kept, never
## freed: a party has a handful of sheets.
static var _wrapped: Array = []


static func of(character: Dictionary) -> SheetUnit:
	for su in _wrapped:
		if is_instance_valid(su) and is_same(su.character_data, character):
			return su
	var unit := SheetUnit.new()
	unit.character_data = character
	unit.team = int(character.get("team", 0))
	if not character.has("statuses"):
		character["statuses"] = []
	if not character.has("holds"):
		character["holds"] = []
	_wrapped.append(unit)
	return unit


var unit_name: String:
	get:
		return str(character_data.get("name", "?"))

var status_effects: Array:
	get:
		if not character_data.has("statuses"):
			character_data["statuses"] = []
		return character_data["statuses"]
	set(value):
		character_data["statuses"] = value

var effect_holds: Array:
	get:
		if not character_data.has("holds"):
			character_data["holds"] = []
		return character_data["holds"]
	set(value):
		character_data["holds"] = value

var current_hp: int:
	get:
		return int(_derived().get("current_hp", max_hp))
	set(value):
		_derived()["current_hp"] = value

var max_hp: int:
	get:
		return int(_derived().get("max_hp", 1))
	set(value):
		_derived()["max_hp"] = value

var current_mana: int:
	get:
		return int(_derived().get("current_mana", max_mana))
	set(value):
		_derived()["current_mana"] = value

var max_mana: int:
	get:
		return int(_derived().get("max_mana", 0))
	set(value):
		_derived()["max_mana"] = value

var current_stamina: int:
	get:
		return int(_derived().get("current_stamina", max_stamina))
	set(value):
		_derived()["current_stamina"] = value

var max_stamina: int:
	get:
		return int(_derived().get("max_stamina", 0))
	set(value):
		_derived()["max_stamina"] = value


func _derived() -> Dictionary:
	if not character_data.has("derived"):
		character_data["derived"] = {}
	return character_data["derived"]


func is_alive() -> bool:
	return true


func has_status(status_name: String) -> bool:
	for entry in status_effects:
		if str(entry.get("status", "")) == status_name:
			return true
	return false


## Off the battlefield nothing dies: HP stops at 1.
func take_damage(amount: int) -> void:
	current_hp = maxi(mini(current_hp, 1), current_hp - maxi(0, amount))


## A heal, with the healing a sheet gets in a fight (healing_pct, and the
## healing_taken multiplier its holds give).
func heal(amount: int) -> void:
	var pct: float = float(_derived().get("healing_pct", 0.0))
	if pct != 0.0:
		amount = int(amount * (1.0 + pct / 100.0))
	var taken: float = ValuePaths.apply_to(self, "stat.healing_taken", 1.0)
	if not is_equal_approx(taken, 1.0):
		amount = int(amount * maxf(0.0, taken))
	current_hp = mini(max_hp, current_hp + maxi(0, amount))


func get_resistance(damage_type: String) -> float:
	return Resistance.total(self, damage_type)
