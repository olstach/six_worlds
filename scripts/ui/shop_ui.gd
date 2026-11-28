extends Control
## Shop UI - FTL-style shop interface
##
## Displays shop tabs (items, spells, training) with buy/sell/barter functionality.
## Connects to ShopSystem for all transactions.

signal shop_closed

@onready var shop_panel: Panel = $ShopPanel
@onready var shop_name_label: Label = $ShopPanel/MarginContainer/VBoxContainer/Header/ShopName
@onready var shop_desc_label: Label = $ShopPanel/MarginContainer/VBoxContainer/Header/ShopDescription
@onready var gold_label: Label = $ShopPanel/MarginContainer/VBoxContainer/Header/GoldDisplay
@onready var modifier_label: Label = $ShopPanel/MarginContainer/VBoxContainer/Header/ModifierDisplay
@onready var tab_container: TabContainer = $ShopPanel/MarginContainer/VBoxContainer/TabContainer
@onready var items_grid: GridContainer = $ShopPanel/MarginContainer/VBoxContainer/TabContainer/Items/ScrollContainer/ItemsGrid
@onready var spells_grid: GridContainer = $ShopPanel/MarginContainer/VBoxContainer/TabContainer/Spells/ScrollContainer/SpellsGrid
@onready var training_container: VBoxContainer = $ShopPanel/MarginContainer/VBoxContainer/TabContainer/Training/ScrollContainer/TrainingContainer
@onready var companions_container: VBoxContainer = $ShopPanel/MarginContainer/VBoxContainer/TabContainer/Companions/ScrollContainer/CompanionsContainer
@onready var rest_container: VBoxContainer = $ShopPanel/MarginContainer/VBoxContainer/TabContainer/Rest/ScrollContainer/RestContainer
@onready var inventory_grid: GridContainer = $ShopPanel/MarginContainer/VBoxContainer/InventorySection/ScrollContainer/InventoryGrid
@onready var close_button: Button = $ShopPanel/MarginContainer/VBoxContainer/Footer/CloseButton

# Styling constants
const GOLD_COLOR = Color(0.9, 0.75, 0.2, 1)
const AFFORDABLE_COLOR = Color(0.3, 0.8, 0.3, 1)
const UNAFFORDABLE_COLOR = Color(0.8, 0.3, 0.3, 1)
const ITEM_SLOT_SIZE = Vector2(180, 80)

var current_shop: Dictionary = {}
## The barter basket. `selected_barter_items` was declared here and cleared on
## close and never otherwise used — the class docstring has promised barter
## since it was written. It is the "you offer" side now.
var selected_barter_items: Array = []   # item ids the player is handing over
var barter_wanted: Array = []           # item ids the player wants from the rack
var barter_mode: bool = false
var _barter_bar: PanelContainer = null
var _barter_lines: VBoxContainer = null
var _barter_confirm: Button = null
var _barter_toggle: Button = null
var _location_data: Dictionary = {}
## The Invest bar (Trade 4 `investment` perk). Built in code like the barter
## bar, so the shop scene stays as it is.
var _invest_bar: PanelContainer = null
var _invest_label: Label = null
var _invest_spin: SpinBox = null
var _invest_button: Button = null
## What happened at the till on the way in ("Collected 300 gold..."), shown
## at the top of the bar until the shop closes.
var _invest_message: String = ""

# Item tooltip
var item_tooltip: Control = null
const ITEM_TOOLTIP_SCENE = preload("res://scenes/ui/item_tooltip.tscn")


func _ready() -> void:
	# Connect signals
	GameState.gold_changed.connect(_on_gold_changed)
	ShopSystem.item_purchased.connect(_on_item_purchased)
	ShopSystem.item_sold.connect(_on_item_sold)
	ShopSystem.spell_purchased.connect(_on_spell_purchased)
	ShopSystem.training_purchased.connect(_on_training_purchased)
	close_button.pressed.connect(_on_close_pressed)

	# Create item tooltip on a high CanvasLayer so it renders above shop overlay
	var tooltip_layer = CanvasLayer.new()
	tooltip_layer.layer = 100
	get_tree().root.add_child.call_deferred(tooltip_layer)
	item_tooltip = ITEM_TOOLTIP_SCENE.instantiate()
	tooltip_layer.add_child.call_deferred(item_tooltip)

	# Hide initially
	visible = false


## Open shop with given shop data
func open_shop(shop_data: Dictionary) -> void:
	current_shop = shop_data
	ShopSystem.open_shop(shop_data)

	# Update header
	shop_name_label.text = shop_data.get("name", "Shop")
	# The generator has been minting Tibetan compound names for settlements
	# and nothing has ever shown one to the player.
	var place: String = ShopSystem.get_settlement_name()
	if place != "":
		shop_name_label.text = "%s — %s" % [shop_data.get("name", "Shop"), place]
	shop_desc_label.text = shop_data.get("description", "")
	_update_gold_display()
	_update_modifier_display()

	# Setup tabs based on shop type
	_setup_tabs()

	_ensure_barter_widgets()
	_reset_barter()

	# Walking into a settlement's shop is how a matured investment is
	# collected. Do it before the gold display is drawn below.
	_invest_message = ""
	var returns: Dictionary = ShopSystem.collect_investment()
	if returns.collected:
		_invest_message = "Your investment in %s has matured: collected %d gold." \
			% [returns.settlement, returns.payout]
		_update_gold_display()
	_ensure_invest_widgets()
	_update_invest_bar()

	# Populate content
	_populate_items_tab()
	_populate_spells_tab()
	_populate_training_tab()
	_populate_companions_tab()
	_populate_rest_tab()
	_populate_inventory()

	visible = true


## Open shop by ID from database
func open_shop_by_id(shop_id: String, location_data: Dictionary = {}) -> bool:
	var shop_data = ShopSystem.get_shop(shop_id)
	if shop_data.is_empty():
		return false
	_location_data = location_data
	# Pass object_id so ShopSystem can cache stable guild curricula, and the
	# settlement the generator stamped on the object: the training cap and the
	# purse are properties of the place, not of the shop template.
	shop_data["_object_id"] = location_data.get("_object_id", "")
	for key in ["settlement", "settlement_tier", "settlement_capital"]:
		if location_data.has(key):
			shop_data[key] = location_data[key]
	open_shop(shop_data)
	return true


func close_shop() -> void:
	ShopSystem.close_shop()
	current_shop = {}
	_reset_barter()
	visible = false
	shop_closed.emit()


func _setup_tabs() -> void:
	var shop_type = current_shop.get("type", "general")
	var type_info = ShopSystem._shop_types.get(shop_type, {})
	var tabs: Array = type_info.get("tabs", ["items"]).duplicate()

	# Always show companions tab first if the shop has available companions,
	# so it opens as the default tab rather than an empty Items tab
	if not current_shop.get("available_companions", []).is_empty():
		if not "companions" in tabs:
			tabs.push_front("companions")

	# Shops offering wound healing get the rest tab even if their type lacks it
	if not current_shop.get("healing", {}).is_empty():
		if not "rest" in tabs:
			tabs.append("rest")
	# Hide rest tab when the shop has neither rest nor healing services
	if current_shop.get("rest", {}).is_empty() and current_shop.get("healing", {}).is_empty():
		tabs.erase("rest")

	# Show/hide tabs based on resolved list
	for i in range(tab_container.get_tab_count()):
		var tab_name = tab_container.get_tab_title(i).to_lower()
		tab_container.set_tab_hidden(i, tab_name not in tabs)

	# Select first visible tab
	for i in range(tab_container.get_tab_count()):
		if not tab_container.is_tab_hidden(i):
			tab_container.current_tab = i
			break


func _update_gold_display() -> void:
	gold_label.text = "Gold: %d" % GameState.get_gold()


func _update_modifier_display() -> void:
	var summary = ShopSystem.get_price_modifier_summary()
	modifier_label.text = summary


# ============================================
# ITEMS TAB
# ============================================

func _populate_items_tab() -> void:
	# Clear existing
	for child in items_grid.get_children():
		child.queue_free()

	var items = current_shop.get("items", {})
	if items.is_empty():
		var empty_label = Label.new()
		empty_label.text = "No items for sale"
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		items_grid.add_child(empty_label)
		return

	# Sort items: by type category first, then alphabetically by name
	var type_priority := {
		"sword": 0, "axe": 1, "mace": 2, "dagger": 3, "spear": 4,
		"bow": 5, "crossbow": 6, "staff": 7,
		"armor": 10, "helmet": 11, "boots": 12, "gloves": 13, "shield": 14,
		"ring": 20, "amulet": 21, "talisman": 22, "trinket": 23,
		"potion": 30, "scroll": 31, "charm": 32, "bomb": 33, "oil": 34,
		"supply": 40, "material": 41
	}
	var sorted_ids = items.keys()
	sorted_ids.sort_custom(func(a, b):
		var ia = ItemSystem.get_item(a)
		var ib = ItemSystem.get_item(b)
		var pa = type_priority.get(ia.get("type", ""), 50)
		var pb = type_priority.get(ib.get("type", ""), 50)
		if pa != pb:
			return pa < pb
		return ia.get("name", a) < ib.get("name", b))

	for item_id in sorted_ids:
		var quantity = items[item_id]
		if quantity == 0:
			continue
		_create_item_slot(item_id, quantity, true)


func _create_item_slot(item_id: String, quantity: int, is_shop_item: bool) -> void:
	var item_data = ItemSystem.get_item(item_id)
	if item_data.is_empty():
		return

	var slot = PanelContainer.new()
	slot.custom_minimum_size = ITEM_SLOT_SIZE

	# Style the slot
	var style = UIStyle.make_stylebox(Color(0.4, 0.35, 0.25), 2, 4, 0)
	style.bg_color = Color(0.15, 0.12, 0.2, 0.9)
	slot.add_theme_stylebox_override("panel", style)

	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	slot.add_child(margin)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	# Item name (colored by rarity)
	var name_label = Label.new()
	name_label.text = item_data.get("name", item_id)
	name_label.add_theme_font_size_override("font_size", 14)
	var rarity_color = ItemSystem.get_rarity_color(item_id)
	name_label.add_theme_color_override("font_color", rarity_color)
	vbox.add_child(name_label)

	# Quantity and price
	var info_hbox = HBoxContainer.new()
	info_hbox.add_theme_constant_override("separation", 10)
	vbox.add_child(info_hbox)

	if quantity > 0:
		var qty_label = Label.new()
		qty_label.text = "x%d" % quantity if quantity > 0 else "∞"
		qty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
		qty_label.add_theme_font_size_override("font_size", 12)
		info_hbox.add_child(qty_label)

	var price: int
	if is_shop_item:
		price = ShopSystem.get_buy_price(item_id)
	else:
		price = ShopSystem.get_sell_price(item_id)

	var price_label = Label.new()
	price_label.text = "%d gold" % price
	price_label.add_theme_font_size_override("font_size", 12)

	var can_afford = GameState.can_afford(price) if is_shop_item else true
	price_label.add_theme_color_override("font_color", AFFORDABLE_COLOR if can_afford else UNAFFORDABLE_COLOR)
	info_hbox.add_child(price_label)

	# Buy/Sell button — or, in barter mode, the basket controls
	if barter_mode:
		vbox.add_child(_make_barter_controls(item_id, quantity, is_shop_item))
	else:
		var button = Button.new()
		button.text = "Buy" if is_shop_item else "Sell"
		button.add_theme_font_size_override("font_size", 12)

		if is_shop_item:
			button.disabled = not can_afford
			button.pressed.connect(func(): _on_buy_item_pressed(item_id))
		else:
			button.disabled = not ShopSystem.can_sell_item_here(item_id)
			button.pressed.connect(func(): _on_sell_item_pressed(item_id))

		vbox.add_child(button)

	# Connect hover for item tooltip
	slot.mouse_entered.connect(_on_item_hover.bind(item_data, slot))
	slot.mouse_exited.connect(_on_item_hover_end)

	if is_shop_item:
		items_grid.add_child(slot)
	else:
		inventory_grid.add_child(slot)


# ============================================
# SPELLS TAB
# ============================================

func _populate_spells_tab() -> void:
	# Clear existing
	for child in spells_grid.get_children():
		child.queue_free()

	var spells = current_shop.get("spells", [])
	if spells.is_empty():
		var empty_label = Label.new()
		empty_label.text = "No spells available"
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		spells_grid.add_child(empty_label)
		return

	for spell_id in spells:
		_create_spell_slot(spell_id)


func _create_spell_slot(spell_id: String) -> void:
	var spell_data = CombatManager.get_spell(spell_id)
	if spell_data.is_empty():
		return

	var slot = PanelContainer.new()
	slot.custom_minimum_size = Vector2(200, 100)

	# Style
	var style = UIStyle.make_stylebox(Color(0.3, 0.25, 0.5), 2, 4, 0)
	style.bg_color = Color(0.12, 0.1, 0.18, 0.9)
	slot.add_theme_stylebox_override("panel", style)

	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	slot.add_child(margin)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	# Spell name
	var name_label = Label.new()
	name_label.text = spell_data.get("name", spell_id)
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", Color(0.7, 0.6, 0.9))
	vbox.add_child(name_label)

	# Tier display (e.g. "Outer Circle of Cloud")
	var tier_label = Label.new()
	tier_label.text = CombatManager.get_spell_tier_display(spell_data)
	tier_label.add_theme_color_override("font_color", Color(0.85, 0.75, 0.4))
	tier_label.add_theme_font_size_override("font_size", 11)
	vbox.add_child(tier_label)

	# Skill requirements in grey
	var reqs = CombatManager.get_spell_skill_reqs(spell_data)
	if reqs != "":
		var reqs_label = Label.new()
		reqs_label.text = reqs
		reqs_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
		reqs_label.add_theme_font_size_override("font_size", 10)
		vbox.add_child(reqs_label)

	# Price
	var price = ShopSystem.get_spell_cost(spell_id)
	var price_label = Label.new()
	price_label.text = "%d gold" % price
	price_label.add_theme_font_size_override("font_size", 12)
	var can_afford = GameState.can_afford(price)
	price_label.add_theme_color_override("font_color", AFFORDABLE_COLOR if can_afford else UNAFFORDABLE_COLOR)
	vbox.add_child(price_label)

	# Learn button(s): guilds show one "Buy" button teaching the whole party,
	# regular shops show one button per party member.
	var party = CharacterSystem.get_party()
	var shop_type = current_shop.get("type", "")
	var is_guild = shop_type == "spell_guild" or shop_type == "domain_spell_trainer"

	if party.is_empty():
		var no_party = Label.new()
		no_party.text = "No party members"
		no_party.add_theme_font_size_override("font_size", 11)
		vbox.add_child(no_party)
	elif is_guild:
		# Single "Buy" button — teaches every party member who can cast it and
		# doesn't know it yet (see _guild_learners)
		var all_known = party.all(func(c): return CharacterSystem.knows_spell(c, spell_id))
		var learners := _guild_learners(spell_id)
		var learn_btn = Button.new()
		learn_btn.add_theme_font_size_override("font_size", 11)
		if all_known:
			learn_btn.text = "Known by all"
		elif learners.is_empty():
			learn_btn.text = "Nobody qualifies"
			learn_btn.tooltip_text = reqs
		else:
			learn_btn.text = "Buy"
			var names: Array = learners.map(func(c): return c.get("name", "?"))
			learn_btn.tooltip_text = "Teaches: " + ", ".join(names)
		learn_btn.disabled = learners.is_empty() or not can_afford
		learn_btn.pressed.connect(func(): _on_guild_learn_spell_pressed(spell_id))
		vbox.add_child(learn_btn)
	else:
		for character in party:
			var char_name = character.get("name", "Unknown")
			var knows = CharacterSystem.knows_spell(character, spell_id)

			var learn_btn = Button.new()
			learn_btn.text = char_name + (" (known)" if knows else "")
			learn_btn.add_theme_font_size_override("font_size", 11)
			learn_btn.disabled = knows or not can_afford
			learn_btn.pressed.connect(func(): _on_learn_spell_pressed(character, spell_id))
			vbox.add_child(learn_btn)

	# Tooltip on hover — build a minimal item-like dict for the shared tooltip
	slot.mouse_entered.connect(func():
		if item_tooltip:
			var desc = _build_spell_description(spell_data)
			var spell_item := {
				"name": spell_data.get("name", spell_id),
				"type": "Spell",
				"rarity": "common",
				"description": desc
			}
			item_tooltip.show_item(spell_item, get_global_mouse_position()))
	slot.mouse_exited.connect(_on_item_hover_end)

	spells_grid.add_child(slot)


## Build a compact description string for a spell, used in the shop tooltip.
## Computes damage/heal values using the player character's spellpower if available.
func _build_spell_description(spell_data: Dictionary) -> String:
	var parts: Array[String] = []

	# Get player's spellpower for stat calculations
	var player = CharacterSystem.get_player()
	var spellpower: int = 0
	if not player.is_empty():
		spellpower = player.get("derived", {}).get("spellpower", 0)

	if "description" in spell_data:
		parts.append(spell_data.description)

	# What the spell does, from its effects (SpellInfo).
	if SpellInfo.deals_damage(spell_data):
		var dtype: String = SpellInfo.damage_type_of(spell_data)
		var actual_dmg: int = SpellInfo.damage_of(spell_data) + int(spellpower / 2)
		parts.append("Damage: %d (%s)" % [actual_dmg, dtype.capitalize()])

	var heal = SpellInfo.heal_of(spell_data)
	if heal is String:
		parts.append("Heals: in full")
	elif heal != null:
		var actual_heal: int = int(heal) + int(spellpower / 2)
		parts.append("Heals: %d" % actual_heal)

	var statuses: Array[String] = SpellInfo.statuses_applied(spell_data)
	if not statuses.is_empty():
		parts.append("Inflicts: %s" % ", ".join(statuses))

	var target = spell_data.get("target", {})
	var range_val = target.get("range", "ranged")
	parts.append("Range: %s" % str(range_val).capitalize())

	if "area" in spell_data:
		parts.append("Area: %s" % AoEResolver.describe(spell_data.area))

	var mana_cost: int = SpellInfo.mana_cost(spell_data)
	if mana_cost > 0:
		parts.append("Mana: %d" % mana_cost)

	return "\n".join(parts)


# ============================================
# TRAINING TAB
# ============================================

func _populate_training_tab() -> void:
	# Clear existing
	for child in training_container.get_children():
		child.queue_free()

	# Veteran's Camp mode: skills are chosen at map-gen time, each slot one-use
	var selected_skills: Array = _location_data.get("selected_skills", [])
	if not selected_skills.is_empty():
		_populate_veteran_training(selected_skills, _location_data.get("claimed", []))
		return

	var training = current_shop.get("training", {})
	var attributes = training.get("attributes", [])
	var skills = training.get("skills", [])

	if attributes.is_empty() and skills.is_empty():
		var empty_label = Label.new()
		empty_label.text = "No training available"
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		training_container.add_child(empty_label)
		return

	# Attribute training
	if not attributes.is_empty():
		var attr_header = Label.new()
		attr_header.text = "Attribute Training"
		attr_header.add_theme_font_size_override("font_size", 16)
		attr_header.add_theme_color_override("font_color", GOLD_COLOR)
		training_container.add_child(attr_header)

		# No single price to show any more: an attribute point is priced off the
		# character's current value, and off how many lessons they have already
		# bought here. Each button carries its own number.
		var price_label = Label.new()
		price_label.text = "Priced per character. %d lessons each, then this trainer is done." \
			% ShopSystem.TRAINING_PURCHASE_CAP
		price_label.add_theme_font_size_override("font_size", 12)
		training_container.add_child(price_label)

		for attr in attributes:
			_create_training_option("attribute", attr)

		training_container.add_child(HSeparator.new())

	# Skill training
	if not skills.is_empty():
		var skill_header = Label.new()
		skill_header.text = "Skill Training"
		skill_header.add_theme_font_size_override("font_size", 16)
		skill_header.add_theme_color_override("font_color", GOLD_COLOR)
		training_container.add_child(skill_header)

		for skill in skills:
			_create_skill_training_option(skill)


func _create_training_option(training_type: String, target: String) -> void:
	var party = CharacterSystem.get_party()
	if party.is_empty():
		return

	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	training_container.add_child(hbox)

	var label = Label.new()
	label.text = target.capitalize()
	label.custom_minimum_size.x = 100
	hbox.add_child(label)

	for character in party:
		var char_name = character.get("name", "?")
		var current_val = character.get("attributes", {}).get(target, 10)
		var lessons_left: int = ShopSystem.get_training_lessons_left(character)

		var btn = Button.new()
		btn.add_theme_font_size_override("font_size", 11)

		if lessons_left <= 0:
			btn.text = "%s (%d) — taught out" % [char_name, current_val]
			btn.disabled = true
			btn.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.4))
		else:
			var price: int = ShopSystem.get_attribute_training_cost(character, target)
			btn.text = "%s (%d) — %dg" % [char_name, current_val, price]
			btn.disabled = not GameState.can_afford(price)
			btn.pressed.connect(func(): _on_train_attribute_pressed(character, target))

		hbox.add_child(btn)


func _create_skill_training_option(skill: String) -> void:
	var party = CharacterSystem.get_party()
	if party.is_empty():
		return

	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	training_container.add_child(hbox)

	var label = Label.new()
	label.text = skill.capitalize()
	label.custom_minimum_size.x = 100
	hbox.add_child(label)

	var trainer_cap: int = ShopSystem.get_trainer_skill_cap()

	for character in party:
		var char_name = character.get("name", "?")
		var current_level = character.get("skills", {}).get(skill, 0)

		var btn = Button.new()
		btn.add_theme_font_size_override("font_size", 11)

		if current_level >= trainer_cap:
			btn.text = "%s (Lv.%d) - Capped" % [char_name, current_level]
			btn.disabled = true
			btn.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.4))
		elif ShopSystem.get_training_lessons_left(character) <= 0:
			btn.text = "%s (Lv.%d) - taught out" % [char_name, current_level]
			btn.disabled = true
			btn.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.4))
		else:
			var price = ShopSystem.get_skill_training_cost(current_level, character)
			var can_afford = GameState.can_afford(price) and price > 0
			btn.text = "%s (Lv.%d) - %dg" % [char_name, current_level, price]
			btn.disabled = not can_afford
			btn.pressed.connect(func(): _on_train_skill_pressed(character, skill))

		hbox.add_child(btn)


func _populate_veteran_training(selected_skills: Array, claimed: Array) -> void:
	var header := Label.new()
	header.text = "Combat Training  (one character per slot)"
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", GOLD_COLOR)
	training_container.add_child(header)
	training_container.add_child(HSeparator.new())

	for i in range(selected_skills.size()):
		var skill: String = selected_skills[i]
		var is_claimed: bool = i < claimed.size() and claimed[i]

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)

		var lbl := Label.new()
		lbl.text = skill.replace("_", " ").capitalize()
		lbl.custom_minimum_size.x = 110
		hbox.add_child(lbl)

		if is_claimed:
			var taken := Label.new()
			taken.text = "[ Taken ]"
			taken.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
			hbox.add_child(taken)
		else:
			var trainer_cap: int = ShopSystem.get_trainer_skill_cap()
			for character in CharacterSystem.get_party():
				var current_level: int = character.get("skills", {}).get(skill, 0)

				var btn := Button.new()
				btn.add_theme_font_size_override("font_size", 11)

				if current_level >= trainer_cap:
					btn.text = "%s (Lv.%d) — Capped" % [character.get("name", "?"), current_level]
					btn.disabled = true
					btn.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.4))
				elif ShopSystem.get_training_lessons_left(character) <= 0:
					btn.text = "%s (Lv.%d) — taught out" % [character.get("name", "?"), current_level]
					btn.disabled = true
					btn.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.4))
				else:
					var price: int = ShopSystem.get_skill_training_cost(current_level, character)
					var can_afford: bool = GameState.can_afford(price) and price > 0
					btn.text = "%s (Lv.%d) — %dg" % [character.get("name", "?"), current_level, price]
					btn.disabled = not can_afford
					btn.pressed.connect(func(): _on_veteran_train_pressed(i, character, skill))
				hbox.add_child(btn)

		training_container.add_child(hbox)


func _on_veteran_train_pressed(slot_index: int, character: Dictionary, skill: String) -> void:
	var current_level: int = character.get("skills", {}).get(skill, 0)
	var price: int = ShopSystem.get_skill_training_cost(current_level, character)
	if not GameState.can_afford(price):
		return

	var result: Dictionary = ShopSystem.buy_skill_training(character, skill)
	if not result.get("success", false):
		return

	# Persist claimed state in the map object
	var obj_id: String = _location_data.get("_object_id", "")
	if obj_id != "":
		var new_claimed: Array = _location_data.get("claimed", [false, false]).duplicate()
		new_claimed[slot_index] = true
		_location_data["claimed"] = new_claimed
		MapManager.update_object_data(obj_id, "claimed", new_claimed)

	_populate_training_tab()


# ============================================
# COMPANIONS TAB
# ============================================

const MAX_COMPANIONS_SHOWN := 3  # How many companions to show per visit

func _populate_companions_tab() -> void:
	for child in companions_container.get_children():
		child.queue_free()

	var available: Array = current_shop.get("available_companions", []).duplicate()
	if available.is_empty():
		return  # Tab is hidden by _setup_tabs() when no companions — no label needed

	# Build set of companion_ids already in the party
	var party_companion_ids: Array[String] = []
	for member in CharacterSystem.get_party():
		if member.has("companion_id"):
			party_companion_ids.append(member.companion_id)

	# Remove already-recruited companions, then shuffle and cap the list
	available = available.filter(func(id): return not id in party_companion_ids)
	# Guard against cross-realm rosters: a companion tagged for another realm
	# never appears here, even if a shop's list was copied from another realm.
	# Companions with realm "any" are deliberately realm-agnostic.
	var current_realm: String = GameState.current_world
	available = available.filter(func(id):
		var def_realm: String = CompanionSystem.get_definition(id).get("realm", "any")
		return def_realm == "any" or def_realm == current_realm
	)
	available.shuffle()
	if available.size() > MAX_COMPANIONS_SHOWN:
		available = available.slice(0, MAX_COMPANIONS_SHOWN)

	var shown := 0
	for companion_id in available:
		var def: Dictionary = CompanionSystem.get_definition(companion_id)
		if def.is_empty():
			push_warning("shop_ui: unknown companion id in shop: %s" % companion_id)
			continue
		_create_companion_panel(companion_id, def)
		shown += 1

	if shown == 0:
		var empty_label = Label.new()
		empty_label.text = "No companions available"
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		companions_container.add_child(empty_label)


func _create_companion_panel(companion_id: String, def: Dictionary) -> void:
	# Price scales with party progress — see CompanionSystem.get_recruit_cost()
	var cost: int = CompanionSystem.get_recruit_cost(companion_id)
	var can_afford: bool = GameState.can_afford(cost)
	var party_full: bool = CharacterSystem.get_party().size() >= CharacterSystem.get_max_party_size()

	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 140)

	var style = UIStyle.make_stylebox(Color(0.4, 0.3, 0.55), 2, 4, 0)
	style.bg_color = Color(0.12, 0.1, 0.18, 0.9)
	panel.add_theme_stylebox_override("panel", style)

	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	# Name row: name left, cost right
	var name_row = HBoxContainer.new()
	vbox.add_child(name_row)

	var name_label = Label.new()
	name_label.text = def.get("name", companion_id)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 18)
	name_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.75))
	name_row.add_child(name_label)

	var cost_label = Label.new()
	cost_label.text = "%d gold" % cost
	cost_label.add_theme_font_size_override("font_size", 14)
	cost_label.add_theme_color_override("font_color",
		GOLD_COLOR if can_afford else UNAFFORDABLE_COLOR)
	name_row.add_child(cost_label)

	# Race · Background identity line
	var birth_name: String = def.get("birth", "").replace("_", " ").capitalize()
	var bg_name: String = def.get("background", "").replace("_", " ").capitalize()
	var identity_label = Label.new()
	identity_label.text = "%s · %s" % [birth_name, bg_name]
	identity_label.add_theme_font_size_override("font_size", 12)
	identity_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	vbox.add_child(identity_label)

	vbox.add_child(HSeparator.new())

	# Flavor text
	var flavor_label = Label.new()
	flavor_label.text = def.get("flavor_text", "")
	flavor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	flavor_label.add_theme_font_size_override("font_size", 12)
	flavor_label.add_theme_color_override("font_color", Color(0.7, 0.68, 0.65))
	vbox.add_child(flavor_label)

	# Recruit button, right-aligned
	var btn_row = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(btn_row)

	var recruit_btn = Button.new()
	recruit_btn.text = "Party Full" if party_full else "Recruit"
	recruit_btn.add_theme_font_size_override("font_size", 13)
	recruit_btn.disabled = not can_afford or party_full
	recruit_btn.pressed.connect(func(): _on_recruit_companion_pressed(companion_id))
	btn_row.add_child(recruit_btn)

	companions_container.add_child(panel)


# ============================================
# REST TAB
# ============================================

func _populate_rest_tab() -> void:
	for child in rest_container.get_children():
		child.queue_free()

	var rest_data: Dictionary = current_shop.get("rest", {})
	var healing_data: Dictionary = current_shop.get("healing", {})
	if rest_data.is_empty() and healing_data.is_empty():
		return
	if rest_data.is_empty():
		_populate_healing_section(healing_data)
		return

	var price_mod: float = current_shop.get("price_modifier", 1.0)
	var teapot_cost: int = int(rest_data.get("teapot_cost", 30) * price_mod)
	var night_cost: int = int(rest_data.get("night_cost", 80) * price_mod)
	var teapot_pct: int = rest_data.get("teapot_restore_pct", 50)
	var night_pct: int = rest_data.get("night_restore_pct", 100)
	var teapot_food: int = rest_data.get("teapot_food", 0)
	var night_food: int = rest_data.get("night_food", 0)

	# Party status summary
	for character in CharacterSystem.get_party():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var name_lbl := Label.new()
		name_lbl.text = character.get("name", "?")
		name_lbl.custom_minimum_size.x = 90
		row.add_child(name_lbl)

		var derived: Dictionary = character.get("derived", {})
		var max_hp: int = derived.get("max_hp", 0)
		var max_mp: int = derived.get("max_mana", 0)
		var max_st: int = derived.get("max_stamina", 0)
		var cur_hp: int = derived.get("current_hp", max_hp)
		var cur_mp: int = derived.get("current_mana", max_mp)
		var cur_st: int = derived.get("current_stamina", max_st)

		var status_lbl := Label.new()
		status_lbl.text = "HP %d/%d   MP %d/%d   ST %d/%d" % [cur_hp, max_hp, cur_mp, max_mp, cur_st, max_st]
		status_lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(status_lbl)
		rest_container.add_child(row)

	rest_container.add_child(HSeparator.new())

	_add_rest_option("Order a teapot", teapot_pct, teapot_cost, teapot_food)
	_add_rest_option("Stay for the night", night_pct, night_cost, night_food)

	if not healing_data.is_empty():
		_populate_healing_section(healing_data)


## Wound-healing service — shops with a "healing": {"medicine_level": N} block.
## Each party member with wounds treatable at this facility gets a Treat button;
## cost scales with each wound's cure difficulty.
func _populate_healing_section(healing_data: Dictionary) -> void:
	var med_level: int = int(healing_data.get("medicine_level", 4))
	var price_mod: float = current_shop.get("price_modifier", 1.0)

	rest_container.add_child(HSeparator.new())
	var hdr := Label.new()
	hdr.text = "— Healing —"
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.add_theme_color_override("font_color", Color(0.55, 0.85, 0.6))
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rest_container.add_child(hdr)

	var any_wounded := false
	for character in CharacterSystem.get_party():
		var wounds: Array = character.get("wounds", [])
		if wounds.is_empty():
			continue
		any_wounded = true

		var treatable_names: Array[String] = []
		var untreatable_names: Array[String] = []
		var cost := 0
		for entry in wounds:
			var wdef: Dictionary = WoundSystem.WOUND_TYPES.get(entry.get("id", ""), {})
			var wname: String = wdef.get("display_name", entry.get("id", "?"))
			if med_level >= wdef.get("cure_medicine_level", 99):
				treatable_names.append(wname)
				cost += int((20 + 15 * int(wdef.get("cure_medicine_level", 2))) * price_mod)
			else:
				untreatable_names.append(wname)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		rest_container.add_child(row)

		var lbl := Label.new()
		var parts: Array[String] = []
		if not treatable_names.is_empty():
			parts.append(", ".join(treatable_names))
		if not untreatable_names.is_empty():
			parts.append("(beyond this healer: %s)" % ", ".join(untreatable_names))
		lbl.text = "%s — %s" % [character.get("name", "?"), "  ".join(parts)]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)

		if not treatable_names.is_empty():
			var cost_lbl := Label.new()
			cost_lbl.text = "%d gold" % cost
			var can_afford: bool = GameState.can_afford(cost)
			cost_lbl.add_theme_color_override("font_color", AFFORDABLE_COLOR if can_afford else UNAFFORDABLE_COLOR)
			cost_lbl.custom_minimum_size.x = 70
			row.add_child(cost_lbl)

			var btn := Button.new()
			btn.text = "Treat"
			btn.disabled = not can_afford
			btn.pressed.connect(func(): _on_heal_wounds_pressed(character, cost, med_level))
			row.add_child(btn)

	if not any_wounded:
		var none_lbl := Label.new()
		none_lbl.text = "The party carries no lasting wounds."
		none_lbl.add_theme_font_size_override("font_size", 12)
		none_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		rest_container.add_child(none_lbl)


func _on_heal_wounds_pressed(character: Dictionary, cost: int, med_level: int) -> void:
	if not GameState.can_afford(cost):
		return
	GameState.spend_gold(cost)
	var result: Dictionary = WoundSystem.heal_at_facility(character, med_level)
	for msg in result.get("messages", []):
		print("ShopUI healing: %s — %s" % [character.get("name", "?"), msg])
	_update_gold_display()
	_populate_rest_tab()


func _add_rest_option(label: String, restore_pct: int, cost: int, food_restore: int = 0) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	rest_container.add_child(row)

	var lbl := Label.new()
	var desc = "%s  (%d%% restore" % [label, restore_pct]
	if food_restore > 0:
		desc += ", +%d food" % food_restore
	desc += ")"
	lbl.text = desc
	lbl.custom_minimum_size.x = 260
	row.add_child(lbl)

	var cost_lbl := Label.new()
	cost_lbl.text = "%d gold" % cost
	var can_afford: bool = GameState.can_afford(cost)
	cost_lbl.add_theme_color_override("font_color", AFFORDABLE_COLOR if can_afford else UNAFFORDABLE_COLOR)
	cost_lbl.custom_minimum_size.x = 70
	row.add_child(cost_lbl)

	var btn := Button.new()
	btn.text = "Rest"
	btn.disabled = not can_afford
	btn.pressed.connect(func(): _on_rest_pressed(restore_pct, cost, food_restore))
	row.add_child(btn)


func _on_rest_pressed(restore_pct: int, cost: int, food_restore: int = 0) -> void:
	if not GameState.can_afford(cost):
		return
	GameState.spend_gold(cost)

	for character in CharacterSystem.get_party():
		var derived: Dictionary = character.get("derived", {})
		var max_hp: int = derived.get("max_hp", 0)
		var max_mp: int = derived.get("max_mana", 0)
		var max_st: int = derived.get("max_stamina", 0)
		var cur_hp: int = derived.get("current_hp", max_hp)
		var cur_mp: int = derived.get("current_mana", max_mp)
		var cur_st: int = derived.get("current_stamina", max_st)

		character.derived["current_hp"] = mini(cur_hp + int(float(max_hp - cur_hp) * restore_pct / 100.0), max_hp)
		character.derived["current_mana"] = mini(cur_mp + int(float(max_mp - cur_mp) * restore_pct / 100.0), max_mp)
		character.derived["current_stamina"] = mini(cur_st + int(float(max_st - cur_st) * restore_pct / 100.0), max_st)

	if food_restore > 0:
		GameState.add_supply("food", food_restore)

	_update_gold_display()
	_populate_rest_tab()


# ============================================
# INVENTORY (for selling)
# ============================================

func _populate_inventory() -> void:
	# Clear existing
	for child in inventory_grid.get_children():
		child.queue_free()

	if not ShopSystem.shop_buys_items():
		var no_buy_label = Label.new()
		no_buy_label.text = "This shop doesn't buy items"
		no_buy_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		inventory_grid.add_child(no_buy_label)
		return

	var inventory = ItemSystem.get_inventory()
	if inventory.is_empty():
		var empty_label = Label.new()
		empty_label.text = "Inventory empty"
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		inventory_grid.add_child(empty_label)
		return

	for entry in inventory:
		var item_id = entry.item_id
		var quantity = entry.quantity
		if quantity > 0:
			_create_item_slot(item_id, quantity, false)


# ============================================
# EVENT HANDLERS
# ============================================

func _on_buy_item_pressed(item_id: String) -> void:
	var result = ShopSystem.buy_item(item_id)
	if result.success:
		if result.has("supply_gained"):
			# Supply items (food, etc.) go straight to the party pool
			print("Purchased: %s — +%d %s" % [result.item_name, result.supply_gained, result.supply_type])
		else:
			print("Purchased: ", result.item_name, " for ", result.price, " gold")
		_refresh_display()
	else:
		print("Purchase failed: ", result.reason)


func _on_sell_item_pressed(item_id: String) -> void:
	var result = ShopSystem.sell_item(item_id)
	if result.success:
		print("Sold: ", result.item_name, " for ", result.price, " gold")
		_refresh_display()
	else:
		print("Sale failed: ", result.reason)


func _on_learn_spell_pressed(character: Dictionary, spell_id: String) -> void:
	var result = ShopSystem.buy_spell(character, spell_id)
	if result.success:
		print(character.name, " learned: ", result.spell_name)
		_refresh_display()
	else:
		print("Learning failed: ", result.reason)


## Party members a guild would teach this spell to: those who don't know it
## yet AND whose skills let them cast it (CharacterSystem.meets_spell_skill).
func _guild_learners(spell_id: String) -> Array:
	var spell: Dictionary = CombatManager.get_spell(spell_id)
	return CharacterSystem.get_party().filter(func(c):
		return not CharacterSystem.knows_spell(c, spell_id) \
			and CharacterSystem.meets_spell_skill(c, spell))


## Guild spell purchase — charges once, teaches every qualified party member.
## (Decided 2026-09-26: guilds used to teach everyone regardless of skill,
## which left spells in spellbooks nobody could cast. Now they teach only
## those who meet the spell's skill requirement.)
func _on_guild_learn_spell_pressed(spell_id: String) -> void:
	var learners := _guild_learners(spell_id)
	if learners.is_empty():
		print("Guild purchase failed: nobody in the party qualifies")
		return
	var price = ShopSystem.get_spell_cost(spell_id)
	if not GameState.can_afford(price):
		print("Guild purchase failed: not enough gold")
		return

	GameState.spend_gold(price)
	ShopSystem.spell_purchased.emit(spell_id, price)

	for character in learners:
		CharacterSystem.learn_spell(character, spell_id)

	_refresh_display()


func _on_train_attribute_pressed(character: Dictionary, attribute: String) -> void:
	var result = ShopSystem.buy_attribute_training(character, attribute)
	if result.success:
		print(character.name, "'s ", attribute, " increased to ", result.new_value)
		_refresh_display()
	else:
		print("Training failed: ", result.reason)


func _on_train_skill_pressed(character: Dictionary, skill: String) -> void:
	var result = ShopSystem.buy_skill_training(character, skill)
	if result.success:
		print(character.name, "'s ", skill, " increased to level ", result.new_level)
		_refresh_display()
	else:
		print("Training failed: ", result.reason)


func _on_close_pressed() -> void:
	close_shop()


func _on_gold_changed(_new_amount: int, _change: int) -> void:
	_update_gold_display()
	# The most you can stake is what you are carrying, so the picker follows.
	if visible:
		_update_invest_bar()


func _on_item_purchased(_item_id: String, _price: int) -> void:
	_refresh_display()


func _on_item_sold(_item_id: String, _price: int) -> void:
	_refresh_display()


func _on_spell_purchased(_spell_id: String, _price: int) -> void:
	_refresh_display()


func _on_training_purchased(_type: String, _target: String, _price: int) -> void:
	_refresh_display()


func _on_recruit_companion_pressed(companion_id: String) -> void:
	var result: Dictionary = CompanionSystem.recruit(companion_id)
	if not result.is_empty():
		_refresh_display()
	else:
		print("shop_ui: recruitment failed for companion: ", companion_id)


func _refresh_display() -> void:
	_update_gold_display()
	_populate_items_tab()
	_populate_spells_tab()
	_populate_training_tab()
	_populate_companions_tab()
	_populate_rest_tab()
	_populate_inventory()
	_update_barter_bar()
	_update_invest_bar()


func _on_item_hover(item: Dictionary, control: Control) -> void:
	if item_tooltip and not item.is_empty():
		var mouse_pos = get_global_mouse_position()
		item_tooltip.show_item(item, mouse_pos)


func _on_item_hover_end() -> void:
	if item_tooltip:
		item_tooltip.hide_tooltip()


func _exit_tree() -> void:
	if item_tooltip and is_instance_valid(item_tooltip):
		var tooltip_parent = item_tooltip.get_parent()
		if tooltip_parent and tooltip_parent is CanvasLayer:
			tooltip_parent.queue_free()
		else:
			item_tooltip.queue_free()


# ============================================
# BARTER
#
# Goods against goods, with gold settling the difference. The point of it is
# the shop purse: "sell the sword, buy the armour" is one exchange the shop
# can afford even with an empty till, but as two transactions a poor shop
# cannot do it at all. ShopSystem prices the basket; this draws it.
# ============================================

## The toggle in the footer and the basket bar above it. Built in code rather
## than in the scene so the shop scene stays as it is.
func _ensure_barter_widgets() -> void:
	var footer: HBoxContainer = close_button.get_parent()
	var column: VBoxContainer = footer.get_parent()

	if _barter_toggle == null:
		_barter_toggle = Button.new()
		_barter_toggle.toggle_mode = true
		_barter_toggle.text = "Barter"
		_barter_toggle.add_theme_font_size_override("font_size", 12)
		_barter_toggle.toggled.connect(_on_barter_toggled)
		footer.add_child(_barter_toggle)
		footer.move_child(_barter_toggle, 0)

	if _barter_bar == null:
		_barter_bar = PanelContainer.new()
		var style := UIStyle.make_stylebox(Color(0.45, 0.38, 0.22), 2, 4, 0)
		style.bg_color = Color(0.12, 0.10, 0.16, 0.95)
		_barter_bar.add_theme_stylebox_override("panel", style)

		var margin := MarginContainer.new()
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 8)
		_barter_bar.add_child(margin)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		margin.add_child(row)

		_barter_lines = VBoxContainer.new()
		_barter_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_barter_lines.add_theme_constant_override("separation", 2)
		row.add_child(_barter_lines)

		_barter_confirm = Button.new()
		_barter_confirm.add_theme_font_size_override("font_size", 12)
		_barter_confirm.pressed.connect(_on_barter_confirm)
		row.add_child(_barter_confirm)

		column.add_child(_barter_bar)
		column.move_child(_barter_bar, footer.get_index())

	# Only a shop that takes goods can trade in them.
	_barter_toggle.visible = ShopSystem.shop_buys_items()


func _reset_barter() -> void:
	selected_barter_items.clear()
	barter_wanted.clear()
	barter_mode = false
	if _barter_toggle:
		_barter_toggle.set_pressed_no_signal(false)
	if _barter_bar:
		_barter_bar.visible = false


func _on_barter_toggled(pressed: bool) -> void:
	barter_mode = pressed
	selected_barter_items.clear()
	barter_wanted.clear()
	_refresh_display()


## The per-slot controls while bartering: add one, or step the count of one
## already in the basket. Most gear is a single item, but supplies stack and
## offering three of something should not mean three separate widgets.
func _make_barter_controls(item_id: String, quantity: int, is_shop_item: bool) -> Control:
	var basket: Array = barter_wanted if is_shop_item else selected_barter_items
	var held: int = basket.count(item_id)

	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	if not is_shop_item and not ShopSystem.can_sell_item_here(item_id):
		var refused := Label.new()
		refused.text = "Won't take"
		refused.add_theme_font_size_override("font_size", 12)
		refused.add_theme_color_override("font_color", UNAFFORDABLE_COLOR)
		box.add_child(refused)
		return box

	if held <= 0:
		var add := Button.new()
		add.text = "Want" if is_shop_item else "Offer"
		add.add_theme_font_size_override("font_size", 12)
		add.pressed.connect(func(): _barter_step(item_id, is_shop_item, 1))
		box.add_child(add)
		return box

	var less := Button.new()
	less.text = "−"
	less.add_theme_font_size_override("font_size", 12)
	less.pressed.connect(func(): _barter_step(item_id, is_shop_item, -1))
	box.add_child(less)

	var count := Label.new()
	count.text = "in deal: %d" % held
	count.add_theme_font_size_override("font_size", 12)
	count.add_theme_color_override("font_color", GOLD_COLOR)
	box.add_child(count)

	var more := Button.new()
	more.text = "+"
	more.add_theme_font_size_override("font_size", 12)
	more.disabled = quantity > 0 and held >= quantity
	more.pressed.connect(func(): _barter_step(item_id, is_shop_item, 1))
	box.add_child(more)

	return box


func _barter_step(item_id: String, is_shop_item: bool, delta: int) -> void:
	var basket: Array = barter_wanted if is_shop_item else selected_barter_items
	if delta > 0:
		basket.append(item_id)
	else:
		basket.erase(item_id)  # erase() drops the first match, which is what we want
	_refresh_display()


func _barter_line(text: String, color: Color, size: int = 12) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	_barter_lines.add_child(label)


## Redraw the basket summary from ShopSystem's own pricing, so what the player
## reads is what the transaction will do.
func _update_barter_bar() -> void:
	if _barter_bar == null:
		return
	_barter_bar.visible = barter_mode
	if not barter_mode:
		return

	for child in _barter_lines.get_children():
		child.queue_free()

	if selected_barter_items.is_empty() and barter_wanted.is_empty():
		_barter_line("Pick what you are offering and what you want.",
			Color(0.65, 0.65, 0.65))
		_barter_confirm.text = "Trade"
		_barter_confirm.disabled = true
		return

	var deal: Dictionary = ShopSystem.evaluate_barter(selected_barter_items, barter_wanted)

	_barter_line("You offer %d — worth %d gold" % [selected_barter_items.size(),
		int(deal.get("give_value", 0))], Color(0.8, 0.8, 0.85))
	_barter_line("You want %d — worth %d gold" % [barter_wanted.size(),
		int(deal.get("take_value", 0))], Color(0.8, 0.8, 0.85))

	if not deal.get("ok", false):
		_barter_line(str(deal.get("reason", "No deal")), UNAFFORDABLE_COLOR, 13)
		_barter_confirm.text = "Trade"
		_barter_confirm.disabled = true
		return

	var to_player: int = int(deal.get("gold_to_player", 0))
	var from_player: int = int(deal.get("gold_from_player", 0))
	var shortfall: int = int(deal.get("shortfall", 0))

	if from_player > 0:
		_barter_line("You pay %d gold" % from_player, GOLD_COLOR, 13)
	elif to_player > 0:
		_barter_line("They pay you %d gold" % to_player, AFFORDABLE_COLOR, 13)
	elif shortfall <= 0:
		_barter_line("An even trade", AFFORDABLE_COLOR, 13)

	_barter_confirm.disabled = false
	if shortfall > 0:
		# The whole reason barter exists: the deal is still worth taking, and
		# the player decides that rather than discovering it afterwards.
		_barter_line("They cannot find the rest — you will not get %d gold of change."
			% shortfall, UNAFFORDABLE_COLOR, 13)
		_barter_confirm.text = "Trade anyway"
	else:
		_barter_confirm.text = "Trade"


func _on_barter_confirm() -> void:
	# The bar has already shown any shortfall, so the click IS the player
	# accepting it — there is no second modal to dismiss.
	var result: Dictionary = ShopSystem.execute_barter(
		selected_barter_items, barter_wanted, true)
	if not result.get("success", false):
		print("Barter failed: ", result.get("reason", "?"))
		_refresh_display()
		return

	selected_barter_items.clear()
	barter_wanted.clear()
	_refresh_display()


# ============================================
# INVESTMENT (Trade 4 perk)
#
# A bar above the footer, like the barter bar. It appears only where there is
# something to say: the party has the perk and is standing in a settlement,
# or there is already money working here (that is shown even without the
# perk — whoever learned it may have died, but the money is still owed).
# ShopSystem holds the rules; this only draws them.
# ============================================

func _ensure_invest_widgets() -> void:
	if _invest_bar != null:
		return
	var footer: HBoxContainer = close_button.get_parent()
	var column: VBoxContainer = footer.get_parent()

	_invest_bar = PanelContainer.new()
	var style := UIStyle.make_stylebox(Color(0.45, 0.38, 0.22), 2, 4, 0)
	style.bg_color = Color(0.12, 0.10, 0.16, 0.95)
	_invest_bar.add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	_invest_bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	# The label says what is happening here: a payout, a stake still growing,
	# or what an investment would return.
	_invest_label = Label.new()
	_invest_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_invest_label.add_theme_font_size_override("font_size", 12)
	row.add_child(_invest_label)

	# Amount picker: fixed steps of INVESTMENT_STEP, capped at the gold carried.
	_invest_spin = SpinBox.new()
	_invest_spin.step = ShopSystem.INVESTMENT_STEP
	_invest_spin.min_value = ShopSystem.INVESTMENT_MIN
	_invest_spin.suffix = "g"
	_invest_spin.custom_minimum_size = Vector2(110, 0)
	_invest_spin.value_changed.connect(func(_v: float) -> void: _update_invest_bar())
	row.add_child(_invest_spin)

	_invest_button = Button.new()
	_invest_button.text = "Invest"
	_invest_button.add_theme_font_size_override("font_size", 12)
	_invest_button.pressed.connect(_on_invest_pressed)
	row.add_child(_invest_button)

	column.add_child(_invest_bar)
	column.move_child(_invest_bar, footer.get_index())


func _update_invest_bar() -> void:
	if _invest_bar == null:
		return
	var standing: Dictionary = ShopSystem.get_investment_here()
	var check: Dictionary = ShopSystem.can_invest_here()
	var in_settlement: bool = ShopSystem.get_settlement_name() != "" \
		and str(current_shop.get("_object_id", "")) != ""
	var perk_here: bool = in_settlement and ShopSystem.party_can_invest()

	_invest_bar.visible = _invest_message != "" or not standing.is_empty() or perk_here
	if not _invest_bar.visible:
		return

	var lines: Array[String] = []
	if _invest_message != "":
		lines.append(_invest_message)
	if not standing.is_empty():
		var days_left: int = int(standing.get("due_day", 0)) - GameState.current_day
		lines.append("%d gold invested here returns %d in %d day%s." % [
			int(standing.get("amount", 0)), int(standing.get("payout", 0)),
			days_left, "" if days_left == 1 else "s"])

	# The picker and button only exist for someone who can invest here.
	_invest_spin.visible = perk_here and standing.is_empty()
	_invest_button.visible = _invest_spin.visible
	if _invest_spin.visible:
		var gold: int = GameState.get_gold()
		# Round the ceiling down to a whole step so the spinner never offers
		# an amount the party cannot pay.
		var top: int = maxi(ShopSystem.INVESTMENT_MIN,
			gold - gold % ShopSystem.INVESTMENT_STEP)
		_invest_spin.max_value = top
		_invest_spin.set_value_no_signal(clampf(_invest_spin.value, _invest_spin.min_value, top))
		if check.ok:
			var amount: int = int(_invest_spin.value)
			lines.append("Invest in %s: %d gold returns %d after %d days." % [
				ShopSystem.get_settlement_name(), amount,
				int(round(amount * ShopSystem.INVESTMENT_RETURN)), ShopSystem.INVESTMENT_DAYS])
			_invest_button.disabled = false
		else:
			lines.append(str(check.reason))
			_invest_button.disabled = true

	_invest_label.text = "\n".join(lines)
	_invest_label.add_theme_color_override("font_color",
		GOLD_COLOR if _invest_message != "" else Color(0.8, 0.8, 0.85))


func _on_invest_pressed() -> void:
	var result: Dictionary = ShopSystem.invest(int(_invest_spin.value))
	if result.get("success", false):
		_invest_message = "You leave %d gold with the merchants of %s." % [
			int(result.amount), ShopSystem.get_settlement_name()]
	else:
		_invest_message = str(result.get("reason", "The investment fell through."))
	_update_gold_display()
	_update_invest_bar()
