extends Control
## Overworld - Main game scene that ties together map, events, combat, and character sheet
##
## This is the central hub: the player explores the map, triggers events and combat,
## and can open the character sheet as an overlay.

# Node references
@onready var map_renderer: Node2D = $MapRenderer
@onready var camera: Camera2D = $Camera2D
@onready var realm_label: Label = %RealmLabel
@onready var gold_label: Label = %GoldLabel
@onready var food_label: Label = %FoodLabel
@onready var herbs_label: Label = %HerbsLabel
@onready var scrap_label: Label = %ScrapLabel
@onready var reagents_label: Label = %ReagentsLabel
@onready var terrain_label: Label = %TerrainLabel
@onready var time_label: Label = %TimeLabel
@onready var char_sheet_button: Button = %CharSheetButton
@onready var equipment_button: Button = %EquipmentButton
@onready var party_button: Button = %PartyButton
@onready var spellbook_button: Button = %SpellbookButton
@onready var crafting_button: Button = %CraftingButton
@onready var journal_button: Button = %JournalButton
@onready var rest_button: Button = %RestButton
@onready var toast_label: Label = %ToastLabel

# Event overlay controls (children of EventOverlay CanvasLayer)
@onready var event_dimmer: ColorRect = $EventOverlay/EventDimmer
@onready var event_display: Control = $EventOverlay/EventDisplay

# Character sheet overlay (child of CharSheetOverlay CanvasLayer)
@onready var char_sheet: Control = $CharSheetOverlay/MainMenu

# Shop overlay CanvasLayer (shop_ui instanced dynamically)
@onready var shop_overlay: CanvasLayer = $ShopOverlay

# Toast fade timer
var _toast_timer: float = 0.0
const TOAST_DURATION: float = 3.0

# Cached crafting tiers for alchemy passive step processing
var _alchemy_tiers_cache: Dictionary = {}

# Track overlay state (since CanvasLayer has no .visible)
var _event_open: bool = false
var _char_sheet_open: bool = false
var _shop_open: bool = false
var _main_menu_open: bool = false
var _quest_board_open: bool = false
var _rest_open: bool = false
var _rest_layer: CanvasLayer = null
var _quest_board_instance: Control = null
var _quest_board_layer: CanvasLayer = null

var _log_panel_visible: bool = false
var _log_panel: PanelContainer = null
var _log_list: VBoxContainer = null
var _log_toggle_btn: Button = null

# Main menu overlay (built in code, opened with Esc)
var _main_menu_layer: CanvasLayer = null
var _abandon_btn: Button = null
var _abandon_confirm: bool = false
var _esc_main_panel: PanelContainer = null  # Main panel in the pause menu
var _esc_settings_panel: Control = null     # Settings sub-panel (hidden by default)
var _abandon_timer: float = 0.0

# Track current event object so we can remove it after the event chain completes
var _current_event_object: Dictionary = {}

# Shop instance and pending outcome (for event→shop flow)
var _shop_instance: Control = null
var _pending_shop_outcome: Dictionary = {}
# Set when a location service button is clicked — shop close returns to location panel
# instead of showing a result screen.
var _in_location_mode: bool = false

# Preload shop scene for event→shop flow
var _shop_scene: PackedScene = preload("res://scenes/ui/shop_ui.tscn")


func _ready() -> void:
	# Load the map if not already loaded (first launch or returning from Bardo)
	if MapManager.current_map_id.is_empty():
		# Use current world to determine which map to load
		# Only hell has a map config so far — other realms will fall back to hell_01
		var world = GameState.current_world
		var map_id = world + "_01"
		if not MapManager.load_map(map_id):
			# Fallback to hell if the realm's map doesn't exist yet
			MapManager.load_map("hell_01")

	# Handle return from combat
	if not GameState.pending_event_outcome.is_empty():
		# Returning from event-triggered combat
		var outcome = GameState.pending_event_outcome.duplicate(true)
		GameState.pending_event_outcome = {}

		if not GameState.last_defeated_mob_id.is_empty():
			# Victory — restore event object for cleanup on Continue
			GameState.last_defeated_mob_id = ""
			_current_event_object = GameState.pending_event_object.duplicate(true)
			# Realm boss defeated — unseal the portal to the next realm
			if _current_event_object.get("id", "") == "realm_boss":
				GameState.defeat_boss(GameState.current_world)
				_show_toast("The realm's tyrant has fallen. The way forward is open.")
			# If the combat outcome has an on_victory block, use it instead
			# (e.g. smoking_mirror: defeat the mirror → shop opens with domain spells)
			if "on_victory" in outcome:
				var victory_outcome: Dictionary = outcome["on_victory"].duplicate(true)
				victory_outcome["text"] = victory_outcome.get("text", "") + "\n\n[b][color=#4ade80]VICTORY![/color][/b]"
				outcome = victory_outcome
			else:
				outcome["text"] = outcome.get("text", "") + "\n\n[b][color=#4ade80]VICTORY![/color][/b]"
		else:
			# Defeat — don't restore event object (so it stays on map for retry)
			outcome["text"] = outcome.get("text", "") + "\n\n[b][color=#ef4444]DEFEAT![/color][/b]\nYou retreat from the battle..."
		GameState.pending_event_object = {}

		# Show the event result panel
		_set_event_visible(true)
		event_display.display_outcome(outcome)
		_expire_combat_buffs()
	elif not GameState.last_defeated_mob_id.is_empty():
		# Normal mob combat return — victory, remove defeated mob
		MapManager.remove_mob(GameState.last_defeated_mob_id)
		GameState.last_defeated_mob_id = ""
		MapManager.resume_movement()
		_expire_combat_buffs()
	elif GameState.returning_from_combat:
		# Returning from combat without victory (fled or defeated) — just resume movement
		MapManager.resume_movement()
		_expire_combat_buffs()

	# Clear the combat return flag
	GameState.returning_from_combat = false

	# The pause flag lives in MapManager (an autoload), so it survives scene
	# changes: a pause set before a load, a New Game, a rebirth or a portal
	# would otherwise carry into this fresh map. Arrow-key movement is skipped
	# while paused (a mouse click happened to clear it), which is why the
	# keyboard seemed dead until the first click. Nothing is open yet unless
	# an event result is showing, so settle it here.
	if not _event_open:
		MapManager.resume_movement()

	# Connect MapManager signals for game loop triggers
	MapManager.event_triggered.connect(_on_event_triggered)
	MapManager.mob_combat_triggered.connect(_on_mob_combat_triggered)
	MapManager.mob_event_triggered.connect(_on_mob_event_triggered)
	MapManager.pickup_collected.connect(_on_pickup_collected)
	MapManager.portal_entered.connect(_on_portal_entered)
	MapManager.portal_blocked.connect(_show_toast)
	MapManager.party_moved.connect(_on_party_moved)
	MapManager.party_position_updated.connect(_on_party_position_updated)

	# Connect gold and supply changes for HUD updates
	GameState.gold_changed.connect(_on_gold_changed)
	GameState.supply_changed.connect(_on_supply_changed)

	# Connect day change for lunar calendar effects
	GameState.day_changed.connect(_on_day_changed)

	# Connect discovery signal (hidden finds on ruins/forest/etc.)
	MapManager.discovery_made.connect(_on_discovery_made)

	# Connect event display close signal
	event_display.event_display_closed.connect(_on_event_display_closed)
	event_display.service_requested.connect(_on_location_service_requested)

	# Connect EventManager signals for event→combat, event→shop, and event→quest_board
	EventManager.combat_requested.connect(_on_event_combat_requested)
	EventManager.shop_requested.connect(_on_event_shop_requested)
	EventManager.quest_board_requested.connect(_on_event_quest_board_requested)

	# Connect companion overflow signal to show mastery popup
	CompanionSystem.companion_overflow.connect(_on_companion_overflow)

	# Connect PsychologySystem signals so emotional crises surface as toasts
	if PsychologySystem:
		PsychologySystem.autonomous_event_triggered.connect(_on_psychology_crisis)
		PsychologySystem.emotional_crisis_log.connect(_on_emotional_crisis_log)

	# Traits gained or lost, and relationships crossing a band, are things the
	# player should never have to go looking in the character sheet to discover.
	if TraitSystem:
		TraitSystem.trait_gained.connect(_on_trait_gained)
		TraitSystem.trait_lost.connect(_on_trait_lost)
		TraitSystem.trait_replaced.connect(_on_trait_replaced)
	if RelationshipSystem:
		RelationshipSystem.relationship_changed.connect(_on_relationship_changed)

	# Connect char sheet button and visibility sync
	char_sheet_button.pressed.connect(func(): _open_char_sheet_to_tab(0))
	equipment_button.pressed.connect(func(): _open_char_sheet_to_tab(1))
	party_button.pressed.connect(func(): _open_char_sheet_to_tab(2))
	spellbook_button.pressed.connect(func(): _open_char_sheet_to_tab(3))
	crafting_button.pressed.connect(func(): _open_char_sheet_to_tab(4))
	journal_button.pressed.connect(func(): _open_char_sheet_to_tab(5))
	char_sheet.visibility_changed.connect(_on_char_sheet_visibility_changed)
	char_sheet.overworld_spell_cast.connect(_on_overworld_spell_cast)
	char_sheet.overworld_spell_targeting.connect(_on_overworld_spell_targeting)
	char_sheet.overworld_spell_world_choice.connect(_open_world_picker)
	map_renderer.target_picked.connect(_on_spell_target_picked)
	map_renderer.targeting_cancelled.connect(_on_spell_targeting_cancelled)

	# Ensure overlays start hidden
	_set_event_visible(false)
	_set_char_sheet_visible(false)

	# Build the Esc main menu overlay
	_build_main_menu_panel()
	_build_log_panel()

	# Initialize HUD
	_update_hud()

	# Connect rest button
	rest_button.pressed.connect(_open_rest_panel)

	# Add hover tooltips to supply counter labels
	gold_label.mouse_filter = Control.MOUSE_FILTER_PASS
	gold_label.tooltip_text = "Gold — used for shopping, hiring companions, and bribes"
	food_label.mouse_filter = Control.MOUSE_FILTER_PASS
	food_label.tooltip_text = "Food — consumed when resting. Feeds the party between combats."
	herbs_label.mouse_filter = Control.MOUSE_FILTER_PASS
	herbs_label.tooltip_text = "Herbs — consumed when resting (Camp and Full Rest). Boosts healing recovery."
	scrap_label.mouse_filter = Control.MOUSE_FILTER_PASS
	scrap_label.tooltip_text = "Scrap — raw material for Crafting"
	reagents_label.mouse_filter = Control.MOUSE_FILTER_PASS
	reagents_label.tooltip_text = "Reagents — used for Ritual, Sorcery, and high-level spells"

	# Center camera on party
	_update_camera()

	# Fade in from black when entering this scene
	_fade_in_from_black()


func _process(delta: float) -> void:
	# Update camera to follow party smoothly
	_update_camera(delta)

	# Holding Space keeps waiting, one step per WAIT_REPEAT_INTERVAL
	if _wait_held:
		if Input.is_key_pressed(KEY_SPACE) and _can_wait():
			_wait_repeat_timer -= delta
			if _wait_repeat_timer <= 0.0:
				_wait_repeat_timer = WAIT_REPEAT_INTERVAL
				_do_wait_step()
		else:
			_wait_held = false

	# Fade toast
	if _toast_timer > 0:
		_toast_timer -= delta
		if _toast_timer <= 0:
			toast_label.visible = false
		elif _toast_timer < 1.0:
			toast_label.modulate.a = _toast_timer

	# Abandon run confirmation timeout
	if _abandon_confirm and _abandon_timer > 0:
		_abandon_timer -= delta
		if _abandon_timer <= 0:
			_abandon_confirm = false
			if _abandon_btn:
				_abandon_btn.text = "Abandon Run"


## Waiting with Space: the first step on press, then one step every
## WAIT_REPEAT_INTERVAL while the key stays held (after a short delay, so a
## single tap never counts twice).
const WAIT_HOLD_DELAY := 0.35
const WAIT_REPEAT_INTERVAL := 0.15
var _wait_held: bool = false
var _wait_repeat_timer: float = 0.0


func _can_wait() -> bool:
	return not (_event_open or _shop_open or _quest_board_open
		or _main_menu_open or _char_sheet_open or _rest_open
		or GameState.is_party_wiped)


## Wait action: advance time + tick mobs + tick statuses
func _do_wait_step() -> void:
	GameState.advance_time(GameState.HOURS_PER_STEP)
	MapManager.tick_mobs()
	_tick_overworld_statuses()
	_update_time_label()
	_check_party_death()


## Middle-mouse drag pans the camera. Uses _input (not _unhandled_input) so the
## drag keeps working when the mouse passes over a HUD panel mid-drag.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed and _can_wait():
			_cam_dragging = true
			_cam_drag_start_mouse = event.position
			_cam_drag_start_offset = _cam_offset
		elif not event.pressed:
			_cam_dragging = false
	elif event is InputEventMouseMotion and _cam_dragging:
		_cam_offset = _cam_drag_start_offset + (_cam_drag_start_mouse - event.position)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_C:
				# Character / Stats tab (index 0)
				_open_char_sheet_to_tab(0)
				get_viewport().set_input_as_handled()
			KEY_R:
				# Crafting tab (index 4)
				_open_char_sheet_to_tab(4)
				get_viewport().set_input_as_handled()
			KEY_E:
				# Equipment tab (index 1)
				_open_char_sheet_to_tab(1)
				get_viewport().set_input_as_handled()
			KEY_P:
				# Party tab (index 2)
				_open_char_sheet_to_tab(2)
				get_viewport().set_input_as_handled()
			KEY_S:
				# Spellbook tab (index 3)
				_open_char_sheet_to_tab(3)
				get_viewport().set_input_as_handled()
			KEY_J:
				# Journal tab (index 5)
				_open_char_sheet_to_tab(5)
				get_viewport().set_input_as_handled()
			KEY_L:
				# Message log toggle
				_toggle_log_panel()
				get_viewport().set_input_as_handled()
			KEY_SPACE:
				if not _can_wait():
					return
				# First step happens at once; _process repeats it while Space is held
				_do_wait_step()
				_wait_held = true
				_wait_repeat_timer = WAIT_HOLD_DELAY
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if _world_picker_layer != null:
					_on_world_pick_cancelled()
					get_viewport().set_input_as_handled()
				elif map_renderer.is_targeting():
					map_renderer.cancel_targeting()
					get_viewport().set_input_as_handled()
				elif _rest_open:
					_close_rest_panel()
					get_viewport().set_input_as_handled()
				elif _main_menu_open:
					_close_main_menu()
					get_viewport().set_input_as_handled()
				elif _char_sheet_open:
					_toggle_char_sheet()
					get_viewport().set_input_as_handled()
				elif not _event_open and not _shop_open and not _quest_board_open:
					_open_main_menu()
					get_viewport().set_input_as_handled()


## Free-look camera. The camera follows the party, plus an offset the player
## can push around by holding the mouse at a screen edge or dragging with the
## middle button. The offset snaps back to zero whenever the party takes a
## step (see _on_party_moved), so walking always brings the view home.
const EDGE_SCROLL_MARGIN := 16      # pixels from the window edge that trigger scrolling
const EDGE_SCROLL_SPEED := 900.0    # pixels per second
var _cam_offset: Vector2 = Vector2.ZERO
var _cam_dragging: bool = false
var _cam_drag_start_mouse: Vector2 = Vector2.ZERO
var _cam_drag_start_offset: Vector2 = Vector2.ZERO


func _update_camera(delta: float = 0.0) -> void:
	var old_offset := _cam_offset
	# Edge scrolling only while the map itself is what the player is looking at
	var map_has_focus := not (_event_open or _shop_open or _main_menu_open
		or _char_sheet_open or _quest_board_open or _rest_open)
	if map_has_focus and not _cam_dragging and delta > 0.0:
		_cam_offset += _edge_scroll_direction() * EDGE_SCROLL_SPEED * delta
	# party_world_position is already tile center (from _tile_to_world), no extra offset
	var ts: float = MapManager.tile_size
	var map_px := Vector2(MapManager.map_size) * ts
	var target: Vector2 = MapManager.party_world_position + _cam_offset
	target = target.clamp(Vector2.ZERO, map_px)
	# Keep the offset honest when the clamp stopped it, so scrolling back
	# away from a map edge responds immediately instead of "unwinding" first.
	_cam_offset = target - MapManager.party_world_position
	camera.position = target
	if _cam_offset != old_offset:
		map_renderer.queue_redraw()   # visible tile range changed


## Returns a direction vector (-1..1 per axis) when the mouse sits at a window edge.
func _edge_scroll_direction() -> Vector2:
	# Ignore the mouse when the window isn't focused (e.g. alt-tabbed away)
	if not get_window().has_focus():
		return Vector2.ZERO
	var rect := get_viewport().get_visible_rect()
	var mouse := get_viewport().get_mouse_position()
	if not rect.has_point(mouse):
		return Vector2.ZERO
	var dir := Vector2.ZERO
	if mouse.x < rect.position.x + EDGE_SCROLL_MARGIN: dir.x = -1.0
	elif mouse.x > rect.end.x - EDGE_SCROLL_MARGIN: dir.x = 1.0
	if mouse.y < rect.position.y + EDGE_SCROLL_MARGIN: dir.y = -1.0
	elif mouse.y > rect.end.y - EDGE_SCROLL_MARGIN: dir.y = 1.0
	return dir


func _update_hud() -> void:
	var world_data = GameState.WORLDS.get(GameState.current_world, {})
	var map_name = MapManager.current_map_id.replace("_", " ").capitalize()
	realm_label.text = world_data.get("name", "Unknown") + " - " + map_name
	gold_label.text = "Gold: " + str(GameState.gold)
	food_label.text = "Food: " + str(GameState.food)
	herbs_label.text = "Herbs: " + str(GameState.herbs)
	scrap_label.text = "Scrap: " + str(GameState.scrap)
	reagents_label.text = "Reagents: " + str(GameState.reagents)
	_update_terrain_label()
	_update_time_label()


func _update_terrain_label() -> void:
	var terrain_name = MapManager.get_terrain_name(MapManager.party_position)
	var speed = MapManager.get_terrain_speed(MapManager.party_position)
	var speed_text = ""
	if speed >= 2.0:
		speed_text = " (Fast)"
	elif speed >= 1.25:
		speed_text = " (Quick)"
	elif speed == 1.0:
		speed_text = ""
	elif speed > 0:
		speed_text = " (Slow)"
	else:
		speed_text = " (Blocked)"
	terrain_label.text = terrain_name + speed_text


func _update_time_label() -> void:
	time_label.text = "%s\n%s" % [GameState.get_lunar_day_label(), GameState.get_time_of_day_label()]


# ============================================
# OVERLAY VISIBILITY HELPERS
# ============================================

func _set_event_visible(show: bool) -> void:
	_event_open = show
	event_dimmer.visible = show
	event_display.visible = show


func _set_char_sheet_visible(show: bool) -> void:
	_char_sheet_open = show
	char_sheet.visible = show


# ============================================
# EVENT HANDLING
# ============================================

func _on_event_triggered(event_id: String, object: Dictionary) -> void:
	_current_event_object = object
	MapManager.pause_movement()
	_record_healing_location(event_id, object)
	_set_event_visible(true)
	event_display.show_event(event_id, object.get("id", ""), object.get("one_time", false))


## Remember healing-flavored locations (safe camps, shops/towns/teahouses) so
## Cloud Gate can teleport the party back to the most recent one.
func _record_healing_location(event_id: String, object: Dictionary) -> void:
	var ev: Dictionary = EventManager.event_database.get(event_id, {})
	if ev.is_empty():
		return
	var is_healing: bool = ev.get("safe_camp", false)
	if not is_healing:
		for ch in ev.get("choices", []):
			if ch.get("outcome", {}).get("type", "") == "shop":
				is_healing = true
				break
	if is_healing:
		var pos: Vector2i = object.get("position", MapManager.party_position)
		GameState.last_healing_location = {
			"map_id": MapManager.current_map_id,
			"x": pos.x, "y": pos.y,
			"name": object.get("name", ev.get("title", "sanctuary")),
		}


func _on_mob_event_triggered(_mob: Dictionary) -> void:
	# Event display is handled by _on_event_triggered (MapManager emits both signals
	# for friendly mobs). This handler exists for future mob-specific logic.
	pass


func _on_event_display_closed() -> void:
	_in_location_mode = false
	_set_event_visible(false)
	# Remove the source of the event after the chain completes
	if not _current_event_object.is_empty():
		var obj_id = _current_event_object.get("id", "")
		if not obj_id.is_empty():
			if _current_event_object.has("attitude"):
				# It's a mob (has attitude field) - remove it from the map
				MapManager.remove_mob(obj_id)
			elif _current_event_object.get("one_time", false):
				# It's a one-time event object - mark as collected
				MapManager.collected_objects.append(obj_id)
				var obj_pos = _current_event_object.get("position", Vector2i(-1, -1))
				if obj_pos in MapManager.objects:
					MapManager.objects.erase(obj_pos)
		_current_event_object = {}
	SaveManager.autosave()
	MapManager.resume_movement()


# ============================================
# COMBAT HANDLING
# ============================================

func _on_mob_combat_triggered(mob: Dictionary) -> void:
	MapManager.pause_movement()
	GameState.pending_combat_mob = mob.duplicate(true)
	GameState.last_defeated_mob_id = mob.get("id", "")
	# Capture overworld terrain context for battle map generation
	GameState.combat_terrain_context = _sample_terrain_context(
		mob.get("position", MapManager.party_position))
	get_tree().change_scene_to_file("res://scenes/combat/combat_arena.tscn")


## Event outcome triggered combat — store state and transition to combat_arena
func _on_event_combat_requested(enemy_group: String, outcome: Dictionary) -> void:
	# Store event state to survive scene change
	GameState.pending_event_outcome = outcome.duplicate(true)
	GameState.pending_event_object = _current_event_object.duplicate(true)

	# Build a combat mob dict from the event outcome
	var combat_mob = {
		"id": _current_event_object.get("id", "event_combat"),
		"name": enemy_group.replace("_", " ").capitalize(),
		"data": {"enemy_group": enemy_group, "difficulty": outcome.get("difficulty", "normal")}
	}

	# Use last_defeated_mob_id as victory flag (combat_arena clears it on defeat)
	GameState.pending_combat_mob = combat_mob
	GameState.last_defeated_mob_id = combat_mob.id
	# Capture overworld terrain context for battle map generation
	GameState.combat_terrain_context = _sample_terrain_context(MapManager.party_position)

	# Close event overlay and transition to combat
	_set_event_visible(false)
	_current_event_object = {}
	get_tree().change_scene_to_file("res://scenes/combat/combat_arena.tscn")


## Event outcome triggered shop — open shop as overlay
func _on_event_shop_requested(shop_id: String, outcome: Dictionary) -> void:
	_pending_shop_outcome = outcome.duplicate(true)
	_in_location_mode = false
	_open_shop_overlay(shop_id)


## Location service button clicked — open that service's shop, then return to location panel
func _on_location_service_requested(shop_id: String) -> void:
	_in_location_mode = true
	_pending_shop_outcome = {}
	_open_shop_overlay(shop_id)


## Shared helper: instance the shop_ui scene and open a shop by ID.
## Called from both the event→shop flow and the location service flow.
func _open_shop_overlay(shop_id: String) -> void:
	event_display.visible = false
	_shop_instance = _shop_scene.instantiate()
	shop_overlay.add_child(_shop_instance)
	_shop_instance.shop_closed.connect(_on_event_shop_closed)
	_shop_open = true

	var loc_data: Dictionary = _current_event_object.get("data", {}).duplicate()
	loc_data["_object_id"] = _current_event_object.get("id", "")
	if not _shop_instance.open_shop_by_id(shop_id, loc_data):
		print("Shop '%s' not found, closing shop overlay" % shop_id)
		_on_event_shop_closed()


## Shop closed:
##   - In location mode: restore the location panel so the player can browse other services.
##   - In event mode: show the event result panel with Continue button as usual.
func _on_event_shop_closed() -> void:
	if _shop_instance:
		_shop_instance.queue_free()
		_shop_instance = null
	_shop_open = false

	# Clear any event-set price multiplier so it doesn't bleed into subsequent shops
	GameState.set_flag("event_shop_price_multiplier", 1.0)

	event_display.visible = true
	if _in_location_mode:
		# Return to location panel — player can browse other services or Leave
		event_display.restore_location_panel()
	else:
		# Normal event→shop flow: show result panel with Continue button
		event_display.display_outcome(_pending_shop_outcome)
		_pending_shop_outcome = {}


## Event outcome triggered quest board — open quest board as overlay
func _on_event_quest_board_requested(realm: String, outcome: Dictionary) -> void:
	# Hide event display while board is open
	if is_instance_valid(event_display):
		event_display.visible = false

	if not is_instance_valid(_quest_board_instance):
		var board_script := load("res://scripts/ui/quest_board.gd")
		_quest_board_instance = board_script.new()
		# Add to a CanvasLayer above events (z=25, same as shop)
		var board_layer := CanvasLayer.new()
		board_layer.layer = 25
		board_layer.add_child(_quest_board_instance)
		add_child(board_layer)
		_quest_board_layer = board_layer

	_quest_board_open = true
	# Disconnect before reconnect to avoid duplicate callbacks
	if _quest_board_instance.quest_board_closed.is_connected(_on_quest_board_closed_wrapper):
		_quest_board_instance.quest_board_closed.disconnect(_on_quest_board_closed_wrapper)
	_quest_board_instance.quest_board_closed.connect(_on_quest_board_closed_wrapper.bind(outcome), CONNECT_ONE_SHOT)
	_quest_board_instance.show_board(realm)


func _on_quest_board_closed_wrapper(outcome: Dictionary) -> void:
	_quest_board_open = false
	if is_instance_valid(_quest_board_layer):
		_quest_board_layer.queue_free()
		_quest_board_layer = null
		_quest_board_instance = null
	# Show event result panel (outcome text if any)
	if is_instance_valid(event_display):
		event_display.visible = true
		event_display.display_outcome(outcome)


## Show a popup when a companion's build_weights are all maxed out (overflow mode).
func _on_companion_overflow(companion: Dictionary) -> void:
	var companion_name: String = companion.get("name", "Your companion")
	var dialog := AcceptDialog.new()
	dialog.title = "Mastery Achieved"
	dialog.dialog_text = "%s has mastered their calling.\nYou can direct their growth, or let them find their own way." % companion_name
	add_child(dialog)
	dialog.popup_centered()
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)


# ============================================
# PICKUP HANDLING
# ============================================

func _on_pickup_collected(obj: Dictionary, rewards: Array) -> void:
	# Flavor text first (if the pickup has a message/description)
	var flavor: String = obj.get("data", {}).get("message", obj.get("message", ""))

	var parts: Array[String] = []
	for reward in rewards:
		var rtype: String = reward.get("type", "")
		var rval = reward.get("value", 0)
		match rtype:
			"gold":
				parts.append("+" + str(rval) + " gold")
			"xp":
				parts.append("+%d XP" % int(rval))
			"heal":
				parts.append("Healed " + str(int(rval)) + "%")
			"mana":
				parts.append("Mana +" + str(int(rval)) + "%")
			"item":
				parts.append(str(rval).replace("_", " ").capitalize())
			"item_random", "item_random_scaled":
				var chosen: String = reward.get("chosen", "")
				if chosen != "":
					parts.append(chosen.replace("_", " ").capitalize())
			"buff":
				if rval is Dictionary:
					var stat: String = rval.get("stat", "")
					var amount = rval.get("amount", 0)
					var combats: int = rval.get("combats_remaining", 1)
					var duration_str: String = "(permanent)" if combats == -1 \
						else ("(%d battle)" % combats if combats == 1 else "(%d battles)" % combats)
					var sign: String = "+" if amount >= 0 else ""
					parts.append("%s%s %s %s" % [sign, str(int(amount)), _buff_stat_label(stat), duration_str])
			"food":
				parts.append("+%d food" % int(rval))
			"damage":
				parts.append("-%d HP (cursed!)" % int(rval))
			"cleanse":
				parts.append("Statuses cleared")
			"spell":
				var spell_id: String = reward.get("chosen_spell", "")
				if not spell_id.is_empty():
					var spell_data = CharacterSystem.get_spell_database().get(spell_id, {})
					var spell_name: String = spell_data.get("name", spell_id.replace("_", " ").capitalize())
					parts.append("Learned: " + spell_name)
				else:
					parts.append("(spell already known)")
			_:
				pass  # karma and other silent rewards don't show in toast

	# Play a contextual pickup sound based on what was found
	var is_cursed := rewards.any(func(r): return r.get("type", "") == "damage")
	if is_cursed:
		AudioManager.play("pickup_cursed")
	elif rewards.any(func(r): return r.get("type", "") in ["item", "item_random", "item_random_scaled"]):
		AudioManager.play("pickup_item")
	elif rewards.any(func(r): return r.get("type", "") == "gold"):
		AudioManager.play("pickup_gold")
	elif rewards.any(func(r): return r.get("type", "") == "buff"):
		AudioManager.play("pickup_buff")

	var msg: String = obj.get("name", "Pickup")
	if not flavor.is_empty():
		msg += "\n" + flavor
	if parts.size() > 0:
		msg += "\n" + ", ".join(parts)
	_show_toast(msg)
	gold_label.text = "Gold: " + str(GameState.gold)


## Translate a buff stat key to a short human-readable label for the toast.
func _buff_stat_label(stat: String) -> String:
	match stat:
		"strength": return "STR"
		"constitution": return "CON"
		"finesse": return "FIN"
		"focus": return "FOC"
		"awareness": return "AWA"
		"charm": return "CHA"
		"luck": return "LCK"
		"fire_resistance": return "Fire Resist"
		"spellpower_fire": return "Fire Spellpower"
		"initiative": return "Initiative"
		"loot_chance_pct": return "Loot Chance"
		"xp_gain_pct": return "XP Gain"
		_: return stat.replace("_", " ").capitalize()


## Fade in from black on scene enter — covers abrupt pop-in.
func _fade_and_goto(scene_path: String) -> void:
	var overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.modulate.a = 0.0
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = 100
	add_child(overlay)
	var tween = create_tween()
	tween.tween_property(overlay, "modulate:a", 1.0, 0.5)
	tween.tween_callback(func(): get_tree().change_scene_to_file(scene_path))


func _fade_in_from_black() -> void:
	var overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 100
	add_child(overlay)
	var tween = create_tween()
	tween.tween_property(overlay, "modulate:a", 0.0, 0.5)
	tween.tween_callback(overlay.queue_free)


## Decrement combat-duration map buffs and re-derive party stats.
## Called after every combat resolves (win, loss, or flee).
func _expire_combat_buffs() -> void:
	if GameState.active_map_buffs.is_empty():
		return
	GameState.decrement_combat_buffs()
	for char in CharacterSystem.get_party():
		CharacterSystem.update_derived_stats(char)


# ============================================
# PORTAL HANDLING
# ============================================

func _on_portal_entered(destination: Dictionary) -> void:
	var dest_map = destination.get("destination_map", "")
	if dest_map.is_empty():
		_show_toast("Portal leads nowhere...")
		return
	MapManager.pause_movement()
	# Fade to black, load the new realm while fully dark, then fade back out
	var overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.modulate.a = 0.0
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = 200
	add_child(overlay)
	var tween = create_tween()
	tween.tween_property(overlay, "modulate:a", 1.0, 0.4)
	tween.tween_callback(func():
		MapManager.load_map(dest_map)
		_update_hud()
		MapManager.resume_movement()   # paused above for the fade
	)
	tween.tween_interval(0.1)  # One frame of breathing room after load
	tween.tween_property(overlay, "modulate:a", 0.0, 0.5)
	tween.tween_callback(overlay.queue_free)


# ============================================
# CHARACTER SHEET
# ============================================

func _toggle_char_sheet() -> void:
	_set_char_sheet_visible(not _char_sheet_open)
	if _char_sheet_open:
		MapManager.pause_movement()
	else:
		if not _event_open:
			MapManager.resume_movement()


## Open the character sheet to a specific tab. If already on that tab, toggle closed.
func _open_char_sheet_to_tab(tab_idx: int) -> void:
	AudioManager.play("ui_click")
	if _char_sheet_open and char_sheet.get_current_tab() == tab_idx:
		# Same tab — toggle closed
		_toggle_char_sheet()
	else:
		char_sheet.open_to_tab(tab_idx)
		if not _char_sheet_open:
			_toggle_char_sheet()


func _on_char_sheet_visibility_changed() -> void:
	# Sync state if main_menu hides itself (e.g. via ESC in its own _input)
	if not char_sheet.visible and _char_sheet_open:
		_char_sheet_open = false
		if not _event_open:
			MapManager.resume_movement()


# ============================================
# HUD UPDATES
# ============================================

func _on_party_moved(_from: Vector2i, _to: Vector2i) -> void:
	_cam_offset = Vector2.ZERO   # walking brings a scrolled camera back to the party
	GameState.advance_time(GameState.HOURS_PER_STEP)
	_update_terrain_label()
	_tick_overworld_statuses()
	_tick_planar_excursion()
	_update_time_label()
	_tick_supply_step()
	_check_party_death()


## Check if all party members have died from status damage or other sources.
## If so, transition to the Bardo death screen.
func _check_party_death() -> void:
	var party := CharacterSystem.get_party()
	if party.is_empty():
		return
	var any_alive := false
	for char in party:
		var hp: int = char.get("derived", {}).get("current_hp", 1)
		if hp > 0:
			any_alive = true
			break
	if not any_alive:
		GameState.is_party_wiped = true
		_show_toast("Your party has perished...")
		await get_tree().create_timer(1.5).timeout
		_fade_and_goto("res://scenes/ui/bardo_screen.tscn")


## Apply one tick of any persisting DoT statuses (Poison, Bleed, Burn, etc.)
## Called once per step. Removes expired statuses. Shows a toast per damage tick.
func _tick_overworld_statuses() -> void:
	# The rule and the arithmetic live in StatusOps, which mutates party data
	# and is testable without a scene. This shows the results.
	var lines: Array[String] = StatusOps.tick_overworld(
		CharacterSystem.get_party(), CombatManager.get_all_status_definitions())
	for line in lines:
		_show_toast(line)


## Process one step's worth of supply consumption and passive effects.
## Called from _on_party_moved after status ticks.
## Food and herbs are no longer consumed per step — they are consumed only at rest.
func _tick_supply_step() -> void:
	var party := CharacterSystem.get_party()
	if party.is_empty():
		return

	var best_logistics := 0
	var best_smithing  := 0
	var best_alchemy   := 0

	for char in party:
		# Effective levels, so a boost or a drain counts here as everywhere.
		best_logistics = maxi(best_logistics, CharacterSystem.get_effective_skill_level(char, "logistics"))
		best_smithing  = maxi(best_smithing,  CharacterSystem.get_effective_skill_level(char, "smithing"))
		best_alchemy   = maxi(best_alchemy,   CharacterSystem.get_effective_skill_level(char, "alchemy"))

	# --- Scrap: Smithing passive repair ---
	GameState.process_scrap_step(best_smithing, best_logistics)

	# PLAYTEST: move to camp-only? Passive alchemy step brewing disabled for now.
	# Re-enable by uncommenting the block below and running playtests.
	# if best_alchemy > 0:
	# 	var unlocked := _get_unlocked_alchemy_items(party)
	# 	if not unlocked.is_empty():
	# 		var brewed: String = GameState.process_alchemy_step(best_alchemy, best_logistics, unlocked)
	# 		if not brewed.is_empty():
	# 			ItemSystem.add_to_inventory(brewed)
	# 			var item_data := ItemSystem.get_item(brewed)
	# 			_show_toast("Alchemy: brewed %s!" % item_data.get("name", brewed))


## Build the list of item IDs any party member can brew based on their perks.
## Loads and caches the alchemy_crafting_tiers table from supplies.json.
func _get_unlocked_alchemy_items(party: Array) -> Array:
	if _alchemy_tiers_cache.is_empty():
		var path := "res://resources/data/supplies.json"
		if FileAccess.file_exists(path):
			var file := FileAccess.open(path, FileAccess.READ)
			var json := JSON.new()
			if json.parse(file.get_as_text()) == OK:
				_alchemy_tiers_cache = json.get_data().get("alchemy_crafting_tiers", {})
			file.close()

	var unlocked: Array[String] = []
	for category in _alchemy_tiers_cache:
		var cat_data: Dictionary = _alchemy_tiers_cache[category]
		for tier_key in ["tier_1", "tier_2", "tier_3"]:
			var tier: Dictionary = cat_data.get(tier_key, {})
			if tier.is_empty():
				continue
			var required_perk: String = tier.get("perk", "")
			var any_has_perk := false
			for char in party:
				if PerkSystem.has_perk(char, required_perk):
					any_has_perk = true
					break
			if any_has_perk:
				for item_id in tier.get("items", []):
					unlocked.append(str(item_id))
	return unlocked


## Hook for rest perks — called for each character after healing/decay.
func _process_rest_perks(character: Dictionary, _tier: int) -> void:
	# Lucid Rest (Yoga 7): accumulate mantra at half Yoga level during any rest
	if PerkSystem.has_perk(character, "lucid_rest"):
		var yoga_level := CharacterSystem.get_effective_skill_level(character, "yoga")
		var increment := maxi(1, yoga_level / 2)
		character["mantra_count"] = int(character.get("mantra_count", 0)) + increment


## Restore durability on all equipped items for all party members by the given fraction.
## Only works on runtime items (generated weapons/armor) that track durability.
func _restore_party_durability(restore_pct: float) -> void:
	var party := CharacterSystem.get_party()
	var armor_slots: Array[String] = ["head", "chest", "hand_l", "hand_r", "legs", "feet"]
	for char in party:
		var equipment: Dictionary = char.get("equipment", {})
		# Armor slots
		for slot in armor_slots:
			var item_id: String = equipment.get(slot, "")
			if item_id.is_empty():
				continue
			var item_data: Dictionary = ItemSystem.get_item(item_id)
			var max_dur: int = int(item_data.get("max_durability", 0))
			if max_dur <= 0:
				continue
			var cur_dur: int = int(item_data.get("durability", max_dur))
			var restored: int = mini(max_dur, cur_dur + maxi(1, int(max_dur * restore_pct)))
			ItemSystem.update_item_durability(item_id, restored)
		# Weapon sets
		for set_key in ["weapon_set_1", "weapon_set_2"]:
			var ws: Dictionary = equipment.get(set_key, {})
			for sub in ["main", "off"]:
				var item_id: String = ws.get(sub, "")
				if item_id.is_empty():
					continue
				var item_data: Dictionary = ItemSystem.get_item(item_id)
				var max_dur: int = int(item_data.get("max_durability", 0))
				if max_dur <= 0:
					continue
				var cur_dur: int = int(item_data.get("durability", max_dur))
				var restored: int = mini(max_dur, cur_dur + maxi(1, int(max_dur * restore_pct)))
				ItemSystem.update_item_durability(item_id, restored)


## Opens the rest popup — Stage 1: pick rest tier.
## Quick Rest executes directly; Camp and Full Rest open the activity panel.
func _open_rest_panel() -> void:
	if _rest_open or _event_open or _shop_open or _quest_board_open or _main_menu_open or _char_sheet_open:
		return

	# Block rest when a hostile mob is standing adjacent (unless at a safe camp)
	if not _check_is_safe_camp() and _has_adjacent_mob():
		_show_toast("Cannot rest — enemies are too close!")
		return

	_rest_open = true
	rest_button.disabled = true

	var party      := CharacterSystem.get_party()
	var party_size := party.size()
	var is_safe    := _check_is_safe_camp()

	var best_logistics := 0
	var best_smithing  := 0
	for char in party:
		best_logistics = maxi(best_logistics, CharacterSystem.get_effective_skill_level(char, "logistics"))
		best_smithing  = maxi(best_smithing,  CharacterSystem.get_effective_skill_level(char, "smithing"))

	var food_discount:      int = best_logistics / 3
	var herb_scrap_discount: int = best_logistics / 4

	# Insatiable eats half again as much, so the party's food bill is counted
	# in MOUTHS rather than heads. The trait said "consume 50% more food per
	# meal and rest" in a `todo` key and nothing read it.
	var mouths: float = 0.0
	for char in party:
		mouths += TraitSystem.food_multiplier(char) if TraitSystem else 1.0

	# Per-tier costs
	var food_costs:  Array[int] = [
		maxi(1, int(ceil(maxi(1, 2 - food_discount) * mouths))),
		maxi(1, int(ceil(maxi(1, 4 - food_discount) * mouths))),
		maxi(1, int(ceil(maxi(1, 6 - food_discount) * mouths))),
	]
	var herbs_costs: Array[int] = [0, maxi(0, 2 - herb_scrap_discount), maxi(0, 4 - herb_scrap_discount)]
	var scrap_costs: Array[int] = [
		0,
		maxi(0, 2 - herb_scrap_discount) + (best_smithing / 3),
		maxi(0, 4 - herb_scrap_discount) + (best_smithing / 3),
	]
	if is_safe:
		food_costs  = [0, 0, 0]   # safe camps provide food and shelter
		herbs_costs = herbs_costs  # herbs/scrap still used for recovery quality
		scrap_costs = scrap_costs

	var tier_names:    Array[String] = ["Quick Rest", "Camp", "Full Rest"]
	var tier_slots:    Array[String] = ["(no activities)", "(1 activity)", "(2 activities)"]
	var tier_restores: Array[String] = ["40% HP/Mana/Stamina", "70% HP/Mana/Stamina", "Full HP/Mana/Stamina"]
	var tier_pressure: Array[String] = ["+20 pressure decay", "+40 pressure decay", "Full pressure reset"]

	_rest_layer = CanvasLayer.new()
	_rest_layer.layer = 28
	add_child(_rest_layer)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0, 0, 0, 0.6)
	_rest_layer.add_child(dimmer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rest_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	panel.add_theme_stylebox_override("panel", UIStyle.make_stylebox(Color(0.3, 0.45, 0.35), 2, 10, 28, 0.9))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "REST" + (" (Safe Camp)" if is_safe else "")
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.65, 0.9, 0.65))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	vbox.add_child(HSeparator.new())

	for i in range(3):
		var tier: int = i + 1
		var can_afford: bool = GameState.food >= food_costs[i]
		if tier >= 2:
			can_afford = can_afford and GameState.herbs >= herbs_costs[i] and GameState.scrap >= scrap_costs[i]

		var cost_parts: Array[String] = []
		if food_costs[i] > 0:
			cost_parts.append("Food: %d" % food_costs[i])
		elif is_safe:
			cost_parts.append("Food: free")
		if tier >= 2:
			cost_parts.append("Herbs: %d" % herbs_costs[i])
			cost_parts.append("Scrap: %d" % scrap_costs[i])
		var cost_str := " | ".join(cost_parts) if cost_parts else "No cost"

		var tier_btn := Button.new()
		tier_btn.text = "%s  %s\n%s\n%s  |  %s" % [
			tier_names[i], tier_slots[i], cost_str, tier_restores[i], tier_pressure[i]
		]
		tier_btn.custom_minimum_size = Vector2(0, 70)
		tier_btn.add_theme_font_size_override("font_size", 13)
		tier_btn.disabled = not can_afford
		if can_afford:
			tier_btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.25, 0.5, 0.3), 1, 6, 10))
			tier_btn.add_theme_stylebox_override("hover",  UIStyle.make_stylebox(Color(0.35, 0.65, 0.4), 1, 6, 10))
			if tier == 1:
				# Capture loop vars by value; lambda avoids typed-array coercion issues with bind()
				var _t := tier; var _fc := food_costs[i]; var _hc := herbs_costs[i]; var _sc := scrap_costs[i]
				tier_btn.pressed.connect(func():
					var acts: Array[String] = []
					_confirm_rest(_t, _fc, _hc, _sc, acts))
			else:
				tier_btn.pressed.connect(_open_activity_panel.bind(
					tier, food_costs[i], herbs_costs[i], scrap_costs[i], is_safe))
		else:
			tier_btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.3, 0.3, 0.3), 1, 6, 10))
			tier_btn.tooltip_text = "Cannot afford this rest tier"
		vbox.add_child(tier_btn)

	vbox.add_child(HSeparator.new())
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel  [Esc]"
	cancel_btn.custom_minimum_size = Vector2(0, 40)
	cancel_btn.pressed.connect(_close_rest_panel)
	vbox.add_child(cancel_btn)


## Returns true if any mob occupies a tile adjacent (8-directional) to the party.
func _has_adjacent_mob() -> bool:
	var pos := MapManager.party_position
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			if not MapManager.get_mob_at(pos + Vector2i(dx, dy)).is_empty():
				return true
	return false


## Returns true if the current tile is a safe camp (teahouse, gompa, etc.).
## Suppress/enhance activity lists from the current tile's location event, if any.
## Returns {"suppress": Array, "enhance": Array}.
func _get_location_camp_lists() -> Dictionary:
	var obj := MapManager.get_object_at(MapManager.party_position)
	if not obj.is_empty():
		# Event id lives in obj.data for map objects (top-level fallback for mobs)
		var event_id: String = obj.get("data", {}).get("event_id", obj.get("event_id", ""))
		if not event_id.is_empty():
			var ev: Dictionary = EventManager.event_database.get(event_id, {})
			return {
				"suppress": ev.get("suppress_activities", []),
				"enhance": ev.get("enhance_activities", []),
			}
	return {"suppress": [], "enhance": []}


func _check_is_safe_camp() -> bool:
	var obj := MapManager.get_object_at(MapManager.party_position)
	if obj.is_empty():
		return false
	var event_id: String = obj.get("event_id", "")
	if event_id.is_empty():
		return false
	var event: Dictionary = EventManager.event_database.get(event_id, {})
	return event.get("safe_camp", false)


## Stage 2 of rest panel — choose camp activities.
## Called for Camp (1 slot) and Full Rest (2 slots).
func _open_activity_panel(tier: int, food_cost: int, herbs_cost: int, scrap_cost: int, is_safe: bool) -> void:
	# Clear existing layer content and rebuild
	if is_instance_valid(_rest_layer):
		_rest_layer.queue_free()
		_rest_layer = null

	_rest_layer = CanvasLayer.new()
	_rest_layer.layer = 28
	add_child(_rest_layer)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0, 0, 0, 0.6)
	_rest_layer.add_child(dimmer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rest_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 0)
	panel.add_theme_stylebox_override("panel", UIStyle.make_stylebox(Color(0.28, 0.42, 0.32), 2, 10, 28, 0.92))
	center.add_child(panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 8)
	panel.add_child(outer_vbox)

	var tier_names := ["", "Quick Rest", "Camp", "Full Rest"]
	var max_slots  := tier - 1  # Camp=1, Full=2

	var hdr := Label.new()
	hdr.text = "%s — Choose up to %d activit%s" % [tier_names[tier], max_slots, "y" if max_slots == 1 else "ies"]
	hdr.add_theme_font_size_override("font_size", 16)
	hdr.add_theme_color_override("font_color", Color(0.65, 0.9, 0.65))
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(hdr)
	outer_vbox.add_child(HSeparator.new())

	var party     := CharacterSystem.get_party()
	# Read location-specific suppress/enhance lists from the safe camp event dict
	var _loc_lists := _get_location_camp_lists()
	var available := CampSystem.get_available_activities(party, tier, is_safe,
			_loc_lists.get("suppress", []), _loc_lists.get("enhance", []))

	# Track selection
	var selected_ids: Array[String] = []
	var activity_buttons: Dictionary = {}  # id → Button

	# Scrollable activity list
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 340)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer_vbox.add_child(scroll)

	var act_vbox := VBoxContainer.new()
	act_vbox.add_theme_constant_override("separation", 6)
	act_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(act_vbox)

	var current_category := ""
	for activity in available:
		var act_id: String = activity.get("id", "")
		var cat: String    = activity.get("category", "")
		var is_stub: bool  = activity.get("stub", false)

		if cat != current_category:
			current_category = cat
			var cat_lbl := Label.new()
			cat_lbl.text = "— %s —" % cat
			cat_lbl.add_theme_font_size_override("font_size", 11)
			cat_lbl.add_theme_color_override("font_color", Color(0.6, 0.7, 0.6))
			cat_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			act_vbox.add_child(cat_lbl)

		var performer: Dictionary = activity.get("performer", {})
		var perf_name: String = performer.get("name", "?")

		var costs: Dictionary = activity.get("costs", {})
		var cost_str := ""
		if not costs.is_empty():
			var cost_parts: Array[String] = []
			for res in costs:
				cost_parts.append("%s: %d" % [res.capitalize(), costs[res]])
			cost_str = " [%s]" % " | ".join(cost_parts)

		var effect_line: String = activity.get("effect_desc", "")
		if act_id == "sadhana" and not performer.is_empty():
			var preview := CampSystem.get_sadhana_preview(performer)
			effect_line = preview.tier_name + " · " + effect_line

		var can_afford: bool = activity.get("can_afford", true)
		var btn := Button.new()
		btn.text = "%s%s\n%s — by %s" % [
			activity.get("name", act_id), cost_str,
			effect_line, perf_name
		]
		btn.custom_minimum_size = Vector2(0, 54)
		btn.add_theme_font_size_override("font_size", 12)
		btn.disabled = is_stub or not can_afford

		if is_stub:
			btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.2, 0.2, 0.2), 1, 4, 8, 0.6))
			btn.tooltip_text = "Requires a future system — coming soon"
		elif not can_afford:
			btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.3, 0.2, 0.2), 1, 4, 8, 0.7))
			btn.tooltip_text = "Cannot afford the extra costs for this activity"
		else:
			btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.22, 0.38, 0.26), 1, 4, 8))
			btn.add_theme_stylebox_override("hover",  UIStyle.make_stylebox(Color(0.3,  0.52, 0.35), 1, 4, 8))

			btn.pressed.connect(func():
				if act_id in selected_ids:
					selected_ids.erase(act_id)
					btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.22, 0.38, 0.26), 1, 4, 8))
				elif selected_ids.size() < max_slots:
					selected_ids.append(act_id)
					btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.45, 0.65, 0.3), 1, 4, 8))
			)

		activity_buttons[act_id] = btn
		act_vbox.add_child(btn)

	if available.is_empty():
		var no_act := Label.new()
		no_act.text = "No activities available for this party at this tier."
		no_act.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
		no_act.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		act_vbox.add_child(no_act)

	outer_vbox.add_child(HSeparator.new())

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	outer_vbox.add_child(btn_row)

	var back_btn := Button.new()
	back_btn.text = "← Back"
	back_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_btn.pressed.connect(func():
		_close_rest_panel()
		_open_rest_panel()
	)
	btn_row.add_child(back_btn)

	var begin_btn := Button.new()
	begin_btn.text = "Begin Rest"
	begin_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	begin_btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(Color(0.25, 0.5, 0.3), 1, 6, 10))
	begin_btn.add_theme_stylebox_override("hover",  UIStyle.make_stylebox(Color(0.35, 0.65, 0.4), 1, 6, 10))
	begin_btn.pressed.connect(func():
		_confirm_rest(tier, food_cost, herbs_cost, scrap_cost, selected_ids)
	)
	btn_row.add_child(begin_btn)


## Called when a tier button is pressed (Quick Rest) or Begin Rest is clicked.
func _confirm_rest(tier: int, food_cost: int, herbs_cost: int, scrap_cost: int, selected_activities: Array[String]) -> void:
	_close_rest_panel()
	_do_rest(tier, food_cost, herbs_cost, scrap_cost, selected_activities)


## Close the rest panel.
func _close_rest_panel() -> void:
	_rest_open = false
	rest_button.disabled = false
	if is_instance_valid(_rest_layer):
		_rest_layer.queue_free()
		_rest_layer = null


## Perform a rest action for the party.
## tier: 1 (Quick Rest), 2 (Camp), 3 (Full Rest)
## Costs are pre-computed in _open_rest_panel; selected_activities run after recovery.
func _do_rest(tier: int, food_cost: int, herbs_cost: int, scrap_cost: int, selected_activities: Array[String]) -> void:
	var party := CharacterSystem.get_party()
	if party.is_empty():
		return

	var best_medicine := 0
	var best_smithing := 0
	for char in party:
		best_medicine = maxi(best_medicine, CharacterSystem.get_effective_skill_level(char, "medicine"))
		best_smithing = maxi(best_smithing, CharacterSystem.get_effective_skill_level(char, "smithing"))

	# === Disturbance check ===
	# Scout activity, safe camp location, or Safe Campsite perk eliminates disturbance chance.
	var is_safe   := _check_is_safe_camp()
	var scouted   := "scout" in selected_activities
	var has_safe_campsite := false
	for char in party:
		if PerkSystem.has_perk(char, "safe_campsite"):
			has_safe_campsite = true
			break
	var effective_tier := tier
	var _disturbance_event_id: String = ""
	if not is_safe and not scouted and not has_safe_campsite and tier >= 2:
		if CampSystem.roll_disturbance(tier, GameState.current_world, GameState.hour_of_day):
			effective_tier = maxi(1, tier - 1)
			if selected_activities.size() > 0:
				selected_activities = selected_activities.slice(0, selected_activities.size() - 1)
			_show_toast("The rest was disturbed! Reduced to %s effectiveness." % ["Quick Rest", "Camp", "Full Rest"][effective_tier - 1])
			_disturbance_event_id = EventManager.get_random_camp_event(GameState.current_world)

	# "Stacks up to 2 times BETWEEN RESTS" — so a rest is where the count goes
	# back to nothing, and the night's speeches are spent.
	GameState.set_flag("sermon_stacks", 0)

	# === Consume resources ===
	GameState.consume_supply("food", food_cost)
	if tier >= 2:
		GameState.consume_supply("herbs", herbs_cost)
		GameState.consume_supply("scrap", scrap_cost)

	# === Healing ===
	# herb_prep_bonus from a previous camp activity adds +15% HP restore.
	var herb_prep: bool = GameState.flags.get("herb_prep_bonus", false)
	if herb_prep:
		GameState.set_flag("herb_prep_bonus", false)

	var tier_base_pct: float  = [0.4, 0.7, 1.0][effective_tier - 1]
	var medicine_bonus: float = best_medicine * 0.02
	var restore_pct: float    = tier_base_pct + medicine_bonus \
		+ (0.15 if herb_prep else 0.0) \
		+ (0.15 if has_safe_campsite else 0.0)

	for char in party:
		var derived: Dictionary = char.get("derived", {})
		var max_hp:      int = int(derived.get("max_hp",      100))
		var max_mana:    int = int(derived.get("max_mana",     50))
		var max_stamina: int = int(derived.get("max_stamina",  50))
		# An Insatiable body takes half the good out of a night's sleep.
		var own_pct: float = restore_pct \
			* (TraitSystem.rest_recovery_multiplier(char) if TraitSystem else 1.0)
		var new_hp: int = int(derived.get("current_hp", max_hp)) + floori(max_hp * own_pct)
		if new_hp > max_hp:
			derived["temp_hp"]    = new_hp - max_hp
			derived["current_hp"] = max_hp
		else:
			derived["current_hp"] = new_hp
		derived["current_mana"]    = mini(max_mana,    int(derived.get("current_mana",    max_mana))    + floori(max_mana    * own_pct))
		derived["current_stamina"] = mini(max_stamina, int(derived.get("current_stamina", max_stamina)) + floori(max_stamina * own_pct))

		# Yoga skill increases pressure decay: +2 per Yoga level on top of tier base
		var yoga_level: int = CharacterSystem.get_effective_skill_level(char, "yoga")
		var decay_amount: float = [20.0, 40.0, 100.0][effective_tier - 1] + yoga_level * 2.0
		PsychologySystem.decay_toward_baseline(char, decay_amount)
		_process_rest_perks(char, effective_tier)

	# === Well-Rested perk (Medicine 8): party-wide combat buff after a full rest ===
	if effective_tier >= 3:
		var has_well_rested := false
		for char in party:
			if PerkSystem.has_perk(char, "well_rested"):
				has_well_rested = true
				break
		if has_well_rested:
			GameState.active_map_buffs.append({"stat": "awareness",    "amount": 3, "combats_remaining": 1, "source": "Well-Rested"})
			GameState.active_map_buffs.append({"stat": "constitution", "amount": 2, "combats_remaining": 1, "source": "Well-Rested"})
			GameState.active_map_buffs.append({"stat": "initiative",   "amount": 5, "combats_remaining": 1, "source": "Well-Rested"})
			for char in party:
				CharacterSystem.update_derived_stats(char)
			_show_toast("The party is well rested. Combat buffs active until next battle.")

	# === Durability restore (tier 2+) ===
	if effective_tier >= 2:
		var smithing_restore_pct: float = best_smithing * 0.05
		var tier_max_pct: float         = [0.0, 0.2, 1.0][effective_tier - 1]
		var actual_pct: float           = minf(tier_max_pct, smithing_restore_pct)
		if actual_pct > 0.0:
			_restore_party_durability(actual_pct)

	# === Execute camp activities ===
	var activity_messages: Array[String] = []
	var _activity_camp_event_id: String = ""
	if not selected_activities.is_empty():
		var enhance_ids: Array = _get_location_camp_lists().get("enhance", [])
		for act_id in selected_activities:
			var act_def: Dictionary = {}
			for a in CampSystem.ACTIVITIES:
				if a.get("id") == act_id:
					act_def = a
					break
			var performer: Dictionary = CampSystem._best_performer(party, act_def)
			var result := CampSystem.execute_activity(act_id, performer, party, act_id in enhance_ids)
			activity_messages.append(result.get("message", ""))
			if _activity_camp_event_id.is_empty():
				_activity_camp_event_id = result.get("camp_event_id", "")

	# === Rest heals persistent `damage` entries that a rest of this tier clears ===
	for char in party:
		if not char.get("damaged_values", []).is_empty():
			ValuePaths.clear_damage(char, "rest", {"tier": effective_tier})
			CharacterSystem.update_derived_stats(char)

	# === Tick persistent wounds (after activities so Field Surgery cures first) ===
	var wound_messages: Array[String] = []
	if WoundSystem:
		for char in party:
			var escalations := WoundSystem.tick_wounds(char)
			wound_messages.append_array(escalations)

	# === Advance time ===
	GameState.advance_time(GameState.HOURS_PER_REST)

	# === Rest-driven traits and rapport ===
	var trait_messages: Array[String] = _tick_rest_traits(party)
	if RelationshipSystem:
		# A night that passed without incident is worth a little to everyone.
		RelationshipSystem.adjust_party(party, 0.5, "rested together")

	# === Toast ===
	var day_str := "%s, %s" % [GameState.get_lunar_day_label(), GameState.get_time_of_day_label()]
	var toast := "Party rested. %s." % day_str
	for msg in activity_messages:
		if not msg.is_empty():
			toast += "\n" + msg
	for msg in trait_messages:
		if not msg.is_empty():
			toast += "\n" + msg
	for msg in wound_messages:
		if not msg.is_empty():
			toast += "\n⚠ " + msg
	_show_toast(toast)
	_update_time_label()

	# === Post-rest camp event (disturbance or night_music) ===
	var pending_camp_event: String = _disturbance_event_id if not _disturbance_event_id.is_empty() else _activity_camp_event_id
	if not pending_camp_event.is_empty():
		call_deferred("_show_camp_event", pending_camp_event)
	else:
		# Nothing else claimed the night — the party's own dispositions may.
		_roll_character_event(party)


## Roll for an event the party generates by itself — one member's disposition
## acting up, or two of them finally having it out.
##
## Only fires on a night nothing else claimed, so it never stacks on top of a
## disturbance. Rates are first-pass: with both rolling, roughly one such night
## in six, which should be an occasional punctuation rather than a routine.
const TRAIT_EVENT_CHANCE: float = 0.12
const RELATIONSHIP_EVENT_CHANCE: float = 0.08

func _roll_character_event(party: Array) -> void:
	if party.is_empty():
		return
	var realm: String = GameState.current_world

	if randf() < TRAIT_EVENT_CHANCE:
		var picked: Dictionary = EventManager.get_random_trait_event(realm, party)
		if not picked.is_empty():
			EventManager.event_actors = {
				"a": picked["character"].get("name", "Someone"),
			}
			call_deferred("_show_camp_event", str(picked["event_id"]))
			return

	if randf() < RELATIONSHIP_EVENT_CHANCE:
		var pair: Dictionary = EventManager.get_random_relationship_event(realm, party)
		if not pair.is_empty():
			EventManager.event_actors = {
				"a": pair["a"].get("name", "Someone"),
				"b": pair["b"].get("name", "Someone"),
			}
			call_deferred("_show_camp_event", str(pair["event_id"]))


## Traits that are earned or lost by the passage of rests rather than by any
## single event. Runs once per rest, after time has advanced.
##
## Rest counting lives on the character rather than in GameState so that a
## companion recruited late does not inherit the road the others walked.
const RESTS_FOR_LONG_MARCHED: int = 30
const RESTS_FOR_GRIEF_TO_SETTLE: int = 25

func _tick_rest_traits(party: Array) -> Array[String]:
	var messages: Array[String] = []
	if not TraitSystem:
		return messages

	for char in party:
		char["rests_taken"] = int(char.get("rests_taken", 0)) + 1
		var name: String = char.get("name", "Someone")

		# Long-marched: the road stops being an event.
		if int(char["rests_taken"]) >= RESTS_FOR_LONG_MARCHED:
			if TraitSystem.grant_trait(char, "long_marched"):
				messages.append("%s has been on the road a long time now." % name)

		# Grief does not vanish; it settles into observance. Counted from the
		# rest at which the grief was first carried into camp.
		if "grief_struck" in char.get("traits", []):
			char["grief_rests"] = int(char.get("grief_rests", 0)) + 1
			if int(char["grief_rests"]) >= RESTS_FOR_GRIEF_TO_SETTLE:
				if TraitSystem.replace_trait(char, "grief_struck", "mourner"):
					char["grief_rests"] = 0
					messages.append("%s's grief has settled into something they can carry." % name)
		elif char.has("grief_rests"):
			char.erase("grief_rests")

	return messages


## Show a camp event in the event display after a rest concludes.
## Used for disturbance encounters and night_music draws.
func _show_camp_event(event_id: String) -> void:
	if event_id.is_empty() or not EventManager.event_database.has(event_id):
		return
	MapManager.pause_movement()
	_set_event_visible(true)
	event_display.show_event(event_id, "", false)


## A party away on another plane is pulled home when their time runs out.
func _tick_planar_excursion() -> void:
	if GameState.planar_return.is_empty():
		return
	if not GameState.tick_planar_excursion():
		var left: int = int(GameState.planar_return.get("steps_left", 0))
		if left <= 5:
			_show_toast("The pull home strengthens — %d steps" % left)
		return
	var home: Dictionary = GameState.planar_return
	GameState.planar_return = {}
	MapManager.stash_current_map()
	MapManager.load_map(str(home.get("map_id", "hell_01")))
	MapManager.teleport_party(Vector2i(int(home.get("x", 0)), int(home.get("y", 0))))
	_update_hud()
	_show_toast("The world takes the party back")


# ============================================
# WORLD PICKER
# ============================================

var _world_picker_layer: CanvasLayer = null


## Choose a plane. Built for the Planar Gate, which is the whole of high
## bodhisattva magic in one button — so it shows every realm, including the
## ones the party has never reached, because reaching them is the point.
##
## Realms already unlocked read bright; the rest are dimmed but selectable,
## which is the difference between "somewhere you know" and "somewhere you are
## about to."
func _open_world_picker(label: String) -> void:
	if _world_picker_layer != null:
		return
	MapManager.pause_movement()

	_world_picker_layer = CanvasLayer.new()
	_world_picker_layer.layer = 32
	add_child(_world_picker_layer)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0, 0, 0, 0.7)
	_world_picker_layer.add_child(dimmer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_world_picker_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	panel.add_theme_stylebox_override("panel",
		UIStyle.make_stylebox(Color(0.35, 0.3, 0.6), 2, 10, 24, 0.9))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = label
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.75, 0.7, 0.95))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var blurb := Label.new()
	blurb.text = "Where does the gate open?"
	blurb.add_theme_font_size_override("font_size", 12)
	blurb.add_theme_color_override("font_color", Color(0.62, 0.58, 0.72))
	blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(blurb)

	var sep := HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.35, 0.3, 0.6, 0.5))
	vbox.add_child(sep)

	for world_id in GameState.WORLDS:
		var info: Dictionary = GameState.WORLDS[world_id]
		var known: bool = world_id in GameState.unlocked_worlds
		var here: bool = world_id == GameState.current_world

		var btn := Button.new()
		btn.text = info.get("name", world_id)
		if here:
			btn.text += "   (you are here)"
		elif not known:
			btn.text += "   (never reached)"
		btn.disabled = here
		btn.custom_minimum_size = Vector2(0, 34)
		btn.add_theme_font_size_override("font_size", 14)
		btn.tooltip_text = info.get("description", "")
		# Dimmed for somewhere the party has never been, bright for somewhere
		# they know — but both are open to a gate.
		var tint := Color(0.85, 0.82, 0.95) if known else Color(0.48, 0.45, 0.60)
		if here:
			tint = Color(0.40, 0.38, 0.45)
		btn.add_theme_color_override("font_color", tint)
		btn.add_theme_stylebox_override("normal", UIStyle.make_stylebox(
			Color(0.32, 0.27, 0.5) if known else Color(0.20, 0.18, 0.30), 1, 5, 10))
		if not here:
			btn.pressed.connect(func(): _on_world_picked(world_id))
		vbox.add_child(btn)

	var cancel := Button.new()
	cancel.text = "Close the ways"
	cancel.custom_minimum_size = Vector2(0, 30)
	cancel.add_theme_font_size_override("font_size", 12)
	cancel.pressed.connect(_on_world_pick_cancelled)
	vbox.add_child(cancel)


func _close_world_picker() -> void:
	if _world_picker_layer == null:
		return
	_world_picker_layer.queue_free()
	_world_picker_layer = null
	MapManager.resume_movement()


func _on_world_picked(world_id: String) -> void:
	_close_world_picker()
	var detail: String = char_sheet.resolve_pending_world_cast(world_id)
	if detail != "":
		_show_toast(detail)
	_update_hud()


func _on_world_pick_cancelled() -> void:
	var spell_name: String = char_sheet.pending_map_cast_name()
	_close_world_picker()
	char_sheet.cancel_pending_map_cast()
	if spell_name != "":
		_show_toast("%s — cancelled" % spell_name)


## A spell needs aiming: hand the map over and wait for a click.
func _on_overworld_spell_targeting(kind: String, reach: int, label: String) -> void:
	map_renderer.begin_targeting(kind, reach, label)
	_show_toast("%s — choose a target" % label)


func _on_spell_target_picked(tile: Vector2i) -> void:
	var detail: String = char_sheet.resolve_pending_map_cast(tile)
	if detail != "":
		_show_toast(detail)


func _on_spell_targeting_cancelled() -> void:
	var spell_name: String = char_sheet.pending_map_cast_name()
	char_sheet.cancel_pending_map_cast()
	if spell_name != "":
		_show_toast("%s — cancelled" % spell_name)


## Show a toast when the player casts a spell from the overworld spellbook.
func _on_overworld_spell_cast(spell_name: String, detail: String) -> void:
	_show_toast("%s: %s" % [spell_name, detail])


func _on_party_position_updated(_world_pos: Vector2) -> void:
	pass  # Camera update happens in _process


func _on_gold_changed(new_amount: int, _change: int) -> void:
	gold_label.text = "Gold: " + str(new_amount)


func _on_supply_changed(supply_type: String, new_amount: int, _change: int) -> void:
	match supply_type:
		"food":     food_label.text = "Food: " + str(new_amount)
		"herbs":    herbs_label.text = "Herbs: " + str(new_amount)
		"scrap":    scrap_label.text = "Scrap: " + str(new_amount)
		"reagents": reagents_label.text = "Reagents: " + str(new_amount)


func _on_discovery_made(_pos: Vector2i, discovery: Dictionary) -> void:
	# Reward is already applied by MapManager._check_discovery()
	var message: String = discovery.get("message", "You found something!")
	# Append a second line describing exactly what was found
	var dtype: String = discovery.get("type", "")
	var dvalue = discovery.get("value", 0)
	match dtype:
		"gold":
			message += "\n+%d gold" % int(dvalue)
		"xp":
			message += "\n+%d XP" % int(dvalue)
		"heal":
			message += "\nRestored %d%% HP" % int(dvalue)
		"item":
			var item_name: String = dvalue
			var item_data := ItemSystem.get_item(str(dvalue))
			if not item_data.is_empty():
				item_name = item_data.get("name", str(dvalue))
			message += "\nFound: %s" % item_name
	_show_toast(message)
	# Update gold display in case gold was found
	gold_label.text = "Gold: " + str(GameState.gold)


## Sample overworld terrain around a position for combat battle map generation
## Checks a 5x5 area and returns the dominant terrain type and all terrain counts
## Take a 5×5 window of world tiles around the party, keeping WHERE each one
## is and not only how many there are.
##
## `counts` and `dominant` are still returned — dominant feeds the Summoning
## affinity — but `grid` is the one the battlefield is built from. The old
## version returned counts alone, which is why the battlefield could reflect
## the proportions of the ground around the party and nothing of its shape.
func _sample_terrain_context(center: Vector2i) -> Dictionary:
	var terrain_counts: Dictionary = {}
	var grid: Array = []
	for dy in range(-2, 3):
		var row: Array = []
		for dx in range(-2, 3):
			var pos = center + Vector2i(dx, dy)
			var t = MapManager.get_terrain(pos)
			row.append(t)
			terrain_counts[t] = terrain_counts.get(t, 0) + 1
		grid.append(row)

	# Find dominant terrain (most common type in the sample area)
	var dominant = MapManager.Terrain.PLAINS
	var max_count = 0
	for t in terrain_counts:
		if terrain_counts[t] > max_count:
			max_count = terrain_counts[t]
			dominant = t

	return {
		"dominant": dominant,
		"counts": terrain_counts,
		"grid": grid,
		"region": MapManager.get_region_at(center)
	}


## Called when a character's pressure crosses ±75 and triggers an autonomous emotional event.
func _on_psychology_crisis(character: Dictionary, element: String, polarity: String) -> void:
	var char_name: String = character.get("name", "?")
	var label: String = PsychologySystem.get_emotional_label(character, element)
	var msg: String
	if polarity == "dark":
		msg = "%s is overwhelmed — %s [%s crisis]" % [char_name, label, element.capitalize()]
	else:
		msg = "%s achieves clarity — %s [%s]" % [char_name, label, element.capitalize()]
	_show_toast(msg)


## Called when a quirk reaction fires (e.g. phobia triggered, trauma response).
func _on_emotional_crisis_log(_character_name: String, message: String) -> void:
	_show_toast(message)


func _on_trait_gained(character_name: String, trait_id: String) -> void:
	_show_toast("%s is now %s." % [character_name, TraitSystem.get_trait_name(trait_id)])


func _on_trait_lost(character_name: String, trait_id: String) -> void:
	_show_toast("%s is no longer %s." % [character_name, TraitSystem.get_trait_name(trait_id)])


func _on_trait_replaced(character_name: String, old_id: String, new_id: String) -> void:
	_show_toast("%s: %s has become %s." % [
		character_name, TraitSystem.get_trait_name(old_id), TraitSystem.get_trait_name(new_id)])


func _on_relationship_changed(name_a: String, name_b: String, band: String) -> void:
	var phrasing: Dictionary = {
		"sworn": "%s and %s have become inseparable.",
		"warm": "%s and %s are getting on well.",
		"neutral": "%s and %s have settled into civility.",
		"cool": "%s and %s have cooled toward each other.",
		"rival": "%s and %s can barely stand each other.",
	}
	_show_toast(str(phrasing.get(band, "%s and %s.")) % [name_a, name_b])


func _show_toast(msg: String) -> void:
	toast_label.text = msg
	# Two-line toasts use a smaller font so both lines fit comfortably
	toast_label.add_theme_font_size_override("font_size", 16 if "\n" in msg else 20)
	toast_label.visible = true
	toast_label.modulate.a = 1.0
	_toast_timer = TOAST_DURATION
	GameState.append_overworld_log(msg)


## Fires whenever the calendar day rolls over. Handles full moon and new moon effects.
## Fires once per day crossed, so read `new_day` rather than today: a long
## rest can cross a full moon and land on the day after it.
func _on_day_changed(new_day: int) -> void:
	_update_time_label()
	if GameState.is_full_moon(new_day):
		# Full Moon (14th lunar day): restore 20% mana to all party members
		for char in CharacterSystem.party:
			var derived: Dictionary = char.get("derived", {})
			var max_mana: int = int(derived.get("max_mana", 50))
			derived["current_mana"] = mini(max_mana, int(derived.get("current_mana", max_mana)) + floori(max_mana * 0.2))
		_show_toast("Full moon — the dharma light shines. The party's mana is partially restored.")
	elif GameState.is_new_moon(new_day):
		_show_toast("New moon — the realm grows darker. Spirits are restless tonight.")


## Spawn a floating text label above the party (screen-space, camera-independent).
## The party is always at screen center since the camera follows it.
func _spawn_floating_text(text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(140, 0)

	var vp := get_viewport().get_visible_rect().size
	# Centre horizontally over the party; start just above the party icon
	label.position = Vector2(vp.x / 2.0 - 70.0, vp.y / 2.0 - 56.0)

	$HUDLayer.add_child(label)

	var tween := create_tween().set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 52.0, 1.4)
	tween.tween_property(label, "modulate:a", 0.0, 1.4)
	tween.finished.connect(func(): label.queue_free())


# ============================================
# MAIN MENU OVERLAY (Esc)
# ============================================

## Build the Esc-activated pause/menu panel entirely in code
func _build_main_menu_panel() -> void:
	_main_menu_layer = CanvasLayer.new()
	_main_menu_layer.layer = 30  # Above everything else
	add_child(_main_menu_layer)

	# Dim background
	var dimmer = ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0, 0, 0, 0.65)
	_main_menu_layer.add_child(dimmer)

	# Center the panel
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_main_menu_layer.add_child(center)

	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	var panel_style = UIStyle.make_stylebox(Color(0.45, 0.3, 0.55), 2, 10, 28, 0.85)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)
	_esc_main_panel = panel

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	# Title
	var title = Label.new()
	title.text = "PAUSE"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.7, 0.6, 0.85))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sep = HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.45, 0.3, 0.55, 0.5))
	vbox.add_child(sep)

	# Helper to build styled buttons
	var btn_style_base = UIStyle.make_stylebox(Color(0.4, 0.28, 0.52), 1, 5, 10)
	btn_style_base.bg_color = Color(0.12, 0.08, 0.18)
	var btn_hover_style = btn_style_base.duplicate()
	btn_hover_style.bg_color = Color(0.2, 0.13, 0.28)
	btn_hover_style.border_color = Color(0.6, 0.45, 0.75)

	for btn_def in [
		["Save & Return to Title", "_on_main_menu_return_title"],
		["Save & Exit to Desktop", "_on_main_menu_exit_desktop"],
		["Abandon Run", "_on_main_menu_abandon"],
		["Settings", "_on_main_menu_settings"],
	]:
		var btn = Button.new()
		btn.text = btn_def[0]
		btn.custom_minimum_size = Vector2(0, 44)
		btn.add_theme_font_size_override("font_size", 15)
		var ns = btn_style_base.duplicate()
		btn.add_theme_stylebox_override("normal", ns)
		btn.add_theme_stylebox_override("hover", btn_hover_style.duplicate())
		btn.add_theme_stylebox_override("pressed", btn_hover_style.duplicate())
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		if btn_def[1] == "":
			btn.disabled = true
			btn.add_theme_color_override("font_disabled_color", Color(0.4, 0.4, 0.4))
		else:
			btn.pressed.connect(Callable(self, btn_def[1]))
		vbox.add_child(btn)
		# Keep a reference to the abandon button for two-click confirm
		if btn_def[0] == "Abandon Run":
			_abandon_btn = btn

	# Resume button
	var resume_sep = HSeparator.new()
	resume_sep.add_theme_color_override("separator", Color(0.45, 0.3, 0.55, 0.5))
	vbox.add_child(resume_sep)

	var resume_btn = Button.new()
	resume_btn.text = "Resume  [Esc]"
	resume_btn.custom_minimum_size = Vector2(0, 44)
	resume_btn.add_theme_font_size_override("font_size", 15)
	resume_btn.add_theme_stylebox_override("normal", btn_style_base.duplicate())
	resume_btn.add_theme_stylebox_override("hover", btn_hover_style.duplicate())
	resume_btn.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
	resume_btn.add_theme_color_override("font_hover_color", Color(0.7, 0.9, 0.7))
	resume_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		_close_main_menu())
	vbox.add_child(resume_btn)

	# Start hidden
	_main_menu_layer.visible = false
	# Build the settings sub-panel (hidden until opened)
	_build_settings_panel()


func _build_log_panel() -> void:
	# Create a CanvasLayer so it floats above the map (layer 11 = above event overlay at 10)
	var log_layer := CanvasLayer.new()
	log_layer.layer = 11
	add_child(log_layer)

	# Intermediate full-rect Control required so that child anchor presets work correctly
	# (Control nodes cannot anchor relative to a CanvasLayer directly in Godot 4)
	# Must be MOUSE_FILTER_IGNORE — default STOP would block all clicks on the entire screen.
	var root_ctrl := Control.new()
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_layer.add_child(root_ctrl)

	# Toggle button — bottom-right corner
	_log_toggle_btn = Button.new()
	_log_toggle_btn.text = "💬"
	_log_toggle_btn.tooltip_text = "Toggle message log"
	_log_toggle_btn.custom_minimum_size = Vector2(36, 36)
	_log_toggle_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_log_toggle_btn.position = Vector2(-44, -44)
	_log_toggle_btn.pressed.connect(_toggle_log_panel)
	root_ctrl.add_child(_log_toggle_btn)

	# Log panel — above the toggle button
	_log_panel = PanelContainer.new()
	_log_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_log_panel.custom_minimum_size = Vector2(320, 240)
	_log_panel.position = Vector2(-328, -292)
	_log_panel.visible = false
	var lp_style := UIStyle.make_stylebox(Color(0.30, 0.25, 0.15), 2, 0, 8)
	lp_style.bg_color = Color(0.05, 0.04, 0.04, 0.90)
	lp_style.content_margin_top = 6
	lp_style.content_margin_bottom = 6
	_log_panel.add_theme_stylebox_override("panel", lp_style)
	root_ctrl.add_child(_log_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_panel.add_child(scroll)

	_log_list = VBoxContainer.new()
	_log_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_log_list)

	# Connect to future log entries
	GameState.overworld_log_updated.connect(_on_overworld_log_updated)

	# Populate with any existing entries (e.g. after scene reload)
	for msg in GameState.overworld_log:
		_append_log_entry(msg)


func _toggle_log_panel() -> void:
	_log_panel_visible = not _log_panel_visible
	_log_panel.visible = _log_panel_visible


func _on_overworld_log_updated(msg: String) -> void:
	_append_log_entry(msg)


func _append_log_entry(msg: String) -> void:
	if not is_instance_valid(_log_list):
		return
	var lbl := Label.new()
	lbl.text = msg
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
	_log_list.add_child(lbl)
	# Auto-scroll to bottom on next frame
	await get_tree().process_frame
	if not is_instance_valid(_log_list):
		return
	var scroll := _log_list.get_parent() as ScrollContainer
	if is_instance_valid(scroll):
		scroll.scroll_vertical = scroll.get_v_scroll_bar().max_value


func _open_main_menu() -> void:
	_main_menu_open = true
	_main_menu_layer.visible = true
	MapManager.pause_movement()


func _close_main_menu() -> void:
	_main_menu_open = false
	_main_menu_layer.visible = false
	if not _event_open and not _char_sheet_open and not _shop_open:
		MapManager.resume_movement()


func _on_main_menu_return_title() -> void:
	AudioManager.play("ui_click")
	SaveManager.autosave()
	_close_main_menu()
	get_tree().change_scene_to_file("res://scenes/ui/title_screen.tscn")


func _on_main_menu_exit_desktop() -> void:
	AudioManager.play("ui_click")
	SaveManager.autosave()
	get_tree().quit()


func _on_main_menu_abandon() -> void:
	AudioManager.play("ui_click")
	if not _abandon_confirm:
		# First click — ask for confirmation
		_abandon_confirm = true
		_abandon_timer = 3.0
		if _abandon_btn:
			_abandon_btn.text = "Abandon? Click again to confirm"
	else:
		# Second click — do it
		_abandon_confirm = false
		# Delete the current save slot and return to title
		SaveManager.delete_save(SaveManager.current_slot)
		get_tree().change_scene_to_file("res://scenes/ui/title_screen.tscn")


func _on_main_menu_settings() -> void:
	AudioManager.play("ui_click")
	if _esc_main_panel:
		_esc_main_panel.hide()
	if _esc_settings_panel:
		_esc_settings_panel.show()


func _on_settings_back() -> void:
	AudioManager.play("ui_click")
	if _esc_settings_panel:
		_esc_settings_panel.hide()
	if _esc_main_panel:
		_esc_main_panel.show()


## Build the settings sub-panel (SFX volume, etc.) inside the pause menu layer.
func _build_settings_panel() -> void:
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.visible = false
	_main_menu_layer.add_child(center)
	_esc_settings_panel = center

	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	var panel_style = UIStyle.make_stylebox(Color(0.45, 0.3, 0.55), 2, 10, 28, 0.85)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	# Title
	var title = Label.new()
	title.text = "SETTINGS"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.7, 0.6, 0.85))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sep = HSeparator.new()
	sep.add_theme_color_override("separator", Color(0.45, 0.3, 0.55, 0.5))
	vbox.add_child(sep)

	# SFX Volume section
	var sfx_section = VBoxContainer.new()
	sfx_section.add_theme_constant_override("separation", 8)
	vbox.add_child(sfx_section)

	var sfx_label = Label.new()
	sfx_label.text = "SFX Volume"
	sfx_label.add_theme_font_size_override("font_size", 15)
	sfx_label.add_theme_color_override("font_color", Color(0.8, 0.75, 0.7))
	sfx_section.add_child(sfx_label)

	var slider_row = HBoxContainer.new()
	slider_row.add_theme_constant_override("separation", 10)
	sfx_section.add_child(slider_row)

	var slider = HSlider.new()
	slider.min_value = -24.0
	slider.max_value = 0.0
	slider.step = 1.0
	slider.value = AudioManager.sfx_volume_db
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_row.add_child(slider)

	var val_label = Label.new()
	val_label.text = _sfx_db_to_label(AudioManager.sfx_volume_db)
	val_label.add_theme_font_size_override("font_size", 13)
	val_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.6))
	val_label.custom_minimum_size.x = 44
	val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider_row.add_child(val_label)

	slider.value_changed.connect(func(v: float):
		AudioManager.sfx_volume_db = v
		val_label.text = _sfx_db_to_label(v))

	vbox.add_child(HSeparator.new())

	# Back button
	var back_btn = Button.new()
	back_btn.text = "← Back"
	back_btn.custom_minimum_size = Vector2(0, 44)
	back_btn.add_theme_font_size_override("font_size", 15)
	UIStyle.apply_button_style(back_btn, Color(0.4, 0.28, 0.52), 1, 5, 10)
	back_btn.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
	back_btn.add_theme_color_override("font_hover_color", Color(0.7, 0.9, 0.7))
	back_btn.pressed.connect(_on_settings_back)
	vbox.add_child(back_btn)


func _sfx_db_to_label(db: float) -> String:
	if db <= -24.0:
		return "0%"
	var pct = int(((db + 24.0) / 24.0) * 100.0)
	return str(pct) + "%"
