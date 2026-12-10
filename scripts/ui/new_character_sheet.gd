extends Control
## New Character Sheet - Clean implementation matching design mockup

# Left panel - top left (Name, Race, Background, XP)
@onready var name_label: Label = $HBox/LeftPanel/TopRow/TopLeft/Margin/Content/NameLabel
@onready var birth_label: Label = $HBox/LeftPanel/TopRow/TopLeft/Margin/Content/BirthLabel
@onready var background_label: Label = $HBox/LeftPanel/TopRow/TopLeft/Margin/Content/BackgroundLabel
@onready var xp_total_label: Label = $HBox/LeftPanel/TopRow/TopLeft/Margin/Content/XPTotalLabel
@onready var xp_free_label: Label = $HBox/LeftPanel/TopRow/TopLeft/Margin/Content/XPFreeLabel

# Left panel - top right (Karma)
@onready var karma_list: VBoxContainer = $HBox/LeftPanel/TopRow/TopRight/Margin/Content/KarmaList

# Left panel - bottom left (Main Attributes)
@onready var attributes_list: VBoxContainer = $HBox/LeftPanel/BottomRow/BottomLeft/Margin/Content/AttributesList

# Left panel - bottom right (Derived Stats)
@onready var derived_list: VBoxContainer = $HBox/LeftPanel/BottomRow/BottomRight/Margin/Content/DerivedList

# Right panel - Skills grid (8 columns x 5 rows)
@onready var skills_grid: GridContainer = $HBox/RightPanel/Margin/Content/SkillsGrid

# Right panel - Perks list (below skills)
@onready var perks_list: HFlowContainer = $"HBox/RightPanel/Margin/Content/PerksList"
@onready var perks_title: Label = $"HBox/RightPanel/Margin/Content/PerksTitle"
@onready var perks_separator: HSeparator = $"HBox/RightPanel/Margin/Content/PerksSeparator"

var current_character: Dictionary

func _ready() -> void:
	# Connect to signals
	CharacterSystem.character_updated.connect(_on_character_updated)
	
	# Wait one frame for autoloads to initialize
	await get_tree().process_frame
	
	# Display character
	refresh_display()

func refresh_display() -> void:
	current_character = CharacterSystem.get_player()
	
	if current_character.is_empty():
		print("No character yet")
		return
	
	# Update all sections
	update_header()
	update_karma()
	update_attributes()
	update_derived_stats()
	update_skills_grid()
	update_perks_list()

func update_header() -> void:
	name_label.text = current_character.name
	birth_label.text = current_character.get("birth", "").capitalize()
	background_label.text = current_character.background.capitalize()
	xp_total_label.text = "XP Total: " + str(current_character.get("xp_earned", current_character.xp))
	xp_free_label.text = "Free XP: " + str(current_character.xp)

func update_karma() -> void:
	# Clear existing
	for child in karma_list.get_children():
		child.queue_free()
	
	var karma_scores = KarmaSystem.karma_scores
	var realms = ["god", "asura", "human", "animal", "hungry_ghost", "hell"]
	
	for realm in realms:
		var hbox = HBoxContainer.new()
		
		var label = Label.new()
		label.text = realm.replace("_", " ").capitalize()
		label.custom_minimum_size.x = 100
		hbox.add_child(label)
		
		var value_label = Label.new()
		value_label.text = str(karma_scores[realm])
		hbox.add_child(value_label)
		
		karma_list.add_child(hbox)

func update_attributes() -> void:
	# Clear existing
	for child in attributes_list.get_children():
		child.queue_free()
	
	for attr_name in current_character.attributes:
		var value = current_character.attributes[attr_name]
		var cost = CharacterSystem.calculate_attribute_cost(value, 1)
		
		var hbox = HBoxContainer.new()
		
		var label = Label.new()
		label.text = attr_name.capitalize()
		label.custom_minimum_size.x = 80
		hbox.add_child(label)
		
		var value_label = Label.new()
		value_label.text = str(int(value))
		value_label.custom_minimum_size.x = 30
		hbox.add_child(value_label)

		var button = Button.new()
		button.text = "+" + str(int(cost))
		button.custom_minimum_size = Vector2(70, 0)
		button.disabled = current_character.xp < cost
		button.pressed.connect(func(): increase_attribute(attr_name))
		hbox.add_child(button)
		
		attributes_list.add_child(hbox)

func update_derived_stats() -> void:
	# Clear existing
	for child in derived_list.get_children():
		child.queue_free()
	
	var derived = current_character.derived
	var stats = [
		["HP", str(int(derived.current_hp)) + "/" + str(int(derived.max_hp))],
		["Mana", str(int(derived.current_mana)) + "/" + str(int(derived.max_mana))],
		["Init", str(int(derived.initiative))],
		["Dodge", str(int(derived.dodge))],
		["Crit", str(int(derived.crit_chance)) + "%"],
		["Weight", str(int(derived.weight_limit))]
	]
	
	for stat in stats:
		var hbox = HBoxContainer.new()
		
		var name_label = Label.new()
		name_label.text = stat[0]
		name_label.custom_minimum_size.x = 60
		hbox.add_child(name_label)
		
		var value_label = Label.new()
		value_label.text = stat[1]
		hbox.add_child(value_label)
		
		derived_list.add_child(hbox)

func update_skills_grid() -> void:
	# Clear existing
	for child in skills_grid.get_children():
		child.queue_free()
	
	# Element rows: Space, Air, Fire, Water, Earth
	var elements = ["space", "air", "fire", "water", "earth"]
	
	# Load skills data to map skills to elements
	var skills_by_element = get_skills_by_element()
	
	for element in elements:
		# Column 1: Element name and affinity
		var element_label = Label.new()
		element_label.text = element.capitalize() + "\nAff: " + str(int(current_character.elements[element]))
		element_label.custom_minimum_size = Vector2(100, 60)
		skills_grid.add_child(element_label)
		
		# Columns 2-8: Skills for this element
		var element_skills = skills_by_element.get(element, [])
		
		for i in range(7):  # 7 skill slots per row
			if i < element_skills.size():
				var skill_name = element_skills[i]
				var skill_level = current_character.skills.get(skill_name, 0)
				
				var skill_button = Button.new()
				skill_button.text = skill_name.replace("_", " ").capitalize() + "\nLv " + str(int(skill_level))
				skill_button.custom_minimum_size = Vector2(100, 60)
				
				if skill_level < 5:
					var cost = CharacterSystem.SKILL_COSTS[skill_level + 1] if skill_level < 5 else 0
					skill_button.disabled = current_character.xp < cost
					skill_button.pressed.connect(func(): upgrade_skill(skill_name))
				else:
					skill_button.disabled = true
				
				skills_grid.add_child(skill_button)
			else:
				# Empty slot
				var empty = Control.new()
				empty.custom_minimum_size = Vector2(100, 60)
				skills_grid.add_child(empty)

func get_skills_by_element() -> Dictionary:
	# Build element -> [skill_ids] mapping from PerkSystem's loaded skill data
	var result: Dictionary = {}
	for skill_id in PerkSystem._skill_elements:
		var element: String = PerkSystem._skill_elements[skill_id]
		if not element in result:
			result[element] = []
		result[element].append(skill_id)
	return result

func update_perks_list() -> void:
	# Clear existing
	for child in perks_list.get_children():
		child.queue_free()

	# Get all perks with full data from PerkSystem
	var character_perks = PerkSystem.get_character_perks(current_character)

	# Hide section if no perks yet
	var has_perks = character_perks.size() > 0
	perks_title.visible = has_perks
	perks_list.visible = has_perks
	perks_separator.visible = has_perks

	for perk_entry in character_perks:
		var perk_data: Dictionary = perk_entry.get("data", {})
		var perk_name: String = perk_data.get("name", perk_entry.get("id", "???"))
		var perk_desc: String = TooltipText.rules_text(str(perk_data.get("description", "")))

		var label = Label.new()
		label.text = perk_name
		# The hand-written description, then what the perk's data does.
		var data_lines: PackedStringArray = TooltipText.perk_lines(perk_data)
		label.tooltip_text = perk_desc if data_lines.is_empty() \
			else perk_desc + "\n\n" + "\n".join(Array(data_lines).map(func(l): return "• " + l))
		# Mouse filter must be Stop so the tooltip triggers on hover
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		perks_list.add_child(label)

func increase_attribute(attr_name: String) -> void:
	CharacterSystem.increase_attribute(current_character, attr_name, 1)

func upgrade_skill(skill_name: String) -> void:
	CharacterSystem.upgrade_skill(current_character, skill_name)

func _on_character_updated(_character: Dictionary) -> void:
	refresh_display()
