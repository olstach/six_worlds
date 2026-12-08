class_name WorldOps
extends RefCounted
## The map's own ops (stage 5): `travel`, `reveal` and `affect_mob`, what a
## world spell does on the map (their code was main_menu's translocation and
## its reveal / mob branches). Any effect list resolved off the battlefield
## may use them: a spell's `world_effects`, an event, a shrine.
##
## EffectResolver calls each once per effect. The aimed tile is
## ctx.target_pos, a chosen world ctx.event["world"]. Each returns the log
## entry with detail {"say": the toast's words, "refund": true when the
## caster should have its mana back (a gate with nowhere to open)}.

static func travel(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var how: String = str(effect.get("how", ""))
	var aim: Vector2i = ctx.target_pos
	match how:
		"sanctuary":
			var loc: Dictionary = GameState.last_healing_location
			if loc.is_empty():
				return _said("travel", false, "The clouds find no remembered sanctuary — visit a town or teahouse first", true)
			if loc.get("map_id", "") != MapManager.current_map_id:
				return _said("travel", false, "The gate cannot reach across realms", true)
			MapManager.teleport_party(Vector2i(int(loc.get("x", 0)), int(loc.get("y", 0))))
			return _said("travel", true, "The party steps through the clouds to %s" % loc.get("name", "sanctuary"))
		"tile":
			if aim.x < 0 or not MapManager.is_passable(aim):
				return _said("travel", false, "Nowhere to step to")
			MapManager.teleport_party(aim)
			return _said("travel", true, "The party steps across")
		"refuge":
			var haven: Dictionary = MapManager.nearest_object_of(
				MapManager.get_party_position(), MapManager.REVEAL_GROUPS["shelter"])
			if haven.is_empty():
				return _said("travel", false, "There is no refuge in this realm to reach for")
			MapManager.teleport_party(haven.get("position", MapManager.get_party_position()))
			return _said("travel", true, "The party is pulled to %s" % haven.get("name", "safety"))
		"excursion", "gate":
			return _shift_plane(effect, how == "gate", str(ctx.event.get("world", "")))
	return _said("travel", false, "Nothing happens")


## Planar Shift (excursion) and Planar Gate (gate). Both cross worlds; only
## the Gate keeps one. The Gate opens onto the next plane the party has not
## unlocked unless the caster chose a world (`chosen`); the Shift picks one.
static func _shift_plane(effect: Dictionary, permanent: bool, chosen: String) -> Dictionary:
	var candidates: Array[String] = []
	for world in GameState.WORLDS:
		if world == GameState.current_world:
			continue
		if permanent and world in GameState.unlocked_worlds:
			continue
		candidates.append(world)
	if candidates.is_empty():
		for world in GameState.WORLDS:
			if world != GameState.current_world:
				candidates.append(world)
	if candidates.is_empty():
		return _said("travel", false, "There is nowhere else to go")
	var destination: String = chosen
	if destination == "" or destination == GameState.current_world:
		destination = candidates[0] if permanent else candidates[randi() % candidates.size()]
	var here: String = MapManager.current_map_id
	var at: Vector2i = MapManager.get_party_position()
	var steps: int = int(effect.get("steps", 30))
	if permanent:
		GameState.unlock_world(destination)
		GameState.travel_to_world(destination)
		GameState.planar_return = {}
	elif not GameState.begin_planar_excursion(destination, steps, here, at):
		return _said("travel", false, "The ways will not open from here")
	MapManager.stash_current_map()
	MapManager.load_map("%s_01" % destination)
	var world_name: String = GameState.WORLDS[destination].get("name", destination)
	return _said("travel", true, ("A gate opens onto %s, and holds" % world_name) if permanent
		else ("The party slips into %s — %d steps before the pull home" % [world_name, steps]))


static func reveal(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var spec: Dictionary = _spec(effect)
	# A radius may be worked out (a scout reaches further with Logistics).
	if typeof(spec.get("radius", 0)) == TYPE_DICTIONARY:
		spec["radius"] = int(EffectResolver.magnitude(spec["radius"], ctx, ctx.caster))
	var found: Dictionary = MapManager.reveal(MapManager.get_party_position(), spec)
	var seen: Array[String] = []
	if str(found.get("nearest_name", "")) != "":
		seen.append("%s lies to the %s" % [found.nearest_name, found.nearest_dir])
	if int(found.get("mobs", 0)) > 0:
		seen.append("%d creature(s) sensed" % found.mobs)
	if int(found.get("objects", 0)) > 0:
		seen.append("%d place(s) revealed" % found.objects)
	if int(found.get("tiles", 0)) > 0:
		seen.append("%d tiles mapped" % found.tiles)
	return _said("reveal", not seen.is_empty(), " | ".join(seen) if not seen.is_empty() else "Nothing new to see")


static func affect_mob(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var hit: Dictionary = MapManager.affect_mob_at(ctx.target_pos, _spec(effect))
	if not hit.get("ok", false):
		return _said("affect_mob", false, "The spell finds nothing to work on — %s" % hit.get("reason", ""))
	var said: String = "%s is affected" % hit.name
	match str(effect.get("what", "")):
		"sleep":     said = "%s sleeps" % hit.name
		"befriend":  said = "%s no longer means you harm" % hit.name
		"displace":  said = "%s is swept aside" % hit.name
		"banish":    said = "%s is gone from the road" % hit.name
	return _said("affect_mob", true, said)


## The effect's own fields, as the spec MapManager reads.
static func _spec(effect: Dictionary) -> Dictionary:
	var spec: Dictionary = effect.duplicate()
	for k in ["op", "to", "if", "chance"]:
		spec.erase(k)
	return spec


static func _said(op: String, applied: bool, say: String, refund: bool = false) -> Dictionary:
	var e: Dictionary = EffectResolver._entry(op, null, applied, "" if applied else say, 0.0)
	e["detail"] = {"say": say, "refund": refund}
	return e


# ── The camp's ops (normalization loose ends: camp activities as data) ──────
# Each was the body of an old CampSystem activity function; each is universal (an
# event, a shrine or a rest may use it). `unit` is the recipient (a SheetUnit)
# for the per-member ops (calm, count, repair) and the effect's target for the
# once-only ones (EffectVocab.ONCE_WORLD_OPS). The performer is ctx.caster.

static func camp_op(op: String, effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var performer: Dictionary = _sheet(ctx.caster)
	var site: float = ctx.site_mult if bool(effect.get("site", false)) else 1.0
	match op:
		"calm":
			var sheet: Dictionary = _sheet(unit)
			if sheet.is_empty():
				return _said(op, false, "")
			var amount: float = EffectResolver.magnitude(effect.get("amount", 0), ctx, unit) * site
			PsychologySystem.decay_toward_baseline(sheet, amount)
			return _said(op, true, "")
		"purify_karma":
			var level: int = CharacterSystem.get_effective_skill_level(performer, str(effect.get("skill", "")))
			var r: Dictionary = KarmaSystem.perform_purification(level, int(effect.get("tier", 0)), site)
			if bool(r.get("success", false)):
				return _said(op, true, "~%d karma purified" % int(r.get("total", 0)))
			return _said(op, false, "the practice faltered — no karma purified")
		"purge_trait":
			return _purge_trait(performer, effect, _party(ctx))
		"count":
			var sheet: Dictionary = _sheet(unit)
			if sheet.is_empty():
				return _said(op, false, "")
			var name: String = str(effect.get("name", ""))
			var by: int = roundi(EffectResolver.magnitude(effect.get("by", 1), ctx, unit) * site)
			sheet[name] = int(sheet.get(name, 0)) + by
			return _said(op, true, "%s %d (+%d)" % [name.replace("_", " ").capitalize(), sheet[name], by])
		"repair":
			var sheet: Dictionary = _sheet(unit)
			for item_id in _worn_items(sheet):
				var max_dur: int = int(ItemSystem.get_item(item_id).get("max_durability", 0))
				if max_dur > 0:
					ItemSystem.update_item_durability(item_id, max_dur)
			return _said(op, true, "")
		"teach_spell":
			return _teach_spell(performer, _party(ctx))
		"improve_item":
			return _improve_item(performer, effect)
		"cure":
			var level: int = CharacterSystem.get_effective_skill_level(performer, str(effect.get("skill", "")))
			var lines: Array = []
			if str(effect.get("kind", "")) == "wounds":
				var r: Dictionary = WoundSystem.cure_wounds_field_surgery(performer,
					_party(ctx), bool(effect.get("all", false)))
				lines = r.get("messages", [])
			else:
				for member in _party(ctx):
					lines.append_array(WoundSystem.try_spiritual_cure(member, str(effect.get("skill", "")),
						level).get("messages", []))
			return _said(op, not lines.is_empty(), "\n".join(lines) if not lines.is_empty() else "nothing to treat")
		"camp_event":
			var event_id: String = EventManager.get_random_camp_event(GameState.current_world)
			var e: Dictionary = _said(op, event_id != "", "something else found the camp too" if event_id != "" else "")
			e["detail"]["camp_event_id"] = event_id
			return e
		"forage":
			return _forage(performer, effect, _party(ctx))
	return _said(op, false, "")


## The character sheet behind a unit (a SheetUnit off the battlefield).
static func _sheet(unit: Node) -> Dictionary:
	return unit.character_data if unit != null and "character_data" in unit else {}


## Every item `sheet` wears (its slots and both weapon sets).
static func _worn_items(sheet: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var equipment: Dictionary = sheet.get("equipment", {})
	for slot in equipment:
		var v: Variant = equipment[slot]
		if v is Dictionary:
			for sub in v:
				if str(v[sub]) != "":
					out.append(str(v[sub]))
		elif str(v) != "":
			out.append(str(v))
	return out


## The party the effects act on: the context's, else the game's.
static func _party(ctx: EffectContext) -> Array:
	return ctx.party if not ctx.party.is_empty() else CharacterSystem.get_party()


## The member of the party best at `skill` ({} for an empty party).
static func _best_at(skill: String, party: Array) -> Dictionary:
	var best: Dictionary = {}
	var top: int = -1
	for member in party:
		var lv: int = CharacterSystem.get_effective_skill_level(member, skill)
		if lv > top:
			top = lv
			best = member
	return best


## purge_trait: each of `by` in turn ({skill, min?}: the performer must have
## `min` of it); the party's best at that skill tries the traits that skill
## purges and no earlier entry's does. One trait at most.
static func _purge_trait(performer: Dictionary, effect: Dictionary, party: Array) -> Dictionary:
	var earlier: Array[String] = []
	var ease: int = int(effect.get("ease", 0))
	for b in effect.get("by", []):
		var skill: String = str(b.get("skill", ""))
		var who: Dictionary = _best_at(skill, party)
		var may: bool = CharacterSystem.get_effective_skill_level(performer, skill) >= int(b.get("min", 0))
		if may and not who.is_empty():
			for trait_id in who.get("traits", []).duplicate():
				var purgeable: Array = TraitSystem.get_trait(str(trait_id)).get("purgeable_by", [])
				if not skill in purgeable or earlier.any(func(e): return e in purgeable):
					continue
				if TraitSystem.try_purge(who, str(trait_id), skill, ease):
					return _said("purge_trait", true, "%s has shed the '%s' trait" % [who.get("name", "?"),
						TraitSystem.get_trait_name(str(trait_id))])
		earlier.append(skill)
	return _said("purge_trait", false, "")


## teach_spell: the most advanced spell the performer knows that a member
## lacks and can work (one of its schools at its level, as casting asks).
static func _teach_spell(performer: Dictionary, party: Array) -> Dictionary:
	var best: Dictionary = {}
	for spell_id in performer.get("known_spells", []):
		var spell: Dictionary = CombatManager.get_spell(str(spell_id))
		if spell.is_empty():
			continue
		for student in party:
			if str(spell_id) in student.get("known_spells", []) or not _can_learn(student, spell):
				continue
			if best.is_empty() or int(spell.get("level", 1)) > int(best.level):
				best = {"spell": str(spell_id), "student": student, "level": int(spell.get("level", 1))}
	if best.is_empty():
		return _said("teach_spell", false, "nobody here can take on anything %s knows" % performer.get("name", "the teacher"))
	var student: Dictionary = best.student
	if not student.has("known_spells"):
		student["known_spells"] = []
	student["known_spells"].append(best.spell)
	return _said("teach_spell", true, "teaches %s to %s" % [CombatManager.get_spell(best.spell).get("name", best.spell),
		student.get("name", "a companion")])


## Can this character work this spell's school at its level?
static func _can_learn(student: Dictionary, spell: Dictionary) -> bool:
	var required: int = int(spell.get("level", 1))
	for school in spell.get("schools", []):
		var skill_id: String = str(CharacterSystem.SCHOOL_SKILLS.get(str(school).to_lower(), str(school).to_lower()))
		if CharacterSystem.get_effective_skill_level(student, skill_id) >= required:
			return true
	return false


## improve_item: the first of `slots` the performer wears becomes its own copy
## (improving a sword must not improve every sword of that make) with its
## biggest stat `pct`% better, at least 1.
static func _improve_item(performer: Dictionary, effect: Dictionary) -> Dictionary:
	var slot: String = ""
	var item_id: String = ""
	for candidate in effect.get("slots", []):
		var found: String = ItemSystem.get_equipped_item(performer, str(candidate))
		if found != "":
			slot = str(candidate)
			item_id = found
			break
	if item_id == "":
		return _said("improve_item", false, "%s has nothing equipped to work on" % performer.get("name", "?"))
	var item: Dictionary = ItemSystem.get_item(item_id)
	var stats: Dictionary = item.get("stats", {})
	var primary: String = ""
	var best: float = -1.0
	for stat in stats:
		if (stats[stat] is int or stats[stat] is float) and float(stats[stat]) > best:
			best = float(stats[stat])
			primary = str(stat)
	if primary == "":
		return _said("improve_item", false, "%s cannot be improved" % item.get("name", item_id))
	var gain: int = maxi(1, int(ceil(best * float(effect.get("pct", 10)) / 100.0)))
	item["stats"][primary] = int(best) + gain
	if not str(item.get("name", "")).ends_with("(reinforced)"):
		item["name"] = "%s (reinforced)" % str(item.get("name", item_id))
	var new_id: String = ItemSystem.register_runtime_item(item)
	ItemSystem.swap_equipped(performer, slot, new_id)
	CharacterSystem.update_derived_stats(performer)
	return _said("improve_item", true, "%s: +%d %s" % [item.get("name", new_id), gain, primary])


## forage: what the ground under the party yields (terrain.json, Ground), one
## more of each per `per` levels of the performer's `skill`, the forager's
## world.forage_yield on top, food for half the party; a trained forager
## (forage_yield above 1) finds a little food even on barren ground.
static func _forage(performer: Dictionary, effect: Dictionary, party: Array) -> Dictionary:
	var level: int = CharacterSystem.get_effective_skill_level(performer, str(effect.get("skill", "")))
	var per: int = maxi(1, int(effect.get("per", 3)))
	var ground: int = MapManager.get_terrain(MapManager.party_position) if MapManager else 0
	var yields: Dictionary = Ground.forage_of(ground)
	var yield_mult: float = CharacterSystem.world_value(performer, "forage_yield", 1.0)
	var found: Dictionary = {}
	for supply in yields:
		var amount: int = int(yields[supply]) + level / per
		if yield_mult != 1.0:
			amount = int(ceil(amount * yield_mult))
		if supply == "food":
			amount += party.size() / 2
		if amount > 0:
			GameState.add_supply(supply, amount)
			found[supply] = amount
	if found.is_empty():
		if yield_mult <= 1.0:
			return _said("forage", false, "nothing on this ground")
		GameState.add_supply("food", 1)
		found["food"] = 1
	var parts: Array[String] = []
	for supply in found:
		parts.append("+%d %s" % [int(found[supply]), supply])
	return _said("forage", true, "%s: %s" % [MapManager.get_terrain_name(MapManager.party_position)
		if MapManager else "the ground", ", ".join(parts)])
