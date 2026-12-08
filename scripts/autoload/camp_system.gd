extends Node

## CampSystem — the camp menu and what doing an activity does.
## The activities are data: resources/data/camp_activities.json (normalization
## loose ends, Task 6). Each row says who can do it and what it costs; its
## `effects` are an effect list (EffectResolver.resolve_world, the performer as
## caster) — the same language a spell, an event or a shrine speaks.
## Camp rest gets 1 slot, Full Rest 2.
##
## A row's fields:
## skill_req: Dictionary — all entries must be met; checked as best-in-party per skill.
## skill_req_any: Array[Dictionary] — OR list; any one dict fully met by party = available.
## skill_req_any_weapon: int — available if any party member has any weapon skill >= this.
## unlock_req: String — an unlock (EffectVocab.UNLOCKS) someone in the party
##   must have (a perk's or an upgrade's `unlocks`), checked in addition to
##   whatever skill requirement the activity carries.
## min_tier: minimum rest tier (1=quick, 2=camp, 3=full). Quick has 0 slots so never shows.
## costs: {supply: amount} — spent when the activity is done, after `requires`.
## cost_cut: a borrowed number ({from, cap}) that takes that % off every cost
##   (never below 1): Deep Repair's smithing.
## requires: conditions on the performer and the world, checked before any
##   cost is spent (the sermon's two a night).
## message: what the camp log says ({performer} is the performer's name),
##   followed by what the effects said they did.
## effects: the effect list. One marked `needed` that does nothing refuses
##   the whole activity and gives its costs back.

const DATA_PATH: String = "res://resources/data/camp_activities.json"

const WEAPON_SKILLS: Array[String] = [
	"swords", "axes", "maces", "spears", "daggers", "unarmed", "ranged"
]

var _activities: Array = []


## Every camp activity, available or not (the camp menu's whole table).
func all_activities() -> Array:
	if _activities.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if not parsed is Dictionary:
			push_error("CampSystem: cannot read %s" % DATA_PATH)
			return []
		for row in parsed.get("activities", []):
			if row is Dictionary:
				_activities.append(row)
	return _activities


## One activity's row, or {}.
func get_activity(activity_id: String) -> Dictionary:
	for a in all_activities():
		if str(a.get("id", "")) == activity_id:
			return a
	return {}


func get_available_activities(party: Array, rest_tier: int, _is_safe_camp: bool,
		suppress_ids: Array = [], enhance_ids: Array = []) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for activity in all_activities():
		if activity.get("min_tier", 1) > rest_tier:
			continue
		if activity.get("id", "") in suppress_ids:
			continue
		if not _party_meets_req(party, activity):
			continue
		var out: Dictionary = activity.duplicate()
		out["performer"] = _best_performer(party, activity)
		out["costs"] = activity_costs(str(activity.get("id", "")), out["performer"])
		out["can_afford"] = _can_afford_costs(out["costs"])
		out["enhanced"] = activity.get("id", "") in enhance_ids
		result.append(out)
	return result


## What the activity costs when `performer` does it: its `costs`, less its
## `cost_cut` per cent (capped), each at least 1.
func activity_costs(activity_id: String, performer: Dictionary) -> Dictionary:
	var activity: Dictionary = get_activity(activity_id)
	var costs: Dictionary = (activity.get("costs", {}) as Dictionary).duplicate()
	var cut: Dictionary = activity.get("cost_cut", {})
	if cut.is_empty() or costs.is_empty():
		return costs
	var ctx := EffectContext.new()
	ctx.caster = SheetUnit.of(performer) if not performer.is_empty() else null
	var pct: float = minf(EffectResolver.borrow(cut, ctx, ctx.caster), 100.0)
	for kind in costs:
		costs[kind] = maxi(1, int(round(float(costs[kind]) * (1.0 - pct / 100.0))))
	return costs


## Returns true if the party can currently pay the extra activity costs.
func _can_afford_costs(costs: Dictionary) -> bool:
	for resource in costs:
		var needed: int = costs[resource]
		match resource:
			"herbs":    if GameState.herbs    < needed: return false
			"reagents": if GameState.reagents < needed: return false
			"scrap":    if GameState.scrap    < needed: return false
			"food":     if GameState.food     < needed: return false
	return true


## Roll for disturbance at rest start. Returns true if rest is disturbed.
func roll_disturbance(rest_tier: int, realm: String, hour_of_day: int) -> bool:
	var base_chance: float = [0.10, 0.15, 0.20][clampi(rest_tier - 1, 0, 2)]
	if realm in ["hell", "hungry_ghost"]:
		base_chance += 0.15
	if hour_of_day >= 20 or hour_of_day < 5:
		base_chance += 0.10
	if GameState.flags.get("guile_work_done", false):
		base_chance -= 0.20
		GameState.set_flag("guile_work_done", false)
	return randf() < base_chance


## Returns a preview dict for what sadhana tier would auto-select given the performer and current supplies.
func get_sadhana_preview(performer: Dictionary) -> Dictionary:
	var yoga_level   := CharacterSystem.get_effective_skill_level(performer, "yoga")
	var ritual_level := CharacterSystem.get_effective_skill_level(performer, "ritual")
	var ritual_tier := 0
	if ritual_level >= 2 and GameState.herbs >= 2:
		ritual_tier = 1
	if ritual_level >= 4 and GameState.reagents >= 2:
		ritual_tier = 2
	if ritual_level >= 6 and yoga_level >= 5 and GameState.reagents >= 3:
		ritual_tier = 3
	var tier_names := [
		"Yoga Practice (free)",
		"Smoke Offering (herbs: 2)",
		"Torma Offering (reagents: 2)",
		"Mandala Offering (reagents: 3)",
	]
	return {"tier_name": tier_names[ritual_tier], "tier": ritual_tier}


## Do an activity: check its `requires`, spend its costs, run its effects
## with `performer` as the caster (`enhanced`: the location's 1.5x on the
## effects marked `site`). An effect marked `needed` that did nothing refuses
## the activity and gives the costs back.
## Returns {message: String, ok: bool, camp_event_id?: String}.
func execute_activity(activity_id: String, performer: Dictionary, party: Array, enhanced: bool = false) -> Dictionary:
	var activity: Dictionary = get_activity(activity_id)
	if activity.is_empty():
		return {"message": "Activity '%s' does not exist." % activity_id, "ok": false}
	var who: String = str(performer.get("name", "Performer"))
	# A stub waits on something that is not there yet (its notes say what).
	if bool(activity.get("stub", false)):
		return {"message": "%s is not available yet." % str(activity.get("name", activity_id)), "ok": false}
	# requires: judged on the performer, before anything is spent.
	if not activity.get("requires", []).is_empty():
		var ctx := EffectContext.new()
		ctx.caster = SheetUnit.of(performer)
		for cond in activity["requires"]:
			if not EffectResolver._condition_met(cond, ctx, ctx.caster):
				return {"message": "%s cannot do that now." % who, "ok": false}
	var costs: Dictionary = activity_costs(activity_id, performer)
	if not _can_afford_costs(costs):
		return {"message": "Not enough supplies for %s." % str(activity.get("name", activity_id)), "ok": false}
	# What was really taken (a quartermaster's Logistics spends less), so a
	# refusal gives back exactly that.
	var spent: Dictionary = {}
	for kind in costs:
		var before: int = GameState.get_supply(str(kind))
		GameState.consume_supply(str(kind), int(costs[kind]))
		spent[kind] = before - GameState.get_supply(str(kind))
	var entries: Array[Dictionary] = EffectResolver.resolve_world(activity.get("effects", []), performer,
		{"id": "camp:" + activity_id, "site_mult": 1.5 if enhanced else 1.0, "party": party})
	var flat: Array[Dictionary] = _flatten(entries)
	var said: Array[String] = []
	var event_id: String = ""
	for entry in flat:
		var detail: Dictionary = entry.get("detail", {}) if entry.get("detail") is Dictionary else {}
		if bool(entry.get("needed", false)) and not bool(entry.get("applied", false)):
			for kind in spent:
				GameState.add_supply(str(kind), int(spent[kind]))
			return {"message": "%s: %s." % [who, str(detail.get("say", "nothing to work on"))], "ok": false}
		if str(detail.get("say", "")) != "" and bool(entry.get("applied", false)):
			said.append(str(detail["say"]))
		if str(detail.get("camp_event_id", "")) != "" and event_id == "":
			event_id = str(detail["camp_event_id"])
	var msg: String = str(activity.get("message", "{performer} is done.")).replace("{performer}", who)
	if not said.is_empty():
		msg += " " + "; ".join(said) + "."
	var result: Dictionary = {"message": msg, "ok": true}
	if event_id != "":
		result["camp_event_id"] = event_id
	return result


## The log with every first_of's inner entries in place of it.
func _flatten(entries: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in entries:
		var detail: Variant = entry.get("detail", {})
		if str(entry.get("op", "")) == "first_of" and detail is Dictionary and detail.has("effects"):
			out.append_array(_flatten(detail["effects"]))
		else:
			out.append(entry)
	return out


# ─── Requirement checking ────────────────────────────────────────────────────

func _party_meets_req(party: Array, activity: Dictionary) -> bool:
	# An unlock requirement gates on top of any skill requirement rather than
	# instead of it: Brew Coatings wants Alchemy 3 AND Applied Toxicology's
	# unlock, which is what the perk means by "can craft weapon coatings".
	if activity.has("unlock_req"):
		var anyone := false
		for char in party:
			if CharacterSystem.has_unlock(char, str(activity.unlock_req)):
				anyone = true
				break
		if not anyone:
			return false

	if activity.has("skill_req"):
		for skill_id: String in activity.skill_req:
			var min_level: int = activity.skill_req[skill_id]
			var best := 0
			for char in party:
				best = maxi(best, CharacterSystem.get_effective_skill_level(char, skill_id))
			if best < min_level:
				return false
		return true
	if activity.has("skill_req_any"):
		for req_dict in activity.skill_req_any:
			var met := true
			for skill_id: String in req_dict:
				var min_level: int = req_dict[skill_id]
				var best := 0
				for char in party:
					best = maxi(best, CharacterSystem.get_effective_skill_level(char, skill_id))
				if best < min_level:
					met = false
					break
			if met:
				return true
		return false
	if activity.has("skill_req_any_weapon"):
		var threshold: int = activity.skill_req_any_weapon
		for char in party:
			for ws: String in WEAPON_SKILLS:
				if CharacterSystem.get_effective_skill_level(char, ws) >= threshold:
					return true
		return false
	return true


func _best_performer(party: Array, activity: Dictionary) -> Dictionary:
	if party.is_empty():
		return {}
	var best_char: Dictionary = party[0]
	var best_score := -1
	for char in party:
		var score := _performer_score(char, activity)
		if score > best_score:
			best_score = score
			best_char = char
	return best_char


func _performer_score(char: Dictionary, activity: Dictionary) -> int:
	if activity.has("skill_req"):
		var total := 0
		for skill_id: String in activity.skill_req:
			total += CharacterSystem.get_effective_skill_level(char, skill_id)
		return total
	if activity.has("skill_req_any"):
		var best := 0
		for req_dict in activity.skill_req_any:
			var total := 0
			for skill_id: String in req_dict:
				total += CharacterSystem.get_effective_skill_level(char, skill_id)
			best = maxi(best, total)
		return best
	if activity.has("skill_req_any_weapon"):
		var best := 0
		for ws: String in WEAPON_SKILLS:
			best = maxi(best, CharacterSystem.get_effective_skill_level(char, ws))
		return best
	return 0


