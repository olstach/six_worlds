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


static func reveal(effect: Dictionary, _ctx: EffectContext) -> Dictionary:
	var found: Dictionary = MapManager.reveal(MapManager.get_party_position(), _spec(effect))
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
